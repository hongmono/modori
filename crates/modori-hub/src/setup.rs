use super::*;
use anyhow::Context;
use sha2::{Digest, Sha256};
use std::{
    io::{Read, Seek},
    process::{Command, Stdio},
    time::Instant,
};

// A previous installer registered the old executable as the service and
// hard-linked modori to it. Never infer ownership from the executable alone.
fn installed_slug() -> Result<&'static str> {
    if SLUG == "modori" {
        let folder = root()?;
        let marker = folder.join("installed.json");
        if folder.ends_with("mochi")
            && marker.try_exists()?
            && read_json(marker)?["label"] == "app.mochi.hub"
        {
            return Ok("mochi");
        }
    }
    Ok(SLUG)
}
fn service_label() -> Result<String> {
    Ok(format!("app.{}.hub", installed_slug()?))
}
use super::update::VERSION;

// Never send command output, paths, login details or credentials to the UI.
#[derive(Clone, Copy, Debug)]
enum Issue {
    Tailscale,
    Engine,
    Conflict,
    Busy,
    Config,
    Service,
}
impl Issue {
    fn info(self) -> (&'static str, &'static str) {
        match self {
            Self::Tailscale => (
                "tailscale_required",
                "Sign in to Tailscale and enable MagicDNS, HTTPS and Serve.",
            ),
            Self::Engine => (
                "engine_required",
                "Install and sign in to Claude Code, Codex CLI, omo, pi or Antigravity CLI.",
            ),
            Self::Conflict => (
                "conflict",
                "The service, executable, port or Tailscale route is already in use or has changed.",
            ),
            Self::Busy => ("busy", "Another hub operation is in progress."),
            Self::Config => (
                "invalid_config",
                concat!(
                    "Check the local ",
                    env!("BRAND_NAME_EN"),
                    " installation and settings."
                ),
            ),
            Self::Service => (
                "service_failed",
                concat!(
                    "The local ",
                    env!("BRAND_NAME_EN"),
                    " login service could not complete the operation."
                ),
            ),
        }
    }
}
impl std::fmt::Display for Issue {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        f.write_str(self.info().1)
    }
}
impl std::error::Error for Issue {}

