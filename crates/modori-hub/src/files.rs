//! Extensions written as files in the assistant's working folder.
//!
//! `extensions/<id>.json` uses the same manifest as `extensions[]` in
//! settings.json, plus what the assistant needs to act on it. Changes apply
//! without a restart. The settings file and other conversations keep their names
//! unless a file says `"replaces": true`. Then the file takes over the channel with
//! its messages, place and switch, and gives everything back when it is removed.
use super::*;
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, HashSet};

const LIMIT: u64 = 256 * 1024;
/// Parts of the hub that the app knows by name.
const RESERVED: [&str; 5] = ["chat", "approvals", "sessions", "t3", "__proto__"];
/// Built-in entries without a channel. A file can stand in for one of them.
const BUILTIN: [&str; 3] = ["library", "watchers", "spaces"];

#[derive(Deserialize, Clone, Default)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Manifest {
    id: Option<String>,
    name: Option<String>,
    description: Option<String>,
    icon: Option<String>,
    speaker: Option<String>,
    enabled: Option<bool>,
    #[serde(default)]
    channels: Vec<Channel>,
    #[serde(default)]
    commands: Vec<Named>,
    surfaces: Option<Vec<Surface>>,
    program: Option<Program>,
    /// More than one program, each with its own `id` and `name`.
    #[serde(default)]
    programs: Vec<Program>,
    /// Tools it gives the assistant, see `kit.rs`.
    #[serde(default)]
    tools: Vec<kit::Tool>,
    /// What the assistant has to know to use this extension.
    assistant: Option<String>,
    /// Takes over an extension or a channel that exists already.
    #[serde(default)]
    replaces: bool,
}
#[derive(Deserialize, Clone, Copy, PartialEq, Default)]
#[serde(rename_all = "lowercase")]
pub(super) enum Kind {
    #[default]
    Chat,
    Forum,
    /// One HTML file shown as the channel.
    Page,
}
#[derive(Deserialize, Clone)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(super) struct Channel {
    pub id: String,
    pub title: String,
    #[serde(default)]
    pub kind: Kind,
    #[serde(default)]
    read_only: bool,
    /// Whether the app has a place to write below it.
    #[serde(default = "yes")]
    input: bool,
    #[serde(default)]
    transcript: bool,
    #[serde(default)]
    notify: bool,
    /// Its name cannot be changed in the app.
    #[serde(default)]
    fixed: bool,
    /// The HTML file of a page, from the working folder.
    pub page: Option<String>,
    /// How the assistant should behave in this channel.
    pub instructions: Option<String>,
    /// Another AI than the assistant answers here.
    pub ai: Option<bots::Named>,
    #[serde(default = "on")]
    pub search: bool,
    pub view: Option<String>,
    pub sort: Option<String>,
    pub fields: Option<Vec<String>>,
    #[serde(default)]
    pub labels: BTreeMap<String, String>,
    pub layout: Option<V>,
}
#[derive(Deserialize, Clone)]
#[serde(untagged)]
enum Named {
    Name(String),
    Full(Command),
}
#[derive(Deserialize, Clone)]
#[serde(deny_unknown_fields)]
pub(super) struct Command {
    pub name: String,
    #[serde(default)]
    pub description: String,
    pub prompt: Option<String>,
}
#[derive(Deserialize, Clone)]
#[serde(deny_unknown_fields)]
struct Surface {
    kind: String,
    id: String,
    title: Option<String>,
    /// The same as for a channel. Only the list of tasks has one of its own.
    #[serde(default = "yes")]
    input: bool,
}
fn yes() -> bool {
    true
}
#[derive(Deserialize, Clone, PartialEq, Debug)]
#[serde(deny_unknown_fields)]
pub(super) struct Secret {
    pub name: String,
    pub label: String,
}
#[derive(Deserialize, Clone, Copy, PartialEq, Debug, Default)]
#[serde(rename_all = "lowercase")]
pub(super) enum Deliver {
    /// Wakes the assistant, which decides what to say.
    #[default]
    Assistant,
    /// Posts the output as it is, without using the assistant.
    Post,
    /// The other side of a conversation. The assistant's answer goes back to
    /// the program's standard input.
    Talk,
    /// Only keeps files up to date.
    None,
}
#[derive(Deserialize, Clone, PartialEq, Debug)]
#[serde(deny_unknown_fields)]
pub(super) struct Program {
    /// Only for an entry of `programs`.
    id: Option<String>,
    name: Option<String>,
    pub run: Vec<String>,
    /// Minutes between runs. Without it the program keeps running.
    pub every: Option<u64>,
    #[serde(default)]
    pub deliver: Deliver,
    pub room: Option<String>,
    pub prompt: Option<String>,
    /// At most one wake in this many minutes.
    pub gather: Option<u64>,
    /// At most this many wakes in an hour.
    pub limit: Option<usize>,
    #[serde(default)]
    pub secrets: Vec<Secret>,
    #[serde(default = "on")]
    pub enabled: bool,
    /// Whether the app lists it among the watchers.
    #[serde(default = "on")]
    pub listed: bool,
    /// The app's own screen it fills. It is told on its standard input while
    /// the owner looks at that screen.
    pub live: Option<String>,
}
fn on() -> bool {
    true
}

