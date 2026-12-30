//! Threads: work that was handed over, as the owner sees it. The hidden channel
//! of the work is what they open (`works.rs`): what it was asked for, its steps,
//! its questions and its report.
//!
//! - What the owner says there goes to that work at once. The one who handed it
//!   over reads those words with the report.
//! - A question stands in the thread and in the chat. An answer in one place
//!   closes the other.
//! - A message of the chat about a piece of work names it in `works`, so that the
//!   app can open it from there.
use super::*;
use chat::parse;

/// What the app lists. Older threads stay closed.
const DAYS: i64 = 60;
const MOST: usize = 60;
const STEPS: usize = 40;
const QUESTION: &str = "modori-hub-work-";

/// Words as they stand under a question that was answered elsewhere.
pub fn answer(words: &str) -> String {
    let words = words.strip_prefix(cards::ANSWERED).unwrap_or(words);
    words.trim().chars().take(80).collect()
}

impl Store {
    /// The threads for the app, shaped like rooms. The newest come first.
    pub(super) fn threads(&self) -> Result<Vec<V>> {
        let since = (chrono::Utc::now() - chrono::Duration::days(DAYS))
            .to_rfc3339_opts(SecondsFormat::Millis, true);
        self.rows(
            "SELECT w.*,r.version,r.activity,p.status,
             coalesce((SELECT max(seq) FROM messages WHERE room=w.id AND json_extract(data,'$.author')='engine'),0) AS lastReply
             FROM works w JOIN rooms r ON r.id=w.id LEFT JOIN progress p ON p.room=w.id
             WHERE w.state='working' OR w.updated>? ORDER BY w.updated DESC LIMIT ?",
            params![since, MOST as i64],
        )?
        .iter()
        .map(|r| {
            let busy = r["state"] == "working";
            let waits = busy && self.work_waits(s(&r["id"]))?;
            let status = match busy && !waits {
                true => r["status"].as_str().unwrap_or("준비하는 중이에요").into(),
                false => V::Null,
            };
            Ok(json!({"id":r["id"],"title":r["title"],"forum":null,"tags":[],"version":r["version"],"activity":r["activity"],
                "typing":!status.is_null(),"status":status,"lastReply":r["lastReply"],"readSeq":null,"unreadCount":0,
                "state":if waits { json!("needs_input") } else { r["state"].clone() },
                "ai":works::ai(s(&r["program"])),"startedAt":r["begun"],"updatedAt":r["updated"]}))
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
        self.command(true, id, "ask", &body, vec![]).map(drop)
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
    /// The same question in the chat, once the answer came from the thread.
    fn settle_chat(&self, id: &str, words: &str) -> Result<()> {
        for r in self.rows(
            "SELECT id FROM messages WHERE room<>?1 AND json_extract(data,'$.works') IS NOT NULL
             AND json_extract(data,'$.question.key') IS NOT NULL AND coalesce(json_extract(data,'$.closed'),0)=0
             AND json_extract(data,'$.question.key') NOT LIKE ?2
             AND EXISTS(SELECT 1 FROM json_each(data,'$.works') w WHERE json_extract(w.value,'$.id')=?1)",
            params![id, format!("{}%", room::PERMISSION)],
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
        let words = match cmd {
            "send" => {
                m["order"] = json!(false);
                self.save_message(id, &m)?;
                s(&m["text"])
            }
            _ => s(&m["answer"]),
        };
        if row["state"] == "needs_input" {
            self.settle_thread(id, words)?;
            self.settle_chat(id, words)?;
            if let Some(task) = self.task_of(id)? {
                self.task_goes_on(&task)?;
            }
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
    /// The work that an event for the chat is about, or that was begun for it.
    pub(super) fn event_works(&self, event: &V) -> Result<Vec<String>> {
        let mut ids: Vec<String> = items(&event["threads"])
            .iter()
            .map(|x| s(x).to_owned())
            .collect();
        if ids.is_empty() && works::is(s(&event["workId"])) {
            ids.push(s(&event["workId"]).into());
        }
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
    /// Names the work in a message about it. A question that was answered in the
    /// thread while the chat put it into words is closed at once.
    pub(super) fn link_works(&self, message: &str, ids: &[String], asked: bool) -> Result<()> {
        if ids.is_empty() || message.is_empty() {
            return Ok(());
        }
        let row = self.one("SELECT room,data FROM messages WHERE id=?", [message])?;
        let mut m = parse(&row)?;
        let mut list = vec![];
        let mut open = false;
        for id in ids {
            let work = self.work(id)?;
            open |= work["state"] == "needs_input";
            list.push(json!({"id":id,"title":work["title"]}));
        }
        m["works"] = json!(list);
        self.save_message(s(&row["room"]), &m)?;
        if asked && !open {
            self.settle_elsewhere(message, "스레드에서 답했어요")?;
        }
        self.change(s(&row["room"]), "chat.updated")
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
