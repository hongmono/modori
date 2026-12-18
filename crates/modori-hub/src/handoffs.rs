//! Work that is going on somewhere: what a program read from a tool into
//! `sessions` of `data/tasks.json`, what the assistant noted in
//! `data/handoffs.json`, and what the assistant is doing itself. Both files have
//! one writer each. They meet here by id. No tool is known by name.
use super::*;

/// A program reads its tool again and again. Without news for longer, nobody knows.
const READ_MINUTES: i64 = 2;
/// The assistant writes when something changes, not all the time.
const NOTED_MINUTES: i64 = 60;
const WAITING_MINUTES: i64 = 1440;
const DAY: i64 = 86_400_000;

fn millis(v: &V) -> i64 {
    chrono::DateTime::parse_from_rfc3339(s(v)).map_or(0, |t| t.timestamp_millis())
}
fn stamp(at: i64) -> V {
    chrono::DateTime::from_timestamp_millis(at).map_or(V::Null, |t| {
        json!(t.to_rfc3339_opts(SecondsFormat::Millis, true))
    })
}
fn short(text: &str, max: usize) -> String {
    let line = text.split_whitespace().collect::<Vec<_>>().join(" ");
    if line.chars().count() <= max {
        return line;
    }
    line.chars().take(max - 1).chain(['…']).collect()
}
fn finished(row: &V) -> bool {
    row["state"] == "done"
}
/// A turn runs from the instruction until the work rests again.
fn busy(state: &V) -> bool {
    matches!(s(state), "working" | "waiting")
}
/// What the owner has to look at. Work that stopped leaves by itself after a day,
/// like work that is done.
fn needs_owner(row: &V, now: i64) -> bool {
    row["state"] == "needs_input"
        || row["state"] == "stopped" && now - millis(&row["updatedAt"]) < DAY
}
/// Marks what was not checked for too long. Nothing is stored: only the clock decides.
fn age(row: &mut V, minutes: i64, now: i64) {
    let open = matches!(s(&row["state"]), "working" | "waiting" | "needs_input");
    if open && now - millis(&row["progressAt"]) > minutes * 60_000 {
        row["stale"] = json!(true)
    }
}
/// Earlier apps know three states and refuse the whole list for another one.
fn wire(mut row: V) -> V {
    remove(&mut row, "noted");
    let (old, state) = match s(&row["state"]) {
        "waiting" => ("working", "waiting"),
        "stopped" => ("needs_input", "stopped"),
        _ => return row,
    };
    if state == "waiting" {
        row["pending"] = json!(true)
    }
    merge(&mut row, json!({"state":old,"status":state}));
    row
}