#[derive(Clone)]
pub(super) struct Entry {
    pub id: String,
    pub name: String,
    pub channels: Vec<Channel>,
    pub commands: Vec<Command>,
    pub programs: Vec<(String, String, Program)>,
    pub tools: Vec<kit::Tool>,
    pub assistant: Option<String>,
    pub replaces: bool,
    enabled: bool,
    manifest: V,
}
#[derive(Default)]
pub(super) struct Files {
    signature: Option<[u8; 32]>,
    pub entries: Vec<Entry>,
    pub problems: Vec<String>,
}
impl Files {
    pub fn channel(&self, id: &str) -> Option<&Channel> {
        self.entries
            .iter()
            .flat_map(|e| &e.channels)
            .find(|c| c.id == id)
    }
}

pub(super) fn name_ok(name: &str) -> bool {
    (1..=64).contains(&name.len())
        && name
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'-'))
}
/// Every regular `.json` file of a folder, in name order.
pub(super) fn json_files(dir: &Path, max: usize) -> Vec<(String, PathBuf)> {
    let mut names: Vec<_> = fs::read_dir(dir)
        .into_iter()
        .flatten()
        .filter_map(|e| {
            let e = e.ok()?;
            let name = e.file_name().into_string().ok()?;
            let stem = name.strip_suffix(".json")?.to_owned();
            (!stem.starts_with('.') && e.path().is_file()).then(|| (stem, e.path()))
        })
        .collect();
    names.sort();
    names.truncate(max);
    names
}
pub(super) fn read_limited(path: &Path, max: u64) -> Result<Vec<u8>, String> {
    let size = path.metadata().map_err(|_| "파일을 읽을 수 없음")?.len();
    if size > max {
        return Err(format!("파일이 {}KB보다 큼", max / 1024));
    }
    fs::read(path).map_err(|_| "파일을 읽을 수 없음".into())
}
fn parse(id: &str, raw: &[u8]) -> Result<Entry, String> {
    if !name_ok(id) {
        return Err("파일 이름은 영문·숫자·-·_ 64자 이하".into());
    }
    if RESERVED.contains(&id) {
        return Err("앱이 쓰는 이름이라 쓸 수 없음".into());
    }
    let m: Manifest = serde_json::from_slice(raw).map_err(|e| format!("형식 오류: {e}"))?;
    if m.id.as_deref().is_some_and(|v| v != id) {
        return Err("id는 파일 이름과 같아야 함".into());
    }
    if BUILTIN.contains(&id) && !(m.replaces && m.channels.is_empty()) {
        return Err(
            "앱이 쓰는 이름. 기본 기능을 대신하려면 `replaces`를 켜고 채널 없이 써야 함".into(),
        );
    }
    let short = |what: &str, text: &str, max: usize| {
        let n = text.trim().encode_utf16().count();
        if n == 0 || n > max {
            return Err(format!("{what}은(는) 1~{max}자"));
        }
        Ok(())
    };
    let mut m = m;
    if id == "alerts" && m.channels.is_empty() {
        // Turning the built-in channel on needs no more than a name.
        m.channels.push(Channel {
            id: "alerts".into(),
            title: m.name.clone().unwrap_or("알림".into()),
            kind: Kind::Chat,
            read_only: true,
            input: false,
            transcript: false,
            notify: false,
            fixed: false,
            page: None,
            instructions: None,
            ai: None,
            search: false,
            view: None,
            sort: None,
            fields: None,
            labels: Default::default(),
            layout: None,
        });
    }
    if id == "alerts" && m.surfaces.is_none() {
        m.surfaces = Some(vec![Surface {
            kind: "alerts".into(),
            id: "alerts".into(),
            title: None,
            input: false,
        }]);
    }
    let mut ids = HashSet::new();
    for c in &m.channels {
        if !name_ok(&c.id) || matches!(c.id.as_str(), "chat" | "t3") || !ids.insert(&c.id) {
            return Err(format!("채널 id `{}`를 쓸 수 없음", c.id));
        }
        short("채널 title", &c.title, 100)?;
        if let Some(text) = &c.instructions {
            short("instructions", text, 8000)?;
        }
        if let Some(ai) = &c.ai {
            ai.bot()?;
            if c.kind != Kind::Chat || c.transcript {
                return Err("ai는 chat 채널에만 쓸 수 있음".into());
            }
        }
        if c.kind == Kind::Page && c.page.as_deref().is_none_or(|p| !p.ends_with(".html"))
            || c.kind != Kind::Page && c.page.is_some()
        {
            return Err("page 채널에는 `page`에 .html 파일 경로가 필요".into());
        }
        if c.transcript && c.kind != Kind::Chat {
            return Err("transcript는 chat 채널에만 쓸 수 있음".into());
        }
        if c.kind == Kind::Forum {
            spaces::checked(posts::layout(c))
                .map_err(|_| format!("채널 `{}`의 화면 구성(view, sort, layout)이 잘못됨", c.id))?;
        }
    }
    let mut commands = vec![];
    for c in &m.commands {
        let c = match c {
            Named::Name(name) => Command {
                name: name.clone(),
                description: String::new(),
                prompt: None,
            },
            Named::Full(c) => c.clone(),
        };
        let name = c.name.trim_start_matches('/').to_owned();
        if name.is_empty()
            || name.chars().count() > 30
            || name.contains('/')
            || name.chars().any(|c| c.is_whitespace() || c.is_control())
        {
            return Err(format!(
                "명령 이름 `{}`를 쓸 수 없음(공백 없이 30자 이하)",
                c.name
            ));
        }
        if c.prompt.as_ref().is_some_and(|p| p.len() > 16384) || c.description.len() > 600 {
            return Err(format!("명령 `{name}`의 설명이 너무 김"));
        }
        commands.push(Command { name, ..c });
    }
    for x in m.surfaces.iter().flatten() {
        if !matches!(
            x.kind.as_str(),
            "chat" | "forum" | "tasks" | "alerts" | "screen" | "space" | "watchers"
        ) || !valid_id(&x.id)
        {
            return Err(
                "surfaces의 kind는 chat, forum, space, tasks, alerts, screen 중 하나".into(),
            );
        }
    }
    let name = m.name.clone().unwrap_or_else(|| {
        m.channels
            .first()
            .map_or(id.to_owned(), |c| c.title.clone())
    });
    short("name", &name, 100)?;
    let mut programs = vec![];
    if let Some(p) = m.program {
        programs.push((id.to_owned(), name.trim().to_owned(), p))
    }
    for p in m.programs {
        let (own, label) = (
            p.id.clone().unwrap_or_default(),
            p.name.clone().unwrap_or_default(),
        );
        if !name_ok(&own) || programs.iter().any(|x| x.0 == format!("{id}.{own}")) {
            return Err("programs의 항목마다 서로 다른 영문 id가 필요".into());
        }
        short("programs의 name", &label, 100)?;
        programs.push((format!("{id}.{own}"), label.trim().to_owned(), p))
    }
    if programs.len() > 50 {
        return Err("programs는 50개까지".into());
    }
    for (_, _, p) in &programs {
        programs::validate(p)?;
        if p.deliver == Deliver::Talk
            && !m
                .channels
                .iter()
                .any(|c| c.transcript && p.room.as_ref().is_none_or(|r| *r == c.id))
        {
            return Err("deliver가 talk이면 transcript 채널이 필요".into());
        }
    }
    kit::validate(id, &m.tools)?;
    if let Some(text) = &m.assistant {
        short("assistant", text, 4000)?;
    }
    // One private form and one file serve all of an extension.
    let mut secrets: Vec<Secret> = vec![];
    let main = programs.iter().find(|p| p.0 == id).map(|p| &p.2.secrets);
    for x in main
        .into_iter()
        .chain(m.tools.iter().map(|t| &t.secrets))
        .flatten()
    {
        if !secrets.iter().any(|y| y.name == x.name) {
            secrets.push(x.clone());
        }
    }
    programs::secrets_ok(&secrets)?;
    for t in m.tools.iter_mut().filter(|t| !t.secrets.is_empty()) {
        t.secrets.clone_from(&secrets);
    }
    for p in programs
        .iter_mut()
        .filter(|p| p.0 == id && !p.2.secrets.is_empty())
    {
        p.2.secrets.clone_from(&secrets);
    }
    let channels: Vec<_> = m
        .channels
        .iter()
        .filter(|c| c.kind != Kind::Page)
        .map(|c| {
            json!({"id":c.id,"title":c.title.trim(),"kind":if c.kind==Kind::Forum{"forum"}else{"chat"},
                "readOnly":c.read_only,"input":c.input,"transcript":c.transcript,"notify":c.notify,"fixed":c.fixed})
        })
        .collect();
    let mut manifest = json!({"id":id,"name":name.trim(),"description":m.description.unwrap_or_default(),
        "enabled":m.enabled.unwrap_or(true),"channels":channels,
        "commands":commands.iter().map(|c| &c.name).collect::<Vec<_>>()});
    let pages: Vec<_> = m
        .channels
        .iter()
        .filter(|c| c.kind == Kind::Page)
        .map(|c| &c.id)
        .collect();
    if !pages.is_empty() {
        manifest["spaces"] = json!(pages)
    }
    if let Some(icon) = m.icon {
        manifest["icon"] = json!(icon)
    }
    if let Some(speaker) = m.speaker {
        manifest["speaker"] = json!(speaker)
    }
    if let Some(list) = m.surfaces {
        manifest["surfaces"] = list
            .iter()
            .map(|x| {
                let mut v =
                    json!({"kind":x.kind,"id":x.id,"title":x.title.as_ref().unwrap_or(&name)});
                if !x.input {
                    v["input"] = json!(false)
                }
                v
            })
            .collect()
    }
    Ok(Entry {
        id: id.to_owned(),
        name: name.trim().to_owned(),
        channels: m.channels,
        commands,
        programs,
        tools: m.tools,
        assistant: m.assistant,
        replaces: m.replaces,
        enabled: m.enabled.unwrap_or(true),
        manifest,
    })
}
/// The valid files, what is wrong with the others, and the ids of those.
fn load(c: &Config) -> (Vec<Entry>, Vec<(String, String)>) {
    let (mut entries, mut broken) = (vec![], vec![]);
    for (id, path) in json_files(&c.workspace().join("extensions"), 200) {
        match read_limited(&path, LIMIT).and_then(|raw| parse(&id, &raw)) {
            Ok(entry) => entries.push(entry),
            Err(why) => broken.push((id, why)),
        }
    }
    (entries, broken)
}
/// Changes with any file of the folders below, without reading them.
pub(super) fn stamp(c: &Config) -> u64 {
    use std::hash::{Hash, Hasher};
    let mut hash = std::hash::DefaultHasher::new();
    if c.dev {
        return 0;
    }
    let mut folders = vec![
        c.workspace().join("extensions"),
        c.workspace().join("extensions/icons"),
        c.workspace().join("pages"),
    ];
    folders.extend(
        fs::read_dir(c.workspace().join("posts"))
            .into_iter()
            .flatten()
            .flatten()
            .map(|e| e.path()),
    );
    for entry in folders
        .iter()
        .filter_map(|f| fs::read_dir(f).ok())
        .flatten()
        .flatten()
    {
        let Ok(meta) = entry.metadata() else { continue };
        (entry.file_name(), meta.len(), meta.modified().ok()).hash(&mut hash);
    }
    hash.finish()
}
fn signature(c: &Config) -> [u8; 32] {
    let mut hash = Sha256::new();
    hash.update(c.profile.name.as_bytes());
    for (id, path) in json_files(&c.workspace().join("extensions"), 200) {
        hash.update(id.as_bytes());
        hash.update([0]);
        hash.update(read_limited(&path, LIMIT).unwrap_or_default());
        hash.update([0]);
    }
    for path in looks::drawings(c) {
        let meta = path.metadata().ok();
        let changed = meta.as_ref().and_then(|m| m.modified().ok());
        hash.update(format!(
            "{path:?} {:?} {changed:?}\0",
            meta.map(|m| m.len())
        ));
    }
    hash.finalize().into()
}

