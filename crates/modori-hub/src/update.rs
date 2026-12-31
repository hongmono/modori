//! The installed service is a stable launcher. Versioned workers are never
//! overwritten in place.
use super::*;
use base64::{Engine, engine::general_purpose::STANDARD};
use ring::signature::{ED25519, UnparsedPublicKey};
use sha2::{Digest, Sha256};
use std::{io::Read, process::Stdio};
use tokio::{
    process::{Child, Command},
    sync::Mutex as AsyncMutex,
    time::sleep,
};

pub const VERSION: &str = match option_env!("MODORI_RELEASE_VERSION") {
    Some(v) => v,
    None => env!("CARGO_PKG_VERSION"),
};
/// GitHub repository and Ed25519 public key from branding.json. Empty in a fork
/// until it names its own, so a fork never installs somebody else's hub.
const RELEASES: &str = env!("BRAND_HUB_RELEASES");
const KEY: &str = env!("BRAND_HUB_UPDATE_KEY");
const MAX: usize = 128 * 1024 * 1024;
const RESTART: i32 = 75;
const BIN: &str = "hub";
const POLL: Duration = Duration::from_millis(200);
static RELEASE: AsyncMutex<Option<(std::time::Instant, Option<Package>)>> =
    AsyncMutex::const_new(None);
static JOB: AsyncMutex<()> = AsyncMutex::const_new(());

fn directory(c: &Config) -> PathBuf {
    c.dir.join("hub-updates")
}
pub fn supervise_service(c: &Config) -> bool {
    !c.dev
        && !RELEASES.is_empty()
        && (setting("UPDATES").as_deref() == Some("1")
            || c.dir.join("installed.json").is_file()
            || directory(c).join("active.json").is_file())
}

/// `"updates": false` in the settings file marks a hub that its owner replaces by hand,
/// with a build or extensions of its own. It wins over MODORI_UPDATES, which such a hub
/// may still set to run under the stable launcher.
fn enabled(c: &Config) -> bool {
    c.settings["updates"] != false
        && supervise_service(c)
        && setting("UPDATES").as_deref() != Some("0")
        && envvar("MODORI_WORKER_PROBE").is_some()
}

