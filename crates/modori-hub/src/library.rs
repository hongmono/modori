//! Memory and schedules are plain files in the assistant's working folder, so
//! Claude Code, Codex and omo all read and write them the same way. An owner
//! installation that registers its own `library` keeps using its provider.
use super::*;
use chrono::{DateTime, Datelike, Days, Local, NaiveDate, NaiveDateTime, TimeZone, Weekday};
use serde::Deserialize;

const LIMIT: u64 = 1048576;
const HOUR: i64 = 3_600_000;
const SKILL: &str = "assistant-extension";
const SKILL_FILES: [(&str, &str); 12] = [
    (
        "SKILL.md",
        include_str!("../../../skills/assistant-extension/SKILL.md"),
    ),
    (
        "references/extensions.md",
        include_str!("../../../docs/extensions.md"),
    ),
    (
        "examples/ledger.json",
        include_str!("../../../hub/examples/ledger.json"),
    ),
    (
        "examples/todo.json",
        include_str!("../../../hub/examples/todo.json"),
    ),
    (
        "examples/counter.json",
        include_str!("../../../hub/examples/counter.json"),
    ),
    (
        "examples/board.json",
        include_str!("../../../hub/examples/board.json"),
    ),
    (
        "examples/post.json",
        include_str!("../../../hub/examples/post.json"),
    ),
    (
        "examples/summary.json",
        include_str!("../../../hub/examples/summary.json"),
    ),
    (
        "examples/watcher.json",
        include_str!("../../../hub/examples/watcher.json"),
    ),
    (
        "examples/watcher.py",
        include_str!("../../../hub/examples/watcher.py"),
    ),
    (
        "examples/tool.json",
        include_str!("../../../hub/examples/tool.json"),
    ),
    (
        "examples/tool.py",
        include_str!("../../../hub/examples/tool.py"),
    ),
];

#[derive(Deserialize, Clone, Copy, PartialEq, Debug)]
#[serde(rename_all = "lowercase")]
enum Repeat {
    Daily,
    Weekdays,
    Weekly,
    Monthly,
}
#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Entry {
    id: String,
    title: String,
    prompt: String,
    at: String,
    repeat: Option<Repeat>,
    every_minutes: Option<i64>,
    room: Option<String>,
    #[serde(default = "enabled")]
    enabled: bool,
}
fn enabled() -> bool {
    true
}
pub(super) struct Schedule {
    entry: Entry,
    first: NaiveDateTime,
}