impl Store {
    /// Whether files fill the tasks screen of this installation.
    pub(super) fn lists_work(&self) -> bool {
        !self.c.dev
            && !self.provided("sessions")
            && self.c.extensions.iter().any(|e| {
                !extensions::inactive(e)
                    && (e["id"] == "tasks"
                        || items(&e["surfaces"]).iter().any(|x| x["kind"] == "tasks"))
            })
    }
    /// The turns the assistant is in now, from the line it shows in the chat.
    fn own_work(&self) -> Result<Vec<V>> {
        let now = ms();
        let rows = self.rows(
            "SELECT p.room,p.status,r.title,r.typingUntil,d.data FROM progress p JOIN rooms r ON r.id=p.room
             LEFT JOIN deliveries d ON d.seq=p.delivery WHERE r.typingUntil>? ORDER BY p.room",
            [now],
        )?;
        Ok(rows
            .iter()
            .map(|r| {
                let event: V = serde_json::from_str(s(&r["data"])).unwrap_or_default();
                let title = ["text", "label"]
                    .iter()
                    .map(|key| short(s(&event[*key]), 60))
                    .find(|t| !t.is_empty())
                    .unwrap_or_else(|| s(&r["title"]).to_owned());
                // Every new status moves the end by ten minutes.
                let seen = stamp((n(&r["typingUntil"]) - 600_000).min(now));
                let started = match millis(&event["timestamp"]) {
                    0 => seen.clone(),
                    at => stamp(at),
                };
                json!({"id":format!("own:{}", s(&r["room"])),"title":title,"state":"working","own":true,
                    "source":self.c.profile.name,"progress":r["status"],"progressAt":seen,"sessionTitle":null,
                    "steps":[],"requests":[],"startedAt":started.clone(),"turnStartedAt":started,"updatedAt":seen,"link":null,
                    "origin":event.get("id").unwrap_or(&event["messageId"])})
            })
            .collect())
    }
    /// The message that asked for it, as long as it is still there.
    fn resolve_origin(&self, row: &mut V) -> Result<()> {
        if !row["origin"].is_string() {
            remove(row, "origin");
            return Ok(());
        }
        let found = self
            .rows(
                "SELECT seq,room,json_extract(data,'$.text') text FROM messages WHERE id=?",
                [s(&row["origin"])],
            )?
            .into_iter()
            .next();
        match found {
            Some(m) => {
                row["origin"] =
                    json!({"room":m["room"],"seq":m["seq"],"text":short(s(&m["text"]), 200)})
            }
            None => remove(row, "origin"),
        }
        Ok(())
    }
    /// Every row with its real state. What a program read decides the state. The note
    /// of the assistant adds why, and stands alone for work that no program can see.
    fn all_work(&self) -> Result<Vec<V>> {
        let now = ms();
        let (read, gone, minutes) = self.read_sessions();
        let mut rows = read;
        rows.iter_mut()
            .for_each(|r| age(r, minutes.unwrap_or(READ_MINUTES), now));
        for mut note in self.noted_sessions() {
            note["noted"] = json!(true);
            if let Some(row) = rows.iter_mut().find(|r| r["id"] == note["id"]) {
                for key in [
                    "source",
                    "assignee",
                    "assigneeName",
                    "waitingOn",
                    "origin",
                    "noted",
                ] {
                    if row[key].is_null() {
                        row[key] = note[key].take()
                    }
                }
            } else if !gone.contains(&note["id"]) {
                let limit = if note["state"] == "working" {
                    NOTED_MINUTES
                } else {
                    WAITING_MINUTES
                };
                age(&mut note, limit, now);
                rows.push(note)
            }
        }
        Ok(rows)
    }
    pub(super) fn file_sessions(&self) -> Result<V> {
        let mut rows = self.all_work()?;
        rows.extend(self.own_work()?);
        let seen = self.state("work")?;
        for row in &mut rows {
            self.resolve_origin(row)?;
            // What the hub saw begin when the writer does not say.
            let turn = &seen[s(&row["id"])]["turn"];
            if row["turnStartedAt"].is_null() && turn.is_string() {
                row["turnStartedAt"] = turn.clone()
            }
        }
        let (_, gone, _) = self.read_sessions();
        Ok(
            json!({"sessions":rows.into_iter().map(wire).collect::<Vec<_>>(),"archivedIds":gone,
            "disconnected":self.disconnected_tools()}),
        )
    }
    /// For the dot beside the channel list. Work in both lists counts once, with the
    /// state of its session, as on the tasks screen.
    pub(super) fn attention(&self, tasks: &[V]) -> Result<usize> {
        let now = ms();
        let rows = self.all_work()?;
        let (_, gone, _) = self.read_sessions();
        let waiting = rows
            .iter()
            .filter(|r| !gone.contains(&r["id"]) && needs_owner(r, now))
            .count();
        let plain = tasks
            .iter()
            .filter(|t| {
                flag(&t["needsInput"])
                    && !gone.contains(&t["id"])
                    && !rows.iter().any(|r| r["id"] == t["id"])
            })
            .count();
        Ok(waiting + plain)
    }
    /// What the assistant noted and has not closed, for the start of its next turn.
    pub(super) fn open_handoffs(&self) -> Result<Vec<V>> {
        Ok(self
            .all_work()?
            .iter()
            .filter(|r| flag(&r["noted"]) && !finished(r))
            .take(20)
            .map(|r| {
                let mut out = json!({});
                for key in [
                    "id",
                    "title",
                    "state",
                    "source",
                    "assignee",
                    "assigneeName",
                    "waitingOn",
                    "updatedAt",
                    "stale",
                ] {
                    if !r[key].is_null() {
                        out[key] = r[key].clone()
                    }
                }
                out
            })
            .collect())
    }
    /// Tells the app what changed, and the owner at once when work needs an answer or
    /// has stopped. Returns whether a message was written.
    pub(super) fn watch_work(&mut self) -> Result<bool> {
        // A file that cannot be read says nothing about the work in it.
        if !self.lists_work() || self.work_unreadable() {
            return Ok(false);
        }
        let now = ms();
        let mut rows = self.all_work()?;
        if self
            .read_sessions()
            .0
            .iter()
            .any(|r| !finished(r) && now - millis(&r["progressAt"]) > 60_000)
        {
            // Nobody is looking, but the dot and the alerts still have to be right.
            self.ask_live("tasks");
        }
        rows.extend(self.own_work()?);
        let before = self.state("work")?;
        let first = before.is_null();
        let mut seen = before.as_object().cloned().unwrap_or_default();
        let (mut changed, mut news) = (false, vec![]);
        for row in &rows {
            let own = flag(&row["own"]);
            let look = json!([
                row["title"],
                if own { &V::Null } else { &row["progress"] },
                row["stale"],
                row["waitingOn"],
                row["source"],
                row["assignee"],
                row["assigneeName"]
            ]);
            let old = seen.get(s(&row["id"])).cloned().unwrap_or_default();
            let moved = old["state"] != row["state"];
            if !moved && old["look"] == look && old["gone"].is_null() {
                continue;
            }
            changed = true;
            if moved && !first && needs_owner(row, now) {
                news.push(announcement(row))
            }
            // Only the start of a turn the hub watched is known. Work that was
            // already busy before the list was read has none.
            let turn =
                if !row["turnStartedAt"].is_null() || !busy(&row["state"]) || busy(&old["state"]) {
                    old["turn"].clone()
                } else if old.is_null() {
                    // New work began with its session, if that was just now.
                    let at = millis(&row["startedAt"]);
                    if first || now - at > 600_000 {
                        V::Null
                    } else {
                        stamp(at)
                    }
                } else {
                    stamp(now)
                };
            let mut memo = json!({"state":row["state"],"look":look});
            if turn.is_string() {
                memo["turn"] = turn
            }
            seen.insert(s(&row["id"]).to_owned(), memo);
        }
        // A reader can miss a session once. It is the same work when it comes back.
        seen.retain(|id, old| {
            if !rows.iter().any(|r| r["id"] == id.as_str()) {
                if id.starts_with("own:") {
                    changed = true;
                    return false;
                }
                if old["gone"].is_null() {
                    changed = true;
                    old["gone"] = json!(now)
                }
            }
            old["gone"].is_null() || now - n(&old["gone"]) < 7 * DAY
        });
        let next = V::Object(seen);
        if next != before {
            self.set_state("work", next)?
        }
        if changed {
            self.change("sessions", "session.changed")?
        }
        if news.is_empty() {
            return Ok(false);
        }
        self.announce(&news.join("\n\n"))?;
        Ok(true)
    }
    /// A line of the hub itself in the main conversation. Unlike an answer it leaves
    /// the turn the assistant is in, and what it says it is doing, alone.
    fn announce(&mut self, text: &str) -> Result<()> {
        let id = uid();
        self.transactionally(|| {
            let seq = self.execute_insert(
                &id,
                "chat",
                &json!({"id":id,"channelId":"chat","author":"engine","timestamp":now(),
                    "text":text,"attachments":[],"reactions":[]}),
            )?;
            self.execute(
                "UPDATE rooms SET activity=?,version=? WHERE id='chat'",
                params![seq, uid()],
            )?;
            self.emit(
                "phone",
                json!({"channelId":"chat","messageId":id,"messageSeq":seq,"question":false}),
            )?;
            self.change("chat", "chat.updated")
        })?;
        let _ = self.wake_phones(push::Signal::Message, json!({"id":id,"read":false}));
        Ok(())
    }
}
fn announcement(row: &V) -> String {
    let title = short(s(&row["title"]), 80);
    let mut text = match s(&row["state"]) {
        "stopped" => format!("맡긴 일이 멈췄어요 · {title}"),
        _ => format!("답이 필요한 일이 있어요 · {title}"),
    };
    if let Some(source) = row["source"].as_str() {
        text += &format!(" ({source})")
    }
    let why = short(s(&row["progress"]), 200);
    if !why.is_empty() && why != title {
        text += &format!("\n{why}")
    }
    text
}