fn run(program: &str, args: &[&str]) -> Result<String> {
    // A Serve approval prompt must not keep the desktop app waiting indefinitely.
    let mut stdout = tempfile::tempfile()?;
    let mut cmd = Command::new(program);
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x08000000); // CREATE_NO_WINDOW
    }
    let mut child = cmd
        .args(args)
        // Tailscale.app is also its command line tool and needs to be told.
        .env("TAILSCALE_BE_CLI", "1")
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .stdout(stdout.try_clone()?)
        .spawn()?;
    let start = Instant::now();
    loop {
        if let Some(status) = child.try_wait()? {
            ensure!(
                status.success(),
                "{program} {} failed",
                args.first().unwrap_or(&"")
            );
            stdout.rewind()?;
            let mut output = Vec::new();
            stdout.read_to_end(&mut output)?;
            // Windows service tools can use the local console code page.
            return Ok(String::from_utf8_lossy(&output).into_owned());
        }
        if start.elapsed() > Duration::from_secs(10) {
            let _ = child.kill();
            let _ = child.wait();
            anyhow::bail!("service command timed out")
        }
        std::thread::sleep(Duration::from_millis(20));
    }
}
pub(super) fn tailscale(args: &[&str]) -> Result<String> {
    let exe = engine::executable("tailscale")
        .or_else(|| {
            let p = PathBuf::from("/Applications/Tailscale.app/Contents/MacOS/Tailscale");
            p.is_file().then_some(p)
        })
        .ok_or(Issue::Tailscale)?;
    run(exe.to_str().ok_or(anyhow!("invalid executable"))?, args).context(Issue::Tailscale)
}
pub(super) fn owned_route(status: &V, route: &V, owned: bool) -> Result<bool> {
    let port = n(&route["port"]).to_string();
    let key = format!("{}:{port}", s(&route["dns"]));
    let count = |v: &V| {
        v.as_object().map_or(0, |m| {
            m.keys()
                .filter(|k| k.ends_with(&format!(":{port}")))
                .count()
        })
    };
    let handlers = &status["Web"][&key]["Handlers"];
    let tcp = &status["TCP"][&port];
    ensure!(
        !flag(&status["AllowFunnel"][&key]),
        "Funnel enabled on this port"
    );
    if tcp.is_null() && count(&status["Web"]) == 0 {
        return Ok(false);
    }
    ensure!(
        owned
            && tcp["HTTPS"] == true
            && count(&status["Web"]) == 1
            && handlers.as_object().is_some_and(|m| m.len() == 1)
            && handlers["/"]["Proxy"] == format!("http://127.0.0.1:{port}"),
        "Serve configuration conflict. No route changed"
    );
    Ok(true)
}
fn managed(route: &V, owned: bool) -> Result<bool> {
    owned_route(
        &serde_json::from_str(&tailscale(&["serve", "status", "--json"])?)?,
        route,
        owned,
    )
    .context(Issue::Conflict)
}
fn bin() -> Result<PathBuf> {
    Ok(home()?
        .join(".local/bin")
        .join(format!("{}{}", installed_slug()?, env::consts::EXE_SUFFIX)))
}
fn legacy_alias() -> Result<PathBuf> {
    Ok(bin()?.with_file_name(if cfg!(windows) {
        "modori.exe"
    } else {
        "modori"
    }))
}
#[cfg(target_os = "macos")]
fn unit() -> Result<PathBuf> {
    Ok(home()?.join(format!("Library/LaunchAgents/{}.plist", service_label()?)))
}
#[cfg(target_os = "linux")]
fn unit() -> Result<PathBuf> {
    Ok(home()?.join(format!(
        ".config/systemd/user/{}-hub.service",
        installed_slug()?
    )))
}
#[cfg(windows)]
fn unit() -> Result<PathBuf> {
    Ok(root()?.join("service.xml"))
}
#[cfg(target_os = "macos")]
fn service(start: bool) -> Result<()> {
    let label = service_label()?;
    let domain = format!("gui/{}", unsafe { libc::getuid() });
    let path = unit()?;
    let dest = path.to_string_lossy();
    if start {
        let escape = |v: &str| {
            v.replace('&', "&amp;")
                .replace('<', "&lt;")
                .replace('>', "&gt;")
        };
        let app = escape(&bin()?.to_string_lossy());
        let path_env = escape(&engine::search_path().to_string_lossy());
        let log = escape(&root()?.join("hub.log").to_string_lossy());
        atomic(
            &path,
            format!(
                r#"<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>Label</key><string>{label}</string>
<key>ProgramArguments</key><array><string>{app}</string><string>serve</string></array>
<key>EnvironmentVariables</key><dict><key>PATH</key><string>{path_env}</string></dict>
<key>RunAtLoad</key><true/><key>KeepAlive</key><true/>
<key>StandardErrorPath</key><string>{log}</string>
</dict></plist>"#
            )
            .as_bytes(),
        )?;
        run("launchctl", &["bootstrap", &domain, &dest])?;
    } else if run("launchctl", &["print", &format!("{domain}/{label}")]).is_ok() {
        run("launchctl", &["bootout", &domain, &dest])?;
    }
    Ok(())
}
#[cfg(target_os = "linux")]
fn service(start: bool) -> Result<()> {
    let name = format!("{}-hub.service", installed_slug()?);
    if start {
        let quote = |v: &str| {
            v.replace('\\', "\\\\")
                .replace('"', "\\\"")
                .replace('%', "%%")
        };
        let app = quote(&bin()?.to_string_lossy()).replace('$', "$$");
        let path = quote(&engine::search_path().to_string_lossy());
        atomic(&unit()?, format!("[Unit]\nDescription={PRODUCT} Hub\n[Service]\nExecStart=\"{app}\" serve\nEnvironment=\"PATH={path}\"\nRestart=on-failure\nRestartSec=5\nUMask=0077\n[Install]\nWantedBy=default.target\n").as_bytes())?;
        run("systemctl", &["--user", "daemon-reload"])?;
        run("systemctl", &["--user", "enable", "--now", &name])?;
    } else {
        run("systemctl", &["--user", "disable", "--now", &name])?;
    }
    Ok(())
}
#[cfg(windows)]
fn service(start: bool) -> Result<()> {
    let label = service_label()?;
    if start {
        // The number of the account, because its name arrives in the local code page. Git also has a whoami.
        let whoami = PathBuf::from(env::var_os("SystemRoot").unwrap_or("C:\\Windows".into()))
            .join("System32/whoami.exe");
        let user = run(&whoami.to_string_lossy(), &["/user", "/fo", "csv", "/nh"])?;
        let user = user
            .split('"')
            .find(|part| part.starts_with("S-1-"))
            .ok_or(Issue::Service)?;
        let path = bin()?
            .to_string_lossy()
            .replace('&', "&amp;")
            .replace('<', "&lt;");
        let xml = format!(
            r#"<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
<Triggers><LogonTrigger><UserId>{user}</UserId></LogonTrigger></Triggers>
<Principals><Principal id="Author"><UserId>{user}</UserId><LogonType>InteractiveToken</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal></Principals>
<Settings><MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy><DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries><StopIfGoingOnBatteries>false</StopIfGoingOnBatteries><ExecutionTimeLimit>PT0S</ExecutionTimeLimit><RestartOnFailure><Interval>PT1M</Interval><Count>3</Count></RestartOnFailure></Settings>
<Actions Context="Author"><Exec><Command>{path}</Command><Arguments>serve</Arguments></Exec></Actions></Task>"#
        );
        // schtasks refuses a file that says UTF-8, and guesses wrongly without a mark.
        let text: Vec<u8> = std::iter::once(0xFEFF)
            .chain(xml.encode_utf16())
            .flat_map(u16::to_le_bytes)
            .collect();
        atomic(&unit()?, &text)?;
        run(
            "schtasks",
            &["/Create", "/TN", &label, "/XML", &unit()?.to_string_lossy()],
        )?;
        run("schtasks", &["/Run", "/TN", &label])?;
    } else if run("schtasks", &["/Query", "/TN", &label]).is_ok() {
        let _ = run("schtasks", &["/End", "/TN", &label]);
        run("schtasks", &["/Delete", "/TN", &label, "/F"])?;
    }
    Ok(())
}

