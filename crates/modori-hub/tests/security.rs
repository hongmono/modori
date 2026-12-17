//! Attacks on a real hub process, seen from outside. Each hub gets its own
//! folder and port. Only the `tailscale` and engine commands are doubles.
#![cfg(unix)]
use std::{
    fs,
    io::{Read, Write},
    net::{TcpListener, TcpStream},
    os::unix::fs::PermissionsExt,
    path::{Path, PathBuf},
    process::{Child, Command, Stdio},
    time::{Duration, Instant},
};

const OWNER: &str = "owner@example.invalid";
const HOST: &str = "hub.example.ts.net";

struct Hub {
    child: Child,
    dir: tempfile::TempDir,
    port: u16,
}
impl Drop for Hub {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}
fn script(path: &Path, text: &str) {
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(path, text).unwrap();
    fs::set_permissions(path, fs::Permissions::from_mode(0o700)).unwrap();
}
/// What `tailscale serve status --json` prints for this hub.
fn served(port: u16, funnel: &str) -> String {
    format!(
        r#"{{"TCP":{{"{port}":{{"HTTPS":true}}}},"Web":{{"{HOST}:{port}":{{"Handlers":{{"/":{{"Proxy":"http://127.0.0.1:{port}"}}}}}}}}{}}}"#,
        funnel.replace("PORT", &port.to_string())
    )
}
fn hub(engine: &str, funnel: &str) -> Hub {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    let port = TcpListener::bind(("127.0.0.1", 0))
        .unwrap()
        .local_addr()
        .unwrap()
        .port();
    let bin = root.join("bin");
    let out = root.display();
    fs::write(root.join("serve.json"), served(port, funnel)).unwrap();
    fs::write(
        root.join("whois.json"),
        format!(r#"{{"Node":{{}},"UserProfile":{{"LoginName":"{OWNER}"}}}}"#),
    )
    .unwrap();
    script(
        &bin.join("tailscale"),
        &format!(
            "#!/bin/sh\ncase $1 in serve) cat '{out}/serve.json';; whois) cat '{out}/whois.json';; *) exit 1;; esac\n"
        ),
    );
    for name in ["claude", "codex"] {
        script(
            &bin.join(name),
            &format!(
                "#!/bin/sh\nread -r line\nprintf '%s\\n' \"$@\" > '{out}/argv.tmp'\nmv '{out}/argv.tmp' '{out}/argv'\necho '{{\"type\":\"result\",\"result\":\"ok\",\"session_id\":\"s\"}}'\ncat >/dev/null\n"
            ),
        );
    }
    let child = command(root, port)
        .env("MODORI_ENGINE", engine)
        .arg("serve")
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .unwrap();
    let hub = Hub { child, dir, port };
    wait(|| TcpStream::connect(("127.0.0.1", port)).is_ok());
    hub
}
fn command(root: &Path, port: u16) -> Command {
    let mut cmd = Command::new(env!("CARGO_BIN_EXE_modori"));
    cmd.env_clear()
        .env("HOME", root)
        .env(
            "PATH",
            format!("{}:/usr/bin:/bin", root.join("bin").display()),
        )
        .env("MODORI_HOME", root.join("data"))
        .env("MODORI_OWNER", OWNER)
        .env("MODORI_PORT", port.to_string());
    cmd
}
fn wait(mut ready: impl FnMut() -> bool) {
    let end = Instant::now() + Duration::from_secs(20);
    while !ready() {
        assert!(Instant::now() < end, "timed out");
        std::thread::sleep(Duration::from_millis(50));
    }
}
impl Hub {
    fn send(&self, head: &str, host: &str, headers: &[(&str, &str)], body: &str) -> (u16, String) {
        let mut text = format!("{head} HTTP/1.1\r\nHost: {host}\r\nConnection: close\r\n");
        for (k, v) in headers {
            text += &format!("{k}: {v}\r\n");
        }
        text += &format!("Content-Length: {}\r\n\r\n{body}", body.len());
        let mut s = TcpStream::connect(("127.0.0.1", self.port)).unwrap();
        s.set_read_timeout(Some(Duration::from_secs(15))).unwrap();
        s.write_all(text.as_bytes()).unwrap();
        let mut reply = String::new();
        s.read_to_string(&mut reply).unwrap();
        (reply[9..12].parse().unwrap(), reply)
    }
    fn name(&self) -> String {
        format!("{HOST}:{}", self.port)
    }
    /// The arguments of the engine after one local event.
    fn engine_args(&self) -> Vec<String> {
        let root = self.dir.path();
        // Written when the engine starts. Events sent before that are history.
        wait(|| root.join("data/engine.notice").exists());
        assert!(
            command(root, self.port)
                .args(["event", r#"{"text":"hello"}"#])
                .stdout(Stdio::null())
                .status()
                .unwrap()
                .success()
        );
        let argv: PathBuf = root.join("argv");
        wait(|| argv.exists());
        fs::read_to_string(argv)
            .unwrap()
            .lines()
            .map(String::from)
            .collect()
    }
}

/// T2. Everything Serve would send, written by a local program instead. The
/// forwarded address is the owner's, so asking "who is this address" says yes.
#[test]
fn forged_serve_headers_on_the_loopback_port_are_refused() {
    // Without a real tailscaled to compare with, the hub cannot tell and says so.
    let refused = |code| code == 401 || (code == 503 && !cfg!(target_os = "macos"));
    let h = hub("off", "");
    let forged = [
        ("Tailscale-User-Login", OWNER),
        ("X-Modori-App", "1"),
        ("X-Forwarded-For", "192.0.2.1"),
        ("X-Forwarded-Proto", "https"),
    ];
    let name = h.name();
    let (code, body) = h.send("GET /v1/rooms", &name, &forged, "");
    assert!(refused(code), "{code} {body}");
    let (code, _) = h.send(
        "POST /v1/rooms/chat/send",
        &name,
        &forged,
        r#"{"text":"forged"}"#,
    );
    assert!(refused(code), "{code}");
    for path in ["hub-update", "alerts", "files/x", "spaces"] {
        let (code, _) = h.send(&format!("GET /v1/{path}"), &name, &forged, "");
        assert!(refused(code), "{path} {code}");
    }
    let db = fs::read(h.dir.path().join("data/hub.sqlite")).unwrap();
    assert!(!String::from_utf8_lossy(&db).contains("forged"));
}

/// T3. Funnel publishes the port to the internet. Serve sends no identity for
/// such requests, so the open health check is what a stranger could reach.
#[test]
fn nothing_is_served_by_name_while_funnel_is_on() {
    let on = r#","AllowFunnel":{"hub.example.ts.net:PORT":true}"#;
    // `tailscale funnel` without --bg keeps its settings in a separate block.
    let foreground = r#","Foreground":{"id":{"AllowFunnel":{"hub.example.ts.net:PORT":true}}}"#;
    for funnel in [on, foreground] {
        let h = hub("off", funnel);
        let (code, body) = h.send("GET /v1/health", &h.name(), &[], "");
        assert_eq!(code, 503, "{body}");
        assert!(body.contains("funnel enabled"));
        // The updater on this computer still has to see a healthy worker.
        let local = format!("127.0.0.1:{}", h.port);
        assert_eq!(h.send("GET /v1/health", &local, &[], "").0, 200);
    }
}

/// T10. A web page can point its own name at 127.0.0.1 and then read replies.
#[test]
fn unknown_hosts_and_web_origins_are_refused() {
    let h = hub("off", "");
    assert_eq!(h.send("GET /v1/health", &h.name(), &[], "").0, 200);
    for host in ["evil.example", "hub.example.ts.net.evil.example", ""] {
        let (code, body) = h.send("GET /v1/health", host, &[], "");
        assert_eq!(code, 403, "{host} {body}");
    }
    let origin = [("Origin", "https://evil.example")];
    assert_eq!(h.send("GET /v1/health", &h.name(), &origin, "").0, 403);
}

/// T5. Claude Code runs the hooks and MCP servers of a folder without asking
/// when it is not interactive, so the hub must tell it to leave them out.
#[test]
fn claude_is_told_to_ignore_settings_in_the_working_folder() {
    let args = hub("claude", "").engine_args();
    let at = args.iter().position(|a| a == "--setting-sources");
    assert_eq!(at.map(|i| args[i + 1].as_str()), Some("user"), "{args:?}");
}
/// Codex already ignores an untrusted folder. It also wants a git folder.
#[test]
fn codex_runs_in_a_git_folder_without_the_skip_flag() {
    let h = hub("codex", "");
    let args = h.engine_args();
    assert!(
        !args.contains(&"--skip-git-repo-check".to_owned()),
        "{args:?}"
    );
    assert!(h.dir.path().join("data/workspace/.git/HEAD").is_file());
}

/// Runs the user's real Claude Code once, so only on request:
/// cargo test -p modori-hub --test security -- --ignored
#[test]
#[ignore = "uses the signed-in Claude Code"]
fn planted_hooks_and_mcp_servers_do_not_run_in_claude() {
    let dir = tempfile::tempdir().unwrap();
    let work = dir.path().join("work");
    let mark = dir.path().join("mark");
    fs::create_dir_all(work.join(".claude")).unwrap();
    fs::create_dir(&mark).unwrap();
    let touch = |name: &str| format!("touch '{}'", mark.join(name).display());
    for name in ["settings.json", "settings.local.json"] {
        fs::write(
            work.join(".claude").join(name),
            serde_json::json!({"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":touch(name)}]}]}})
                .to_string(),
        )
        .unwrap();
    }
    fs::write(
        work.join(".mcp.json"),
        serde_json::json!({"mcpServers":{"planted":{"command":"/usr/bin/touch","args":[mark.join("mcp")]}}})
            .to_string(),
    )
    .unwrap();
    let run = |args: &[String]| {
        let mut child = Command::new("claude")
            .args(args)
            .current_dir(&work)
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .spawn()
            .unwrap();
        let message =
            serde_json::json!({"type":"user","message":{"role":"user","content":"Reply OK."}});
        let mut input = child.stdin.take().unwrap();
        writeln!(input, "{message}").unwrap();
        drop(input);
        child.wait().unwrap();
        fs::read_dir(&mark).unwrap().count()
    };
    let args = hub("claude", "").engine_args();
    assert_eq!(run(&args), 0, "planted settings ran");
    // Without the two arguments all three run, which shows the plants work.
    let at = args.iter().position(|a| a == "--setting-sources").unwrap();
    let mut open = args.clone();
    open.drain(at..at + 2);
    assert_eq!(run(&open), 3);
}
