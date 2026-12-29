//! What the assistant knows about the owner: memories, people and the search
//! over them and over every message. The hub's database is the original. The
//! assistant reaches it only through the tools of `assistant.rs`.
//!
//! - A message is never rewritten or replaced by a summary.
//! - A fact that has changed is closed with a date, so that "where did I work
//!   last year" still has an answer. Only the owner's request deletes one.
//! - Exact things, such as a birthday, have a field of a person. They are never
//!   left to the search.
use super::*;
use chrono::{Datelike, Local, NaiveDate};

/// Fields with one value at a time. Any other field keeps several.
const SINGLE: [&str; 9] = [
    "birthday",
    "phone",
    "email",
    "home_address",
    "work_address",
    "job",
    "workplace",
    "daily_routine",
    "address_form",
];
/// Left out of an answer until they are asked for by name: reading one sends it
/// to the AI service.
pub(super) const SENSITIVE: [&str; 5] =
    ["phone", "email", "home_address", "work_address", "health"];
const KINDS: [&str; 4] = ["event", "preference", "decision", "note"];
/// The owner in `people`.
pub const OWNER: &str = "owner";

/// Who asks, and what for.
#[derive(Clone, Default)]
pub struct Asked {
    /// The owner's message this turn answers. The search leaves it out.
    pub messages: Vec<String>,
    /// The owner said it in this turn. Otherwise it is only a proposal.
    pub told: bool,
}

