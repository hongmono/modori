//! The model and reasoning effort of the engine that the hub runs itself, for
//! the model chip above the app's input. The hub answers `/v1/engine` and the
//! chip's entries in `/v1/commands` for these engines. Only an assistant outside
//! the hub, such as one in a terminal, is described by the local provider.
//!
//! A choice is kept in `engine-models.json` in the hub's folder, one per
//! engine, and given to the CLI on its command line or as a protocol message
//! when it starts. The CLI's own settings are read for what it uses by default
//! and never written. A choice takes effect with the next request: a CLI that
//! stays running is started again, its conversation kept.
//!
//! The models on offer are always the engine's own list, asked from its CLI, so
//! that a new model needs no new hub or app. The last list is kept in
//! `engine-model-lists.json` for when the CLI cannot be asked.
//!
//! The app changes it with a message `/model VALUE` or `/thinking LEVEL`, the
//! commands of the chip. The hub takes such a message itself and never passes it
//! to the engine.
use super::*;
use serde::{Deserialize, Serialize};
use std::{collections::HashMap, process::Stdio, time::Instant};
use tokio::{process::Command, time::timeout};

/// What the hub passes to the CLI. Nothing means the CLI's own default.
/// Antigravity names its effort in the model, such as `Gemini Neon (High)`,
/// so it only has a model.
#[derive(Default, Clone, PartialEq, Debug)]
pub struct Choice {
    pub model: Option<String>,
    pub effort: Option<String>,
}
/// A model the engine offers. `value` is what `/model` takes. Each effort is
/// a level and what is passed for it: the level itself, or for Antigravity the
/// model of that level.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Model {
    pub value: String,
    pub label: String,
    pub efforts: Vec<(String, String)>,
    /// The effort the CLI uses for this model when none is given.
    pub default: Option<String>,
}
const FILE: &str = "engine-models.json";
const LISTS: &str = "engine-model-lists.json";
/// From least to most. Codex may offer more, in its own order.
const LEVELS: [&str; 8] = [
    "none", "off", "minimal", "low", "medium", "high", "xhigh", "max",
];
/// The levels that the chip offers for omo and Pi: those that their ACP
/// adapter takes (pi-acp 0.0.36 has no "off").
const THINKING: [&str; 5] = ["low", "medium", "high", "xhigh", "max"];
/// Claude Code's aliases for the latest model of each family, from its `--help`,
/// offered only until its own list has been read once.
const CLAUDE: [(&str, &str); 3] = [("opus", "Opus"), ("sonnet", "Sonnet"), ("fable", "Fable")];
const CLAUDE_EFFORTS: [&str; 5] = ["low", "medium", "high", "xhigh", "max"];

/// The engine the hub runs itself now, if it is one whose model can be chosen.
pub fn runs(c: &Config) -> Option<String> {
    c.engine()
        .filter(|e| engine::ENGINES.iter().any(|(id, _)| id == e))
}
fn engine_name(program: &str) -> &str {
    engine::ENGINES
        .iter()
        .find(|(id, _)| *id == program)
        .map_or(program, |(_, name)| name)
}
fn saved(c: &Config) -> V {
    read_json(c.dir.join(FILE))
        .ok()
        .filter(V::is_object)
        .unwrap_or_else(|| json!({}))
}
/// What the owner chose for this engine.
pub fn chosen(c: &Config, program: &str) -> Choice {
    chosen_in(c, program, "chat")
}
/// The model a channel names comes before what the owner chose for its AI.
pub fn chosen_in(c: &Config, program: &str, room: &str) -> Choice {
    if let Some(bot) = c.bot(room).filter(|b| b.choice != Choice::default()) {
        return bot.choice;
    }
    let all = saved(c);
    let v = &all[key(c, program, room)];
    if v.is_null() && assistant::plays(c, program, room) {
        return assistant::default_model(program);
    }
    let text = |key: &str| v[key].as_str().filter(|x| usable(x)).map(String::from);
    Choice {
        model: text("model"),
        effort: text("effort"),
    }
}
/// The assistant has a model of its own, apart from the same AI at work.
fn key(c: &Config, program: &str, room: &str) -> String {
    if assistant::plays(c, program, room) {
        format!("assistant-{program}")
    } else {
        program.into()
    }
}
static SAVING: Mutex<()> = Mutex::new(());
fn save(c: &Config, program: &str, choice: &Choice) -> Result<()> {
    let _lock = SAVING.lock().map_err(|_| anyhow!("models unavailable"))?;
    let mut all = saved(c);
    all[key(c, program, "chat")] = json!({"model":choice.model,"effort":choice.effort});
    atomic(&c.dir.join(FILE), &serde_json::to_vec_pretty(&all)?)
}
/// A value that can be a command of its own line.
fn usable(x: &str) -> bool {
    !x.is_empty() && x.len() <= 160 && x.trim() == x && !x.chars().any(char::is_control)
}

