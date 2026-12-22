//! Values the assistant and its programs keep in the working folder.
//! `data/tasks.json`, `data/handoffs.json`, `data/usage.json` and `data/today.json`
//! fill the app's own screens.
//! `data/schedules.json` and `data/commands.json` add rows to lists that the hub
//! also fills itself.
use super::*;

const LIMIT: u64 = 1048576;

pub(super) fn file(c: &Config, name: &str) -> PathBuf {
    c.workspace().join("data").join(format!("{name}.json"))
}
fn read(c: &Config, name: &str) -> Option<Result<V, String>> {
    let path = file(c, name);
    path.is_file().then(|| {
        let raw = files::read_limited(&path, LIMIT)?;
        serde_json::from_slice(&raw).map_err(|e| format!("형식 오류: {e}"))
    })
}
fn date(v: &V) -> V {
    chrono::DateTime::parse_from_rfc3339(s(v)).map_or(V::Null, |t| {
        json!(
            t.with_timezone(&Utc)
                .to_rfc3339_opts(SecondsFormat::Millis, true)
        )
    })
}
fn modified(c: &Config, name: &str) -> V {
    file(c, name)
        .metadata()
        .and_then(|m| m.modified())
        .map_or(V::Null, |t| {
            json!(chrono::DateTime::<Utc>::from(t).to_rfc3339_opts(SecondsFormat::Millis, true))
        })
}
/// Other programs name their work like `mcp:1234`.
fn task_id(id: &str) -> bool {
    valid_id(&id.replace(':', "-"))
}
/// The app reads these strictly, so only complete values leave the hub.
fn tasks_from(doc: &V, at: &V) -> Result<Vec<V>, String> {
    let list = doc["tasks"].as_array().ok_or("`tasks` 배열이 없음")?;
    let mut ids = std::collections::HashSet::new();
    list.iter()
        .take(500)
        .enumerate()
        .map(|(i, t)| {
            let place = format!("tasks[{i}]");
            let (id, title) = (s(&t["id"]), s(&t["title"]).trim());
            if !task_id(id) || !ids.insert(id.to_owned()) {
                return Err(format!("{place}: id가 없거나 겹침"));
            }
            if title.is_empty() {
                return Err(format!("{place}: title이 없음"));
            }
            let state = t["state"].as_str().unwrap_or("active");
            if !matches!(state, "active" | "later" | "done") {
                return Err(format!("{place}: state는 active, later, done 중 하나"));
            }
            let checks: Vec<_> = items(&t["checks"])
                .iter()
                .map(|c| {
                    let status = match c["status"].as_str() {
                        Some(v @ ("pass" | "fail" | "unverified" | "not_run")) => v,
                        _ if flag(&c["done"]) => "pass",
                        _ => "not_run",
                    };
                    json!({"what":c["what"].as_str().unwrap_or(s(c)),"kind":if c["cmd"].is_string() {"auto"} else {"manual"},
                        "cmd":c["cmd"].as_str(),"status":status})
                })
                .collect();
            let count = |v: &str| checks.iter().filter(|c| c["status"] == v).count();
            let passed = count("pass");
            let sum = if checks.is_empty() {
                "none"
            } else if count("fail") > 0 {
                "fail"
            } else if passed == checks.len() {
                "pass"
            } else {
                "not_run"
            };
            // Whoever runs the checks may count them in its own way.
            let own = &t["check"];
            let sum = match own["state"].as_str() {
                Some(v @ ("none" | "not_run" | "fail" | "pass")) => {
                    json!({"state":v,"passed":own["passed"].as_u64().unwrap_or(0),"total":own["total"].as_u64().unwrap_or(0)})
                }
                _ => json!({"state":sum,"passed":passed,"total":checks.len()}),
            };
            let activity: Vec<_> = items(&t["activity"])
                .iter()
                .filter(|a| !date(&a["at"]).is_null())
                .map(|a| {
                    let kind = match a["type"].as_str() {
                        Some(v @ ("needs_input" | "run_settled" | "progress")) => v,
                        _ if flag(&a["needsInput"]) => "needs_input",
                        _ => "progress",
                    };
                    json!({"at":date(&a["at"]),"type":kind,"outcome":a["text"].as_str()})
                })
                .collect();
            // An explicit null means that nobody knows.
            let last = match t.get("updatedAt") {
                None => at.clone(),
                Some(v) => date(v),
            };
            Ok(json!({"id":id,"title":title,"state":state,"needsInput":flag(&t["needsInput"]),
                "link":t["link"].as_str(),"lastActivityAt":last,"check":sum,
                "runIn":t["runIn"].as_str(),"checks":checks,"activity":activity}))
        })
        .collect()
}
/// Work that goes on somewhere else: `sessions` in `data/tasks.json`, or `handoffs`
/// in `data/handoffs.json`. Both have the same form.
fn sessions_from(doc: &V, list: &str, at: &V) -> Result<Vec<V>, String> {
    let mut ids = std::collections::HashSet::new();
    items(&doc[list])
        .iter()
        .take(200)
        .enumerate()
        .map(|(i, x)| {
            let (id, title) = (s(&x["id"]), s(&x["title"]).trim());
            if !task_id(id) || title.is_empty() || !ids.insert(id.to_owned()) {
                return Err(format!("{list}[{i}]: id와 title이 필요하고 id는 겹치면 안 됨"));
            }
            let state = x["state"].as_str().unwrap_or("working");
            if !matches!(state, "working" | "needs_input" | "waiting" | "stopped" | "done") {
                return Err(format!("{list}[{i}]: state는 working, needs_input, waiting, stopped, done 중 하나"));
            }
            let or = |key: &str, other: &V| match date(&x[key]) {
                V::Null => other.clone(),
                v => v,
            };
            let updated = or("updatedAt", at);
            let steps: Vec<_> = items(&x["steps"]).iter().filter(|v| v.is_string()).take(4).collect();
            let requests: Vec<_> = items(&x["requests"])
                .iter()
                .filter(|r| r["text"].is_string())
                .take(20)
                .map(|r| {
                    let state = r["state"].as_str().filter(|v| matches!(*v, "working" | "needs_input")).unwrap_or("done");
                    json!({"text":r["text"],"state":state})
                })
                .collect();
            let mut row = json!({"id":id,"title":title,"state":state,"progress":s(&x["progress"]),"sessionTitle":x["sessionTitle"].as_str(),
                "steps":steps,"requests":requests,"progressAt":or("progressAt", if list == "sessions" { at } else { &updated }),
                "startedAt":or("startedAt", &updated),"updatedAt":updated,"link":x["link"].as_str()});
            // Who has the work: `assignee` is a short id, `assigneeName` the name to show. Provisional.
            for (key, max) in [("source", 40), ("assignee", 40), ("assigneeName", 40), ("waitingOn", 80), ("origin", 100)] {
                if let Some(text) = x[key].as_str().map(str::trim).filter(|t| !t.is_empty()) {
                    row[key] = json!(text.chars().take(max).collect::<String>())
                }
            }
            if x["model"].is_string() {
                row["model"] = x["model"].clone()
            }
            // When the current or last turn began. A session can take many turns.
            if let turn @ V::String(_) = date(&x["turnStartedAt"]) {
                row["turnStartedAt"] = turn
            }
            if flag(&x["pending"]) {
                row["pending"] = json!(true)
            }
            Ok(row)
        })
        .collect()
}
fn usage_from(doc: &V, at: &V) -> Result<V, String> {
    let list = doc["providers"]
        .as_array()
        .ok_or("`providers` 배열이 없음")?;
    let mut rows = vec![];
    for (i, p) in list.iter().take(10).enumerate() {
        if !matches!(s(&p["id"]), "claude" | "codex" | "agy") {
            return Err(format!("providers[{i}]: id는 claude, codex, agy 중 하나"));
        }
        let mut row = json!({"id":p["id"],"at":match date(&p["at"]) { V::Null => at.clone(), v => v },"stale":flag(&p["stale"])});
        let credits: Vec<V> = items(&p["credits"])
            .iter()
            .take(5)
            .map(|c| {
                let kind = c["kind"].as_str().unwrap_or("balance");
                let unit = c["unit"].as_str().unwrap_or("credits");
                if !matches!(kind, "balance" | "promo" | "extra")
                    || unit.is_empty()
                    || unit.len() > 20
                    || !c["amount"].as_f64().is_some_and(|n| n >= 0.)
                {
                    return Err(format!("providers[{i}].credits: amount는 0 이상, kind는 balance, promo, extra 중 하나"));
                }
                Ok(json!({"kind":kind,"unit":unit,"amount":c["amount"],"expiresAt":date(&c["expiresAt"])}))
            })
            .collect::<Result<Vec<_>, _>>()?;
        if !credits.is_empty() {
            row["credits"] = json!(credits)
        }
        for key in ["five", "week"] {
            let left = &p[key]["remaining"];
            if !left.is_null() && !left.as_f64().is_some_and(|n| (0.0..=100.).contains(&n)) {
                return Err(format!("providers[{i}].{key}: remaining은 0~100"));
            }
            row[key] = json!({"remaining":left.as_f64().map(|n| n.round() as i64),"resetsAt":date(&p[key]["resetsAt"])});
        }
        rows.push(row)
    }
    let window = |key: &str| {
        let pct = doc[key]["pct"]
            .as_f64()
            .filter(|n| (0.0..=1000.).contains(n));
        json!({"pct":pct.map(|_| &doc[key]["pct"]),"resetsAt":date(&doc[key]["resetsAt"])})
    };
    let own = date(&doc["at"]);
    Ok(
        json!({"at":if own.is_null() {at} else {&own},"stale":flag(&doc["stale"]),
        "five":window("five"),"week":window("week"),"providers":rows}),
    )
}
/// Names of the tools or computers whose work cannot be read now, as the app shows them.
fn disconnected(doc: &V) -> Result<Vec<&V>, String> {
    let list = items(&doc["disconnected"]);
    if list
        .iter()
        .any(|v| s(v).trim().is_empty() || s(v).chars().count() > 40)
    {
        return Err("disconnected에는 40자까지의 이름만 쓸 수 있음".into());
    }
    Ok(list.iter().collect())
}
/// How long a program may be silent, for one that reads less often.
fn stale_minutes(doc: &V) -> Result<Option<i64>, String> {
    match &doc["staleMinutes"] {
        V::Null => Ok(None),
        v => v
            .as_i64()
            .filter(|n| (2..=1440).contains(n))
            .map(Some)
            .ok_or("staleMinutes는 2~1440".into()),
    }
}
fn notes_from(doc: &V, at: &V) -> Result<Vec<V>, String> {
    if !doc["handoffs"].is_array() {
        return Err("`handoffs` 배열이 없음".into());
    }
    sessions_from(doc, "handoffs", at)
}
fn schedules_from(doc: &V) -> Result<Vec<V>, String> {
    let list = doc["items"].as_array().ok_or("`items` 배열이 없음")?;
    let text = |v: &V, max: usize| v.as_str().map(|t| t.chars().take(max).collect::<String>());
    list.iter()
        .take(500)
        .enumerate()
        .map(|(i, x)| {
            let at = date(&x["at"]);
            let title = s(&x["title"]).trim();
            if title.is_empty() || at.is_null() {
                return Err(format!(
                    "items[{i}]: title과 at(2026-01-31T07:00:00+09:00 형식)이 필요"
                ));
            }
            let kind = x["kind"].as_str().unwrap_or("agent");
            if !matches!(kind, "agent" | "post" | "muse" | "reminder") {
                return Err(format!(
                    "items[{i}]: kind는 agent, post, muse, reminder 중 하나"
                ));
            }
            let mut row = json!({"kind":kind,"title":title,"at":at});
            for (key, max) in [("source", 120), ("note", 240), ("label", 120)] {
                if let Some(v) = text(&x[key], max) {
                    row[key] = json!(v)
                }
            }
            if let Some(n) = x["intervalSeconds"].as_i64().filter(|n| *n > 0) {
                row["intervalSeconds"] = json!(n)
            }
            Ok(row)
        })
        .collect()
}
fn commands_from(doc: &V) -> Result<Vec<V>, String> {
    let list = doc["commands"].as_array().ok_or("`commands` 배열이 없음")?;
    for (i, c) in list.iter().enumerate() {
        if !s(&c["command"]).starts_with('/')
            || s(&c["label"]).is_empty()
            || !matches!(s(&c["action"]), "compose" | "terminal")
        {
            return Err(format!(
                "commands[{i}]: /로 시작하는 command, label, action(compose 또는 terminal)이 필요"
            ));
        }
    }
    Ok(list.iter().take(500).cloned().collect())
}
/// What the owner's day holds and what they may have missed. Only the assistant
/// can judge what is worth a line here, so the hub adds nothing of its own.
fn today_from(doc: &V, now: i64) -> Result<V, String> {
    const HOUR: i64 = 3_600_000;
    let time = |v: &V| {
        chrono::DateTime::parse_from_rfc3339(s(v))
            .ok()
            .map(|t| t.timestamp_millis())
    };
    let list = |key: &str| match &doc[key] {
        V::Null => Ok(&[][..]),
        V::Array(a) => Ok(&a[..]),
        _ => Err(format!("`{key}`는 배열이어야 함")),
    };
    let word = |v: &V, max: usize| {
        let text = s(v).split_whitespace().collect::<Vec<_>>().join(" ");
        (!text.is_empty()).then(|| text.chars().take(max).collect::<String>())
    };
    let link = |v: &V| {
        Some(s(v))
            .filter(|l| l.starts_with("https://"))
            .map(String::from)
    };
    let mut events = vec![];
    for (i, e) in list("events")?.iter().take(100).enumerate() {
        let (Some(title), Some(at)) = (word(&e["title"], 120), time(&e["at"])) else {
            return Err(format!("events[{i}]: title과 시간대가 있는 at이 필요"));
        };
        let whole = flag(&e["allDay"]);
        // One without an end counts as an hour, or as its day.
        let end = time(&e["end"])
            .filter(|end| *end > at)
            .unwrap_or(at + if whole { 24 * HOUR } else { HOUR });
        if end <= now {
            continue;
        }
        events.push((
            at,
            json!({"title":title,"at":date(&e["at"]),"end":date(&e["end"]),"allDay":whole,
                "place":word(&e["place"],80),"link":link(&e["link"])}),
        ));
    }
    let mut notices = vec![];
    for (i, m) in list("notices")?.iter().take(100).enumerate() {
        let (Some(title), Some(source), Some(at)) = (
            word(&m["title"], 120),
            word(&m["source"], 40),
            time(&m["at"]),
        ) else {
            return Err(format!(
                "notices[{i}]: title, source와 시간대가 있는 at이 필요"
            ));
        };
        if at < now - 48 * HOUR {
            continue;
        }
        notices.push((
            at,
            json!({"title":title,"text":word(&m["text"],300),"source":source,"at":date(&m["at"]),"link":link(&m["link"])}),
        ));
    }
    events.sort_by_key(|(at, _)| *at);
    notices.sort_by_key(|(at, _)| -*at);
    let take = |list: Vec<(i64, V)>| {
        list.into_iter()
            .take(10)
            .map(|(_, v)| v)
            .collect::<Vec<_>>()
    };
    Ok(json!({"events":take(events),"notices":take(notices)}))
}
pub(super) fn problems(c: &Config) -> Vec<String> {
    let mut out = vec![];
    for name in [
        "tasks",
        "handoffs",
        "usage",
        "today",
        "schedules",
        "commands",
    ] {
        let why = match read(c, name) {
            None => continue,
            Some(Err(why)) => Some(why),
            Some(Ok(doc)) if name == "tasks" => tasks_from(&doc, &V::Null)
                .and_then(|_| sessions_from(&doc, "sessions", &V::Null))
                .and_then(|_| disconnected(&doc).map(drop))
                .and_then(|_| stale_minutes(&doc).map(drop))
                .err(),
            Some(Ok(doc)) if name == "handoffs" => notes_from(&doc, &V::Null).err(),
            Some(Ok(doc)) if name == "today" => today_from(&doc, 0).err(),
            Some(Ok(doc)) if name == "schedules" => schedules_from(&doc).err(),
            Some(Ok(doc)) if name == "commands" => commands_from(&doc).err(),
            Some(Ok(doc)) => usage_from(&doc, &V::Null).err(),
        };
        out.extend(why.map(|why| format!("data/{name}.json: {why}")));
    }
    out
}
impl Store {
    pub(super) fn file_tasks(&self) -> V {
        match read(&self.c, "tasks") {
            Some(Ok(doc)) => {
                json!(tasks_from(&doc, &modified(&self.c, "tasks")).unwrap_or_default())
            }
            _ => json!([]),
        }
    }
    fn tasks_doc(&self) -> V {
        match read(&self.c, "tasks") {
            Some(Ok(doc)) => doc,
            _ => V::Null,
        }
    }
    /// What programs read, the ids that are closed, and how long the program may be silent.
    pub(super) fn read_sessions(&self) -> (Vec<V>, Vec<V>, Option<i64>) {
        let doc = self.tasks_doc();
        let rows = sessions_from(&doc, "sessions", &modified(&self.c, "tasks")).unwrap_or_default();
        let gone = items(&doc["archivedIds"])
            .iter()
            .filter(|v| v.is_string())
            .cloned()
            .collect();
        (rows, gone, stale_minutes(&doc).unwrap_or_default())
    }
    /// What the assistant wrote down itself.
    pub(super) fn noted_sessions(&self) -> Vec<V> {
        match read(&self.c, "handoffs") {
            Some(Ok(doc)) => notes_from(&doc, &modified(&self.c, "handoffs")).unwrap_or_default(),
            _ => vec![],
        }
    }
    pub(super) fn work_unreadable(&self) -> bool {
        match read(&self.c, "tasks") {
            None => false,
            Some(Err(_)) => true,
            Some(Ok(doc)) => sessions_from(&doc, "sessions", &V::Null).is_err(),
        }
    }
    pub(super) fn disconnected_tools(&self) -> V {
        json!(disconnected(&self.tasks_doc()).unwrap_or_default())
    }
    /// How much is going on, for the character. Null without `work` in the file.
    pub(super) fn file_work(&self) -> V {
        let Some(Ok(doc)) = read(&self.c, "tasks") else {
            return V::Null;
        };
        let w = &doc["work"];
        match (w["running"].as_u64(), w["waiting"].as_u64()) {
            (Some(running), Some(waiting)) => {
                json!({"running":running,"waiting":waiting,"completed":date(&w["completed"])})
            }
            _ => V::Null,
        }
    }
    /// Rows for the list of schedules that something else on this computer runs.
    pub(super) fn file_schedules(&self) -> Vec<V> {
        let now = ms();
        let Some(Ok(doc)) = read(&self.c, "schedules") else {
            return vec![];
        };
        let mut rows = schedules_from(&doc).unwrap_or_default();
        rows.retain_mut(|r| {
            let Ok(at) = chrono::DateTime::parse_from_rfc3339(s(&r["at"])) else {
                return false;
            };
            let at = at.timestamp_millis();
            if at > now {
                return true;
            }
            // A job that repeats shows its next turn until the file is written again.
            let Some(step) = r["intervalSeconds"]
                .as_i64()
                .and_then(|n| n.checked_mul(1000))
            else {
                return false;
            };
            let next = at.saturating_add(((now - at) / step + 1).saturating_mul(step));
            let Some(time) = chrono::DateTime::from_timestamp_millis(next) else {
                return false;
            };
            r["at"] = json!(time.to_rfc3339_opts(chrono::SecondsFormat::Millis, true));
            true
        });
        rows
    }
    /// Commands of the assistant's own program, beside those of extensions.
    pub(super) fn file_commands(&self) -> Vec<V> {
        match read(&self.c, "commands") {
            Some(Ok(doc)) => commands_from(&doc).unwrap_or_default(),
            _ => vec![],
        }
    }
    pub(super) fn file_today(&self) -> V {
        match read(&self.c, "today") {
            Some(Ok(doc)) => today_from(&doc, ms()).unwrap_or_default(),
            _ => V::Null,
        }
    }
    pub(super) fn file_usage(&self) -> Option<V> {
        usage_from(&read(&self.c, "usage")?.ok()?, &modified(&self.c, "usage")).ok()
    }
}
