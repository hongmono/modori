//! What was said in a voice call, as a thread of its own. The hidden channel of the
//! call holds the lines, and the chat only one message that opens it. For the
//! assistant the call stays a part of the chat, see `TALK`.
//!
//! The owner's words come from a computer that listens and gets some wrong. After the
//! call the assistant, which understood them, writes them down right.
use super::*;
use chat::parse;

const PREFIX: &str = "call-";
/// The messages of a channel, with its calls when it is the chat. `?1` is the channel.
pub const TALK: &str = "(room=?1 OR ?1='chat' AND room LIKE 'call-%')";
/// A call that nobody holds open counts as going on this long after its last line.
const QUIET_SECONDS: i64 = 60;
const TITLE: usize = 30;
const LINES: usize = 200;
const TIDY: &str = r#"The call has ended. `lines` is what was said in it. A computer wrote down the lines of `user` while it listened, so some words in them are wrong. Write each of them as you understood it in the talk, with the right words, names and spelling. Add nothing, leave nothing out, do not make it politer, and keep a line that you are not sure about. Return only {"title":"...","lines":[{"n":1,"text":"..."}]}: in `lines` only those of the user that change, each with its `n`, and as `title` what the call was about, in the user's language and up to 15 characters. The app uses it for the record of the call. Say nothing to the user and use no tool."#;

pub fn is(room: &str) -> bool {
    room.starts_with(PREFIX)
}
/// The hidden channel of this call.
pub fn room(call: &V) -> Result<String> {
    let id = s(&call["id"]);
    let room = match is(id) {
        true => id.to_owned(),
        false => format!("{PREFIX}{id}"),
    };
    check(valid_id(&room), 400)?;
    Ok(room)
}
/// Where the app shows what is said to this event.
pub fn place(event: &V, home: &str) -> String {
    match event["call"].is_object() {
        true => room(&event["call"]).unwrap_or_else(|_| home.into()),
        false => home.into(),
    }
}
fn length(seconds: i64) -> String {
    let parts = [
        (seconds / 3600, "시간"),
        (seconds / 60 % 60, "분"),
        (seconds % 60, "초"),
    ];
    let parts: Vec<_> = parts
        .iter()
        .filter(|(n, _)| *n > 0)
        .map(|(n, unit)| format!("{n}{unit}"))
        .collect();
    match parts.is_empty() {
        true => "0초".into(),
        false => parts.join(" "),
    }
}
fn title(row: &V) -> String {
    let name = row["title"].as_str().unwrap_or("통화");
    match row["seconds"].as_i64() {
        Some(seconds) => format!("{name} · {}", length(seconds)),
        None => name.into(),
    }
}