/// Where the CLIs keep their settings. Only read.
pub(super) fn config_dir(program: &str, home: &Path) -> PathBuf {
    let var = |key: &str| envvar(key).map(PathBuf::from);
    match program {
        "agy" => home.join(".gemini/antigravity-cli"),
        "claude" => var("CLAUDE_CONFIG_DIR").unwrap_or_else(|| home.join(".claude")),
        "codex" => var("CODEX_HOME").unwrap_or_else(|| home.join(".codex")),
        "pi" => var("PI_CODING_AGENT_DIR").unwrap_or_else(|| home.join(".pi/agent")),
        _ => home.join(".omo/agent"),
    }
}
/// What the CLI uses when the hub passes nothing, as its own settings say.
pub fn defaults(program: &str, home: &Path) -> Choice {
    let dir = config_dir(program, home);
    let json = || read_json(dir.join("settings.json")).unwrap_or_default();
    let text = |v: &V| v.as_str().filter(|x| usable(x)).map(String::from);
    match program {
        "agy" => Choice {
            model: text(&json()["model"]),
            effort: None,
        },
        "claude" => {
            let v = json();
            Choice {
                model: text(&v["model"]),
                effort: text(&v["effortLevel"]),
            }
        }
        "codex" => {
            let file = fs::read_to_string(dir.join("config.toml")).unwrap_or_default();
            // Only keys before the first table belong to the default profile.
            let mut top = HashMap::new();
            for line in file.lines().map(str::trim) {
                if line.starts_with('[') {
                    break;
                }
                if let Some((k, v)) = line.split_once('=') {
                    let v = v.trim();
                    let v = v.split_once(" #").map_or(v, |(v, _)| v).trim();
                    top.insert(k.trim().to_owned(), v.trim_matches('"').to_owned());
                }
            }
            let get = |k: &str| top.get(k).filter(|x| usable(x)).cloned();
            Choice {
                model: get("model"),
                effort: get("model_reasoning_effort"),
            }
        }
        _ => {
            let v = json();
            let model = match (text(&v["defaultProvider"]), text(&v["defaultModel"])) {
                (Some(p), Some(m)) if !m.contains('/') => Some(format!("{p}/{m}")),
                (_, m) => m,
            };
            Choice {
                model,
                effort: text(&v["defaultThinkingLevel"]),
            }
        }
    }
}
/// The owner's choice where there is one, otherwise the CLI's default.
fn current(c: &Config, program: &str, home: &Path) -> Choice {
    let own = chosen(c, program);
    let default = defaults(program, home);
    if program == "agy" {
        return Choice {
            model: own.model.or(default.model),
            effort: None,
        };
    }
    Choice {
        model: own.model.or(default.model),
        effort: own.effort.or(default.effort),
    }
}
/// `Gemini Neon (High)` is the model `Gemini Neon` with the effort high.
/// `Orchestrator (Neon)` has none.
pub fn split(name: &str) -> (String, Option<String>) {
    if let Some(open) = name.rfind(" (")
        && let Some(inner) = name[open + 2..].strip_suffix(')')
    {
        let level = inner.to_lowercase();
        if LEVELS.contains(&level.as_str()) {
            return (name[..open].to_owned(), Some(level));
        }
    }
    (name.to_owned(), None)
}
fn order(levels: &mut [(String, String)]) {
    let rank = |l: &str| LEVELS.iter().position(|x| *x == l).unwrap_or(LEVELS.len());
    levels.sort_by_key(|(l, _)| rank(l));
}
/// `agy models`: an ID and a name on each line. The names are what agy keeps in
/// its settings and takes with `--model`.
pub fn parse_agy(out: &str) -> Vec<Model> {
    let mut list: Vec<Model> = vec![];
    for line in out.lines() {
        let Some((_, name)) = line.split_once('\t') else {
            continue;
        };
        let name = name.trim();
        if !usable(name) {
            continue;
        }
        let (family, level) = split(name);
        let at = match list.iter().position(|m| m.value == family) {
            Some(i) => i,
            None => {
                list.push(Model {
                    value: family.clone(),
                    label: family.clone(),
                    efforts: vec![],
                    default: None,
                });
                list.len() - 1
            }
        };
        if let Some(level) = level {
            list[at].efforts.push((level, name.to_owned()));
        }
    }
    for m in &mut list {
        order(&mut m.efforts);
        if m.efforts.iter().any(|(l, _)| l == "medium") {
            m.default = Some("medium".into());
        }
    }
    list
}
/// `codex debug models`: the catalog that Codex itself offers.
pub fn parse_codex(out: &str) -> Vec<Model> {
    let Ok(v) = serde_json::from_str::<V>(out) else {
        return vec![];
    };
    items(&v["models"])
        .iter()
        .filter(|m| m["visibility"] == "list" && usable(s(&m["slug"])))
        .map(|m| {
            let label = s(&m["display_name"]);
            Model {
                value: s(&m["slug"]).into(),
                label: if usable(label) { label } else { s(&m["slug"]) }.into(),
                efforts: items(&m["supported_reasoning_levels"])
                    .iter()
                    .map(|l| s(&l["effort"]))
                    .filter(|l| usable(l) && !l.contains(' '))
                    .map(|l| (l.to_owned(), l.to_owned()))
                    .collect(),
                default: m["default_reasoning_level"].as_str().map(String::from),
            }
        })
        .collect()
}
/// `omo --list-models` and `pi --list-models`: a table of every provider.
/// Only the models of the provider in use are offered, without dated copies.
pub fn parse_table(out: &str, provider: &str) -> Vec<Model> {
    let dated = regex::Regex::new(r"-\d{8}$").unwrap();
    out.lines()
        .skip(1)
        .filter_map(|line| {
            let cols: Vec<_> = line.split_whitespace().collect();
            let [p, id, .., thinking, _images] = cols.as_slice() else {
                return None;
            };
            (*p == provider && usable(id) && !dated.is_match(id)).then(|| Model {
                value: format!("{p}/{id}"),
                label: (*id).into(),
                efforts: if *thinking == "yes" {
                    THINKING
                        .iter()
                        .map(|l| (l.to_string(), l.to_string()))
                        .collect()
                } else {
                    vec![]
                },
                default: None,
            })
        })
        .collect()
}
/// Claude Code's models and efforts from the configuration options of its ACP
/// adapter, such as `opus` named "Opus 5.6". Without `default`, which follows
/// the account.
pub fn parse_claude(options: &[V]) -> Vec<Model> {
    let of = |category: &str, id: &str| -> Vec<(String, String)> {
        options
            .iter()
            .filter(|o| o["category"] == category || o["id"] == id)
            .flat_map(|o| items(&o["options"]))
            .filter_map(|o| {
                let value = o["value"]
                    .as_str()
                    .filter(|v| usable(v) && *v != "default")?;
                let name = o["name"].as_str().filter(|n| usable(n)).unwrap_or(value);
                Some((value.to_owned(), name.to_owned()))
            })
            .collect()
    };
    let levels: Vec<_> = of("thought_level", "effort")
        .into_iter()
        .map(|(l, _)| l)
        .collect();
    of("model", "model")
        .into_iter()
        .map(|(value, label)| claude(value, label, &levels))
        .collect()
}
fn claude(value: String, label: String, levels: &[String]) -> Model {
    let efforts = if levels.is_empty() {
        CLAUDE_EFFORTS.map(String::from).to_vec()
    } else {
        levels.to_vec()
    };
    Model {
        value,
        label,
        efforts: efforts.into_iter().map(|l| (l.clone(), l)).collect(),
        default: None,
    }
}
/// Offered when the engine has never told its models.
fn fallback(program: &str) -> Vec<Model> {
    match program {
        "claude" => CLAUDE
            .iter()
            .map(|(v, l)| claude(v.to_string(), l.to_string(), &[]))
            .collect(),
        _ => vec![],
    }
}
/// Keeps what Claude Code offers in a conversation that has just opened.
pub fn offered(c: &Config, program: &str, options: &[V]) {
    if program == "claude" {
        keep(c, "claude:", parse_claude(options));
    }
}