fn hangul(c: char) -> bool {
    matches!(c, '\u{ac00}'..='\u{d7a3}' | '\u{3040}'..='\u{30ff}' | '\u{4e00}'..='\u{9fff}')
}
/// Words of two letters for Korean, so that "병원" finds "병원에서". The last
/// letter stands alone too: "약" finds "감기약" and, as a prefix, "약속".
fn tokens(text: &str) -> Vec<String> {
    let mut out = vec![];
    let mut run: Vec<char> = vec![];
    let mut end = |run: &mut Vec<char>| {
        if run.first().is_some_and(|c| hangul(*c)) {
            out.extend(run.windows(2).map(|w| w.iter().collect::<String>()));
            out.extend(run.last().map(char::to_string));
        } else if !run.is_empty() {
            out.push(run.iter().collect());
        }
        run.clear();
    };
    for c in text.to_lowercase().chars() {
        if run.last().is_some_and(|l| hangul(*l) != hangul(c)) || !c.is_alphanumeric() {
            end(&mut run);
        }
        if c.is_alphanumeric() {
            run.push(c);
        }
    }
    end(&mut run);
    out
}
/// Matches any part of the query. Rare parts count more (bm25).
pub(super) fn matching(query: &str) -> Option<String> {
    let mut parts: Vec<String> = vec![];
    for word in query.split_whitespace().take(24) {
        let all = tokens(word);
        // The single last letter is only useful when it is all there is.
        let long: Vec<_> = all.iter().filter(|t| t.chars().count() > 1).collect();
        if long.is_empty() {
            parts.extend(all.iter().map(|t| format!("\"{t}\"*")));
        } else {
            parts.extend(long.iter().map(|t| format!("\"{t}\"")));
        }
    }
    // Every memory is about the user.
    parts.retain(|p| {
        !matches!(
            p.as_str(),
            "\"사용\"" | "\"용자\"" | "\"자는\"" | "\"자가\"" | "\"자의\""
        )
    });
    parts.sort();
    parts.dedup();
    (!parts.is_empty()).then(|| parts.join(" OR "))
}
/// Passwords, resident numbers and card numbers are never kept.
fn secret(text: &str) -> bool {
    static FOUND: std::sync::LazyLock<[regex::Regex; 3]> = std::sync::LazyLock::new(|| {
        [
            r"(?:^|\D)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\s*-?\s*[1-8]\d{6}(?:\D|$)",
            r"(?i)(비밀\s*번호|비번|패스워드|password|passcode)\s*(는|은|가|이|:|=|is)?\s*[A-Za-z0-9!@#$%^&*]{4,}",
            r"\d(?:[ -]?\d){12,18}",
        ]
        .map(|r| regex::Regex::new(r).expect("valid pattern"))
    });
    FOUND[0].is_match(text)
        || FOUND[1].is_match(text)
        || FOUND[2].find_iter(text).any(|m| card(m.as_str()))
}
/// The check digit of a card number.
fn card(text: &str) -> bool {
    let digits: Vec<u32> = text.chars().filter_map(|c| c.to_digit(10)).collect();
    let sum: u32 = digits
        .iter()
        .rev()
        .enumerate()
        .map(|(i, d)| match (i % 2, d * 2) {
            (0, _) => *d,
            (_, x) => x / 10 + x % 10,
        })
        .sum();
    (13..=19).contains(&digits.len()) && sum.is_multiple_of(10)
}
fn today() -> NaiveDate {
    Local::now().date_naive()
}
/// The owner's day of a stored moment.
pub(super) fn day(at: &str) -> String {
    chrono::DateTime::parse_from_rfc3339(at)
        .map(|t| t.with_timezone(&Local).format("%Y-%m-%d").to_string())
        .unwrap_or_else(|_| at.chars().take(10).collect())
}
fn date(v: &V) -> Result<Option<String>> {
    let text = s(v).trim();
    if text.is_empty() {
        return Ok(None);
    }
    NaiveDate::parse_from_str(text, "%Y-%m-%d")
        .map(|d| Some(d.to_string()))
        .map_err(|_| wrong("a date is YYYY-MM-DD"))
}
/// `1994-03-04`, `--03-04` without the year, `lunar:1960-03-04`.
fn birthday(text: &str) -> Result<()> {
    let (lunar, day) = match text.strip_prefix("lunar:") {
        Some(day) => (true, day),
        None => (false, text),
    };
    let full = day.strip_prefix("--").map(|d| format!("2000-{d}"));
    let full = full.as_deref().unwrap_or(day);
    let fine = if lunar {
        regex::Regex::new(r"^\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|30)$")?.is_match(full)
    } else {
        NaiveDate::parse_from_str(full, "%Y-%m-%d").is_ok() && full.len() == 10
    };
    if fine {
        return Ok(());
    }
    Err(wrong(
        "a birthday is YYYY-MM-DD, --MM-DD without the year, or lunar:YYYY-MM-DD",
    ))
}
pub(super) fn age(birthday: &str) -> Option<i32> {
    let born = NaiveDate::parse_from_str(birthday, "%Y-%m-%d").ok()?;
    let now = today();
    let before = (now.month(), now.day()) < (born.month(), born.day());
    Some(now.year() - born.year() - i32::from(before)).filter(|a| (0..150).contains(a))
}
/// A mistake the model can correct. It reads the text.
pub(super) fn wrong(text: &str) -> anyhow::Error {
    fail(400, text)
}
pub(super) fn short<'a>(v: &'a V, what: &str, max: usize) -> Result<&'a str> {
    let text = s(v).trim();
    if text.is_empty() || text.chars().count() > max {
        return Err(wrong(&format!("{what} needs 1 to {max} characters")));
    }
    if secret(text) {
        return Err(wrong(
            "passwords, resident registration numbers and card numbers are never stored; tell the user so",
        ));
    }
    Ok(text)
}
fn plain(text: &str) -> String {
    text.to_lowercase()
        .chars()
        .filter(|c| c.is_alphanumeric())
        .collect()
}
fn about(text: &str, query: &str, max: usize) -> String {
    let lower: Vec<char> = text.chars().collect();
    if lower.len() <= max {
        return text.into();
    }
    // Case changes can change the length, so look in the text as it is.
    let at = query
        .split_whitespace()
        .filter_map(|w| text.find(w))
        .min()
        .map_or(0, |b| text[..b].chars().count());
    let from = at.saturating_sub(max / 3).min(lower.len() - max);
    let cut: String = lower[from..from + max].iter().collect();
    let (a, z) = (
        if from > 0 { "…" } else { "" },
        if from + max < lower.len() { "…" } else { "" },
    );
    format!("{a}{cut}{z}")
}