impl Store {
    /// A line of a call is written into its thread. The first one opens it.
    pub(super) fn call_line(&self, room: &str, record: &V) -> Result<()> {
        if self.execute(
            "INSERT OR IGNORE INTO calls(id,begun) VALUES(?,?)",
            [room, &now()],
        )? > 0
        {
            self.execute("INSERT OR IGNORE INTO hidden_rooms VALUES(?)", [room])?;
            let message = uid();
            let m = json!({"id":message,"channelId":room::MAIN,"author":"engine","timestamp":now(),"text":"전화로 이야기하고 있어요.",
                "works":[{"id":room,"title":"통화"}],"attachments":[],"reactions":[]});
            let seq = self.execute_insert(&message, room::MAIN, &m)?;
            self.execute(
                "UPDATE rooms SET activity=?,version=? WHERE id=?",
                params![seq, uid(), room::MAIN],
            )?;
            self.execute("UPDATE calls SET message=? WHERE id=?", [&message, room])?;
        }
        if record["kind"] == "end" {
            self.call_over(room, record["seconds"].as_i64())?;
        }
        self.change(room::MAIN, "chat.updated")
    }
    fn call_over(&self, room: &str, seconds: Option<i64>) -> Result<()> {
        self.execute(
            "UPDATE calls SET ended=coalesce(ended,?1),seconds=coalesce(?2,seconds) WHERE id=?3",
            params![now(), seconds, room],
        )?;
        self.call_named(room)?;
        // An AI that answers without the hub's own prompt would tell the user its result.
        if !assistant::checked(&self.c, room::MAIN) {
            return Ok(());
        }
        let mut rows = self.rows(
            "SELECT seq n,json_extract(data,'$.author') author,json_extract(data,'$.text') text FROM messages
             WHERE room=? AND json_extract(data,'$.call.kind')='turn' ORDER BY seq DESC LIMIT ?",
            params![room, LINES as i64],
        )?;
        rows.reverse();
        if !rows.iter().any(|r| r["author"] == "owner") {
            return Ok(());
        }
        let lines: Vec<V> = rows
            .iter()
            .map(|r| {
                let by = if r["author"] == "owner" {
                    "user"
                } else {
                    "you"
                };
                json!({"n":r["n"],"by":by,"text":r["text"]})
            })
            .collect();
        self.emit(
            "engine",
            json!({"kind":"call","channelId":room::MAIN,"thread":room,"text":TIDY,"lines":lines,"timestamp":now(),"wake":true}),
        )
    }
    /// The message of the chat that opens the call says how it is now.
    fn call_named(&self, room: &str) -> Result<()> {
        let row = self.one("SELECT * FROM calls WHERE id=?", [room])?;
        if let Some(r) = self
            .rows("SELECT data FROM messages WHERE id=?", [s(&row["message"])])?
            .pop()
        {
            let mut m = parse(&r)?;
            m["text"] = json!("전화로 이야기했어요.");
            m["works"] = json!([{"id":room,"title":title(&row)}]);
            self.save_message(room::MAIN, &m)?;
            self.change(room::MAIN, "chat.updated")?;
        }
        self.thread_moved(room)
    }
    /// The owner's words as the assistant understood them.
    fn call_tidied(&self, room: &str, answer: &V) -> Result<()> {
        let name = s(&answer["title"]).split_whitespace().collect::<Vec<_>>();
        let name: String = name.join(" ").chars().take(TITLE).collect();
        if !name.is_empty() {
            self.execute("UPDATE calls SET title=? WHERE id=?", [&name, room])?;
        }
        for line in items(&answer["lines"]) {
            let text = s(&line["text"]).trim();
            let row = self
                .rows(
                    "SELECT data FROM messages WHERE room=? AND seq=? AND json_extract(data,'$.author')='owner'",
                    params![room, n(&line["n"])],
                )?
                .pop();
            let Some(mut m) = row.map(|r| parse(&r)).transpose()? else {
                continue;
            };
            // A correction is about as long as what it corrects. Anything else is an answer.
            let size = |t: &str| t.chars().count();
            if text.is_empty() || size(text) > size(s(&m["text"])) * 2 + 20 || m["text"] == text {
                continue;
            }
            if m["raw"].is_null() {
                m["raw"] = m["text"].clone();
            }
            m["text"] = json!(text);
            self.save_message(room, &m)?;
        }
        self.call_named(room)
    }
    /// The calls for the app, shaped like the threads of work.
    pub(super) fn call_threads(&self, since: &str) -> Result<Vec<V>> {
        self.rows(
            "SELECT c.*,r.version,r.activity,
             (SELECT json_extract(data,'$.timestamp') FROM messages WHERE room=c.id ORDER BY seq DESC LIMIT 1) last,
             coalesce((SELECT max(seq) FROM messages WHERE room=c.id AND json_extract(data,'$.author')='engine'),0) lastReply,
             coalesce(o.readSeq,0) readSeq
             FROM calls c JOIN rooms r ON r.id=c.id LEFT JOIN owner_reads o ON o.room=c.id WHERE c.begun>? ORDER BY c.begun DESC LIMIT 60",
            [since],
        )?
        .iter()
        .map(|r| {
            let on = r["ended"].is_null() && self.call_goes_on(r);
            let status = on.then_some("통화 중");
            // Nothing is written here: the owner speaks to the assistant in the chat.
            Ok(json!({"id":r["id"],"title":title(r),"forum":null,"tags":[],"version":r["version"],"activity":r["activity"],
                "typing":on,"status":status,"lastReply":r["lastReply"],"readSeq":r["readSeq"],"unreadCount":i32::from(n(&r["lastReply"])>n(&r["readSeq"])),"input":false,
                "state":if on { "working" } else { "done" },"startedAt":r["begun"],
                "updatedAt":if r["ended"].is_null() { &r["last"] } else { &r["ended"] }}))
        })
        .collect()
    }
    fn call_goes_on(&self, row: &V) -> bool {
        let id = s(&row["id"]);
        let last = chrono::DateTime::parse_from_rfc3339(s(&row["last"]));
        self.calls.on(id)
            || last.is_ok_and(|at| ms() - at.timestamp_millis() < QUIET_SECONDS * 1000)
    }
    /// The owner hangs up from the thread.
    pub(super) fn call_stop(&self, room: &str) -> Result<V> {
        if !self.calls.hang_up(room) {
            self.execute(
                "UPDATE calls SET ended=coalesce(ended,?) WHERE id=?",
                [&now(), room],
            )?;
            self.call_named(room)?;
        }
        Ok(json!({"status":200,"id":room}))
    }
    /// Until 0.4.6 the lines of a call stood in the chat.
    pub(super) fn calls_apart(&self) -> Result<()> {
        let old = self.rows(
            "SELECT data FROM messages WHERE room='chat' AND json_extract(data,'$.call') IS NOT NULL ORDER BY seq",
            [],
        )?;
        if old.is_empty() {
            return Ok(());
        }
        self.transactionally(|| {
            for r in &old {
                let mut m = parse(r)?;
                let (call, at) = (m["call"].clone(), m["timestamp"].clone());
                let Ok(room) = room(&call) else { continue };
                if self.execute(
                    "INSERT OR IGNORE INTO calls(id,begun,ended,message) VALUES(?1,?2,?2,?3)",
                    [&room, s(&at), s(&m["id"])],
                )? > 0
                {
                    self.execute(
                        "INSERT OR IGNORE INTO rooms(id,title,tags) VALUES(?,?,'[]')",
                        [&room, &room],
                    )?;
                    self.execute("INSERT OR IGNORE INTO hidden_rooms VALUES(?)", [&room])?;
                    // The first line keeps its place in the chat and opens the others.
                    remove(&mut m, "call");
                    m["author"] = json!("engine");
                    self.save_message(room::MAIN, &m)?;
                } else {
                    m["channelId"] = json!(room);
                    self.execute(
                        "UPDATE messages SET room=?,data=? WHERE id=?",
                        params![room, m, s(&m["id"])],
                    )?;
                }
                self.execute(
                    "UPDATE calls SET ended=?,seconds=coalesce(?,seconds) WHERE id=?",
                    params![s(&at), call["seconds"].as_i64(), room],
                )?;
                self.call_named(&room)?;
            }
            Ok(())
        })
    }
}

/// What the assistant answered to the end of a call. It is for the record only.
pub async fn tidied(h: &Hub, event: &V, text: &str) {
    let (room, answer) = (s(&event["thread"]).to_owned(), engine::action(text));
    if h.run(move |st| st.transactionally(|| st.call_tidied(&room, &answer)))
        .await
        .is_err()
    {
        eprintln!("cannot correct the record of a call");
    }
    h.notify();
}