/// The last list of an engine, and when to ask for it again.
struct Known {
    list: Vec<Model>,
    until: Instant,
}
/// By data folder and `program:provider`.
type Cache = HashMap<(PathBuf, String), Known>;
static CACHE: Mutex<Option<Cache>> = Mutex::new(None);
/// A list is asked for again after this long, or a minute after it failed.
const KEEP: Duration = Duration::from_secs(600);
const RETRY: Duration = Duration::from_secs(60);
/// Changes what is known of a list. The first use reads what an earlier hub kept.
fn known<T>(c: &Config, key: &str, change: impl FnOnce(&mut Known) -> T) -> Option<T> {
    let mut cache = CACHE.lock().ok()?;
    let entry = cache
        .get_or_insert_default()
        .entry((c.dir.clone(), key.to_owned()))
        .or_insert_with(|| Known {
            list: read_json(c.dir.join(LISTS))
                .ok()
                .and_then(|v| serde_json::from_value(v[key].clone()).ok())
                .unwrap_or_default(),
            until: Instant::now(),
        });
    Some(change(entry))
}
/// Keeps a list the engine gave. An empty one tells nothing.
pub fn keep(c: &Config, key: &str, list: Vec<Model>) {
    if list.is_empty() {
        return;
    }
    let new = known(c, key, |k| {
        k.until = Instant::now() + KEEP;
        let new = k.list != list;
        k.list = list.clone();
        new
    });
    if new != Some(true) {
        return;
    }
    let Ok(_lock) = SAVING.lock() else { return };
    let mut all = read_json(c.dir.join(LISTS))
        .ok()
        .filter(V::is_object)
        .unwrap_or_else(|| json!({}));
    all[key] = json!(list);
    let saved = serde_json::to_vec_pretty(&all)
        .map_err(Into::into)
        .and_then(|text| atomic(&c.dir.join(LISTS), &text));
    if let Err(error) = saved {
        eprintln!("cannot keep the models of {key} {error}");
    }
}
/// Asks the engine for its models. When it cannot tell, the last list stays.
async fn ask(c: &Config, program: &str, provider: &str) {
    // Tests give the lists themselves and never start the CLIs of this computer.
    if cfg!(test) {
        return;
    }
    let list = match program {
        "agy" => output("agy", &["models"]).await.map(|o| parse_agy(&o)),
        "codex" => output("codex", &["debug", "models"])
            .await
            .map(|o| parse_codex(&o)),
        "claude" => acp::options(c, "claude").await.map(|o| parse_claude(&o)),
        "omo" | "pi" if !provider.is_empty() => output(program, &["--list-models"])
            .await
            .map(|o| parse_table(&o, provider)),
        _ => None,
    };
    match list {
        Some(list) if !list.is_empty() => keep(c, &format!("{program}:{provider}"), list),
        _ => eprintln!("{program} did not tell its models"),
    }
}
/// The models the engine offers. An old list is answered at once and asked for
/// again meanwhile. An engine that never told any is waited for if `wait`.
async fn list(c: &Config, program: &str, provider: &str, wait: bool) -> Vec<Model> {
    let key = format!("{program}:{provider}");
    let read = || known(c, &key, |k| (k.list.clone(), Instant::now() >= k.until));
    let Some((mut list, due)) = read() else {
        return fallback(program);
    };
    let retry = || known(c, &key, |k| k.until = Instant::now() + RETRY);
    if due && list.is_empty() && fallback(program).is_empty() {
        if wait {
            ask(c, program, provider).await;
            list = read().unwrap_or_default().0;
            if list.is_empty() {
                retry();
            }
        }
    } else if due {
        // The next question is due only when this one brings nothing.
        retry();
        let (c, program, provider) = (c.clone(), program.to_owned(), provider.to_owned());
        tokio::spawn(async move { ask(&c, &program, &provider).await });
    }
    if list.is_empty() {
        fallback(program)
    } else {
        list
    }
}
async fn output(program: &str, args: &[&str]) -> Option<String> {
    let run = Command::new(engine::executable(program)?)
        .args(args)
        .env("PATH", engine::search_path())
        // Neither the hub's nor a downloaded folder's settings.
        .current_dir(env::temp_dir())
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .kill_on_drop(true)
        .output();
    let out = timeout(Duration::from_secs(20), run).await.ok()?.ok()?;
    out.status
        .success()
        .then(|| String::from_utf8_lossy(&out.stdout).into_owned())
}
/// The provider of an omo or Pi model, such as `anthropic` of `anthropic/claude-opus-5-5`.
fn provider(program: &str, model: Option<&str>) -> String {
    match (program, model.and_then(|m| m.split_once('/'))) {
        ("omo" | "pi", Some((p, _))) => p.into(),
        _ => String::new(),
    }
}
/// The model of the list that this choice uses.
fn find<'a>(program: &str, list: &'a [Model], model: &str) -> Option<&'a Model> {
    let model = if program == "agy" {
        split(model).0
    } else {
        model.to_owned()
    };
    // Claude Code lists its newest model as `opus`, named "Opus 5.6". That is
    // `claude-opus-5-6` too.
    let id = |m: &Model| format!("claude-{}", m.label.to_lowercase().replace([' ', '.'], "-"));
    list.iter()
        .find(|m| m.value == model)
        .or_else(|| list.iter().find(|m| program == "claude" && id(m) == model))
}
fn level(program: &str, choice: &Choice) -> Option<String> {
    if program == "agy" {
        return split(choice.model.as_deref()?).1;
    }
    choice.effort.clone()
}

