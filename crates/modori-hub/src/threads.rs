//! Threads: work that was handed over, as the owner sees it. The hidden channel
//! of the work is what they open (`works.rs`): what it was asked for, its steps,
//! its questions and its report.
//!
//! - What the owner says there goes to that work at once. The one who handed it
//!   over reads those words with the report.
//! - Its questions stand only there, with their buttons, also those of the foreman
//!   about it (`cards.rs`). The chat hears that work was handed over and once how it
//!   ended. What is said in the thread after that stays there.
//! - The answer to the words that asked for it names it in `works`, so that the app
//!   can open it from there. Nothing else says that it was handed over.
//! - The owner puts a thread away. One that ended is put away by itself after a week.
use super::*;
use chat::parse;

/// What the app lists. Older threads stay closed.
const DAYS: i64 = 60;
const MOST: usize = 60;
const STEPS: usize = 40;
/// It stays in the list of work this long after its end.
const LISTED: i64 = 7;
/// With more messages than this below it, an answer is out of sight.
const NEAR: i64 = 2;
const QUESTION: &str = "modori-hub-work-";

fn ago(days: i64) -> String {
    (chrono::Utc::now() - chrono::Duration::days(days)).to_rfc3339_opts(SecondsFormat::Millis, true)
}
/// The oldest work that the app gets.
pub fn since() -> String {
    ago(DAYS)
}
/// Whether this row of `works` is put away.
pub fn archived(work: &V) -> bool {
    match work["archived"].as_i64() {
        Some(by_owner) => by_owner == 1,
        None => {
            !matches!(s(&work["state"]), "working" | "needs_input")
                && s(&work["updated"]) < ago(LISTED).as_str()
        }
    }
}
/// Words as they stand under a question that was answered elsewhere.
pub fn answer(words: &str) -> String {
    let words = words.strip_prefix(cards::ANSWERED).unwrap_or(words);
    words.trim().chars().take(80).collect()
}

