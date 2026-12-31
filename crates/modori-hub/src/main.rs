use anyhow::{Result, anyhow, ensure};
use chrono::{SecondsFormat, Utc};
use modori_protocol::{AssistantProfile, HubEvent};
use rusqlite::{Connection, OptionalExtension, params};
use serde_json::{Value as V, json};
use std::{
    env, fs,
    path::{Path, PathBuf},
    sync::{Arc, Mutex},
    time::Duration,
};
mod about;
mod acp;
mod assistant;
mod bots;
mod buttons;
mod call;
mod capsule;
mod cards;
mod care;
mod character;
mod chat;
mod commitments;
mod content;
mod data;
mod day;
mod door;
mod engine;
mod extensions;
mod files;
mod foreman;
mod guess;
mod handoffs;
mod http;
mod input;
mod kit;
mod knowledge;
mod library;
mod looks;
mod machine;
mod models;
mod peer;
mod place;
mod plugin;
mod posts;
mod prefs;
mod profile;
mod programs;
mod provide;
mod push;
mod recall;
mod relocate;
mod room;
mod screens;
mod setup;
mod spaces;
mod spoken;
mod supervisor;
mod tailnet;
mod threads;
mod update;
mod voice;
mod widget_art;
mod widgets;
mod works;
mod writing;

#[cfg(not(target_os = "macos"))]
compile_error!("The hub runs on macOS only.");

const SLUG: &str = env!("BRAND_SLUG");
const PRODUCT: &str = env!("BRAND_NAME_EN");
const DISPLAY_NAME: &str = env!("BRAND_NAME");

fn envvar(key: &str) -> Option<String> {
    env::var(key).ok().filter(|v| !v.is_empty())
}
fn setting(name: &str) -> Option<String> {
    envvar(&format!("MODORI_{name}")).or_else(|| envvar(&format!("MODORI_HUB_{name}")))
}
fn home() -> Result<PathBuf> {
    Ok(PathBuf::from(
        envvar("HOME").ok_or(anyhow!("home unavailable"))?,
    ))
}
fn root() -> Result<PathBuf> {
    match setting("HOME") {
        Some(x) => Ok(x.into()),
        None => place::root_in(&home()?),
    }
}
fn now() -> String {
    Utc::now().to_rfc3339_opts(SecondsFormat::Millis, true)
}
fn ms() -> i64 {
    Utc::now().timestamp_millis()
}
fn uid() -> String {
    uuid::Uuid::new_v4().to_string()
}
fn read_json(p: impl AsRef<Path>) -> Result<V> {
    Ok(serde_json::from_slice(&fs::read(p)?)?)
}
fn atomic(path: &Path, data: &[u8]) -> Result<()> {
    use std::io::Write;
    let dir = path.parent().ok_or(anyhow!("missing directory"))?;
    fs::create_dir_all(dir)?;
    let mut t = tempfile::NamedTempFile::new_in(dir)?;
    t.write_all(data)?;
    t.as_file().sync_all()?;
    t.persist(path)?;
    Ok(())
}
fn items(v: &V) -> &[V] {
    v.as_array().map(Vec::as_slice).unwrap_or_default()
}
fn s(v: &V) -> &str {
    v.as_str().unwrap_or_default()
}
fn n(v: &V) -> i64 {
    v.as_i64().unwrap_or_default()
}
fn flag(v: &V) -> bool {
    v.as_bool() == Some(true)
}
fn fields(v: &V, allowed: &str) -> Result<()> {
    check(
        v.as_object()
            .is_some_and(|m| m.keys().all(|k| allowed.split_whitespace().any(|a| k == a))),
        400,
    )
}
fn label(v: &V, max: usize) -> Result<&str> {
    let t = s(v).trim();
    check(!t.is_empty() && t.encode_utf16().count() <= max, 400)?;
    Ok(t)
}
fn valid_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 100
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"_-.".contains(&b))
        && !matches!(id, "." | "..")
}
fn positive(v: &V) -> Result<i64> {
    let i = n(v);
    check((1..=9007199254740991).contains(&i), 400)?;
    Ok(i)
}
fn merge(v: &mut V, more: V) {
    if let (Some(a), V::Object(b)) = (v.as_object_mut(), more) {
        a.extend(b)
    }
}
fn remove(v: &mut V, keys: &str) {
    if let Some(o) = v.as_object_mut() {
        for k in keys.split_whitespace() {
            o.remove(k);
        }
    }
}
#[derive(Debug)]
struct Failure(u16, String);
impl std::fmt::Display for Failure {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        write!(f, "{}", self.1)
    }
}
impl std::error::Error for Failure {}
fn fail(code: u16, msg: &str) -> anyhow::Error {
    Failure(code, msg.into()).into()
}
fn check(cond: bool, code: u16) -> Result<()> {
    if !cond {
        return Err(fail(code, "invalid action"));
    }
    Ok(())
}