/// `GET /v1/engine` for an engine of the hub. `model` is a name to show.
pub async fn status(c: &Config) -> V {
    let program = runs(c).unwrap_or_default();
    let now = current(c, &program, &home().unwrap_or_default());
    let mut thinking = level(&program, &now);
    // Read when the app opens, so that the chip has the newest list when it does.
    let list = list(
        c,
        &program,
        &provider(&program, now.model.as_deref()),
        false,
    )
    .await;
    let model = match (program.as_str(), &now.model) {
        (_, None) => None,
        ("agy", Some(m)) => Some(split(m).0),
        ("codex", Some(m)) => {
            let found = find("codex", &list, m);
            if thinking.is_none() {
                thinking = found.and_then(|f| f.default.clone());
            }
            Some(found.map_or(m.clone(), |f| f.label.clone()))
        }
        ("claude", Some(m)) => {
            Some(find("claude", &list, m).map_or(m.clone(), |x| x.label.clone()))
        }
        // The app names a known model ID by itself.
        (_, Some(m)) => Some(m.rsplit('/').next().unwrap_or(m).to_owned()),
    };
    json!({"provider":program,"model":model.unwrap_or_else(|| engine_name(&program).into()),
        "thinking":thinking,"actualModel":null,"at":null})
}
fn ko(level: &str) -> &str {
    match level {
        "none" | "off" => "끔",
        "minimal" => "최소",
        "low" => "낮음",
        "medium" => "보통",
        "high" => "높음",
        "xhigh" => "매우 높음",
        "max" => "최대",
        _ => level,
    }
}
/// The chip's entries for the engine in use: its models and the efforts of the
/// model in use. A model without a choice of effort has none.
pub async fn commands(c: &Config) -> Vec<V> {
    let program = runs(c).unwrap_or_default();
    let now = current(c, &program, &home().unwrap_or_default());
    let list = list(c, &program, &provider(&program, now.model.as_deref()), true).await;
    let using = now.model.as_deref().and_then(|m| find(&program, &list, m));
    let mut out = vec![];
    for m in &list {
        let this = using.is_some_and(|u| u.value == m.value);
        out.push(json!({"group":"모델","command":format!("/model {}",m.value),"label":m.label,
            "description":if this {"지금 쓰는 모델".to_owned()} else {format!("{} 모델 바꾸기",engine_name(&program))},
            "action":"terminal"}));
    }
    // Without a model of its own the CLI's default is unknown. Claude Code
    // takes these for every model.
    let efforts = match using {
        Some(m) => m.efforts.clone(),
        None if program == "claude" => list[0].efforts.clone(),
        None => vec![],
    };
    let level = level(&program, &now).or_else(|| using.and_then(|m| m.default.clone()));
    for (l, _) in efforts {
        let description = if level.as_deref() == Some(&l) {
            "지금 생각 수준"
        } else {
            "답하기 전에 얼마나 깊게 생각할지"
        };
        out.push(
            json!({"group":"생각 수준","command":format!("/thinking {l}"),
            "label":format!("생각 수준: {}",ko(&l)),"description":description,"action":"terminal"}),
        );
    }
    out
}
/// `/model VALUE` or `/thinking LEVEL` alone in a message.
pub fn request(text: &str) -> Option<(&str, &str)> {
    let text = text.trim();
    if text.contains('\n') {
        return None;
    }
    let (kind, value) = text.strip_prefix('/')?.split_once(' ')?;
    let value = value.trim();
    (matches!(kind, "model" | "thinking") && !value.is_empty()).then_some((kind, value))
}
/// Changes the choice for `program`. The error is for the owner to read.
pub async fn change(c: &Config, program: &str, kind: &str, value: &str) -> Result<Choice, String> {
    let home = home().unwrap_or_default();
    let now = current(c, program, &home);
    let mut next = chosen(c, program);
    let wanted = if kind == "model" {
        Some(value)
    } else {
        now.model.as_deref()
    };
    let from = provider(program, wanted);
    let mut list = list(c, program, &from, true).await;
    // It may have come out since the list was read.
    let has = |list: &[Model]| {
        list.iter()
            .any(|m| m.value == value || m.efforts.iter().any(|(_, v)| v == value))
    };
    if kind == "model" && !has(&list) {
        ask(c, program, &from).await;
        list = self::list(c, program, &from, true).await;
    }
    let unknown = || {
        format!(
            "{}에서 고를 수 없는 모델이에요: {value}",
            engine_name(program)
        )
    };
    match kind {
        "model" => {
            // Antigravity's own name for a model of one effort is taken as it is.
            let exact = list
                .iter()
                .find_map(|m| m.efforts.iter().find(|(_, v)| v == value).map(|_| m))
                .filter(|_| program == "agy");
            let m = exact
                .or_else(|| list.iter().find(|m| m.value == value))
                .ok_or_else(unknown)?;
            let keep = level(program, &now).filter(|l| m.efforts.iter().any(|(e, _)| e == l));
            let effort = if exact.is_some() {
                split(value).1
            } else if m.efforts.is_empty() {
                None
            } else {
                keep.clone()
                    .or_else(|| m.default.clone())
                    .or_else(|| m.efforts.first().map(|(e, _)| e.clone()))
            };
            next.model = Some(match (program, &effort) {
                ("agy", Some(e)) => m.efforts.iter().find(|(l, _)| l == e).unwrap().1.clone(),
                _ => m.value.clone(),
            });
            // A level the new model does not have would make the CLI fail.
            if program != "agy" && keep.is_none() {
                next.effort = effort;
            }
        }
        _ => {
            let efforts = match now.model.as_deref().and_then(|m| find(program, &list, m)) {
                Some(m) => m.efforts.clone(),
                None if program == "claude" => list[0].efforts.clone(),
                None => vec![],
            };
            let Some((_, pass)) = efforts.iter().find(|(l, _)| l == value) else {
                return Err(format!(
                    "지금 모델에서는 생각 수준을 {value}(으)로 바꿀 수 없어요."
                ));
            };
            if program == "agy" {
                next.model = Some(pass.clone());
            } else {
                next.effort = Some(pass.clone());
            }
        }
    }
    save(c, program, &next).map_err(|_| "설정을 저장하지 못했어요.".to_owned())?;
    Ok(next)
}
/// Takes a `/model` or `/thinking` message for the engine in use. False when
/// the message is something else, which then goes to the engine.
pub async fn answer(h: &Hub, program: &str, event: &V) -> bool {
    if event["kind"] != "message" || !items(&event["attachments"]).is_empty() {
        return false;
    }
    let Some((kind, value)) = request(s(&event["text"])) else {
        return false;
    };
    let result = if h.c.bot(s(&event["channelId"])).is_some() {
        Err("이 채널은 따로 정한 AI가 답해요. 비서에게 이 채널의 AI나 모델을 바꿔 달라고 말씀해 주세요.".into())
    } else {
        change(&h.c, program, kind, value).await.map(|_| ())
    };
    // Delivered, not read: a read message shows that an answer is coming.
    let (seq, id) = (n(&event["seq"]), s(&event["id"]).to_owned());
    let _ = h.run(move |st| st.received(seq, &id, "delivered")).await;
    h.notify();
    if let Err(why) = result {
        let room = s(&event["channelId"]);
        if engine::post(h, room, why).await.is_err() {
            eprintln!("cannot post the model change");
        }
    }
    true
}

