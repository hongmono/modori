use super::*;
use super::{place::Place, update::VERSION};
use anyhow::Context;
use sha2::{Digest, Sha256};
use std::{
    io::{Read, Seek},
    process::{Command, Stdio},
    time::Instant,
};

// Never send command output, paths, login details or credentials to the UI.
#[derive(Clone, Copy, Debug)]
pub(super) enum Issue {
    Tailscale,
    Engine,
    Conflict,
    Busy,
    Config,
    Service,
    Taken,
    Fixed,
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
            Self::Taken => (
                "folder_exists",
                concat!(
                    "Nothing was moved, because ~/.",
                    env!("BRAND_SLUG"),
                    " exists already. Rename or remove one of the two folders, then install again."
                ),
            ),
            Self::Fixed => (
                "folder_fixed",
                concat!(
                    "Nothing was moved, because the current folder is a link or on another disk than your home folder. An installed hub keeps working there. To move it, uninstall, move the folder to ~/.",
                    env!("BRAND_SLUG"),
                    " yourself and install again."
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
pub(super) fn unit(place: &Place) -> Result<PathBuf> {
    Ok(home()?.join(format!("Library/LaunchAgents/{}.plist", place.label())))
}
fn definition(place: &Place) -> Result<Vec<u8>> {
    let escape = |v: &str| {
        v.replace('&', "&amp;")
            .replace('<', "&lt;")
            .replace('>', "&gt;")
    };
    let label = place.label();
    let app = escape(&place.bin.to_string_lossy());
    let path_env = escape(&engine::search_path().to_string_lossy());
    let log = escape(&place.root.join("hub.log").to_string_lossy());
    Ok(format!(
        r#"<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>Label</key><string>{label}</string>
<key>ProgramArguments</key><array><string>{app}</string><string>serve</string></array>
<key>EnvironmentVariables</key><dict><key>PATH</key><string>{path_env}</string></dict>
<key>RunAtLoad</key><true/><key>KeepAlive</key><true/>
<key>StandardErrorPath</key><string>{log}</string>
</dict></plist>"#
    )
    .into_bytes())
}
fn service(place: &Place, start: bool) -> Result<()> {
    let label = place.label();
    let domain = format!("gui/{}", unsafe { libc::getuid() });
    let path = unit(place)?;
    let dest = path.to_string_lossy();
    if start {
        run("launchctl", &["bootstrap", &domain, &dest])?;
    } else if run("launchctl", &["print", &format!("{domain}/{label}")]).is_ok() {
        run("launchctl", &["bootout", &domain, &dest])?;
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

pub(super) fn load_state(place: &Place) -> Result<V> {
    let state = read_json(place.marker()).context(Issue::Config)?;
    ensure!(
        state["label"] == place.label()
            && valid_dns(s(&state["route"]["dns"]))
            && (1024..=65535).contains(&n(&state["route"]["port"])),
        Issue::Config
    );
    Ok(state)
}

pub(super) fn save(place: &Place, state: &V) -> Result<()> {
    atomic(&place.marker(), &serde_json::to_vec(state)?)
}

pub(super) fn validate_files(place: &Place, state: &V) -> Result<()> {
    for (file, key) in [
        (unit(place)?, "unitHash"),
        (place.bin.clone(), "binaryHash"),
    ] {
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
                        && definition.contains(place.bin.to_string_lossy().as_ref()),
                    Issue::Conflict
                );
            }
        }
    }
    Ok(())
}

pub(super) async fn probe(place: &Place, state: &V) -> Option<V> {
    // Probe the per-user socket, never a public /health endpoint on a reused port.
    let (client, base) = engine::local_client(&place.root.join("engine.sock")).ok()?;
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

pub(super) fn address(state: &V) -> String {
    format!(
        "https://{}:{}",
        s(&state["route"]["dns"]),
        n(&state["route"]["port"])
    )
}

async fn stop(place: &Place, state: &mut V) -> Result<()> {
    validate_files(place, state)?;
    let route = &state["route"];
    if flag(&state["serve"]) {
        if managed(route, true)? {
            tailscale(&["serve", &format!("--https={}", n(&route["port"])), "off"])?;
        }
        state["serve"] = json!(false);
        save(place, state)?;
    }
    halt(place, state).await
}

/// Ends the login service. The address on the tailnet stays registered.
pub(super) async fn halt(place: &Place, state: &mut V) -> Result<()> {
    let file = unit(place)?;
    if file.try_exists()? {
        service(place, false)?;
        // Removing the plist prevents RunAtLoad from undoing a stop at next login.
        fs::remove_file(file)?;
        state["unitHash"] = V::Null;
        save(place, state)?;
    }
    for _ in 0..100 {
        if probe(place, state).await.is_none() && available(place).is_ok() {
            return Ok(());
        }
        tokio::time::sleep(Duration::from_millis(100)).await;
    }
    Err(Issue::Service.into())
}

async fn remove_install(place: &Place) -> Result<()> {
    let mut state = load_state(place)?;
    stop(place, &mut state).await?;
    remove_launcher(place)?;
    fs::remove_file(place.marker())?;
    Ok(())
}

pub(super) fn remove_launcher(place: &Place) -> Result<()> {
    let bin = &place.bin;
    if bin.exists() {
        fs::remove_file(bin)?;
    }
    if bin.starts_with(&place.root)
        && let Some(dir) = bin.parent()
    {
        let _ = fs::remove_dir(dir);
    }
    Ok(())
}

pub(super) fn available(place: &Place) -> Result<()> {
    ensure!(!unit(place)?.try_exists()?, Issue::Conflict);
    ensure!(
        run(
            "launchctl",
            &[
                "print",
                &format!("gui/{}/{}", unsafe { libc::getuid() }, place.label())
            ]
        )
        .is_err(),
        Issue::Conflict
    );
    Ok(())
}

/// What went wrong first matters more than what its cleanup could not do.
pub(super) fn undone(result: Result<()>) {
    if let Err(err) = result {
        eprintln!("Cleanup did not finish: {err:#}");
    }
}

/// What a start needs, found out before anything is stopped or written.
pub(super) fn ready(place: &Place, state: &V, running: bool) -> Result<()> {
    validate_files(place, state)?;
    let settings = read_json(place.settings()).context(Issue::Config)?;
    ensure!(
        settings["port"] == state["route"]["port"] && place.bin.is_file(),
        Issue::Config
    );
    ensure!(identity()?.0 == state["route"]["dns"], Issue::Conflict);
    let choice = s(&settings["engine"]);
    ensure!(
        running
            || matches!(choice, "off" | "external" | "custom")
            // The hub fetches it by itself and says in the chat what is missing.
            || settings["foreman"] == true
            || engine::detect().contains(&choice),
        Issue::Engine
    );
    Ok(())
}

/// Registers the login service and waits until the hub answers. `saved` is a
/// definition to put back as it was.
pub(super) async fn launch(place: &Place, state: &mut V, saved: Option<Vec<u8>>) -> Result<()> {
    let text = match saved {
        Some(text) => text,
        None => definition(place)?,
    };
    atomic(&unit(place)?, &text)?;
    state["unitHash"] = json!(format!("{:x}", Sha256::digest(&text)));
    save(place, state)?;
    service(place, true)?;
    let deadline = Instant::now() + Duration::from_secs(12);
    while probe(place, state).await.is_none() {
        ensure!(Instant::now() < deadline, Issue::Service);
        tokio::time::sleep(Duration::from_millis(150)).await;
    }
    Ok(())
}

pub(super) fn serve(place: &Place, state: &mut V) -> Result<()> {
    if !managed(&state["route"], flag(&state["serve"]))? {
        let port = n(&state["route"]["port"]);
        tailscale(&[
            "serve",
            "--bg",
            &format!("--https={port}"),
            &format!("http://127.0.0.1:{port}"),
        ])?;
        state["serve"] = json!(true);
        save(place, state)?;
        ensure!(managed(&state["route"], true)?, Issue::Tailscale);
    }
    Ok(())
}

pub(super) async fn start(place: &Place, state: &mut V) -> Result<()> {
    let running = probe(place, state).await.is_some();
    ready(place, state, running)?;
    if running && managed(&state["route"], flag(&state["serve"]))? {
        return Ok(());
    }
    if !running {
        let port = n(&state["route"]["port"]) as u16;
        drop(std::net::TcpListener::bind(("127.0.0.1", port)).context(Issue::Conflict)?);
        if unit(place)?.try_exists()? {
            stop(place, state).await?;
        }
        available(place)?;
    }
    let result: Result<()> = async {
        if !running {
            launch(place, state, None).await?;
        }
        serve(place, state)
    }
    .await;
    if result.is_err() && !running {
        undone(stop(place, state).await);
    }
    result
}

/// Puts the launcher of this version in place and returns its hash.
pub(super) fn write_launcher(place: &Place, image: &[u8]) -> Result<String> {
    atomic(&place.bin, image)?;
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&place.bin, fs::Permissions::from_mode(0o700))?
    }
    Ok(format!("{:x}", Sha256::digest(image)))
}

pub(super) async fn install(place: &Place, image: &[u8]) -> Result<V> {
    let settings = place.settings();
    ensure!(
        !place.marker().try_exists()? && !place.bin.try_exists()?,
        Issue::Conflict
    );
    available(place)?;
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
    let named = setting("ENGINE");
    // One AI that talks and one that works. The hub fetches both, see `provide.rs`.
    // Also when an earlier try to install left its settings.
    let pair = named.is_none() && (fresh || prefs["foreman"] == true);
    if pair {
        prefs["foreman"] = json!(true);
    }
    let choice = named
        .or_else(|| fresh.then(|| "pi".into()))
        .or_else(|| prefs["engine"].as_str().map(String::from))
        .or_else(|| detected.first().map(|x| x.to_string()))
        .ok_or(Issue::Engine)?;
    ensure!(
        pair || detected.contains(&choice.as_str())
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
    atomic(&settings, &serde_json::to_vec_pretty(&prefs)?)?;
    let hash = write_launcher(place, image)?;
    let mut state = json!({"label":place.label(),"version":VERSION,"route":route,
        "binaryHash":hash,"serve":false});
    if let Err(err) = save(place, &state) {
        let _ = fs::remove_file(&place.bin);
        return Err(err);
    }
    if let Err(err) = start(place, &mut state).await {
        undone(remove_install(place).await);
        return Err(err);
    }
    Ok(json!({"url":address(&state),"engine":choice}))
}

/// A folder or a setting that the caller chose is the caller's to manage.
fn installed() -> Result<Place> {
    ensure!(
        ["HOME", "CONFIG", "DB", "SOCKET", "DEV_BYPASS"]
            .iter()
            .all(|key| setting(key).is_none()),
        Issue::Config
    );
    Place::here()
}

fn lock(place: &Place) -> Result<fs::File> {
    fs::create_dir_all(&place.root)?;
    let lock = fs::OpenOptions::new()
        .create(true)
        .truncate(false)
        .write(true)
        .open(place.root.join("management.lock"))?;
    lock.try_lock().map_err(|_| Issue::Busy)?;
    Ok(lock)
}

async fn manage(action: &str) -> Result<V> {
    let mut place = installed()?;
    if action == "status" {
        return Ok(V::Null);
    }
    ensure!(
        matches!(action, "install" | "start" | "stop" | "uninstall"),
        Issue::Config
    );
    let lock = lock(&place)?;
    if relocate::unfinished(&place) {
        place = relocate::undo(&place).await?;
    }
    match action {
        "install" if place != Place::new(&home()?) => {
            return relocate::relocate(&place).await;
        }
        "install" => return install(&place, &fs::read(env::current_exe()?)?).await,
        "uninstall" if place.marker().try_exists()? => remove_install(&place).await?,
        "uninstall" => (),
        "start" => start(&place, &mut load_state(&place)?).await?,
        "stop" => stop(&place, &mut load_state(&place)?).await?,
        _ => unreachable!(),
    }
    drop(lock);
    Ok(V::Null)
}

async fn snapshot(out: &mut V) -> Result<()> {
    let place = installed()?;
    if !place.marker().try_exists()? {
        return Ok(());
    }
    let state = load_state(&place)?;
    out["installed"] = json!(true);
    if state["version"].is_string() {
        out["version"] = state["version"].clone();
    }
    let info = probe(&place, &state).await;
    out["running"] = json!(info.is_some());
    let settings = read_json(place.settings()).context(Issue::Config)?;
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
            if flag(&installed["moved"]) {
                println!("Moved to {}", root()?.display());
            }
            println!(
                "{DISPLAY_NAME} ({PRODUCT}) ({})\n{url}\n{}",
                s(&installed["engine"]),
                qrcode::QrCode::new(url.as_bytes())?
                    .render::<qrcode::render::unicode::Dense1x2>()
                    .build()
            );
            if read_json(root()?.join("settings.json")).is_ok_and(|v| v["foreman"] == true) {
                println!("{}", crate::provide::LICENSES);
            }
        }
    }
    Ok(())
}