/// A wall-clock time skipped by a daylight saving change runs one hour later.
fn instant(time: NaiveDateTime) -> Option<i64> {
    Local
        .from_local_datetime(&time)
        .earliest()
        .or_else(|| {
            Local
                .from_local_datetime(&(time + chrono::Duration::hours(1)))
                .earliest()
        })
        .map(|t| t.timestamp_millis())
}
fn month_end(day: NaiveDate) -> u32 {
    (28..=31)
        .rev()
        .find(|d| day.with_day(*d).is_some())
        .unwrap_or(28)
}
impl Schedule {
    fn parse(value: &V) -> Result<Self, &'static str> {
        let entry: Entry = serde_json::from_value(value.clone()).map_err(|_| "알 수 없는 형식")?;
        if !valid_id(&entry.id) {
            return Err("id는 영문·숫자·-·_·. 100자 이하");
        }
        if entry.title.trim().is_empty() || entry.prompt.trim().is_empty() {
            return Err("title과 prompt가 필요");
        }
        if entry.prompt.len() > 32768 || entry.title.encode_utf16().count() > 120 {
            return Err("title 또는 prompt가 너무 김");
        }
        if entry.room.as_deref().is_some_and(|r| !valid_id(r)) {
            return Err("room이 잘못됨");
        }
        if entry.repeat.is_some() && entry.every_minutes.is_some() {
            return Err("repeat와 everyMinutes는 함께 쓸 수 없음");
        }
        if entry
            .every_minutes
            .is_some_and(|m| !(1..=525600).contains(&m))
        {
            return Err("everyMinutes는 1~525600");
        }
        let first = DateTime::parse_from_rfc3339(&entry.at)
            .map(|t| t.with_timezone(&Local).naive_local())
            .or_else(|_| NaiveDateTime::parse_from_str(&entry.at, "%Y-%m-%dT%H:%M:%S"))
            .or_else(|_| NaiveDateTime::parse_from_str(&entry.at, "%Y-%m-%dT%H:%M"))
            .map_err(|_| "at은 2026-01-31T07:00 형식")?;
        instant(first).ok_or("at이 잘못됨")?;
        Ok(Self { entry, first })
    }
    fn next_after(&self, after: i64) -> Option<i64> {
        let first = instant(self.first)?;
        if first > after {
            return Some(first);
        }
        if let Some(minutes) = self.entry.every_minutes {
            let step = minutes * 60_000;
            return Some(first + ((after - first) / step + 1) * step);
        }
        let repeat = self.entry.repeat?;
        let start = Local
            .timestamp_millis_opt(after)
            .earliest()?
            .date_naive()
            .max(self.first.date());
        (0..400)
            .filter_map(|i| start.checked_add_days(Days::new(i)))
            .filter(|day| match repeat {
                Repeat::Daily => true,
                Repeat::Weekdays => !matches!(day.weekday(), Weekday::Sat | Weekday::Sun),
                Repeat::Weekly => day.weekday() == self.first.weekday(),
                Repeat::Monthly => day.day() == self.first.day().min(month_end(*day)),
            })
            .filter_map(|day| instant(day.and_time(self.first.time())))
            .find(|at| *at > after)
    }
    fn signature(&self) -> String {
        let e = &self.entry;
        format!("{}|{:?}|{:?}", e.at, e.repeat, e.every_minutes)
    }
    /// A new one-off reminder may already be due when a long turn finishes.
    fn baseline(&self, now: i64) -> i64 {
        match instant(self.first) {
            Some(first) if first > now - HOUR => first - 1,
            _ => now,
        }
    }
    fn source(&self) -> String {
        match (self.entry.repeat, self.entry.every_minutes) {
            (Some(Repeat::Daily), _) => "매일".into(),
            (Some(Repeat::Weekdays), _) => "평일마다".into(),
            (Some(Repeat::Weekly), _) => "매주".into(),
            (Some(Repeat::Monthly), _) => "매달".into(),
            (None, Some(m)) if m % 60 == 0 => format!("{}시간마다", m / 60),
            (None, Some(m)) => format!("{m}분마다"),
            (None, None) => "한 번".into(),
        }
    }
}

fn read_text(path: &Path) -> Result<Option<String>> {
    match path.symlink_metadata() {
        Ok(meta) if meta.is_file() && meta.len() <= LIMIT => Ok(Some(fs::read_to_string(path)?)),
        Ok(_) => Err(anyhow!("not a readable file")),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(e) => Err(e.into()),
    }
}
/// One bad entry must not stop the others. Problems are reported in the chat.
pub(super) fn load(c: &Config) -> (Vec<Schedule>, Vec<String>) {
    let broken = |text: &str| (vec![], vec![text.to_owned()]);
    let text = match read_text(&c.workspace().join("schedules.json")) {
        Ok(Some(text)) => text,
        Ok(None) => return (vec![], vec![]),
        Err(_) => return broken("파일을 읽을 수 없음"),
    };
    let Ok(V::Array(rows)) = serde_json::from_str::<V>(&text) else {
        return broken("JSON 배열이 아님");
    };
    let (mut valid, mut problems) = (Vec::<Schedule>::new(), vec![]);
    for (i, row) in rows.iter().enumerate() {
        match Schedule::parse(row) {
            Ok(e) if valid.iter().any(|v| v.entry.id == e.entry.id) => {
                problems.push(format!("{}: id가 겹침", e.entry.id))
            }
            Ok(e) => valid.push(e),
            Err(why) => {
                let id = row["id"].as_str().filter(|v| valid_id(v));
                problems.push(format!(
                    "{}: {why}",
                    id.map_or(format!("{}번째 항목", i + 1), str::to_owned)
                ))
            }
        }
    }
    (valid, problems)
}
fn upcoming(list: &[Schedule]) -> Vec<V> {
    let time = ms();
    let mut rows: Vec<_> = list
        .iter()
        .filter(|e| e.entry.enabled)
        .filter_map(|e| Some((e.next_after(time)?, e)))
        .collect();
    rows.sort_by_key(|(at, _)| *at);
    rows.iter()
        .filter_map(|(at, e)| {
            let at = DateTime::from_timestamp_millis(*at)?.to_rfc3339_opts(SecondsFormat::Millis, true);
            Some(json!({"kind":if e.entry.repeat.is_none() && e.entry.every_minutes.is_none() {"reminder"} else {"schedule"},
                "id":e.entry.id,"title":e.entry.title,"at":at,"source":e.source(),
                "note":e.entry.prompt.chars().take(240).collect::<String>()}))
        })
        .collect()
}
/// Lets an engine check a file it has just written.
pub(super) fn cli(c: &Config) {
    let (list, problems) = load(c);
    println!("{}", json!({"items":upcoming(&list),"problems":problems}));
}