impl Store {
    pub(super) fn files_active(&self) -> bool {
        !self.c.dev
    }
    /// Whether a file stands for this extension.
    pub(super) fn has_file(&self, id: &str) -> bool {
        self.files.entries.iter().any(|e| e.id == id)
    }
    pub(super) fn state(&self, key: &str) -> Result<V> {
        Ok(self
            .query_row("SELECT value FROM file_state WHERE key=?", [key], |r| {
                r.get::<_, V>(0)
            })
            .optional()?
            .unwrap_or_default())
    }
    pub(super) fn set_state(&self, key: &str, value: V) -> Result<()> {
        if value.is_null() {
            self.execute("DELETE FROM file_state WHERE key=?", [key])?;
        } else {
            self.execute(
                "INSERT OR REPLACE INTO file_state VALUES(?,?)",
                params![key, value],
            )?;
        }
        Ok(())
    }
    /// Applies what changed in the working folder. Returns whether anything did.
    pub(super) fn poll_files(&mut self) -> Result<bool> {
        if !self.files_active() {
            return Ok(false);
        }
        let next = signature(&self.c);
        let changed = self.files.signature != Some(next);
        if changed {
            self.apply_files()?;
            self.files.signature = Some(next);
        }
        Ok(self.sync_posts()? | self.sync_pages()? | changed)
    }
    fn apply_files(&mut self) -> Result<()> {
        let (entries, broken) = load(&self.c);
        let mut problems: Vec<_> = broken
            .iter()
            .map(|(id, why)| format!("extensions/{id}.json: {why}"))
            .collect();
        // While a file is broken, its last working version stays in use.
        let kept: Vec<_> = self
            .files
            .entries
            .iter()
            .filter(|e| broken.iter().any(|(id, _)| *id == e.id))
            .cloned()
            .collect();
        let (mut channels, mut extensions) = self.base.clone();
        let mut used: Vec<Entry> = vec![];
        for entry in entries.into_iter().chain(kept) {
            // Names of the settings file that this file also uses.
            let same = |e: &V| {
                e["id"] == entry.id.as_str()
                    || ["channels", "spaces", "managedSpaces"].iter().any(|key| {
                        items(&e[key])
                            .iter()
                            .map(|c| c.as_str().unwrap_or(s(&c["id"])))
                            .any(|id| entry.channels.iter().any(|c| c.id == id))
                    })
            };
            let clash = items(&self.c.settings["extensions"]).iter().any(same);
            if clash && !entry.replaces {
                problems.push(format!(
                    "extensions/{}.json: settings.json의 확장과 id나 채널 id가 겹쳐 쓰지 않음. 이어받으려면 `\"replaces\":true`",
                    entry.id
                ));
                continue;
            }
            let place = self
                .c
                .workspace()
                .join("extensions")
                .join(format!("{}.json", entry.id));
            let mut taken = None;
            for c in &entry.channels {
                // A channel the owner made in another way keeps its name.
                if !entry.replaces
                    && c.id != "alerts"
                    && self.state(&format!("room:{}", c.id))?.is_null()
                    && self.scalar(
                        "SELECT count(*) FROM (SELECT id FROM rooms UNION SELECT id FROM spaces) WHERE id=?",
                        [&c.id],
                    )? > 0
                {
                    taken = Some(&c.id)
                }
            }
            if let Some(id) = taken {
                problems.push(format!(
                    "extensions/{}.json: 채널 id `{id}`는 이미 있는 대화가 쓰고 있음. 이어받으려면 `\"replaces\":true`",
                    entry.id
                ));
                continue;
            }
            let before = (channels.clone(), extensions.clone());
            if entry.replaces || entry.id == "alerts" {
                // What another file brought stays. The first one keeps the name.
                let gone: Vec<V> = extensions
                    .iter()
                    .filter(|e| same(e) && !used.iter().any(|u| e["id"] == u.id.as_str()))
                    .cloned()
                    .collect();
                extensions.retain(|e| !gone.contains(e));
                channels.retain(|c| {
                    !gone
                        .iter()
                        .any(|e| items(&e["channels"]).iter().any(|x| x["id"] == c["id"]))
                });
            }
            match register(
                entry.manifest.clone(),
                &self.c.profile.name,
                &place,
                &mut channels,
                &mut extensions,
            ) {
                Ok(()) => used.push(entry),
                Err(_) => {
                    (channels, extensions) = before;
                    problems.push(format!(
                        "extensions/{}.json: id나 채널 id가 다른 확장과 겹침",
                        entry.id
                    ))
                }
            }
        }
        let mut commands = HashSet::new();
        for e in &used {
            for c in &e.commands {
                if !commands.insert(c.name.clone()) {
                    problems.push(format!(
                        "extensions/{}.json: 명령 `/{}`가 겹침. 먼저 나온 것이 쓰임",
                        e.id, c.name
                    ))
                }
            }
        }
        self.c.channels = channels;
        self.c.extensions = extensions;
        self.c.apply_profile(self.c.profile.clone());
        self.c.name_bots(
            used.iter()
                .flat_map(|e| &e.channels)
                .filter_map(|c| Some((c.id.clone(), c.ai.as_ref()?.bot().ok()?)))
                .collect(),
        );
        self.files.entries = used.clone();
        problems.extend(self.collect_drawings()?);
        self.files.problems = problems;
        self.remember(&used, &broken)?;
        self.load_extension_preferences()?;
        self.sync_quiet()?;
        // Nobody is connected yet when the hub starts.
        if self.files.signature.is_some() {
            self.change("navigation", "chat.updated")?;
        }
        Ok(())
    }
    /// The app's switch and the file can both turn an extension on or off. The
    /// later change counts. Removing a file hides its channels and keeps the
    /// conversation for when it comes back.
    fn remember(&mut self, used: &[Entry], broken: &[(String, String)]) -> Result<()> {
        let mut prefs = self.preferences()?;
        let before = prefs.clone();
        let provider = self.controls_provider().is_some();
        let settings = self.c.settings["extensions"].clone();
        let registered = |id: &str| items(&settings).iter().any(|e| e["id"] == id);
        let mut switched = vec![];
        let mut forget = |id: &str| {
            remove(&mut prefs, id);
            if let Some(marks) = prefs["@deleted"].as_array_mut() {
                marks.retain(|v| v != id)
            }
        };
        self.transactionally(|| {
            for e in used {
                let programs = e.programs.iter().map(|(id, _, p)| {
                    (format!("switch:{id}"), format!("program:{id}"), p.enabled)
                });
                for (key, pref, value) in
                    std::iter::once((format!("ext:{}", e.id), e.id.clone(), e.enabled))
                        .chain(programs)
                {
                    let old = self.state(&key)?;
                    if old != value {
                        // A provider starts with every new one turned on.
                        if provider
                            && pref == e.id
                            && (!old.is_null() || !value && !registered(&e.id))
                        {
                            switched.push((e.id.clone(), value))
                        }
                        if !old.is_null() {
                            forget(&pref)
                        }
                        self.set_state(&key, json!(value))?;
                    }
                }
                for c in &e.channels {
                    if e.replaces && self.state(&format!("room:{}", c.id))?.is_null() {
                        self.take_over(&c.id)?
                    }
                    if c.kind == Kind::Chat {
                        self.execute(
                            "INSERT OR IGNORE INTO rooms(id,title,tags) VALUES(?,?,'[]')",
                            params![c.id, c.title],
                        )?;
                    }
                    if self.execute("DELETE FROM hidden_rooms WHERE id=?", [&c.id])? > 0 {
                        self.execute("UPDATE spaces SET archived=0 WHERE id=?", [&c.id])?;
                    }
                    self.set_state(&format!("room:{}", c.id), json!(e.id))?;
                }
            }
            for row in self.rows(
                "SELECT key,value FROM file_state WHERE key LIKE 'ext:%' OR key LIKE 'room:%'",
                [],
            )? {
                let (kind, id) = s(&row["key"]).split_once(':').unwrap_or_default();
                if kind == "ext" {
                    if !used.iter().any(|e| e.id == id) && !broken.iter().any(|(b, _)| b == id) {
                        forget(id);
                        forget(&format!("program:{id}"));
                        for row in self.rows(
                            "SELECT key FROM file_state WHERE substr(key,1,instr(key,':')) IN ('ext:','switch:','stopped:','ran:','asked:','last:')
                             AND (substr(key,instr(key,':')+1)=?1 OR instr(key,':'||?1||'.')>0)",
                            [id],
                        )? {
                            let key = s(&row["key"]);
                            let (kind, id) = key.split_once(':').unwrap_or_default();
                            if kind == "switch" {
                                forget(&format!("program:{id}"));
                                // Another program with the same id must not receive them.
                                self.drop_secrets(id);
                            }
                            if kind == "asked" {
                                self.drop_secrets(id);
                            }
                            self.set_state(key, V::Null)?
                        }
                    }
                } else if !used.iter().any(|e| e.channels.iter().any(|c| c.id == id)) {
                    // The built-in alerts channel takes its room back, and so does
                    // whoever had the channel before the file took it over.
                    if !self.give_back(id)? && id != "alerts" {
                        self.execute("INSERT OR IGNORE INTO hidden_rooms VALUES(?)", [id])?;
                        self.execute("UPDATE spaces SET archived=1 WHERE id=?", [id])?;
                    }
                }
            }
            Ok(())
        })?;
        if prefs != before {
            self.save_preferences(&prefs)?;
        }
        for (id, enabled) in switched {
            let change = modori_protocol::ExtensionChange::Toggle { id, enabled };
            self.save_extension(change)?;
        }
        Ok(())
    }
    /// Writes down what a channel looked like before a file took it over. Its
    /// messages, title, place and switch stay where they are.
    fn take_over(&self, id: &str) -> Result<()> {
        // A board or page of an earlier version may have no room of its own.
        if self.scalar(
            "SELECT count(*) FROM (SELECT id FROM rooms UNION SELECT id FROM spaces) WHERE id=?",
            [id],
        )? == 0
        {
            return Ok(());
        }
        let space = self
            .rows("SELECT data,due FROM spaces WHERE id=?", [id])?
            .pop();
        let mut was = json!({"posts":{}});
        if let Some(row) = space {
            let mut d: V = serde_json::from_str(s(&row["data"]))?;
            was["space"] = json!({"screen":d["screen"],"refresh":d["refresh"],"kind":d["kind"]});
            was["due"] = row["due"].clone();
            // A script of the old owner of this channel no longer fills it.
            if d["refresh"]["kind"] == "script" {
                d["refresh"] = V::Null;
                self.execute(
                    "UPDATE spaces SET data=?,due=NULL WHERE id=?",
                    params![d, id],
                )?;
            }
        }
        self.set_state(&format!("was:{id}"), was)
    }
    /// The other way round. False when the channel was made by the file.
    fn give_back(&self, id: &str) -> Result<bool> {
        let mut was = self.state(&format!("was:{id}"))?;
        if was.is_null() {
            return Ok(false);
        }
        let row = self
            .rows("SELECT data FROM spaces WHERE id=?", [id])?
            .pop()
            .filter(|_| was["space"].is_object());
        if let Some(row) = row {
            let mut d: V = serde_json::from_str(s(&row["data"]))?;
            merge(&mut d, was["space"].take());
            if d["kind"].is_null() {
                remove(&mut d, "kind")
            }
            d["revision"] = json!(n(&d["revision"]) + 1);
            self.execute(
                "UPDATE spaces SET data=?,due=?,contentVersion=contentVersion+1 WHERE id=?",
                params![d, was["due"].as_i64(), id],
            )?;
            self.change(id, "space.updated")?;
        }
        for (post, old) in was["posts"].as_object().into_iter().flatten() {
            self.return_post(post, old)?
        }
        self.execute("DELETE FROM file_posts WHERE forum=?", [id])?;
        for kind in ["was", "room", "forum", "page", "summary", "sections"] {
            self.set_state(&format!("{kind}:{id}"), V::Null)?
        }
        Ok(true)
    }
    /// What the assistant has to know about the room an event came from.
    pub(super) fn room_context(&self, event: &V) -> Result<V> {
        let room = s(&event["channelId"]);
        let forum = self
            .query_row("SELECT forum FROM rooms WHERE id=?", [room], |r| {
                r.get::<_, Option<String>>(0)
            })
            .optional()?
            .flatten();
        let channel = self.files.channel(forum.as_deref().unwrap_or(room));
        let mut out = json!({});
        if let Some(text) = channel.and_then(|c| c.instructions.as_ref()) {
            out["instructions"] = json!(text)
        }
        if let Some(name) = event["command"].as_str()
            && let Some(prompt) = self.command_named(name).and_then(|c| c.prompt.as_ref())
        {
            out["commandPrompt"] = json!(prompt)
        }
        if let Some(file) = self
            .query_row("SELECT file FROM file_posts WHERE id=?", [room], |r| {
                r.get::<_, String>(0)
            })
            .optional()?
        {
            out["postFile"] = json!(file)
        }
        let open = self.open_handoffs()?;
        if !open.is_empty() {
            out["handoffs"] = json!(open)
        }
        Ok(out)
    }
    pub(super) fn command_named(&self, name: &str) -> Option<&Command> {
        self.files
            .entries
            .iter()
            .flat_map(|e| &e.commands)
            .find(|c| c.name == name)
    }
    /// Everything in the working folder that the hub could not use.
    pub(super) fn file_problems(&self) -> Vec<String> {
        if !self.files_active() {
            return vec![];
        }
        let mut all = self.files.problems.clone();
        all.extend(self.post_problems.iter().cloned());
        all.extend(screens::problems(&self.c));
        all.extend(buttons::load(&self.c).1);
        all.extend(data::problems(&self.c));
        all
    }
}