fn version(v: &str) -> Result<[u32; 3]> {
    let parts = v
        .split('.')
        .map(|p| {
            let n = p.parse::<u32>()?;
            ensure!(n.to_string() == p);
            Ok(n)
        })
        .collect::<Result<Vec<_>>>()?;
    ensure!(parts.len() == 3);
    Ok([parts[0], parts[1], parts[2]])
}
fn asset() -> Result<String> {
    let suffix = match env::consts::ARCH {
        "aarch64" => "macos-arm64",
        "x86_64" => "macos-x64",
        _ => anyhow::bail!("unsupported platform"),
    };
    Ok(format!("{SLUG}-{suffix}"))
}
#[derive(Clone)]
struct Package {
    version: String,
    hash: String,
    size: usize,
    envelope: Vec<u8>,
}
impl Package {
    fn verify(bytes: Vec<u8>, key: &[u8]) -> Result<Self> {
        ensure!(bytes.len() <= 16384);
        let signed: V = serde_json::from_slice(&bytes)?;
        let payload = STANDARD.decode(s(&signed["manifest"]))?;
        let sig = STANDARD.decode(s(&signed["signature"]))?;
        UnparsedPublicKey::new(&ED25519, key)
            .verify(&payload, &sig)
            .map_err(|_| anyhow!("signature"))?;
        let doc: V = serde_json::from_slice(&payload)?;
        // Only rollback-compatible releases can use the in-app update path.
        ensure!(doc["product"] == SLUG && doc["protocol"] == 1 && doc["storage"] == 1);
        let v = s(&doc["version"]);
        version(v)?;
        let item = &doc["assets"][asset()?];
        let hash = s(&item["sha256"]);
        ensure!(hash.len() == 64 && hash.bytes().all(|b| b.is_ascii_hexdigit()));
        let size = usize::try_from(n(&item["size"]))?;
        ensure!((1..=MAX).contains(&size));
        Ok(Self {
            version: v.into(),
            hash: hash.into(),
            size,
            envelope: bytes,
        })
    }
    fn check(&self, data: &[u8]) -> Result<()> {
        ensure!(data.len() == self.size && format!("{:x}", Sha256::digest(data)) == self.hash);
        Ok(())
    }
    fn stage(&self, dir: &Path, data: &[u8]) -> Result<()> {
        self.check(data)?;
        let path = dir.join(&self.hash).join(BIN);
        atomic(&path, data)?;
        {
            use std::os::unix::fs::PermissionsExt;
            fs::set_permissions(&path, fs::Permissions::from_mode(0o700))?;
        }
        atomic(&dir.join("pending.json"), &self.envelope)
    }
}
async fn download(path: &str, limit: usize) -> Result<Vec<u8>> {
    let client = reqwest::Client::builder()
        .https_only(true)
        .connect_timeout(Duration::from_secs(4))
        .timeout(Duration::from_secs(if limit <= 16384 { 6 } else { 180 }))
        .build()?;
    let mut res = client
        .get(format!("https://github.com/{RELEASES}/releases/{path}"))
        .send()
        .await?;
    ensure!(res.status() == 200 && res.content_length().is_none_or(|x| x <= limit as u64));
    let mut bytes = Vec::new();
    while let Some(part) = res.chunk().await? {
        ensure!(bytes.len() + part.len() <= limit);
        bytes.extend_from_slice(&part);
    }
    Ok(bytes)
}
async fn latest() -> Result<Package> {
    let mut cache = RELEASE.lock().await;
    if let Some((at, value)) = &*cache
        && at.elapsed().as_secs() < if value.is_some() { 900 } else { 60 }
    {
        return value.clone().ok_or(anyhow!("unavailable"));
    }
    let result = async {
        let bytes = download("latest/download/hub-update.json", 16384).await?;
        Package::verify(bytes, &STANDARD.decode(KEY)?)
    }
    .await;
    *cache = Some((std::time::Instant::now(), result.as_ref().ok().cloned()));
    result
}
fn progress(dir: &Path, phase: &str, target: &str) -> Result<()> {
    atomic(
        &dir.join("status.json"),
        &serde_json::to_vec(&json!({"phase":phase,"target":target,"at":now()}))?,
    )
}
pub async fn status(c: &Config) -> V {
    let managed = enabled(c);
    let mut out = json!({"version":VERSION,"managed":managed,"phase":"idle","messageIds":true});
    if !managed {
        return out;
    }
    if let Ok(state) = read_json(directory(c).join("status.json")) {
        merge(&mut out, state);
        // The name that apps know for it.
        if out["phase"] == "waiting" {
            out["phase"] = json!("draining")
        }
    }
    if s(&out["phase"]) == "restarting" || JOB.try_lock().is_err() {
        return out;
    }
    if let Ok(pkg) = latest().await {
        if version(&pkg.version).ok() > version(VERSION).ok() {
            out["latest"] = json!(pkg.version)
        }
    } else {
        out["checkFailed"] = json!(true)
    }
    out
}
pub async fn request(h: Hub, target: &str) -> Result<V> {
    check(enabled(&h.c), 403)?;
    let guard = JOB.try_lock().map_err(|_| fail(409, "busy"))?;
    check(
        read_json(directory(&h.c).join("status.json")).unwrap_or_default()["phase"] != "restarting",
        409,
    )?;
    let pkg = latest()
        .await
        .map_err(|_| fail(503, "release unavailable"))?;
    check(
        pkg.version == target && version(target)? > version(VERSION)?,
        409,
    )?;
    let dir = directory(&h.c);
    progress(&dir, "downloading", target)?;
    tokio::spawn(async move {
        let _guard = guard;
        if apply(&h, &dir, &pkg).await.is_err() {
            let _ = progress(&dir, "failed", &pkg.version);
        }
    });
    Ok(json!({"version":VERSION,"phase":"downloading","target":target,"managed":true}))
}
async fn apply(h: &Hub, dir: &Path, pkg: &Package) -> Result<()> {
    let bytes = download(&format!("download/v{}/{}", pkg.version, asset()?), pkg.size).await?;
    progress(dir, "verifying", &pkg.version)?;
    pkg.stage(dir, &bytes)?;
    progress(dir, "waiting", &pkg.version)?;
    let _rest = rest(h).await;
    h.run(|st| st.scalar("SELECT count(*) FROM rooms", []))
        .await?;
    progress(dir, "restarting", &pkg.version)?;
    sleep(Duration::from_millis(500)).await;
    std::process::exit(RESTART)
}
/// Waits until nothing is at work, for as long as that takes. An engine turn holds a read
/// permit until its cursor is written. Queueing for the write permit would turn away
/// every message and tool in the meantime, so this only looks whether it is free.
pub async fn rest(h: &Hub) -> tokio::sync::OwnedRwLockWriteGuard<()> {
    loop {
        if !h.calls.any()
            && let Ok(guard) = h.writes.clone().try_write_owned()
        {
            return guard;
        }
        sleep(Duration::from_secs(1)).await
    }
}
/// Goes on with an update that was still waiting when the hub stopped.
pub fn resume(h: &Hub) {
    if !enabled(&h.c) {
        return;
    }
    let dir = directory(&h.c);
    let state = read_json(dir.join("status.json")).unwrap_or_default();
    if state["phase"] != "waiting" {
        return;
    }
    let h = h.clone();
    tokio::spawn(async move {
        let target = s(&state["target"]);
        // After a start of the computer the network can take a while.
        for _ in 0..30 {
            if request(h.clone(), target).await.is_ok() {
                return;
            }
            sleep(Duration::from_secs(20)).await
        }
        let _ = progress(&dir, "failed", target);
    });
}