#[cfg(test)]
pub mod tests {
    use super::*;
    /// `agy models` of agy 1.6.1, shortened.
    pub const AGY: &str = "Fetching available models...
gemini-4-neon-high\tGemini Neon (High)
gemini-4-neon-xhigh\tGemini Neon (XHigh)
gemini-4-neon-medium\tGemini Neon (Medium)
gemini-4-neon-low\tGemini Neon (Low)
gemini-4-carbon-medium\tGemini Carbon (Medium)
gemini-4-carbon-high\tGemini Carbon (High)
gemini-4-carbon-low\tGemini Carbon (Low)
gemini-pro-orchestrator-neon\tOrchestrator (Neon)
gemini-pro-orchestrator\tOrchestrator (Carbon)
claude-opus-5-5-high\tClaude Opus 5.5 (High)
";
    /// `codex debug models`, shortened to what is read.
    pub fn codex() -> String {
        let levels = |l: &[&str]| l.iter().map(|e| json!({"effort":e})).collect::<Vec<_>>();
        json!({"models":[
            {"slug":"gpt-6.3-astra","display_name":"GPT-6.3-Astra","visibility":"list",
             "default_reasoning_level":"low","supported_reasoning_levels":levels(&["low","medium","high","xhigh"])},
            {"slug":"gpt-reserve","display_name":"GPT-Reserve","visibility":"hide",
             "default_reasoning_level":"medium","supported_reasoning_levels":levels(&["low"])},
            {"slug":"gpt-6-luna","display_name":"GPT-6-Luna","visibility":"list",
             "default_reasoning_level":"medium","supported_reasoning_levels":levels(&["medium","high"])}]})
        .to_string()
    }
    /// `omo --list-models`, shortened.
    pub const TABLE: &str = "provider  model  context  max-out  thinking  images
anthropic  claude-opus-5-5  1M  128K  yes  yes
anthropic  claude-opus-4-5-20251101  200K  64K  yes  yes
anthropic  claude-haiku-3  200K  4K  no  yes
openai  gpt-6  1M  128K  yes  yes
";
    #[test]
    fn antigravity_names_carry_the_effort() {
        assert_eq!(
            split("Gemini Neon (XHigh)"),
            ("Gemini Neon".into(), Some("xhigh".into()))
        );
        assert_eq!(
            split("Orchestrator (Neon)"),
            ("Orchestrator (Neon)".into(), None)
        );
        assert_eq!(split("Gemini Neon"), ("Gemini Neon".into(), None));
        let list = parse_agy(AGY);
        let names: Vec<_> = list.iter().map(|m| m.value.as_str()).collect();
        assert_eq!(
            names,
            [
                "Gemini Neon",
                "Gemini Carbon",
                "Orchestrator (Neon)",
                "Orchestrator (Carbon)",
                "Claude Opus 5.5"
            ]
        );
        let levels = |m: &Model| m.efforts.iter().map(|(l, _)| l.clone()).collect::<Vec<_>>();
        assert_eq!(levels(&list[0]), ["low", "medium", "high", "xhigh"]);
        assert_eq!(list[0].efforts[3].1, "Gemini Neon (XHigh)");
        assert_eq!(levels(&list[1]), ["low", "medium", "high"]);
        assert!(list[2].efforts.is_empty() && list[2].default.is_none());
        assert_eq!(list[1].default.as_deref(), Some("medium"));
    }
    #[test]
    fn claude_models_are_named_as_claude_code_offers_them() {
        // claude-agent-acp 0.118.1 with Claude Code 2.1.354, shortened.
        let options = [
            json!({"id":"model","category":"model","currentValue":"default","options":[
            {"value":"default","name":"Default (recommended)","description":"Opus 5.6"},
            {"value":"opus","name":"Opus 5.6"},
            {"value":"claude-opus-5-5","name":"Opus 5.5"},
            {"value":"fable","name":"Fable 5.2"},
            {"value":"sonnet","name":"Sonnet 5.6"},
            {"value":"claude-sonnet-5-5","name":"Sonnet 5.5"}]}),
            json!({"id":"effort","category":"thought_level","options":[{"value":"low","name":"Low"}]}),
        ];
        let list = parse_claude(&options);
        let named: Vec<_> = list
            .iter()
            .map(|m| (m.value.as_str(), m.label.as_str()))
            .collect();
        assert_eq!(
            named,
            [
                ("opus", "Opus 5.6"),
                ("claude-opus-5-5", "Opus 5.5"),
                ("fable", "Fable 5.2"),
                ("sonnet", "Sonnet 5.6"),
                ("claude-sonnet-5-5", "Sonnet 5.5")
            ]
        );
        // A model has the name that the list gives it, also under its full ID.
        let found = |id: &str| find("claude", &list, id).map(|m| m.value.as_str());
        assert_eq!(found("claude-opus-5-6"), Some("opus"));
        assert_eq!(found("claude-opus-5-5"), Some("claude-opus-5-5"));
        assert_eq!(found("claude-opus-5-7"), None);
        // The levels are its own too.
        assert!(
            list.iter()
                .all(|m| m.efforts == [("low".into(), "low".into())])
        );
        let bare = parse_claude(&options[..1]);
        assert!(bare.iter().all(|m| m.efforts.len() == CLAUDE_EFFORTS.len()));
        // Before it has told anything, the aliases.
        let aliases: Vec<_> = fallback("claude").into_iter().map(|m| m.value).collect();
        assert_eq!(aliases, ["opus", "sonnet", "fable"]);
        assert!(parse_claude(&[json!({"id":"mode","options":[{"value":"plan"}]})]).is_empty());
    }