#[derive(Clone)]
struct Config {
    db: PathBuf,
    dir: PathBuf,
    socket: PathBuf,
    owner: String,
    dev: bool,
    port: u16,
    profile: AssistantProfile,
    settings: V,
    file: PathBuf,
    engine: Arc<Mutex<String>>,
    /// The channels in which another AI than the assistant answers.
    bots: bots::Bots,
    channels: Vec<V>,
    extensions: Vec<V>,
}
impl Config {
    fn load() -> Result<Self> {
        let root = root()?;
        let file = setting("CONFIG")
            .map(PathBuf::from)
            .unwrap_or(root.join("settings.json"));
        let settings = if file.try_exists()? {
            read_json(&file)?
        } else {
            json!({})
        };
        let db = setting("DB")
            .map(PathBuf::from)
            .unwrap_or(root.join("hub.sqlite"));
        let dir = db.parent().ok_or(anyhow!("bad DB path"))?.to_owned();
        let socket = setting("SOCKET")
            .map(PathBuf::from)
            .unwrap_or(dir.join("engine.sock"));
        let profile: AssistantProfile =
            serde_json::from_value(settings.get("profile").cloned().unwrap_or(json!({})))?;
        ensure!(
            valid_id(&profile.assistant_id) && !profile.name.trim().is_empty(),
            "invalid profile"
        );
        let owner = setting("OWNER").unwrap_or_else(|| s(&settings["owner"]).into());
        let dev = setting("DEV_BYPASS").as_deref() == Some("1");
        let port = match setting("PORT") {
            Some(p) => p.parse()?,
            None => serde_json::from_value(settings.get("port").cloned().unwrap_or(json!(17862)))?,
        };
        let mut channels = vec![json!({"id":"chat","title":profile.name,"kind":"chat"})];
        let mut extensions: Vec<V> = Vec::new();
        let builtin = extensions::builtin_alerts(&settings);
        for ext in items(&settings["extensions"]).iter().chain(&builtin) {
            register(
                ext.clone(),
                &profile.name,
                &file,
                &mut channels,
                &mut extensions,
            )?;
        }
        let engine = setting("ENGINE").unwrap_or_else(|| s(&settings["engine"]).to_owned());
        let config = Self {
            db,
            dir,
            socket,
            bots: Default::default(),
            owner,
            dev,
            port,
            profile,
            settings,
            file,
            engine: Arc::new(Mutex::new(engine)),
            channels,
            extensions,
        };
        ensure!(
            config.workspace().is_absolute(),
            "workspace requires absolute path"
        );
        Ok(config)
    }
    /// The folder every engine runs in. Memory, schedules and screens live here.
    fn workspace(&self) -> PathBuf {
        setting("WORKSPACE")
            .or_else(|| self.settings["workspace"].as_str().map(String::from))
            .map(PathBuf::from)
            .unwrap_or_else(|| self.dir.join("workspace"))
    }
    fn channel(&self, id: &str) -> &V {
        self.channels
            .iter()
            .find(|v| v["id"] == id)
            .unwrap_or(&V::Null)
    }
    fn transcript(&self, id: &str) -> bool {
        flag(&self.channel(id)["transcript"])
    }
    fn managed(&self, id: &str) -> bool {
        self.extensions
            .iter()
            .any(|e| items(&e["managedSpaces"]).iter().any(|v| v == id))
    }
}
/// Checks one manifest and adds it. `file` is where it was written, which is
/// where its pictures are looked up.
fn register(
    mut ext: V,
    name: &str,
    file: &Path,
    channels: &mut Vec<V>,
    extensions: &mut Vec<V>,
) -> Result<()> {
    ensure!(
        valid_id(s(&ext["id"])) && !extensions.iter().any(|x| x["id"] == ext["id"]),
        "duplicate or invalid extension"
    );
    let start = channels.len();
    for c in items(&ext["channels"]) {
        let mut c = c.clone();
        ensure!(
            matches!(s(&c["kind"]), "chat" | "forum")
                && !s(&c["title"]).is_empty()
                && valid_id(s(&c["id"]))
                && !channels.iter().any(|x| x["id"] == c["id"]),
            "duplicate or invalid channel"
        );
        c["title"] = json!(s(&c["title"]).replace("{name}", name));
        channels.push(c)
    }
    // Only publish the capability manifest. Local provider settings stay private.
    ext.as_object_mut().unwrap().retain(|k, _| {
        matches!(
            k.as_str(),
            "id" | "name"
                | "description"
                | "enabled"
                | "surfaces"
                | "features"
                | "commands"
                | "managedSpaces"
                | "spaces"
                | "icon"
                | "speaker"
        )
    });
    // A missing or oversized picture must never keep the hub from starting.
    if let Some(icon) = ext["icon"].as_str() {
        match extension_icon(file, icon) {
            Some(icon) => ext["icon"] = json!(icon),
            None => {
                ext.as_object_mut().unwrap().remove("icon");
            }
        }
    }
    ext["channels"] = json!(&channels[start..]);
    if !ext["name"].is_string() {
        ext["name"] = ext["id"].clone();
    }
    if !ext["description"].is_string() {
        ext["description"] = json!("");
    }
    if !ext["enabled"].is_boolean() {
        ext["enabled"] = json!(true);
    }
    for field in ["features", "commands", "spaces"] {
        if !ext[field].is_array() {
            ext[field] = json!([]);
        }
    }
    extensions.push(ext);
    Ok(())
}
/// A symbol name is drawn by the app. A PNG beside the settings file travels
/// inside the manifest so the sidebar needs no extra request.
fn extension_icon(settings: &std::path::Path, icon: &str) -> Option<String> {
    use base64::Engine as _;
    if !icon.ends_with(".png") {
        return (icon.len() <= 40 || icon.starts_with("data:image/png;base64,"))
            .then(|| icon.into());
    }
    let file = settings.parent()?.join(icon);
    if std::fs::metadata(&file).ok()?.len() > looks::ICON_FILE {
        return None;
    }
    let bytes = std::fs::read(file).ok()?;
    Some(format!(
        "data:image/png;base64,{}",
        base64::engine::general_purpose::STANDARD.encode(bytes)
    ))
}
struct Store {
    db: Connection,
    c: Config,
    plugin: Option<plugin::Plugin>,
    character: character::State,
    activity: plugin::Activity,
    services: V,
    push: push::Push,
    screen_hashes: screens::Hashes,
    widget_push: widgets::Signal,
    widget_requests: std::collections::HashMap<String, i64>,
    quiet: std::collections::HashSet<String>,
    /// The channels and extensions of the settings file.
    base: (Vec<V>, Vec<V>),
    files: files::Files,
    post_problems: Vec<String>,
    programs: std::collections::HashMap<String, programs::Status>,
    /// A change of the profile that waits for the end of a transaction, see prefs.rs.
    later: std::cell::RefCell<Option<V>>,
    /// Pictures of extensions that cannot be kept, by their hash. Tried once.
    unkept_icons: std::collections::HashSet<String>,
    calls: call::Calls,
}
impl std::ops::Deref for Store {
    type Target = Connection;
    fn deref(&self) -> &Connection {
        &self.db
    }
}
impl Store {
    fn open(mut c: Config) -> Result<Self> {
        fs::create_dir_all(&c.dir)?;
        let db = Connection::open(&c.db)?;
        {
            use std::os::unix::fs::PermissionsExt;
            fs::set_permissions(&c.db, fs::Permissions::from_mode(0o600))?;
        }
        db.busy_timeout(Duration::from_secs(5))?;
        db.execute_batch(include_str!("schema.sql"))?;
        c.load_profile(&db)?;
        for ch in &c.channels {
            if ch["kind"] == "chat" {
                db.execute(
                    "INSERT OR IGNORE INTO rooms(id,title,tags) VALUES(?,?,'[]')",
                    params![s(&ch["id"]), s(&ch["title"])],
                )?;
            }
        }
        let plugin = plugin::Plugin::start(&c)?;
        let mut st = Self {
            db,
            c,
            plugin,
            character: Default::default(),
            activity: Default::default(),
            services: json!([]),
            push: Default::default(),
            screen_hashes: Default::default(),
            widget_push: Default::default(),
            widget_requests: Default::default(),
            quiet: Default::default(),
            base: Default::default(),
            files: Default::default(),
            post_problems: vec![],
            programs: Default::default(),
            later: Default::default(),
            unkept_icons: Default::default(),
            calls: Default::default(),
        };
        st.base = (st.c.channels.clone(), st.c.extensions.clone());
        if !st.c.dev {
            st.screen_hashes = st.screen_signatures();
            st.load_extension_preferences()?;
            st.adopt_icons()?;
            st.seed_extensions()?;
        }
        if st.plugin.is_some() {
            st.refresh()?;
        }
        st.load_works()?;
        st.calls_apart()?;
        st.seat_foreman()?;
        // Neither may a file the assistant wrote.
        if st.poll_files().is_err() {
            eprintln!("extension files unavailable");
        }
        // A broken preference file must not keep the hub from starting.
        if st.sync_quiet().is_err() {
            eprintln!("extension settings unavailable");
        }
        Ok(st)
    }
    fn rows(&self, sql: &str, args: impl rusqlite::Params) -> Result<Vec<V>> {
        let mut stmt = self.prepare(sql)?;
        let cols = stmt.column_names().map(str::to_owned).collect::<Vec<_>>();
        let mut rows = stmt.query(args)?;
        let mut out = vec![];
        while let Some(r) = rows.next()? {
            let mut v = json!({});
            for (i, k) in cols.iter().enumerate() {
                use rusqlite::types::ValueRef::*;
                v[k] = match r.get_ref(i)? {
                    Null => V::Null,
                    Integer(x) => json!(x),
                    Real(x) => json!(x),
                    Text(x) => json!(std::str::from_utf8(x)?),
                    Blob(_) => return Err(anyhow!("binary column")),
                };
            }
            out.push(v);
        }
        Ok(out)
    }
    fn one(&self, sql: &str, args: impl rusqlite::Params) -> Result<V> {
        self.rows(sql, args)?
            .into_iter()
            .next()
            .ok_or_else(|| fail(404, "invalid action"))
    }
    fn scalar(&self, sql: &str, args: impl rusqlite::Params) -> Result<i64> {
        Ok(self.query_row(sql, args, |r| r.get(0))?)
    }
    fn transactionally<T>(&self, f: impl FnOnce() -> Result<T>) -> Result<T> {
        let t = self.unchecked_transaction()?;
        let r = f()?;
        t.commit()?;
        Ok(r)
    }
    fn change(&self, id: &str, kind: &str) -> Result<()> {
        self.execute(
            "INSERT INTO events(at,type,subject,data) VALUES(?,?,?,'{}')",
            params![now(), kind, id],
        )?;
        Ok(())
    }
    fn emit(&self, audience: &str, data: V) -> Result<()> {
        self.execute(
            "INSERT INTO deliveries(audience,data) VALUES(?,?)",
            params![audience, data],
        )?;
        Ok(())
    }
    fn events(&self, since: i64) -> Result<Vec<HubEvent>> {
        let mut stmt = self.prepare(
            "SELECT id,at,type,subject,data FROM events WHERE id>? ORDER BY id LIMIT 500",
        )?;
        Ok(stmt
            .query_map([since], |r| {
                Ok(HubEvent {
                    id: r.get(0)?,
                    at: r.get(1)?,
                    kind: r.get(2)?,
                    subject: r.get(3)?,
                    data: r.get(4)?,
                })
            })?
            .collect::<rusqlite::Result<_>>()?)
    }
}
#[derive(Clone)]
struct Hub {
    store: Arc<Mutex<Store>>,
    c: Arc<Config>,
    wake: tokio::sync::watch::Sender<u64>,
    writes: Arc<tokio::sync::RwLock<()>>,
    /// Channels with work in progress.
    running: Arc<std::sync::atomic::AtomicUsize>,
    /// Assistants whose program runs, see `room.rs`.
    assistants: Arc<std::sync::atomic::AtomicUsize>,
    tailnet: Arc<tailnet::Tailnet>,
    /// What the assistant's channels are answering, see `assistant.rs`.
    turns: assistant::Turns,
    /// Replies that are being written, by channel. They are nowhere else until
    /// they are whole, see `writing.rs`.
    writing: writing::Writing,
    /// What keeps the assistant from answering, see `care.rs`.
    care: care::Care,
    /// The voice call that is on, see `call.rs`.
    calls: call::Calls,
}
impl Hub {
    async fn run<T: Send + 'static>(
        &self,
        f: impl FnOnce(&mut Store) -> Result<T> + Send + 'static,
    ) -> Result<T> {
        let st = self.store.clone();
        tokio::task::spawn_blocking(move || {
            let mut g = st.lock().map_err(|_| anyhow!("db unavailable"))?;
            f(&mut g)
        })
        .await?
    }
    fn notify(&self) {
        self.wake.send_modify(|x| *x = x.wrapping_add(1))
    }
}
#[tokio::main]
async fn main() -> Result<()> {
    unsafe {
        libc::umask(0o077);
    }
    door::room();
    let args = env::args().skip(1).collect::<Vec<_>>();
    match args.first().map(String::as_str) {
        Some("supervise-jobs") => supervisor::serve().await,
        Some("check-plan") => supervisor::check_plan(Path::new(
            args.get(1).ok_or_else(|| anyhow!("invalid argument"))?,
        )),
        Some("hub") => {
            if !setup::desktop(&args[1..]).await {
                std::process::exit(1);
            }
            Ok(())
        }
        Some("install" | "uninstall" | "detect") => setup::command(&args).await,
        Some("serve" | "serve-worker") => {
            let c = Config::load()?;
            ensure!(
                setting("HOST").is_none_or(|h| h == "127.0.0.1"),
                "loopback required"
            );
            ensure!(c.dev || !c.owner.trim().is_empty(), "MODORI_OWNER required");
            if args[0] == "serve" && update::supervise_service(&c) {
                return update::supervise(&c).await;
            }
            ensure!(
                args[0] == "serve-worker" || envvar("MODORI_SUPERVISOR").is_none(),
                "supervisor requires stable launcher"
            );
            if args[0] == "serve-worker" {
                update::watch_parent()?;
            }
            let store = Store::open(c.clone())?;
            let hub = Hub {
                calls: store.calls.clone(),
                store: Arc::new(Mutex::new(store)),
                c: Arc::new(c),
                wake: tokio::sync::watch::channel(0).0,
                writes: Default::default(),
                running: Default::default(),
                assistants: Default::default(),
                tailnet: Arc::new(tailnet::Tailnet::new(setup::tailscale)),
                turns: Default::default(),
                writing: Default::default(),
                care: Default::default(),
            };
            engine::link_command(&hub.c);
            if care::on(&hub.c) {
                provide::use_own(&hub.c);
                provide::tidy();
            }
            update::resume(&hub);
            update::tidy(&hub.c);
            http::serve(hub).await
        }
        Some("program-guard") => programs::guard(&args[1..]).await,
        Some("extensions") => {
            files::cli(&Config::load()?);
            Ok(())
        }
        Some("assistant-tools") => assistant::serve().await,
        Some("schedules") => {
            library::cli(&Config::load()?);
            Ok(())
        }
        Some("send" | "ask" | "react" | "status" | "event" | "settings" | "watchers") => {
            engine::cli(Config::load()?, &args).await
        }
        _ => {
            println!(
                "{DISPLAY_NAME} ({PRODUCT})\n{SLUG} hub status|install|start|stop|uninstall --json\n{SLUG} install | uninstall | detect | serve | status | send TEXT | ask QUESTION OPTION... | react ID EMOJI | event JSON | settings [ID VALUE [DEVICE]] | watchers [ID on|off|run] | schedules | extensions"
            );
            Ok(())
        }
    }
}

#[cfg(test)]
mod tests;