/// Deletes the versions before the previous one. The worker does it, because the
/// launcher that started it can be older than this rule.
pub fn tidy(c: &Config) {
    if !enabled(c) {
        return;
    }
    let dir = directory(c);
    // The launcher accepts this version a moment later. Until then this is the one before.
    let before = pointed(&dir, "active.json").ok().flatten();
    tokio::spawn(async move {
        // The launcher needs the version before until it has accepted this one.
        for _ in 0..60 {
            sleep(Duration::from_secs(1)).await;
            let Ok(_guard) = JOB.try_lock() else { continue };
            let (dir, before) = (dir.clone(), before.clone());
            let work = move || prune(&dir, &env::current_exe()?, before.as_deref());
            match tokio::task::spawn_blocking(work).await {
                Ok(Ok(true)) => return,
                Ok(Ok(false)) => (),
                other => return eprintln!("cannot delete old versions: {other:?}"),
            }
        }
    });
}
/// The folder name of the version that a signed pointer names.
fn pointed(dir: &Path, name: &str) -> Result<Option<String>> {
    let file = dir.join(name);
    if !file.try_exists()? {
        return Ok(None);
    }
    let payload = STANDARD.decode(s(&read_json(file)?["manifest"]))?;
    let doc: V = serde_json::from_slice(&payload)?;
    Ok(Some(s(&doc["assets"][asset()?]["sha256"]).to_owned()))
}
/// False while the launcher has not accepted the running version yet.
fn prune(dir: &Path, own: &Path, before: Option<&str>) -> Result<bool> {
    let dir = &dir.canonicalize()?;
    let hash = |exe: &Path| {
        let name = exe.strip_prefix(dir).ok()?.components().next()?;
        Some(name.as_os_str().to_string_lossy().into_owned())
    };
    // Empty for the launcher itself, which runs until the first update.
    let own = hash(&own.canonicalize()?).unwrap_or_default();
    let active = pointed(dir, "active.json")?.unwrap_or_default();
    if !own.is_empty() && own != active {
        return Ok(false);
    }
    let mut system = sysinfo::System::new()?;
    system.refresh_processes_specifics(
        sysinfo::ProcessesToUpdate::All,
        true,
        sysinfo::ProcessRefreshKind::nothing().with_exe(sysinfo::UpdateKind::Always),
    );
    let running: Vec<_> = system
        .processes()
        .values()
        .filter_map(|p| p.exe())
        .collect();
    ensure!(!running.is_empty(), "the running programs are unknown");
    let running: Vec<_> = running.into_iter().filter_map(hash).collect();
    let pending = pointed(dir, "pending.json")?.unwrap_or_default();

    let mut versions = Vec::new();
    for entry in fs::read_dir(dir)?.flatten() {
        let name = entry.file_name().to_string_lossy().into_owned();
        if name.len() == 64 && name.bytes().all(|b| b.is_ascii_hexdigit()) {
            versions.push((entry.metadata()?.modified()?, name));
        }
    }
    versions.sort();
    let file = dir.join("versions.json");
    let previous = match read_json(&file) {
        Ok(known) if known["current"] == own.as_str() => s(&known["previous"]).to_owned(),
        _ if before.is_some_and(|name| name != own) => before.unwrap_or_default().to_owned(),
        Ok(known) => s(&known["current"]).to_owned(),
        // Earlier versions did not note this. The latest download is the best guess.
        Err(_) => versions
            .iter()
            .rev()
            .map(|(_, name)| name)
            .find(|name| **name != own && **name != pending)
            .cloned()
            .unwrap_or_default(),
    };
    atomic(
        &file,
        &serde_json::to_vec(&json!({"current":own,"previous":previous}))?,
    )?;
    for (_, name) in versions {
        if ![&own, &active, &pending, &previous].contains(&&name) && !running.contains(&name) {
            let _ = fs::remove_dir_all(dir.join(&name));
        }
    }
    Ok(true)
}