fn valid_dns(dns: &str) -> bool {
    dns.len() <= 253
        && dns.ends_with(".ts.net")
        && dns.split('.').all(|part| {
            !part.is_empty()
                && part.len() <= 63
                && part.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'-')
        })
}

fn identity() -> Result<(String, String)> {
    let status: V =
        serde_json::from_str(&tailscale(&["status", "--json"])?).context(Issue::Tailscale)?;
    let dns = s(&status["Self"]["DNSName"]).trim_end_matches('.');
    ensure!(
        status["BackendState"] == "Running" && valid_dns(dns),
        Issue::Tailscale
    );
    let user = &status["Self"]["UserID"];
    let key = user
        .as_str()
        .map(String::from)
        .unwrap_or_else(|| user.to_string());
    Ok((
        dns.to_owned(),
        s(&status["User"][key]["LoginName"]).to_owned(),
    ))
}

fn digest(file: &Path) -> Result<String> {
    Ok(format!("{:x}", Sha256::digest(fs::read(file)?)))
}

fn load_state(marker: &Path) -> Result<V> {
    let state = read_json(marker).context(Issue::Config)?;
    ensure!(
        state["label"] == service_label()?
            && valid_dns(s(&state["route"]["dns"]))
            && (1024..=65535).contains(&n(&state["route"]["port"])),
        Issue::Config
    );
    Ok(state)
}

fn save(marker: &Path, state: &V) -> Result<()> {
    atomic(marker, &serde_json::to_vec(state)?)
}