pub(super) fn prepare(c: &Config) -> Result<()> {
    let root = c.workspace();
    for dir in [
        "memory",
        "screens",
        "extensions",
        "posts",
        "programs",
        "data",
        "files",
    ] {
        fs::create_dir_all(root.join(dir))?;
    }
    // Codex and omo discover .agents, Claude Code discovers .claude. This one
    // skill folder follows the hub version. The user's other skills are not touched.
    for dir in [".agents", ".claude"] {
        for (name, text) in SKILL_FILES {
            let path = root.join(dir).join("skills").join(SKILL).join(name);
            if fs::read_to_string(&path).ok().as_deref() != Some(text) {
                atomic(&path, text.as_bytes())?;
            }
        }
    }
    Ok(())
}
/// Where the engine keeps durable notes. `memoryFolder` in the settings file
/// lets several engines, and an assistant outside the hub, share one folder.
pub(super) fn memory_folder(c: &Config) -> PathBuf {
    c.settings["memoryFolder"]
        .as_str()
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .unwrap_or_else(|| c.workspace().join("memory"))
}
fn memory_rule(c: &Config) -> String {
    let dir = memory_folder(c);
    if dir == c.workspace().join("memory") {
        format!(
            "Memory: keep durable facts as Markdown in {}/*.md, one topic per file, first line `# Title`. Read what is relevant, and update it when the user asks you to remember or correct something.",
            dir.display()
        )
    } else {
        format!(
            "Memory: durable facts are kept in {}, which other assistants of this user share. Keep its layout and follow the rules written there about how to save. Read what is relevant, and update it when the user asks you to remember or correct something.",
            dir.display()
        )
    }
}
/// How the app is extended with files, for whoever writes them.
pub(super) fn workshop(c: &Config) -> String {
    let root = c.workspace();
    let path = |name: &str| root.join(name).display().to_string();
    format!(
        "Schedules: the hub runs {}, a JSON array of {{\"id\":\"morning\",\"title\":\"...\",\"at\":\"2026-01-31T07:00\",\"repeat\":\"daily\",\"prompt\":\"what to do then\"}}. `at` is local time. `repeat` is daily, weekdays, weekly or monthly. Use \"everyMinutes\":30 instead of repeat for intervals, or neither for once. Optional: \"room\", \"enabled\". Keep existing entries. Do not use cron or another scheduler.
Extensions: new channels, slash commands, screens, buttons at the bottom of the menu, boards of posts, watchers, tools for the assistant and other programs are files in this folder. The hub applies them without a restart. Follow {}.
Command: `{slug}` is \"{}\" here. Call it by this full path. Another `{slug}` in PATH can be an older version.
Settings of the app itself, such as its look, motion and vibration: `{slug} settings` lists them with their values, and `{slug} settings ID VALUE` changes one, with `this`, `all` or the name of a device after it when the user says where. The app shows the change in the chat with a button to undo it. Only when the user asks for it.",
        path("schedules.json"),
        root.join(".agents/skills")
            .join(SKILL)
            .join("SKILL.md")
            .display(),
        super::engine::command(c).display(),
        slug = super::SLUG,
    )
}
pub(super) fn guide(c: &Config) -> String {
    format!(
        "{}
{}
Handed-over work: when you give work to another agent, tool or person and wait for it, note it in {} as {{\"handoffs\":[{{\"id\":\"the id the tool gave it\",\"title\":\"...\",\"source\":\"where it is\",\"state\":\"working\",\"waitingOn\":\"who or what you wait for\",\"origin\":\"id of the message that asked for it\",\"updatedAt\":\"...\"}}]}}. `state` is working, needs_input (the user has to answer), waiting (on someone else), stopped or done. Update it when you learn more and remove it when the user has the result. The user sees it when `extensions/tasks.json` exists.",
        memory_rule(c),
        workshop(c),
        c.workspace().join("data/handoffs.json").display(),
    )
}

fn memory_name(name: &str) -> bool {
    name.len() <= 240
        && name.ends_with(".md")
        && !name.starts_with('.')
        && !name.contains(['/', '\\'])
        && !name.chars().any(char::is_control)
}
/// The assistant's tools for them.
impl Store {
    fn schedule_told(e: &Schedule) -> V {
        let mut out = json!({"id":e.entry.id,"title":e.entry.title,"prompt":e.entry.prompt,"at":e.entry.at,
            "when":e.source(),"enabled":e.entry.enabled});
        if let Some(room) = &e.entry.room {
            out["channel"] = json!(room);
        }
        if let Some(next) = e.next_after(ms()).filter(|_| e.entry.enabled) {
            let next = Local.timestamp_millis_opt(next).single();
            out["next"] = json!(next.map(|t| t.format("%Y-%m-%dT%H:%M (%a)").to_string()));
        }
        out
    }
    fn own_schedules(&self) -> Result<()> {
        if self.builtin_library() {
            return Ok(());
        }
        Err(knowledge::wrong(
            "another program of the user keeps the schedules of this installation; hand the change over with work_start",
        ))
    }
    pub(super) fn schedule_list(&self, b: &V) -> Result<V> {
        fields(b, "")?;
        self.own_schedules()?;
        let (list, problems) = load(&self.c);
        let rows: Vec<_> = list.iter().map(Self::schedule_told).collect();
        let mut out = json!({"schedules":rows});
        if !problems.is_empty() {
            out["problems"] = json!(problems);
        }
        Ok(out)
    }
    /// Other entries stay as they were written, also ones the hub cannot use.
    pub(super) fn schedule_save(&self, b: &V, room: &str) -> Result<V> {
        let wrong = knowledge::wrong;
        fields(b, "id title prompt at repeat everyMinutes enabled delete")?;
        self.own_schedules()?;
        let path = self.c.workspace().join("schedules.json");
        let text = read_text(&path)
            .map_err(|_| wrong("schedules.json cannot be read"))?
            .unwrap_or_else(|| "[]".into());
        let mut rows = match serde_json::from_str(&text) {
            Ok(V::Array(rows)) => rows,
            _ => {
                return Err(wrong(
                    "schedules.json is not a JSON array now; hand its repair over with work_start",
                ));
            }
        };
        let at = match b["id"].as_str() {
            Some(id) => Some(
                rows.iter()
                    .position(|r| r["id"] == id)
                    .ok_or_else(|| wrong("no schedule has this id; see schedule_list"))?,
            ),
            None => None,
        };
        let write = |rows: &[V]| -> Result<()> {
            atomic(&path, &serde_json::to_vec_pretty(rows)?)?;
            self.change("schedules", "library.changed")
        };
        if flag(&b["delete"]) {
            let gone = rows.remove(at.ok_or_else(|| wrong("give the id from schedule_list"))?);
            write(&rows)?;
            return Ok(json!({"deleted":true,"title":gone["title"]}));
        }
        let mut row = match at {
            Some(at) => rows[at].clone(),
            None => {
                if let Some(same) = rows
                    .iter()
                    .find(|r| r["title"] == b["title"] && r["enabled"] != false)
                {
                    return Err(wrong(&format!(
                        "there is one with this title already; change it with id {}",
                        same["id"]
                    )));
                }
                let mut new = json!({"id":format!("s_{}", &uid()[..8])});
                if room != "chat" {
                    new["room"] = json!(room);
                }
                new
            }
        };
        let map = row
            .as_object_mut()
            .ok_or_else(|| wrong("this entry is broken"))?;
        for key in ["title", "prompt", "at", "repeat", "everyMinutes", "enabled"] {
            match &b[key] {
                V::Null => continue,
                v if key == "repeat" && s(v).is_empty() => {
                    map.remove("repeat");
                }
                v => {
                    map.insert(key.into(), v.clone());
                }
            }
            // One takes the place of the other.
            match key {
                "repeat" => map.remove("everyMinutes"),
                "everyMinutes" => map.remove("repeat"),
                _ => None,
            };
        }
        let entry = Schedule::parse(&row).map_err(|why| wrong(&format!("not saved: {why}")))?;
        if entry.entry.enabled && entry.next_after(ms()).is_none() {
            return Err(wrong("not saved: that time is over; `at` is a coming time"));
        }
        match at {
            Some(at) => rows[at] = row,
            None => rows.push(row),
        }
        write(&rows)?;
        Ok(json!({"saved":true,"schedule":Self::schedule_told(&entry)}))
    }
}
impl Store {
    pub(super) fn builtin_library(&self) -> bool {
        !self.c.dev
            && (self.has_file("library")
                || self.controls_provider().is_none()
                    && !self.c.extensions.iter().any(|e| e["id"] == "library"))
    }
    pub(super) fn library(&self, route: &str, q: &V) -> Result<V> {
        Ok(match route {
            "schedules" => {
                let (list, problems) = load(&self.c);
                if list.is_empty() && !problems.is_empty() {
                    return Err(fail(503, "invalid schedules"));
                }
                let mut rows = upcoming(&list);
                rows.extend(self.file_schedules());
                rows.sort_by_key(|r| (s(&r["at"]).to_owned(), s(&r["title"]).to_owned()));
                json!({"items":rows})
            }
            "memory" => self
                .memory(s(&q["file"]))
                .ok_or_else(|| fail(404, "not found"))?,
            _ => {
                let needle = s(&q["q"]).trim().to_lowercase();
                let mut names: Vec<_> = fs::read_dir(self.c.workspace().join("memory"))
                    .into_iter()
                    .flatten()
                    .filter_map(|e| e.ok()?.file_name().into_string().ok())
                    .collect();
                names.sort();
                names.extend(self.other_memories().into_iter().map(|(name, _)| name));
                let rows: Vec<_> = names
                    .iter()
                    .filter_map(|name| {
                        let doc = self.memory(name)?;
                        let text = s(&doc["body"])
                            .split_whitespace()
                            .collect::<Vec<_>>()
                            .join(" ");
                        let found = text.to_lowercase().find(&needle);
                        if found.is_none() && !name.to_lowercase().contains(&needle) {
                            return None;
                        }
                        // Lowercasing can change byte offsets. Count characters instead.
                        let hit = found.map_or(0, |i| text.to_lowercase()[..i].chars().count());
                        let start = hit.saturating_sub(32);
                        let part: String = text.chars().skip(start).take(132).collect();
                        let lead = if start > 0 { "…" } else { "" };
                        Some(json!({"file":name,"title":doc["title"],"snippet":format!("{lead}{part}")}))
                    })
                    .collect();
                json!({"items":rows})
            }
        })
    }
    /// Notes that an assistant keeps elsewhere. `memories` in the settings file
    /// lists Markdown files and folders. They are named after their folder.
    fn other_memories(&self) -> Vec<(String, PathBuf)> {
        let mut out = vec![];
        for path in items(&self.c.settings["memories"])
            .iter()
            .filter_map(V::as_str)
            .map(PathBuf::from)
            .filter(|p| p.is_absolute())
        {
            let Ok(meta) = path.symlink_metadata() else {
                continue;
            };
            let mut files: Vec<_> = if meta.is_dir() {
                fs::read_dir(&path)
                    .into_iter()
                    .flatten()
                    .filter_map(|e| Some(e.ok()?.path()))
                    .collect()
            } else {
                vec![path]
            };
            files.sort();
            for file in files {
                let name = |p: &Path| Some(p.file_name()?.to_str()?.to_owned());
                if let (Some(dir), Some(name)) = (file.parent().and_then(name), name(&file))
                    && memory_name(&name)
                {
                    out.push((format!("{dir}/{name}"), file))
                }
            }
        }
        out
    }
    fn memory(&self, file: &str) -> Option<V> {
        let path = if memory_name(file) {
            let dir = self.c.workspace().join("memory");
            if !dir.symlink_metadata().ok()?.is_dir() {
                return None;
            }
            dir.join(file)
        } else {
            self.other_memories()
                .into_iter()
                .find(|(name, _)| name == file)?
                .1
        };
        let raw = read_text(&path).ok()??;
        let body = regex::Regex::new(r"(?s)<!--.*?(?:-->|$)")
            .ok()?
            .replace_all(&raw, "")
            .trim()
            .to_owned();
        let title = body
            .lines()
            .find_map(|l| l.strip_prefix("# "))
            .map(str::trim)
            .filter(|t| !t.is_empty())
            .unwrap_or(
                file.rsplit('/')
                    .next()
                    .unwrap_or(file)
                    .trim_end_matches(".md"),
            );
        Some(json!({"file":file,"title":title,"body":body}))
    }
    /// Emit each due entry once. Time missed while the computer was off is
    /// caught up with a single run, never with one run per missed occurrence.
    pub(super) fn run_schedules(&self, time: i64) -> Result<bool> {
        if !self.builtin_library() {
            return Ok(false);
        }
        let (list, problems) = load(&self.c);
        let known = self.scalar(
            "SELECT count(*) FROM sqlite_master WHERE type='table' AND name='schedule_runs'",
            [],
        )? != 0;
        // A half-written or invalid file must not forget what already ran.
        if list.is_empty() && (!known || !problems.is_empty()) {
            return Ok(false);
        }
        let mut fired = false;
        self.transactionally(|| {
            self.execute_batch("CREATE TABLE IF NOT EXISTS schedule_runs(id TEXT PRIMARY KEY, signature TEXT NOT NULL, after INTEGER NOT NULL)")?;
            let active: Vec<_> = list.iter().filter(|e| e.entry.enabled).collect();
            for e in &active {
                let entry = &e.entry;
                let signature = e.signature();
                let saved: Option<i64> = self
                    .query_row(
                        "SELECT after FROM schedule_runs WHERE id=? AND signature=?",
                        [&entry.id, &signature],
                        |r| r.get(0),
                    )
                    .optional()?;
                let mut after = saved.unwrap_or_else(|| e.baseline(time));
                if let Some(due) = e.next_after(after).filter(|due| *due <= time) {
                    let room = entry.room.as_deref().unwrap_or("chat");
                    let open = self.scalar("SELECT count(*) FROM rooms WHERE id=? AND id NOT IN (SELECT id FROM hidden_rooms)", [room])? != 0
                        && !self.c.transcript(room);
                    self.emit(
                        "engine",
                        json!({"kind":"schedule","scheduleId":entry.id,"title":entry.title,
                            "channelId":if open {room} else {"chat"},"text":entry.prompt,
                            "scheduledFor":DateTime::from_timestamp_millis(due).map(|t| t.to_rfc3339_opts(SecondsFormat::Millis, true)),
                            "timestamp":now(),"wake":true}),
                    )?;
                    after = time;
                    fired = true;
                } else if saved.is_some() {
                    continue;
                }
                self.execute(
                    "INSERT OR REPLACE INTO schedule_runs VALUES(?,?,?)",
                    params![entry.id, signature, after],
                )?;
            }
            if problems.is_empty() {
                for row in self.rows("SELECT id FROM schedule_runs", [])? {
                    if !active.iter().any(|e| row["id"] == e.entry.id) {
                        self.execute("DELETE FROM schedule_runs WHERE id=?", [s(&row["id"])])?;
                    }
                }
            }
            Ok(())
        })?;
        Ok(fired)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn at(text: &str) -> i64 {
        instant(NaiveDateTime::parse_from_str(text, "%Y-%m-%dT%H:%M").unwrap()).unwrap()
    }
    fn entry(extra: V) -> Result<Schedule, &'static str> {
        let mut row = json!({"id":"a","title":"t","prompt":"p","at":"2026-01-31T07:00"});
        merge(&mut row, extra);
        Schedule::parse(&row)
    }
    #[test]
    fn repeats_follow_the_local_calendar() {
        for (extra, after, next) in [
            (json!({}), "2026-01-01T00:00", Some("2026-01-31T07:00")),
            (json!({}), "2026-01-31T07:00", None),
            (
                json!({"repeat":"daily"}),
                "2026-03-01T07:00",
                Some("2026-03-02T07:00"),
            ),
            (
                json!({"repeat":"daily"}),
                "2026-03-01T06:59",
                Some("2026-03-01T07:00"),
            ),
            // 2026-01-31 is a Saturday.
            (
                json!({"repeat":"weekdays"}),
                "2026-01-31T07:00",
                Some("2026-02-02T07:00"),
            ),
            (
                json!({"repeat":"weekly"}),
                "2026-01-31T07:00",
                Some("2026-02-07T07:00"),
            ),
            (
                json!({"repeat":"monthly"}),
                "2026-01-31T07:00",
                Some("2026-02-28T07:00"),
            ),
            (
                json!({"everyMinutes":45}),
                "2026-01-31T07:00",
                Some("2026-01-31T07:45"),
            ),
        ] {
            assert_eq!(
                entry(extra.clone()).unwrap().next_after(at(after)),
                next.map(at),
                "{extra} {after}"
            );
        }
    }
    #[test]
    fn invalid_entries_are_rejected() {
        for extra in [
            json!({"at":"tomorrow"}),
            json!({"id":"../x"}),
            json!({"prompt":" "}),
            json!({"repeat":"yearly"}),
            json!({"everyMinutes":0}),
            json!({"repeat":"daily","everyMinutes":5}),
            json!({"command":"rm"}),
        ] {
            assert!(entry(extra.clone()).is_err(), "{extra}")
        }
        assert!(entry(json!({"at":"2026-01-31T07:00:00+09:00"})).is_ok());
    }
}