// Parent death closes the pipe on every supported OS, including forced logout.
pub fn watch_parent() -> Result<()> {
    ensure!(envvar("MODORI_WORKER_PROBE").is_some());
    std::thread::spawn(|| {
        let _ = std::io::stdin().read(&mut [0u8]);
        std::process::exit(1)
    });
    Ok(())
}
fn installed(dir: &Path, name: &str, key: &[u8]) -> Result<(PathBuf, Package)> {
    let pkg = Package::verify(fs::read(dir.join(name))?, key)?;
    let path = dir.join(&pkg.hash).join(BIN);
    let meta = path.symlink_metadata()?;
    ensure!(meta.is_file() && meta.len() == pkg.size as u64);
    pkg.check(&fs::read(&path)?)?;
    Ok((path, pkg))
}
async fn launch(path: &Path, expected: &str, port: u16) -> Result<Child> {
    let probe = uid();
    let mut child = Command::new(path)
        .arg("serve-worker")
        .env("MODORI_WORKER_PROBE", &probe)
        .stdin(Stdio::piped())
        .kill_on_drop(true)
        .spawn()?;
    let client = reqwest::Client::builder()
        .no_proxy()
        .redirect(reqwest::redirect::Policy::none())
        .timeout(Duration::from_secs(1))
        .build()?;
    let ready = tokio::time::timeout(Duration::from_secs(30), async {
        let mut healthy = 0;
        loop {
            ensure!(child.try_wait()?.is_none(), "worker failed");
            if let Ok(res) = client
                .get(format!("http://127.0.0.1:{port}/v1/health"))
                .header("x-hub-probe", &probe)
                .send()
                .await
                && let Ok(v) = res.json::<V>().await
                && v["instance"] == probe
                && v["version"] == expected
                && v["ok"] == true
            {
                healthy += 1;
                if healthy >= 3 {
                    return Ok(());
                }
                sleep(POLL).await;
                continue;
            }
            healthy = 0;
            sleep(POLL).await;
        }
    })
    .await;
    if !matches!(ready, Ok(Ok(()))) {
        let _ = child.kill().await;
        anyhow::bail!("health probe failed")
    }
    Ok(child)
}
pub async fn supervise(c: &Config) -> Result<()> {
    let dir = directory(c);
    fs::create_dir_all(&dir)?;
    let lock = fs::OpenOptions::new()
        .create(true)
        .truncate(false)
        .write(true)
        .open(dir.join("launcher.lock"))?;
    lock.try_lock()?;
    let key = STANDARD.decode(KEY)?;
    let mut current = env::current_exe()?;
    let mut running = VERSION.to_owned();
    if dir.join("active.json").exists() {
        let (path, pkg) = installed(&dir, "active.json", &key)?;
        if version(&pkg.version)? > version(VERSION)? {
            current = path;
            running = pkg.version
        }
    }
    if let Ok(state) = read_json(dir.join("status.json"))
        && matches!(
            s(&state["phase"]),
            "downloading" | "verifying" | "draining" | "restarting"
        )
    {
        let target = s(&state["target"]);
        progress(
            &dir,
            if running == target {
                "completed"
            } else {
                "rolledBack"
            },
            target,
        )?;
    }
    let mut worker = launch(&current, &running, c.port).await?;
    let supervision = super::supervisor::run();
    tokio::pin!(supervision);
    loop {
        // Child::wait closes stdin unless we retain the pipe here.
        let _keep_alive = worker.stdin.take();
        let status = tokio::select! {
            status=worker.wait()=>status?,
            result=&mut supervision=>return result,
        };
        ensure!(status.code() == Some(RESTART), "worker stopped");
        // The previous pointer stays valid through verification, launch and health.
        let next: Result<_> = async {
            let (path, pkg) = installed(&dir, "pending.json", &key)?;
            let requested = read_json(dir.join("status.json"))?;
            ensure!(requested["phase"] == "restarting" && requested["target"] == pkg.version);
            ensure!(version(&pkg.version)? > version(&running)?);
            let mut child = launch(&path, &pkg.version, c.port).await?;
            if let Err(e) = atomic(&dir.join("active.json"), &pkg.envelope) {
                let _ = child.kill().await;
                return Err(e);
            }
            Ok((child, path, pkg.version))
        }
        .await;
        match next {
            Ok((child, path, v)) => {
                current = path;
                running = v;
                worker = child;
                let _ = progress(&dir, "completed", &running);
            }
            Err(_) => {
                let state = read_json(dir.join("status.json")).unwrap_or_default();
                let _ = progress(&dir, "rolledBack", s(&state["target"]));
                worker = launch(&current, &running, c.port).await?;
            }
        }
        let _ = fs::remove_file(dir.join("pending.json"));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use ring::signature::{Ed25519KeyPair, KeyPair};
    #[test]
    fn signature_target_and_payload_are_bound() {
        let key = Ed25519KeyPair::from_seed_unchecked(&[9; 32]).unwrap();
        let pk = key.public_key().as_ref();
        let doc = json!({"product":SLUG,"protocol":1,"storage":1,"version":"1.2.10",
            "assets":{(asset().unwrap()):{"size":3,"sha256":format!("{:x}",Sha256::digest(b"abc"))}}});
        let signed = |d: &V| {
            let raw = serde_json::to_vec(d).unwrap();
            serde_json::to_vec(&json!({"manifest":STANDARD.encode(&raw),"signature":STANDARD.encode(key.sign(&raw))})).unwrap()
        };
        let bytes = signed(&doc);
        assert!(Package::verify(bytes.clone(), &STANDARD.decode(KEY).unwrap()).is_err());
        let pkg = Package::verify(bytes.clone(), pk).unwrap();
        let dir = tempfile::tempdir().unwrap();
        assert!(pkg.stage(dir.path(), b"abd").is_err());
        assert!(!dir.path().join("pending.json").exists());
        pkg.stage(dir.path(), b"abc").unwrap();
        let (path, _) = installed(dir.path(), "pending.json", pk).unwrap();
        fs::write(&path, b"abd").unwrap();
        assert!(installed(dir.path(), "pending.json", pk).is_err());
        let mut other = doc.clone();
        other["version"] = json!("1.2.11");
        let mut tamper: V = serde_json::from_slice(&bytes).unwrap();
        tamper["manifest"] = json!(STANDARD.encode(serde_json::to_vec(&other).unwrap()));
        assert!(Package::verify(serde_json::to_vec(&tamper).unwrap(), pk).is_err());
        for (field, value) in [
            ("product", json!("other")),
            ("storage", json!(2)),
            ("assets", json!({})),
            ("version", json!("../")),
        ] {
            let mut invalid = doc.clone();
            invalid[field] = value;
            assert!(Package::verify(signed(&invalid), pk).is_err());
        }
        assert!(version("1.2.10").unwrap() > version("1.2.9").unwrap());
    }
    #[test]
    fn only_the_current_the_previous_and_running_versions_stay() {
        let tmp = tempfile::tempdir().unwrap();
        let dir = tmp.path().canonicalize().unwrap();
        let name = |c: &str| c.repeat(64);
        let add = |c: &str, data: &[u8]| {
            let path = dir.join(name(c)).join(BIN);
            atomic(&path, data).unwrap();
            // The time of a folder tells which one came later.
            std::thread::sleep(Duration::from_millis(20));
            path
        };
        let point = |file: &str, c: &str| {
            let doc = json!({"assets":{(asset().unwrap()):{"sha256":name(c)}}});
            let text = json!({"manifest":STANDARD.encode(doc.to_string())});
            atomic(&dir.join(file), text.to_string().as_bytes()).unwrap();
        };
        let left = || {
            let mut all: Vec<_> = fs::read_dir(&dir)
                .unwrap()
                .flatten()
                .filter(|e| e.path().is_dir())
                .map(|e| e.file_name().to_string_lossy()[..1].to_owned())
                .collect();
            all.sort();
            all.concat()
        };
        for c in ["1", "2", "3"] {
            add(c, b"x");
        }
        fs::create_dir(dir.join("other")).unwrap();
        let four = add("4", b"x");
        point("active.json", "3");
        // Still a trial of the launcher, which goes back to 3 when it fails.
        assert!(!prune(&dir, &four, None).unwrap());
        assert_eq!(left(), "1234o");
        point("active.json", "4");
        assert!(prune(&dir, &four, None).unwrap());
        assert_eq!(left(), "34o");
        // 5 was downloaded and never ran, so 4 stays the one before 6.
        add("5", b"x");
        let six = add("6", b"x");
        point("active.json", "6");
        assert!(prune(&dir, &six, None).unwrap());
        assert_eq!(left(), "46o");
        assert!(prune(&dir, &six, None).unwrap());
        assert_eq!(left(), "46o");
        {
            let old = dir.join(name("7")).join(BIN);
            fs::create_dir_all(old.parent().unwrap()).unwrap();
            fs::copy("/bin/sleep", &old).unwrap();
            let mut busy = std::process::Command::new(&old).arg("60").spawn().unwrap();
            prune(&dir, &six, None).unwrap();
            let kept = left();
            busy.kill().unwrap();
            busy.wait().unwrap();
            assert_eq!(kept, "467o");
            prune(&dir, &six, None).unwrap();
            assert_eq!(left(), "46o");
        }
        // 8 was tried after 6 and failed, so 6 stays the one before 9.
        fs::remove_file(dir.join("versions.json")).unwrap();
        add("8", b"x");
        let nine = add("9", b"x");
        point("active.json", "9");
        assert!(prune(&dir, &nine, Some(&name("6"))).unwrap());
        assert_eq!(left(), "69o");
    }
}