impl Store {
    /// The threads for the app, shaped like rooms. The newest come first.
    pub(super) fn threads(&self) -> Result<Vec<V>> {
        self.rows(
            "SELECT w.*,r.version,r.activity,p.status,
             coalesce((SELECT max(seq) FROM messages WHERE room=w.id AND json_extract(data,'$.author')='engine' AND json_extract(data,'$.steps') IS NULL),0) AS lastReply,
             coalesce(o.readSeq,0) AS readSeq
             FROM works w JOIN rooms r ON r.id=w.id LEFT JOIN progress p ON p.room=w.id LEFT JOIN owner_reads o ON o.room=w.id
             WHERE w.state='working' OR w.updated>? ORDER BY w.updated DESC LIMIT ?",
            params![since(), MOST as i64],
        )?
        .iter()
        .map(|r| {
            let busy = r["state"] == "working";
            let waits = self.work_waits(s(&r["id"]))?;
            let status = match busy && !waits {
                true => r["status"].as_str().unwrap_or("준비하는 중이에요").into(),
                false => V::Null,
            };
            Ok(json!({"id":r["id"],"title":r["title"],"forum":null,"tags":[],"version":r["version"],"activity":r["activity"],
                "typing":!status.is_null(),"status":status,"lastReply":r["lastReply"],"readSeq":r["readSeq"],"unreadCount":i32::from(n(&r["lastReply"])>n(&r["readSeq"])),
                "state":if waits { json!("needs_input") } else { r["state"].clone() },
                "archived":archived(r) && (!waits || r["archived"] == 1),"ai":works::ai(s(&r["program"])),"startedAt":r["begun"],"updatedAt":r["updated"]}))
        })
        .collect()
    }
    /// The app reads the thread again.
    pub(super) fn thread_moved(&self, id: &str) -> Result<()> {
        self.execute(
            "UPDATE rooms SET version=?,activity=(SELECT coalesce(max(seq),0) FROM messages WHERE room=?2) WHERE id=?2",
            params![uid(), id],
        )?;
        self.change(id, "chat.updated")
    }
    /// One line about what the work does now. The lines of a turn are one message.
    pub(super) fn work_step(&self, id: &str, text: &str) -> Result<()> {
        let last = self
            .rows(
                "SELECT data FROM messages WHERE room=? ORDER BY seq DESC LIMIT 1",
                [id],
            )?
            .pop();
        let last = last.map(|r| parse(&r)).transpose()?.unwrap_or_default();
        if last["steps"].is_array() {
            let mut m = last;
            let mut steps = items(&m["steps"]).to_vec();
            if steps.last().is_some_and(|x| x == text) {
                return Ok(());
            }
            steps.push(json!(text));
            steps.drain(..steps.len().saturating_sub(STEPS));
            m["steps"] = json!(steps);
            m["text"] = json!(text);
            self.save_message(id, &m)?;
        } else {
            let message = uid();
            let m = json!({"id":message,"channelId":id,"author":"engine","timestamp":now(),"text":text,"steps":[text],"attachments":[],"reactions":[]});
            self.execute_insert(&message, id, &m)?;
        }
        self.thread_moved(id)
    }
    /// The question that ends a turn, with its buttons.
    pub(super) fn work_asks(&mut self, id: &str, action: &V) -> Result<()> {
        let body = json!({"key":format!("{QUESTION}{id}"),"question":action["question"],"options":action["options"],"multi":false,"other":true});
        self.command(true, id, "ask", &body, vec![]).map(drop)?;
        self.taken_out(id)
    }
    /// A thread that asks something new is not put away any more.
    pub(super) fn taken_out(&self, id: &str) -> Result<()> {
        self.execute("UPDATE works SET archived=NULL WHERE id=?", [id])?;
        Ok(())
    }
    /// Closes a question that was answered in another place.
    pub(super) fn settle_elsewhere(&self, message: &str, words: &str) -> Result<()> {
        let Some(row) = self
            .rows("SELECT room,data FROM messages WHERE id=?", [message])?
            .pop()
        else {
            return Ok(());
        };
        let mut m = parse(&row)?;
        if flag(&m["closed"]) || m["question"].is_null() {
            return Ok(());
        }
        m["closed"] = json!(true);
        m["answer"] = json!(answer(words));
        let room = s(&row["room"]);
        self.save_message(room, &m)?;
        self.change(room, "chat.updated")
    }
    /// The question in the thread, once the answer came from the chat.
    pub(super) fn settle_thread(&self, id: &str, words: &str) -> Result<()> {
        for r in self.rows(
            "SELECT id FROM messages WHERE room=?1 AND json_extract(data,'$.question.key')=?2 AND coalesce(json_extract(data,'$.closed'),0)=0",
            params![id, format!("{QUESTION}{id}")],
        )? {
            self.settle_elsewhere(s(&r["id"]), words)?;
        }
        Ok(())
    }
    /// The owner wrote in the thread or answered there. `message` is what they sent.
    pub(super) fn thread_spoke(&self, id: &str, cmd: &str, message: &str) -> Result<()> {
        let row = self.work(id)?;
        let mut m = parse(&self.one("SELECT data FROM messages WHERE id=?", [message])?)?;
        if s(&m["question"]["key"]).starts_with(room::PERMISSION) {
            return Ok(());
        }
        self.taken_out(id)?;
        // The foreman asked, so the answer is for the foreman and not for the work.
        if s(&m["question"]["key"]).starts_with(cards::KEY) {
            self.thread_moved(id)?;
            return self.works_moved();
        }
        let words = match cmd {
            "send" => {
                m["order"] = json!(false);
                self.save_message(id, &m)?;
                s(&m["text"])
            }
            _ => s(&m["answer"]),
        };
        if let Some(key) = self.asked_in_thread(id)? {
            self.execute(
                "UPDATE deliveries SET data=json_set(data,'$.key',?1,'$.label',?2) WHERE audience='engine' AND json_extract(data,'$.id')=?3",
                [&key, words, message],
            )?;
            self.thread_moved(id)?;
            return self.works_moved();
        }
        if row["state"] == "needs_input" {
            self.settle_thread(id, words)?;
        }
        // The words count from the event on that carries them.
        let begun = self.query_row(
            "SELECT json_extract(data,'$.timestamp') FROM deliveries WHERE audience='engine' AND json_extract(data,'$.channelId')=? ORDER BY seq DESC LIMIT 1",
            [id],
            |r| r.get::<_, String>(0),
        )?;
        self.execute(
            "UPDATE works SET state='working',begun=CASE WHEN state='working' THEN begun ELSE ?1 END,updated=?2 WHERE id=?3",
            params![begun, now(), id],
        )?;
        self.thread_moved(id)?;
        self.works_moved()
    }
    /// What the owner said in the thread since this turn began.
    pub(super) fn thread_said(&self, id: &str, begun: &str) -> Result<Vec<V>> {
        Ok(self
            .rows(
                "SELECT data FROM deliveries WHERE audience='engine' AND json_extract(data,'$.channelId')=?1
                 AND json_extract(data,'$.kind') IN ('message','button','modal','select') AND json_extract(data,'$.timestamp')>=?2
                 AND coalesce(json_extract(data,'$.key'),'') NOT LIKE ?3 ORDER BY seq",
                params![id, begun, format!("{}%", room::PERMISSION)],
            )?
            .iter()
            .map(parse)
            .collect::<Result<Vec<_>>>()?
            .iter()
            .map(|e| match s(&e["label"]) {
                "" => e["text"].clone(),
                label => json!(label),
            })
            .collect())
    }
    /// The work that was begun for this event of the chat.
    pub(super) fn event_works(&self, event: &V) -> Result<Vec<String>> {
        let mut ids: Vec<String> = items(&event["handed"])
            .iter()
            .map(|x| &x["id"])
            .chain([&event["thread"]])
            .filter_map(|id| id.as_str().map(str::to_owned))
            .collect();
        if ids.is_empty()
            && let Some(id) = event["id"].as_str().or(event["messageId"].as_str())
        {
            let rows = self.rows(
                "SELECT id FROM works WHERE message=? AND room=? AND state='working' ORDER BY created",
                [id, s(&event["channelId"])],
            )?;
            ids.extend(rows.iter().map(|r| s(&r["id"]).to_owned()));
        }
        Ok(ids)
    }
    /// Names the work in the message that says it was handed over. One message for
    /// each piece of work: everything else about it is in the thread.
    pub(super) fn link_works(&self, message: &str, ids: &[String]) -> Result<()> {
        if ids.is_empty() || message.is_empty() {
            return Ok(());
        }
        let row = self.one("SELECT room,data FROM messages WHERE id=?", [message])?;
        let mut m = parse(&row)?;
        let mut list = vec![];
        for id in ids {
            let named = self.scalar(
                "SELECT count(*) FROM messages m, json_each(m.data,'$.works') w WHERE json_extract(w.value,'$.id')=?",
                [id],
            )?;
            if named == 0 {
                list.push(json!({"id":id,"title":self.work(id)?["title"]}));
            }
        }
        if list.is_empty() {
            return Ok(());
        }
        list.splice(0..0, items(&m["works"]).iter().cloned());
        m["works"] = json!(list);
        self.save_message(s(&row["room"]), &m)?;
        self.change(s(&row["room"]), "chat.updated")
    }
    /// Notes which message of the user this one answers.
    pub(super) fn answers(&self, message: &str, event: &V) -> Result<()> {
        if let Some(asked) = event["id"].as_str().or(event["messageId"].as_str()) {
            self.execute(
                "UPDATE messages SET data=json_set(data,'$.answers',?1) WHERE id=?2",
                [asked, message],
            )?;
        }
        Ok(())
    }
    /// Work was handed over and there is nothing else to say. The answer to the words
    /// that asked for it gets the line that opens it, as long as the user still has
    /// that answer before them.
    pub(super) fn show_handed(&mut self, event: &V) -> Result<()> {
        let room = s(&event["channelId"]);
        let answer = self
            .query_row(
                "SELECT m.id FROM messages m WHERE m.room=?1 AND json_extract(m.data,'$.answers')=?2 AND json_extract(m.data,'$.question') IS NULL
                 AND (SELECT count(*) FROM messages l WHERE l.room=?1 AND l.seq>m.seq)<=?3 ORDER BY m.seq LIMIT 1",
                params![room, s(&event["askedIn"]), NEAR],
                |r| r.get::<_, String>(0),
            )
            .optional()?;
        let message = match answer {
            Some(id) => id,
            None => {
                let words = json!({"text":foreman::handed_words(event)});
                s(&self.command(true, room, "send", &words, vec![])?["id"]).to_owned()
            }
        };
        let works = self.event_works(event)?;
        self.link_works(&message, &works)
    }
    /// Until 0.4.5 every message about a piece of work named it, and the chat told
    /// everything that was said in a thread.
    pub(super) fn threads_only(&self) -> Result<()> {
        let old = |table: &str| -> Result<bool> {
            Ok(self.scalar(
                "SELECT count(*) FROM pragma_table_info(?) WHERE name='told'",
                [table],
            )? == 0)
        };
        if !old("works")? {
            return Ok(());
        }
        // Until 0.3.2 there were no tasks. That table has just been made as it is now.
        let tasks = old("tasks")?;
        self.transactionally(|| {
            self.execute_batch(
                "ALTER TABLE works ADD COLUMN told INTEGER NOT NULL DEFAULT 0;
                 ALTER TABLE works ADD COLUMN archived INTEGER;
                 UPDATE works SET told=1 WHERE state NOT IN ('working','needs_input');",
            )?;
            if tasks {
                self.execute_batch(
                    "ALTER TABLE tasks ADD COLUMN told INTEGER NOT NULL DEFAULT 0;
                     UPDATE tasks SET told=1 WHERE state NOT IN ('working','needs_input');",
                )?;
            }
            let mut named = std::collections::HashSet::new();
            for row in self.rows(
                "SELECT room,data FROM messages WHERE json_extract(data,'$.works') IS NOT NULL ORDER BY seq",
                [],
            )? {
                let mut m = parse(&row)?;
                let first: Vec<V> = items(&m["works"])
                    .iter()
                    .filter(|w| named.insert(s(&w["id"]).to_owned()))
                    .cloned()
                    .collect();
                if first.len() == items(&m["works"]).len() {
                    continue;
                }
                match first.is_empty() {
                    true => remove(&mut m, "works"),
                    false => m["works"] = json!(first),
                }
                self.save_message(s(&row["room"]), &m)?;
            }
            Ok(())
        })
    }
    /// The owner puts a thread away, or takes it out again.
    pub(super) fn thread_archive(&self, id: &str, b: &V) -> Result<V> {
        fields(b, "archived")?;
        check(works::is(id) && b["archived"].is_boolean(), 400)?;
        check(self.work(id)?["state"] != "working", 409)?;
        self.execute(
            "UPDATE works SET archived=? WHERE id=?",
            params![flag(&b["archived"]), id],
        )?;
        self.works_moved()?;
        Ok(json!({"status":200,"id":id}))
    }
    /// The owner stops the work from its thread.
    pub(super) fn thread_stop(&mut self, id: &str) -> Result<V> {
        check(works::is(id), 400)?;
        if self.work(id)?["state"] == "working" {
            self.emit(
                "engine",
                json!({"kind":"halt","channelId":id,"timestamp":now(),"wake":true}),
            )?;
            self.work_ended(id, "stopped", "멈췄어요.", &V::Null, true)?;
        }
        Ok(json!({"status":200,"id":id}))
    }
}