fn validate_files(state: &V) -> Result<()> {
    for (file, key) in [(unit()?, "unitHash"), (bin()?, "binaryHash")] {
        if file.try_exists()? {
            ensure!(file.symlink_metadata()?.is_file(), Issue::Conflict);
            if let Some(hash) = state[key].as_str() {
                ensure!(digest(&file)? == hash, Issue::Conflict);
            } else if key == "unitHash" {
                // Installers predating desktop management did not record a hash.
                let definition = fs::read_to_string(file)?;
                ensure!(
                    state.get("unitHash").is_none()
                        && definition.contains("serve")
                        && definition.contains(bin()?.to_string_lossy().as_ref()),
                    Issue::Conflict
                );
            }
        }
    }
    Ok(())
}

async fn probe(state: &V) -> Option<V> {
    // Probe the per-user socket, never a public /health endpoint on a reused port.
    let (client, base) = engine::local_client(&root().ok()?.join("engine.sock")).ok()?;
    let info: V = client
        .get(format!("{base}/service"))
        .timeout(Duration::from_secs(1))
        .send()
        .await
        .ok()?
        .error_for_status()
        .ok()?
        .json()
        .await
        .ok()?;
    (info["port"] == state["route"]["port"] && info["version"].is_string()).then_some(info)
}

fn address(state: &V) -> String {
    format!(
        "https://{}:{}",
        s(&state["route"]["dns"]),
        n(&state["route"]["port"])
    )
}

async fn stop(marker: &Path, state: &mut V) -> Result<()> {
    validate_files(state)?;
    let route = &state["route"];
    if flag(&state["serve"]) {
        if managed(route, true)? {
            tailscale(&["serve", &format!("--https={}", n(&route["port"])), "off"])?;
        }
        state["serve"] = json!(false);
        save(marker, state)?;
    }
    let file = unit()?;
    if file.try_exists()? {
        service(false)?;
        // Removing the plist prevents RunAtLoad from undoing a stop at next login.
        fs::remove_file(file)?;
        state["unitHash"] = V::Null;
        save(marker, state)?;
    }
    for _ in 0..40 {
        if probe(state).await.is_none() {
            return Ok(());
        }
        tokio::time::sleep(Duration::from_millis(100)).await;
    }
    Err(Issue::Service.into())
}

async fn remove_install(marker: &Path) -> Result<()> {
    let mut state = load_state(marker)?;
    stop(marker, &mut state).await?;
    let alias = legacy_alias()?;
    let bin = bin()?;
    if installed_slug()? == "mochi"
        && flag(&state["alias"])
        && alias.exists()
        && bin.exists()
        && fs::read(&alias)? == fs::read(&bin)?
    {
        fs::remove_file(alias)?
    }
    if bin.exists() {
        #[cfg(unix)]
        fs::remove_file(bin)?;
        #[cfg(windows)]
        {
            let tmp = root()?.join(format!("removed-{}.exe", uid()));
            fs::rename(bin, &tmp)?;
            let _ = fs::remove_file(tmp);
        }
    }
    fs::remove_file(marker)?;
    Ok(())
}

fn available() -> Result<()> {
    ensure!(!unit()?.try_exists()?, Issue::Conflict);
    #[cfg(windows)]
    ensure!(
        run("schtasks", &["/Query", "/TN", &service_label()?]).is_err(),
        Issue::Conflict
    );
    #[cfg(target_os = "macos")]
    ensure!(
        run(
            "launchctl",
            &[
                "print",
                &format!("gui/{}/{}", unsafe { libc::getuid() }, service_label()?)
            ]
        )
        .is_err(),
        Issue::Conflict
    );
    Ok(())
}

/// What went wrong first matters more than what its cleanup could not do.
fn undone(result: Result<()>) {
    if let Err(err) = result {
        eprintln!("Cleanup did not finish: {err:#}");
    }
}