impl Store {
    /// Runs one tool of the assistant.
    pub fn knowledge(&self, tool: &str, b: &V, asked: &Asked) -> Result<V> {
        self.transactionally(|| match tool {
            "memory_search" => self.memory_search(b, asked),
            "memory_save" => self.memory_save(b, asked),
            "memory_update" => self.memory_update(b, asked),
            "person_get" => self.person_get(b),
            "person_save" => self.person_save(b, asked),
            "commitment_list" => self.commitment_list(b, commitments::clock()),
            "commitment_save" => self.commitment_save(b, None, asked, commitments::clock()),
            _ => Err(wrong("unknown tool")),
        })
    }
    fn index(&self, rowid: i64, kind: &str, text: &str) -> Result<()> {
        self.execute("DELETE FROM knowledge_index WHERE rowid=?", [rowid])?;
        let words = tokens(text).join(" ");
        if !words.is_empty() {
            self.execute(
                "INSERT INTO knowledge_index(rowid,tokens,kind) VALUES(?,?,?)",
                params![rowid, words, kind],
            )?;
        }
        Ok(())
    }
    /// Catches up with messages that came or changed since the last search.
    fn index_messages(&self) -> Result<()> {
        // Messages from before the index existed. There was no trigger for them.
        if self
            .query_row("SELECT 1 FROM file_state WHERE key='knowledge'", [], |_| {
                Ok(())
            })
            .optional()?
            .is_none()
        {
            self.execute(
                "INSERT OR IGNORE INTO knowledge_stale SELECT seq FROM messages",
                [],
            )?;
            self.execute("INSERT INTO file_state VALUES('knowledge','1')", [])?;
        }
        let rows = self.rows(
            "SELECT s.seq, json_extract(m.data,'$.text') text FROM knowledge_stale s LEFT JOIN messages m ON m.seq=s.seq",
            [],
        )?;
        for r in &rows {
            // A password in the chat stays in the chat: a search does not bring it up.
            let text = s(&r["text"]);
            let text = if secret(text) { "" } else { text };
            self.index(-n(&r["seq"]), "message", text)?;
        }
        if !rows.is_empty() {
            self.execute("DELETE FROM knowledge_stale", [])?;
        }
        Ok(())
    }
    fn remembered(&self, id: &str) -> Result<V> {
        self.rows("SELECT * FROM memories WHERE id=?", [id])?
            .into_iter()
            .next()
            .ok_or_else(|| wrong("no memory has this id"))
    }
    fn shown(m: &V) -> V {
        let mut out = json!({"id":m["id"],"text":m["text"],"saved":day(s(&m["created"]))});
        for key in ["happened", "until"] {
            if !m[key].is_null() {
                out[key] = m[key].clone();
            }
        }
        if m["state"] != "active" {
            out["state"] = m["state"].clone();
        }
        out
    }
    fn memory_search(&self, b: &V, asked: &Asked) -> Result<V> {
        fields(b, "query from to").map_err(|_| wrong("fields are query, from and to"))?;
        let query: String = s(&b["query"]).chars().take(300).collect();
        let (from, to) = (date(&b["from"])?, date(&b["to"])?);
        let find = matching(&query);
        if find.is_none() && from.is_none() && to.is_none() {
            return Err(wrong("give a query, or a range of dates"));
        }
        self.index_messages()?;
        let inside = |at: &str| {
            let at = day(at);
            from.as_ref().is_none_or(|f| at >= *f) && to.as_ref().is_none_or(|t| at <= *t)
        };
        let ranged = from.is_some() || to.is_some();
        // A range is applied after the search, so look at more of it then.
        let limit = if ranged { 2000 } else { 60 };
        let list = |kind: &str, table: &str| -> Result<Vec<V>> {
            let sign = if kind == "message" { "-" } else { "" };
            match &find {
                Some(find) => self.rows(
                    &format!("SELECT t.* FROM knowledge_index i JOIN {table} t ON t.seq={sign}i.rowid WHERE knowledge_index MATCH ? AND i.kind=? ORDER BY rank LIMIT ?"),
                    params![find, kind, limit],
                ),
                None => self.rows(&format!("SELECT * FROM {table} ORDER BY seq DESC LIMIT ?"), [limit]),
            }
        };
        let mut memories: Vec<V> = list("memory", "memories")?
            .into_iter()
            .filter(|m| inside(m["happened"].as_str().unwrap_or(s(&m["created"]))))
            .collect();
        // What is true now comes first. The order of the search stays otherwise.
        memories.sort_by_key(|m| m["state"] == "closed");
        let mut size = 0;
        let mut conversations = vec![];
        for row in list("message", "messages")? {
            let m: V = serde_json::from_str(s(&row["data"]))?;
            let at = s(&m["timestamp"]);
            if asked.messages.iter().any(|id| m["id"] == **id)
                || !inside(at)
                || s(&m["text"]).is_empty()
                // Its report came to the chat, in the assistant's own words.
                || works::is(s(&row["room"]))
            {
                continue;
            }
            let text = about(s(&m["text"]), &query, 500);
            size += text.chars().count();
            if conversations.len() == 8 || size > 4000 {
                break;
            }
            let from = match s(&m["author"]) {
                "owner" => "user",
                "engine" => "assistant",
                other => other,
            };
            conversations.push(json!({"at":day(at),"from":from,"text":text}));
        }
        let memories: Vec<V> = if foreman::on(&self.c) {
            recall::search(&self.c, &query)
        } else {
            memories.iter().take(12).map(Self::shown).collect()
        };
        Ok(json!({"memories":memories,"conversations":conversations}))
    }
    fn memory_save(&self, b: &V, asked: &Asked) -> Result<V> {
        fields(b, "text kind happened guess")
            .map_err(|_| wrong("fields are text, kind, happened and guess"))?;
        let text = short(&b["text"], "text", 400)?;
        let kind = b["kind"].as_str().unwrap_or("note");
        if !KINDS.contains(&kind) {
            return Err(wrong("kind is event, preference, decision or note"));
        }
        let happened = date(&b["happened"])?;
        let key = plain(text);
        let known = self.rows("SELECT * FROM memories WHERE state<>'closed'", [])?;
        let told = asked.told && !flag(&b["guess"]);
        if let Some(same) = known.iter().find(|m| plain(s(&m["text"])) == key) {
            if told && same["state"] == "proposed" {
                self.execute(
                    "UPDATE memories SET state='active',source='told',updated=? WHERE id=?",
                    params![now(), s(&same["id"])],
                )?;
            }
            return Ok(json!({"saved":true,"id":same["id"],"note":"already known"}));
        }
        let similar: Vec<V> = match matching(text) {
            Some(find) => self.rows(
                "SELECT m.* FROM knowledge_index i JOIN memories m ON m.seq=i.rowid WHERE knowledge_index MATCH ? AND i.kind='memory' AND m.state='active' ORDER BY rank LIMIT 4",
                [find],
            )?,
            None => vec![],
        };
        let id = format!("m_{}", &uid()[..8]);
        let state = if told { "active" } else { "proposed" };
        self.execute(
            "INSERT INTO memories(id,text,kind,happened,state,source,message,created,updated) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?8)",
            params![id, text, kind, happened, state, if told {"told"} else {"guessed"}, asked.messages.last(), now()],
        )?;
        self.index(self.last_insert_rowid(), "memory", text)?;
        let mut out = json!({"saved":true,"id":id});
        if !told {
            out["state"] = json!("proposed");
            out["note"] = json!("kept as a proposal until the user confirms it");
        }
        if !similar.is_empty() {
            out["similar"] = similar.iter().map(Self::shown).collect();
            out["todo"] = json!(
                "If one of these is no longer true because of the new memory, close it now with memory_update."
            );
        }
        Ok(out)
    }
    fn log(&self, item: &str, before: &V) -> Result<()> {
        self.execute(
            "INSERT INTO knowledge_log(at,item,before) VALUES(?,?,?)",
            params![now(), item, before],
        )?;
        let old =
            (Utc::now() - chrono::Duration::days(30)).to_rfc3339_opts(SecondsFormat::Millis, true);
        self.execute("DELETE FROM knowledge_log WHERE at<?", [old])?;
        Ok(())
    }
    pub(super) fn memory_update(&self, b: &V, asked: &Asked) -> Result<V> {
        fields(b, "id text close confirm delete")
            .map_err(|_| wrong("fields are id, text, close, confirm and delete"))?;
        if !asked.told {
            return Err(wrong("memories are only changed when the user says so"));
        }
        let old = self.remembered(s(&b["id"]))?;
        let id = s(&old["id"]);
        if flag(&b["delete"]) {
            self.execute(
                "DELETE FROM knowledge_index WHERE rowid=?",
                [n(&old["seq"])],
            )?;
            self.execute("DELETE FROM knowledge_log WHERE item=?", [id])?;
            self.execute("DELETE FROM memories WHERE id=?", [id])?;
            return Ok(
                json!({"deleted":true,"note":"the conversation it came from is still there"}),
            );
        }
        let text = match &b["text"] {
            V::Null => s(&old["text"]),
            v => short(v, "text", 400)?,
        };
        let close = flag(&b["close"]);
        let state = match (close, flag(&b["confirm"]) || !b["text"].is_null()) {
            (true, _) => "closed",
            // A corrected memory of the past stays there until it is confirmed.
            (_, true) if old["state"] == "closed" && !flag(&b["confirm"]) => "closed",
            (_, true) => "active",
            _ => {
                return Err(wrong(
                    "nothing to change: give text, close, confirm or delete",
                ));
            }
        };
        let until = match state {
            "closed" if close => Some(today().to_string()),
            "closed" => old["until"].as_str().map(str::to_owned),
            _ => None,
        };
        self.log(id, &old)?;
        self.execute(
            "UPDATE memories SET text=?,state=?,until=?,source='told',updated=? WHERE id=?",
            params![text, state, until, now(), id],
        )?;
        self.index(n(&old["seq"]), "memory", text)?;
        Ok(json!({"saved":true,"memory":Self::shown(&self.remembered(id)?)}))
    }