    #[test]
    fn other_lists_are_read_from_each_cli() {
        let codex = parse_codex(&codex());
        assert_eq!(codex.len(), 2, "a hidden model is not offered");
        assert_eq!(codex[0].label, "GPT-6.3-Astra");
        assert_eq!(codex[1].default.as_deref(), Some("medium"));
        assert!(parse_codex("not json").is_empty());
        let omo = parse_table(TABLE, "anthropic");
        let values: Vec<_> = omo.iter().map(|m| m.value.as_str()).collect();
        // Dated copies and other providers are left out.
        assert_eq!(
            values,
            ["anthropic/claude-opus-5-5", "anthropic/claude-haiku-3"]
        );
        assert_eq!(omo[0].label, "claude-opus-5-5");
        assert_eq!(omo[0].efforts.len(), THINKING.len());
        assert!(omo[1].efforts.is_empty());
        assert!(parse_table(TABLE, "").is_empty());
    }
    #[test]
    fn defaults_come_from_the_clis_own_settings() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        for program in ["agy", "omo", "codex"] {
            assert_eq!(defaults(program, h), Choice::default());
        }
        let put = |path: &str, text: &str| {
            let file = h.join(path);
            fs::create_dir_all(file.parent().unwrap()).unwrap();
            fs::write(file, text).unwrap();
        };
        put(
            ".gemini/antigravity-cli/settings.json",
            r#"{"model":"Gemini Neon (Medium)"}"#,
        );
        put(
            ".omo/agent/settings.json",
            r#"{"defaultProvider":"anthropic","defaultModel":"claude-opus-5-5","defaultThinkingLevel":"low"}"#,
        );
        put(
            ".codex/config.toml",
            "model = \"gpt-6-luna\" # mine\nmodel_reasoning_effort = \"high\"\n[profiles.fast]\nmodel = \"other\"\n",
        );
        let agy = defaults("agy", h);
        assert_eq!(agy.model.as_deref(), Some("Gemini Neon (Medium)"));
        let omo = defaults("omo", h);
        assert_eq!(omo.model.as_deref(), Some("anthropic/claude-opus-5-5"));
        assert_eq!(omo.effort.as_deref(), Some("low"));
        if envvar("CODEX_HOME").is_none() {
            let codex = defaults("codex", h);
            assert_eq!(codex.model.as_deref(), Some("gpt-6-luna"));
            assert_eq!(codex.effort.as_deref(), Some("high"));
        }
    }
    #[test]
    fn only_a_model_or_thinking_command_alone_is_a_setting() {
        assert_eq!(
            request("/model Gemini Neon (High)"),
            Some(("model", "Gemini Neon (High)"))
        );
        assert_eq!(request(" /thinking high "), Some(("thinking", "high")));
        for text in [
            "/model",
            "/model ",
            "/compact",
            "model x",
            "/model a\nb",
            "/models x",
        ] {
            assert_eq!(request(text), None, "{text}");
        }
    }
}