async fn start(marker: &Path, state: &mut V) -> Result<()> {
    validate_files(state)?;
    let route = &state["route"];
    let port = n(&route["port"]) as u16;
    let settings = read_json(root()?.join("settings.json")).context(Issue::Config)?;
    ensure!(settings["port"] == port && bin()?.is_file(), Issue::Config);
    ensure!(identity()?.0 == route["dns"], Issue::Conflict);
    let serving = managed(route, flag(&state["serve"]))?;
    let running = probe(state).await.is_some();
    if running && serving {
        return Ok(());
    }
    if !running {
        let choice = s(&settings["engine"]);
        ensure!(
            matches!(choice, "off" | "external" | "custom") || engine::detect().contains(&choice),
            Issue::Engine
        );
        drop(std::net::TcpListener::bind(("127.0.0.1", port)).context(Issue::Conflict)?);
        if unit()?.try_exists()? {
            stop(marker, state).await?;
        }
        available()?;
    }
    let result: Result<()> = async {
        if !running {
            let registered = service(true);
            if unit()?.try_exists()? {
                state["unitHash"] = json!(digest(&unit()?)?);
                save(marker, state)?;
            }
            registered?;
            let deadline = Instant::now() + Duration::from_secs(12);
            while probe(state).await.is_none() {
                ensure!(Instant::now() < deadline, Issue::Service);
                tokio::time::sleep(Duration::from_millis(150)).await;
            }
        }
        if !managed(&state["route"], flag(&state["serve"]))? {
            tailscale(&[
                "serve",
                "--bg",
                &format!("--https={port}"),
                &format!("http://127.0.0.1:{port}"),
            ])?;
            state["serve"] = json!(true);
            save(marker, state)?;
            ensure!(managed(&state["route"], true)?, Issue::Tailscale);
        }
        Ok(())
    }
    .await;
    if result.is_err() && !running {
        undone(stop(marker, state).await);
    }
    result
}

async fn install(marker: &Path) -> Result<V> {
    let settings = root()?.join("settings.json");
    ensure!(
        !marker.try_exists()? && !bin()?.try_exists()?,
        Issue::Conflict
    );
    available()?;
    let (dns, login) = identity()?;
    let owner = setting("OWNER").unwrap_or(login);
    ensure!(
        !owner.is_empty() && !owner.chars().any(|v| v.is_control() || v.is_whitespace()),
        Issue::Config
    );
    let port = setting("PORT")
        .unwrap_or("17862".into())
        .parse::<u16>()
        .context(Issue::Config)?;
    ensure!(port >= 1024, Issue::Config);
    let route = json!({"dns":dns,"port":port});
    managed(&route, false)?;
    drop(std::net::TcpListener::bind(("127.0.0.1", port)).context(Issue::Conflict)?);
    // An installation from before the assistant keeps answering as it did.
    let fresh = !settings.try_exists()?;
    let mut prefs = if !fresh {
        read_json(&settings).context(Issue::Config)?
    } else {
        json!({})
    };
    ensure!(prefs.is_object(), Issue::Config);
    let detected = engine::detect();
    let choice = setting("ENGINE")
        .or_else(|| prefs["engine"].as_str().map(String::from))
        .or_else(|| detected.first().map(|x| x.to_string()))
        .ok_or(Issue::Engine)?;
    ensure!(
        detected.contains(&choice.as_str())
            || matches!(choice.as_str(), "external" | "custom" | "off"),
        Issue::Engine
    );
    let mut profile: AssistantProfile =
        serde_json::from_value(prefs.get("profile").cloned().unwrap_or(json!({})))
            .context(Issue::Config)?;
    if prefs.get("profile").is_none() {
        profile.color = Some(env!("BRAND_COLOR").to_owned());
    }
    if let Some(name) = setting("NAME") {
        profile.name = name
    }
    merge(
        &mut prefs,
        json!({"profile":profile,"owner":owner,"port":port,"engine":choice}),
    );
    if fresh {
        prefs["assistant"] = json!(true);
    }
    let dest = bin()?;
    let image = fs::read(env::current_exe()?)?;
    atomic(&settings, &serde_json::to_vec_pretty(&prefs)?)?;
    atomic(&dest, &image)?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&dest, fs::Permissions::from_mode(0o700))?
    }
    let mut state = json!({"label":service_label()?,"version":VERSION,"route":route,
        "binaryHash":format!("{:x}",Sha256::digest(&image)),
        "serve":false});
    if let Err(err) = save(marker, &state) {
        let _ = fs::remove_file(dest);
        return Err(err);
    }
    if let Err(err) = start(marker, &mut state).await {
        undone(remove_install(marker).await);
        return Err(err);
    }
    Ok(json!({"url":address(&state),"engine":choice}))
}