    fn people(&self) -> Result<Vec<V>> {
        self.rows(
            "SELECT p.id,p.name,p.relation,(SELECT json_group_array(name) FROM person_names WHERE person=p.id) names FROM people p WHERE p.id<>'owner' ORDER BY p.updated DESC",
            [],
        )
    }
    /// People this name may mean: the exact name first, then part of it.
    fn persons(&self, name: &str) -> Result<Vec<V>> {
        let key = plain(name);
        let mut people = self.people()?;
        for p in &mut people {
            let mut names: V = serde_json::from_str(s(&p["names"]))?;
            if let Some(list) = names.as_array_mut() {
                list.push(p["name"].clone());
            }
            p["names"] = names;
        }
        let find = |fits: &dyn Fn(&str) -> bool| -> Vec<V> {
            people
                .iter()
                .filter(|p| {
                    items(&p["names"]).iter().any(|n| fits(&plain(s(n))))
                        || fits(&plain(s(&p["relation"])))
                })
                .cloned()
                .collect()
        };
        let exact = find(&|n| n == key);
        if !exact.is_empty() || key.chars().count() < 2 {
            return Ok(exact);
        }
        // "지은이" and "지은" are both 김지은.
        let stem = key
            .strip_suffix('이')
            .filter(|k| k.chars().count() > 1)
            .unwrap_or(&key);
        Ok(find(&|n| !n.is_empty() && n.contains(stem)))
    }
    fn is_owner(&self, name: &str) -> Result<bool> {
        let key = plain(name);
        let named: Option<String> = self
            .query_row("SELECT name FROM people WHERE id='owner'", [], |r| r.get(0))
            .optional()?;
        Ok(
            ["나", "저", "me", "user", "owner", "사용자"].contains(&key.as_str())
                || named.is_some_and(|n| plain(&n) == key && !key.is_empty()),
        )
    }
    fn facts(&self, person: &str) -> Result<Vec<V>> {
        self.rows(
            "SELECT * FROM person_facts WHERE person=? ORDER BY until IS NOT NULL, field, since DESC",
            [person],
        )
    }
    fn person(&self, id: &str, wanted: &str) -> Result<V> {
        let p = self
            .rows("SELECT * FROM people WHERE id=?", [id])?
            .into_iter()
            .next()
            .unwrap_or(json!({"name":""}));
        let (mut facts, mut hidden, mut past) = (json!({}), vec![], vec![]);
        for f in self.facts(id)? {
            let field = s(&f["field"]);
            if SENSITIVE.contains(&field) && field != wanted {
                if f["until"].is_null() && !hidden.contains(&field.to_owned()) {
                    hidden.push(field.to_owned());
                }
                continue;
            }
            let mut value = json!({"value":f["value"],"since":f["since"]});
            if f["state"] == "proposed" {
                value["state"] = json!("proposed");
            }
            if !f["until"].is_null() {
                past.push(
                    json!({"field":field,"value":f["value"],"since":f["since"],"until":f["until"]}),
                );
                continue;
            }
            if field == "birthday"
                && let Some(age) = age(s(&f["value"]))
            {
                value["age"] = json!(age);
            }
            if SINGLE.contains(&field) {
                // What the user said stands before a guess.
                if facts[field].is_null() || facts[field]["state"] == "proposed" {
                    facts[field] = value;
                }
            } else if let Some(list) = facts[field].as_array_mut() {
                list.push(value);
            } else {
                facts[field] = json!([value]);
            }
        }
        let mut out = json!({"id":id,"name":p["name"],"facts":facts});
        if id == OWNER {
            out["person"] = json!("the user");
        } else {
            out["relation"] = p["relation"].clone();
            let names = self.rows("SELECT name FROM person_names WHERE person=?", [id])?;
            if !names.is_empty() {
                out["aliases"] = names.iter().map(|n| n["name"].clone()).collect();
            }
        }
        let links = self.rows(
            "SELECT p.name, l.relation FROM person_links l JOIN people p ON p.id=l.b WHERE l.a=?1
             UNION ALL SELECT p.name, l.relation||' (of '||p.name||')' FROM person_links l JOIN people p ON p.id=l.a WHERE l.b=?1",
            [id],
        )?;
        for (key, list) in [("links", links), ("past", past)] {
            if !list.is_empty() {
                out[key] = json!(list);
            }
        }
        if !hidden.is_empty() {
            out["private"] = json!(hidden);
            out["note"] = json!(
                "fields in `private` are known; ask for one with `field` only when it is needed"
            );
        }
        Ok(out)
    }
    fn person_get(&self, b: &V) -> Result<V> {
        fields(b, "name field").map_err(|_| wrong("fields are name and field"))?;
        let name = s(&b["name"]).trim();
        if name.is_empty() {
            let people: Vec<V> = self
                .people()?
                .iter()
                .take(200)
                .map(|p| json!({"name":p["name"],"relation":p["relation"]}))
                .collect();
            return Ok(json!({"people":people}));
        }
        if self.is_owner(name)? {
            return self.person(OWNER, s(&b["field"]));
        }
        let found = self.persons(name)?;
        match found.as_slice() {
            [] => Ok(json!({"found":false,"note":"nobody with this name is known"})),
            [p] => self.person(s(&p["id"]), s(&b["field"])),
            many => Ok(
                json!({"found":many.len(),"note":"ask the user which one is meant",
                "people":many.iter().take(10).map(|p| json!({"id":p["id"],"name":p["name"],"relation":p["relation"]})).collect::<Vec<_>>()}),
            ),
        }
    }
    fn person_save(&self, b: &V, asked: &Asked) -> Result<V> {
        fields(b, "id name new relation aliases facts remove forget delete links guess").map_err(|_| {
            wrong("fields are id, name, new, relation, aliases, facts, remove, forget, delete, links and guess")
        })?;
        let name = short(&b["name"], "name", 60)?;
        let told = asked.told && !flag(&b["guess"]);
        let id = if self.is_owner(name)? {
            OWNER.to_owned()
        } else if let Some(id) = b["id"].as_str() {
            check(
                self.scalar("SELECT count(*) FROM people WHERE id=?", [id])? == 1,
                400,
            )
            .map_err(|_| wrong("no person has this id"))?;
            id.to_owned()
        } else {
            let found = if flag(&b["new"]) {
                vec![]
            } else {
                self.persons(name)?
            };
            match found.as_slice() {
                [] if told => format!("p_{}", &uid()[..8]),
                [] => {
                    return Err(wrong(
                        "a new person is only added when the user speaks about them",
                    ));
                }
                [p] => s(&p["id"]).to_owned(),
                many => {
                    let list: Vec<String> = many
                        .iter()
                        .map(|p| {
                            format!("{} {} ({})", s(&p["id"]), s(&p["name"]), s(&p["relation"]))
                        })
                        .collect();
                    return Err(wrong(&format!(
                        "several people fit: {}. Ask the user, then give `id`, or `new` for somebody else",
                        list.join(", ")
                    )));
                }
            }
        };
        if flag(&b["delete"]) {
            if !told || id == OWNER {
                return Err(wrong(
                    "only the user can have another person forgotten; for the user use `forget`",
                ));
            }
            if self.scalar("SELECT count(*) FROM people WHERE id=?", [&id])? == 0 {
                return Err(wrong("nobody with this name is known"));
            }
            self.forget_person(&id)?;
            return Ok(
                json!({"deleted":true,"note":"memories and the conversation may still mention this person"}),
            );
        }
        let time = now();
        let shown = if id == OWNER { "" } else { name };
        self.execute(
            "INSERT INTO people(id,name,created,updated) VALUES(?1,?2,?3,?3) ON CONFLICT(id) DO UPDATE SET updated=?3",
            params![id, shown, time],
        )?;
        if told && id != OWNER {
            for v in items(&b["aliases"]).iter().take(10) {
                self.execute(
                    "INSERT OR IGNORE INTO person_names VALUES(?,?)",
                    params![id, short(v, "alias", 60)?],
                )?;
            }
            if !b["relation"].is_null() {
                self.execute(
                    "UPDATE people SET relation=? WHERE id=?",
                    params![short(&b["relation"], "relation", 60)?, id],
                )?;
            }
            for l in items(&b["links"]).iter().take(10) {
                // Who somebody is to the user is their relation, not a link.
                if self.is_owner(s(&l["to"]))? {
                    self.execute(
                        "UPDATE people SET relation=? WHERE id=? AND relation=''",
                        params![short(&l["relation"], "relation", 60)?, id],
                    )?;
                    continue;
                }
                let to = self.persons(short(&l["to"], "to", 60)?)?;
                let [to] = to.as_slice() else {
                    return Err(wrong("`to` must name one person who is already known"));
                };
                self.execute(
                    "INSERT OR REPLACE INTO person_links VALUES(?,?,?)",
                    params![id, s(&to["id"]), short(&l["relation"], "relation", 60)?],
                )?;
            }
        }
        let mut changed = vec![];
        // `remove` keeps the fact as past. `forget` leaves nothing of it.
        let mut deleted = vec![];
        for (f, forget) in items(&b["remove"])
            .iter()
            .map(|f| (f, false))
            .chain(items(&b["forget"]).iter().map(|f| (f, true)))
        {
            if !told {
                return Err(wrong("facts are only removed when the user says so"));
            }
            let (field, value) = (s(&f["field"]), s(&f["value"]));
            let old = self.rows(
                "SELECT * FROM person_facts WHERE person=?1 AND field=?2 AND (?3='' OR value=?3) AND (?4 OR until IS NULL)",
                params![id, field, value, forget],
            )?;
            if old.is_empty() {
                let known: Vec<_> = self
                    .facts(&id)?
                    .into_iter()
                    .filter(|o| forget || o["until"].is_null())
                    .map(|o| json!({"field":o["field"],"value":o["value"]}))
                    .collect();
                return Err(wrong(&format!(
                    "nothing was saved: this fact to remove is not there. These are: {}",
                    json!(known)
                )));
            }
            for o in &old {
                let mut gone = json!({"field":field,"value":o["value"]});
                if forget {
                    self.execute("DELETE FROM knowledge_log WHERE item=?", [s(&o["id"])])?;
                    self.execute("DELETE FROM person_facts WHERE id=?", [s(&o["id"])])?;
                    deleted.push(gone);
                } else {
                    self.close(o)?;
                    gone["note"] = json!("kept as past");
                    changed.push(gone);
                }
            }
        }
        for f in items(&b["facts"]).iter().take(30) {
            self.put_fact(&id, f, told, asked.messages.last(), &mut changed)?;
        }
        let mut out = json!({"saved":true,"id":id});
        if !told {
            out["note"] = json!("kept as a proposal until the user confirms it");
        }
        if !changed.is_empty() {
            out["changed"] = json!(changed);
        }
        if !deleted.is_empty() {
            out["deleted"] = json!(deleted);
            out["note"] = json!("the earlier messages in the chat still say it");
        }
        Ok(out)
    }
    /// One value of one field. What it replaces goes to `changed`.
    fn put_fact(
        &self,
        id: &str,
        f: &V,
        told: bool,
        message: Option<&String>,
        changed: &mut Vec<V>,
    ) -> Result<()> {
        let field = s(&f["field"])
            .trim()
            .to_lowercase()
            .replace([' ', '-'], "_");
        if field.is_empty() || field.chars().count() > 40 {
            return Err(wrong(
                "a fact needs a `field` such as birthday, home_address, allergy or likes",
            ));
        }
        let value = short(&f["value"], "value", 300)?;
        if field == "name" {
            if told {
                self.execute("UPDATE people SET name=? WHERE id=?", params![value, id])?;
            }
            return Ok(());
        }
        if field == "birthday" {
            birthday(value)?;
        }
        let old: Vec<V> = self
            .facts(id)?
            .into_iter()
            .filter(|o| o["field"] == *field && o["until"].is_null())
            .collect();
        if let Some(same) = old.iter().find(|o| plain(s(&o["value"])) == plain(value)) {
            if told {
                self.execute(
                    "UPDATE person_facts SET state='active',source='told' WHERE id=?",
                    [s(&same["id"])],
                )?;
            }
            return Ok(());
        }
        // A guess never replaces what is known.
        if told && SINGLE.contains(&field.as_str()) {
            for o in &old {
                self.close(o)?;
                changed.push(json!({"field":field,"now":value,"before":o["value"],"note":"the one before is kept as past"}));
            }
        }
        self.execute(
            "INSERT INTO person_facts(id,person,field,value,since,state,source,message) VALUES(?,?,?,?,?,?,?,?)",
            params![format!("f_{}", &uid()[..8]), id, field, value, today().to_string(),
                if told {"active"} else {"proposed"}, if told {"told"} else {"guessed"}, message],
        )?;
        Ok(())
    }
    /// The owner adds or replaces a value in the app.
    pub(super) fn add_fact(&self, person: &str, field: &str, value: &V) -> Result<()> {
        if person == OWNER {
            self.execute(
                "INSERT OR IGNORE INTO people(id,name,created,updated) VALUES('owner','',?1,?1)",
                [now()],
            )?;
        }
        let fact = json!({"field":field,"value":value});
        self.put_fact(person, &fact, true, None, &mut vec![])
    }
    /// The owner corrects, confirms, ends or deletes one value in the app.
    pub(super) fn change_fact(&self, action: &str, id: &str, value: &V) -> Result<()> {
        let old = self
            .rows("SELECT * FROM person_facts WHERE id=?", [id])?
            .into_iter()
            .next()
            .ok_or_else(|| fail(404, "no such fact"))?;
        let field = s(&old["field"]);
        let value = match action {
            "delete" => {
                self.execute("DELETE FROM knowledge_log WHERE item=?", [id])?;
                self.execute("DELETE FROM person_facts WHERE id=?", [id])?;
                return Ok(());
            }
            "end" => return self.close(&old),
            "confirm" => s(&old["value"]),
            "correct" => short(value, "value", 300)?,
            _ => return Err(fail(400, "unknown action")),
        };
        if field == "birthday" {
            birthday(value)?;
        }
        self.log(id, &old)?;
        self.execute(
            "UPDATE person_facts SET value=?,state='active',source='told' WHERE id=?",
            params![value, id],
        )?;
        if SINGLE.contains(&field) && old["until"].is_null() {
            let others = self.facts(s(&old["person"]))?;
            for o in others
                .iter()
                .filter(|o| o["field"] == field && o["id"] != id && o["until"].is_null())
            {
                self.close(o)?;
            }
        }
        Ok(())
    }
    pub(super) fn forget_person(&self, id: &str) -> Result<()> {
        for sql in [
            "DELETE FROM knowledge_log WHERE item IN (SELECT id FROM person_facts WHERE person=?)",
            "DELETE FROM person_facts WHERE person=?",
            "DELETE FROM person_names WHERE person=?",
            "DELETE FROM person_links WHERE ? IN (a,b)",
            "DELETE FROM people WHERE id=?",
        ] {
            self.execute(sql, [id])?;
        }
        Ok(())
    }
    fn close(&self, fact: &V) -> Result<()> {
        self.log(s(&fact["id"]), fact)?;
        self.execute(
            "UPDATE person_facts SET until=? WHERE id=?",
            params![today().to_string(), s(&fact["id"])],
        )?;
        Ok(())
    }
    /// What every conversation starts with: at most about 3,000 characters and
    /// nothing private.
    pub fn knowledge_summary(&self) -> Result<String> {
        let mut lines = vec![];
        let owner = self.person(OWNER, "")?;
        if !s(&owner["name"]).is_empty() {
            lines.push(format!("Name: {}", s(&owner["name"])));
        }
        for (field, value) in owner["facts"].as_object().into_iter().flatten() {
            let values: Vec<_> = value
                .as_array()
                .map_or(std::slice::from_ref(value), Vec::as_slice)
                .iter()
                .filter(|v| v["state"] != "proposed")
                .map(|v| s(&v["value"]))
                .collect();
            if !values.is_empty() {
                lines.push(format!("{field}: {}", values.join(", ")));
            }
        }
        let people: Vec<String> = self
            .people()?
            .iter()
            .filter(|p| !s(&p["relation"]).is_empty())
            .take(30)
            .map(|p| format!("{} ({})", s(&p["name"]), s(&p["relation"])))
            .collect();
        if !people.is_empty() {
            lines.push(format!("People: {}", people.join(", ")));
        }
        for m in self.rows(
            "SELECT text FROM memories WHERE state='active' AND kind='preference' ORDER BY updated DESC LIMIT 30",
            [],
        )? {
            lines.push(format!("- {}", s(&m["text"])));
        }
        let mut size = 0;
        lines.retain(|l| {
            size += l.chars().count() + 1;
            size <= 3000
        });
        Ok(lines.join("\n"))
    }
}