/// Lets an engine check the files it has just written.
pub(super) fn cli(c: &Config) {
    let (entries, broken) = load(c);
    let mut problems: Vec<_> = broken
        .iter()
        .map(|(id, why)| format!("extensions/{id}.json: {why}"))
        .collect();
    let registered: HashSet<&str> = items(&c.settings["extensions"])
        .iter()
        .flat_map(|e| {
            std::iter::once(s(&e["id"])).chain(items(&e["channels"]).iter().map(|c| s(&c["id"])))
        })
        .collect();
    let mut seen: HashSet<String> = HashSet::new();
    for e in &entries {
        if registered.contains(e.id.as_str()) && !e.replaces {
            problems.push(format!(
                "extensions/{}.json: id가 settings.json과 겹침. 이어받으려면 `\"replaces\":true`",
                e.id
            ));
        }
        for ch in &e.channels {
            if !seen.insert(ch.id.clone()) || registered.contains(ch.id.as_str()) && !e.replaces {
                problems.push(format!(
                    "extensions/{}.json: 채널 id `{}`가 겹침",
                    e.id, ch.id
                ));
            }
            if ch.kind == Kind::Forum {
                problems.extend(posts::faults(c, &ch.id));
            }
        }
    }
    problems.extend(screens::problems(c));
    problems.extend(buttons::load(c).1);
    problems.extend(data::problems(c));
    problems.extend(
        library::load(c)
            .1
            .into_iter()
            .map(|p| format!("schedules.json: {p}")),
    );
    let list: Vec<_> = entries
        .iter()
        .map(|e| {
            json!({"id":e.id,"name":e.name,"channels":e.channels.iter().map(|c| &c.id).collect::<Vec<_>>(),
                "commands":e.commands.iter().map(|c| format!("/{}",c.name)).collect::<Vec<_>>(),
                "programs":e.programs.iter().map(|(_, _, p)| p.run.join(" ")).collect::<Vec<_>>(),
                "tools":e.tools.iter().map(|t| kit::full_name(&e.id, &t.name)).collect::<Vec<_>>()})
        })
        .collect();
    println!("{}", json!({"extensions":list,"problems":problems}));
}