fn marker() -> Result<PathBuf> {
    ensure!(
        ["HOME", "CONFIG", "DB", "SOCKET", "DEV_BYPASS"]
            .iter()
            .all(|key| setting(key).is_none()),
        Issue::Config
    );
    Ok(root()?.join("installed.json"))
}

async fn manage(action: &str) -> Result<V> {
    let marker = marker()?;
    if action == "status" {
        return Ok(V::Null);
    }
    ensure!(
        matches!(action, "install" | "start" | "stop" | "uninstall"),
        Issue::Config
    );
    let dir = root()?;
    fs::create_dir_all(&dir)?;
    let lock = fs::OpenOptions::new()
        .create(true)
        .truncate(false)
        .write(true)
        .open(dir.join("management.lock"))?;
    lock.try_lock().map_err(|_| Issue::Busy)?;
    match action {
        "install" => return install(&marker).await,
        "uninstall" if marker.try_exists()? => remove_install(&marker).await?,
        "uninstall" => (),
        "start" => start(&marker, &mut load_state(&marker)?).await?,
        "stop" => stop(&marker, &mut load_state(&marker)?).await?,
        _ => unreachable!(),
    }
    Ok(V::Null)
}

async fn snapshot(out: &mut V) -> Result<()> {
    let marker = marker()?;
    if !marker.try_exists()? {
        return Ok(());
    }
    let state = load_state(&marker)?;
    out["installed"] = json!(true);
    if state["version"].is_string() {
        out["version"] = state["version"].clone();
    }
    let info = probe(&state).await;
    out["running"] = json!(info.is_some());
    let settings = read_json(root()?.join("settings.json")).context(Issue::Config)?;
    out["engine"] = settings["engine"].clone();
    if let Some(info) = info {
        out["version"] = info["version"].clone();
        out["engine"] = info["engine"].clone();
        if flag(&state["serve"]) {
            ensure!(managed(&state["route"], true)?, Issue::Tailscale);
            out["url"] = json!(address(&state));
        }
    }
    Ok(())
}

pub async fn desktop(args: &[String]) -> bool {
    let result = match args {
        [action, option] if option == "--json" => manage(action).await,
        _ => Err(Issue::Config.into()),
    };
    let mut out = json!({"ok":true,"installed":false,"running":false,"engine":null,
        "version":VERSION,"url":null,"engines":engine::detect(),"error":null,"message":null});
    let status = snapshot(&mut out).await;
    if let Err(err) = result.and(status) {
        let issue = err
            .downcast_ref::<Issue>()
            .copied()
            .unwrap_or(Issue::Service);
        let (code, message) = issue.info();
        merge(&mut out, json!({"ok":false,"error":code,"message":message}));
    }
    println!("{out}");
    flag(&out["ok"])
}

pub async fn command(args: &[String]) -> Result<()> {
    match args[0].as_str() {
        "detect" => println!("{}", json!(engine::detect())),
        "uninstall" => {
            manage("uninstall").await?;
            println!("{PRODUCT} removed. Data retained at {}", root()?.display());
        }
        _ => {
            let installed = manage("install").await?;
            let url = s(&installed["url"]);
            println!(
                "{DISPLAY_NAME} ({PRODUCT}) ({})\n{url}\n{}",
                s(&installed["engine"]),
                qrcode::QrCode::new(url.as_bytes())?
                    .render::<qrcode::render::unicode::Dense1x2>()
                    .build()
            );
        }
    }
    Ok(())
}
