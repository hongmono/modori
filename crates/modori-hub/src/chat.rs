use super::*;
use std::collections::HashSet;
fn send_id(b: &V) -> Result<String> {
    let id =
        uuid::Uuid::parse_str(s(&b["clientId"])).map_err(|_| fail(400, "invalid message id"))?;
    Ok(format!("owner-{id}"))
}
fn tags(v: &V, min: usize) -> Result<Vec<String>> {
    check(v.is_array() && (min..=12).contains(&items(v).len()), 400)?;
    items(v)
        .iter()
        .map(|t| Ok(label(t, 100)?.to_owned()))
        .collect()
}
pub(super) fn parse(row: &V) -> Result<V> {
    Ok(serde_json::from_str(s(&row["data"]))?)
}
/// How much of a replied-to message the engine sees.
const REPLY_EXCERPT: usize = 1000;
/// Who wrote the message being replied to and how it starts.
fn replied(p: &V) -> V {
    let text = s(&p["text"]);
    let mut excerpt: String = text.chars().take(REPLY_EXCERPT).collect();
    if excerpt.len() < text.len() {
        excerpt.push('…')
    }
    let files: Vec<&str> = items(&p["attachments"])
        .iter()
        .map(|a| s(&a["filename"]))
        .filter(|f| !f.is_empty())
        .take(10)
        .collect();
    let mut r = json!({"id":p["id"],"author":p["author"],"text":excerpt});
    if !files.is_empty() {
        r["attachments"] = json!(files)
    }
    // A reply to a widget block usually asks to change that widget.
    let widgets: Vec<&V> = items(&p["blocks"])
        .iter()
        .filter(|b| b["type"] == "widget")
        .map(|b| &b["id"])
        .collect();
    if !widgets.is_empty() {
        r["widgets"] = json!(widgets)
    }
    r
}
fn text(v: &V) -> Result<&str> {
    check(v.is_string() && s(v).encode_utf16().count() <= 250000, 400)?;
    Ok(s(v))
}
pub fn question(v: &V, defaults: bool) -> Result<V> {
    let key = label(&v["key"], 100)?;
    let opts = items(&v["options"]);
    check((1..=25).contains(&opts.len()), 400)?;
    let opts = opts
        .iter()
        .map(|o| label(o, 80))
        .collect::<Result<Vec<_>>>()?;
    for k in ["multi", "other"] {
        check(v[k].is_boolean() || defaults && v.get(k).is_none(), 400)?
    }
    Ok(json!({"key":key,"options":opts,"multi":flag(&v["multi"]),"other":flag(&v["other"])}))
}
impl Store {
    pub fn rooms(&self) -> Result<Vec<V>> {
        let mut rooms = self.rows(
            "SELECT rooms.*, progress.status, coalesce(owner_reads.readSeq,0) AS readSeq,
 (SELECT count(*) FROM messages WHERE room=rooms.id AND seq>coalesce(owner_reads.readSeq,0) AND json_extract(data,'$.author')='engine') AS unreadCount,
 coalesce((SELECT max(seq) FROM messages WHERE room=rooms.id AND json_extract(data,'$.author')='engine'),0) AS lastReply
 FROM rooms LEFT JOIN progress ON progress.room=rooms.id LEFT JOIN owner_reads ON owner_reads.room=rooms.id WHERE rooms.id NOT IN (SELECT id FROM hidden_rooms) ORDER BY activity DESC",
            [],
        )?;
        let time = ms();
        for r in &mut rooms {
            let channel = self.c.channel(s(&r["id"]));
            if channel["kind"] == "chat" {
                r["title"] = channel["title"].clone();
            }
            // A post is written in like its board.
            let place = r["forum"].as_str().unwrap_or(s(&r["id"]));
            if self.c.channel(place)["input"] == false {
                r["input"] = json!(false);
            }
            if self.c.transcript(s(&r["id"])) {
                merge(r, json!({"readOnly":true,"unreadCount":0,"lastReply":0}));
            }
            r["tags"] = serde_json::from_str(s(&r["tags"]))?;
            r["typing"] = json!(n(&r["typingUntil"]) > time);
            if !flag(&r["typing"]) {
                r["status"] = V::Null
            } else if r["status"].is_null() {
                r["status"] = json!("메시지 확인 중")
            }
            // That the chat itself is at it is seen from its reply, see `writing.rs`.
            if assistant::checked(&self.c, s(&r["id"])) {
                let (status, thread) = self.foreman_does(s(&r["id"]))?;
                r["status"] = status;
                if !thread.is_null() {
                    r["thread"] = thread;
                }
                r["typing"] = json!(!r["status"].is_null());
            }
        }
        Ok(rooms)
    }
    pub fn directory(&self, engine: bool) -> Result<V> {
        let mut rooms = self.rooms()?;
        if engine {
            return Ok(json!({"rooms":rooms}));
        }
        let mut channels: Vec<_> = self
            .c
            .channels
            .iter()
            .map(|c| json!({"id":c["id"],"kind":c["kind"],"title":c["title"]}))
            .collect();
        let docs = self.rows("SELECT id,archived,json_extract(data,'$.title') title,json_extract(data,'$.attached') attached,json_extract(data,'$.forum') forum FROM spaces", [])?;
        for r in &rooms {
            let id = &r["id"];
            if r["forum"].is_null()
                && !docs.iter().any(|d| d["id"] == *id && d["attached"] == 0)
                && !channels.iter().any(|c| c["id"] == *id)
            {
                channels.push(json!({"id":id,"title":r["title"],"kind":"chat"}))
            }
        }
        for d in &docs {
            if d["archived"] == 0 && d["forum"] == 1 {
                let ch = json!({"id":d["id"],"title":d["title"],"kind":"forum"});
                if let Some(c) = channels.iter_mut().find(|c| c["id"] == d["id"]) {
                    *c = ch
                } else {
                    channels.push(ch)
                }
            }
        }
        for r in &rooms {
            if let Some(f) = r["forum"].as_str() {
                if let Some(c) = channels.iter_mut().find(|c| c["id"] == f) {
                    c["kind"] = json!("forum")
                } else {
                    channels.push(json!({"id":f,"title":f,"kind":"forum"}))
                }
            }
        }
        channels.retain(|c| {
            !docs.iter().any(|d| {
                c["id"] == d["id"] && d["archived"] == 1 && (d["forum"] == 1 || d["attached"] == 0)
            })
        });
        let nav = self.rows("SELECT * FROM navigation", [])?;
        let pref = |c: &V| nav.iter().find(|p| p["id"] == c["id"]);
        channels.sort_by_key(|c| {
            pref(c)
                .and_then(|p| p["position"].as_i64())
                .unwrap_or(i64::MAX)
        });
        for c in &mut channels {
            if c["id"] == "chat" {
                c["title"] = json!(self.c.profile.name);
            } else if let Some(l) = pref(c).and_then(|p| p["label"].as_str()) {
                c["title"] = json!(l)
            }
        }
        // A channel with a single room is the same row and header to the owner.
        for r in &mut rooms {
            if r["forum"].is_null()
                && r["id"] != "chat"
                && let Some(l) = pref(r).and_then(|p| p["label"].as_str())
            {
                r["title"] = json!(l)
            }
        }
        let mut threads = self.threads()?;
        threads.extend(self.call_threads(&threads::since())?);
        Ok(json!({"rooms":rooms,"channels":channels,"threads":threads,"looks":self.looks()?}))
    }
    pub fn page(&self, room: &str, before: i64) -> Result<V> {
        positive(&json!(before))?;
        let mut rows = self.rows(
            "SELECT seq,data FROM messages WHERE room=? AND seq<? ORDER BY seq DESC LIMIT 51",
            params![room, before],
        )?;
        let more = if rows.len() > 50 {
            rows.truncate(50);
            rows[49]["seq"].clone()
        } else {
            V::Null
        };
        for r in &mut rows {
            let mut m = parse(r)?;
            m["seq"] = r["seq"].take();
            *r = m
        }
        Ok(json!({"messages":rows,"more":more}))
    }
    pub fn deliveries(&self, engine: bool, since: Option<i64>, preview: bool) -> Result<V> {
        let mut cursor = match since {
            Some(i) => i,
            None => self.scalar("SELECT coalesce(max(seq),0) FROM deliveries", [])?,
        };
        check((0..=9007199254740991).contains(&cursor), 400)?;
        let mut events = vec![];
        let outside = engine && engine::external(&self.c);
        if since.is_some() {
            // A channel can be turned off after a message was queued and before a device fetched it.
            let skipped = if engine { json!([]) } else { json!(self.quiet) };
            for row in self.rows(
                "SELECT seq,data FROM deliveries WHERE audience=?1 AND seq>?2
 AND coalesce(json_extract(data,'$.channelId'),'') NOT IN (SELECT value FROM json_each(?3) UNION ALL
 SELECT id FROM rooms WHERE forum IN (SELECT value FROM json_each(?3))) ORDER BY seq LIMIT 100",
                params![if engine { "engine" } else { "phone" }, cursor, skipped],
            )? {
                let mut e = parse(&row)?;
                cursor = n(&row["seq"]);
                e["seq"] = json!(cursor);
                if engine {
                    if let Some(files) = e.get_mut("attachments").and_then(V::as_array_mut) {
                        for f in files {
                            f["path"] = json!(self.c.dir.join("attachments").join(s(&f["id"])))
                        }
                    }
                    // An engine of its own cannot look the room up any other way.
                    if outside {
                        let context = self.room_context(&e)?;
                        if context.as_object().is_some_and(|o| !o.is_empty()) {
                            e["context"] = context
                        }
                    }
                } else if (preview || e["messageSeq"].is_null())
                    && let Some(r) = self
                        .rows(
                            "SELECT seq,data FROM messages WHERE id=?",
                            [s(&e["messageId"])],
                        )?
                        .first()
                {
                    e["messageSeq"] = r["seq"].clone();
                    if preview {
                        e["preview"] = json!(content::preview(&parse(r)?))
                    }
                }
                events.push(e);
            }
        }
        let mut out = json!({"events":events,"cursor":cursor});
        if !engine {
            out["reads"] = V::Array(
                self.rooms()?
                    .iter()
                    .map(|r| {
                        let count = n(&r["unreadCount"]);
                        let quiet = |id: &V| self.quiet.contains(s(id));
                        let badge = if quiet(&r["id"]) || quiet(&r["forum"]) {
                            0
                        } else if r["forum"].is_null() {
                            count
                        } else {
                            count.min(1)
                        };
                        json!({"id":r["id"],"readSeq":r["readSeq"],"unreadCount":count,"badgeCount":badge})
                    })
                    .collect(),
            );
            // How far the threads were read. They have no place in the badge.
            out["threadReads"] = V::Array(self.rows(
                "SELECT room id,readSeq FROM owner_reads WHERE room IN (SELECT id FROM hidden_rooms) ORDER BY readSeq DESC LIMIT 200",
                [],
            )?);
        }
        Ok(out)
    }
    /// Whether reading from `before` to `seq` takes an alert from the phones. In a
    /// thread most of what is read never rang.
    fn clears(&self, room: &str, before: i64, seq: i64) -> Result<bool> {
        if seq <= before || !(works::is(room) || spoken::is(room)) {
            return Ok(seq > before);
        }
        Ok(self.scalar(
            "SELECT count(*) FROM deliveries WHERE audience='phone' AND json_extract(data,'$.channelId')=?
             AND json_extract(data,'$.messageSeq')>? AND json_extract(data,'$.messageSeq')<=?",
            params![room, before, seq],
        )? > 0)
    }
    pub(super) fn save_message(&self, room: &str, m: &V) -> Result<()> {
        self.execute(
            "UPDATE messages SET data=? WHERE id=?",
            params![m, s(&m["id"])],
        )?;
        self.execute(
            "UPDATE rooms SET version=? WHERE id=?",
            params![uid(), room],
        )?;
        Ok(())
    }
    fn extend(&self, room: &str) -> Result<()> {
        self.execute(
            "UPDATE rooms SET typingUntil=? WHERE id=?",
            params![ms() + 600000, room],
        )?;
        Ok(())
    }
    fn stop(&self, room: &str, through: Option<i64>) -> Result<()> {
        if let Some(seq) = through {
            self.execute(
                "DELETE FROM progress WHERE room=? AND (delivery IS NULL OR delivery<=?)",
                params![room, seq],
            )?;
            self.execute("INSERT INTO replied VALUES(?,?) ON CONFLICT(room) DO UPDATE SET throughSeq=max(throughSeq,excluded.throughSeq)", params![room, seq])?;
        } else {
            self.execute("DELETE FROM progress WHERE room=?", [room])?;
            self.execute("INSERT OR REPLACE INTO replied(room,throughSeq) SELECT ?,coalesce(max(seq),0) FROM deliveries", [room])?;
        }
        self.execute("UPDATE rooms SET typingUntil=0 WHERE id=? AND NOT EXISTS(SELECT 1 FROM progress WHERE room=?)", [room, room])?;
        Ok(())
    }
    pub fn received_chat(&self, seq: i64) -> Result<V> {
        positive(&json!(seq))?;
        let r = self.one("SELECT d.seq,m.id FROM messages m JOIN deliveries d ON json_extract(d.data,'$.id')=m.id WHERE m.seq=? AND m.room='chat' AND json_extract(m.data,'$.author')='owner' AND d.audience='engine' AND json_extract(d.data,'$.kind')='message' AND json_extract(d.data,'$.channelId')='chat' LIMIT 1", [seq])?;
        let mut v = self.received(n(&r["seq"]), s(&r["id"]), "received")?;
        v["delivery"] = r["seq"].clone();
        Ok(v)
    }
    pub fn received(&self, seq: i64, id: &str, stage: &str) -> Result<V> {
        positive(&json!(seq))?;
        check(
            !id.is_empty() && matches!(stage, "received" | "delivered"),
            400,
        )?;
        self.transactionally(|| {
            let e = parse(&self.one("SELECT data FROM deliveries WHERE audience='engine' AND seq=?", [seq])?)?;
            check(matches!(s(&e["kind"]), "message" | "button" | "select" | "modal" | "login" | "form") && e.get("id").unwrap_or(&e["messageId"]) == id, 400)?;
            let room = s(&e["channelId"]);
            let mut m = parse(&self.one("SELECT data FROM messages WHERE id=? AND room=?", [id, room])?)?;
            let k = format!("{stage}At");
            if m[&k].is_null() {
                m[&k] = json!(now());
                self.save_message(room, &m)?;
                if stage == "received"
                    && self.execute(
                        "INSERT INTO progress(room,delivery,status)
 SELECT ?,?,'읽었어요, 생각 중…' WHERE ?>coalesce((SELECT throughSeq FROM replied WHERE room=?),0)
 ON CONFLICT(room) DO UPDATE SET delivery=excluded.delivery,status=CASE WHEN progress.delivery IS NULL THEN progress.status ELSE excluded.status END WHERE coalesce(progress.delivery,0)<excluded.delivery",
                        params![room, seq, seq, room],
                    )? > 0
                {
                    self.extend(room)?
                }
            }
            self.change(room, "chat.updated")?;
            Ok(json!({"channelId":room,(k.clone()):m[&k]}))
        })
    }
    fn status(&self, room: &str, b: &V) -> Result<V> {
        let seq = b.get("delivery").map(positive).transpose()?;
        if b.get("text") == Some(&V::Null) {
            if let Some(i) = seq
                && self.scalar(
                    "SELECT count(*) FROM progress WHERE room=? AND (delivery IS NULL OR delivery<=?)",
                    params![room, i],
                )? == 0
            {
                return Ok(json!({"ignored":true}));
            }
            self.stop(room, seq)?;
            return Ok(json!({"cleared":true}));
        }
        let t = label(&b["text"], 200)?;
        check(
            !t.chars()
                .any(|x| x.is_control() || matches!(x, '\u{2028}' | '\u{2029}')),
            400,
        )?;
        if let Some(i) = seq {
            if self.execute(
                "UPDATE progress SET status=? WHERE room=? AND delivery=?",
                params![t, room, i],
            )? == 0
            {
                return Ok(json!({"ignored":true}));
            }
        } else {
            self.execute("INSERT INTO progress(room,status) VALUES(?,?) ON CONFLICT(room) DO UPDATE SET status=excluded.status", [room, t])?;
        }
        self.extend(room)?;
        Ok(json!({"updated":true}))
    }
    pub(super) fn secrets_dir(&self) -> PathBuf {
        setting("LOGIN_DIR")
            .map(PathBuf::from)
            .unwrap_or(self.c.dir.join("secrets/login"))
    }
    /// Only its owner can read the file. Nothing else keeps these values.
    fn save_secrets(&self, key: &str, values: &serde_json::Map<String, V>) -> Result<()> {
        atomic(
            &self.secrets_dir().join(format!("{key}.json")),
            &serde_json::to_vec(values)?,
        )
    }
    fn answer(&self, m: &mut V, b: &V, mut event: V) -> Result<()> {
        check(!flag(&m["closed"]), 409)?;
        if !m["form"].is_null() {
            check(b.get("indices").is_none() && s(&b["text"]).is_empty(), 400)?;
            let given = input::answers(&m["form"], b)?;
            let key = s(&m["form"]["key"]);
            if !given.secrets.is_empty() {
                self.save_secrets(key, &given.secrets)?
            }
            let answer = input::summary(&given.rows);
            let secrets: Vec<_> = given.secrets.keys().collect();
            merge(
                &mut event,
                json!({"kind":"form","key":key,"values":given.values,"secrets":secrets,"label":answer}),
            );
            m["form"]["answers"] = json!(given.rows);
            m["answer"] = json!(answer);
        } else if !m["login"].is_null() {
            let vals = b["values"].as_object().ok_or(fail(400, "invalid input"))?;
            let fields = items(&m["login"]["fields"]);
            let key = s(&m["login"]["key"]);
            check(
                valid_id(key)
                    && b.get("indices").is_none()
                    && s(&b["text"]).is_empty()
                    && vals.iter().all(|(k, v)| {
                        fields.iter().any(|f| f["name"] == *k)
                            && v.is_string()
                            && s(v).encode_utf16().count() <= 32000
                    })
                    && fields.iter().all(|f| {
                        flag(&f["optional"]) || !s(&b["values"][s(&f["name"])]).is_empty()
                    }),
                400,
            )?;
            self.save_secrets(key, vals)?;
            merge(&mut event, json!({"kind":"login","key":key}));
            m["answer"] = json!("입력 완료");
        } else {
            let q = &m["question"];
            let indices = items(&b["indices"]);
            let typed = b.get("text").map(text).transpose()?.unwrap_or("").trim();
            check(
                !q.is_null()
                    && b.get("values").is_none()
                    && b.get("indices").is_none_or(V::is_array)
                    && typed.is_empty() != indices.is_empty()
                    && (flag(&q["multi"]) || indices.len() <= 1),
                400,
            )?;
            let mut seen = HashSet::new();
            let mut labels = vec![];
            for i in indices {
                let idx = i.as_u64().ok_or(fail(400, "invalid index"))?;
                check(
                    seen.insert(idx) && idx < items(&q["options"]).len() as u64,
                    400,
                )?;
                labels.push(s(&q["options"][idx as usize]));
            }
            let answer = if typed.is_empty() {
                labels.join(", ")
            } else {
                typed.into()
            };
            let kind = if !typed.is_empty() {
                "modal"
            } else if flag(&q["multi"]) {
                "select"
            } else {
                "button"
            };
            merge(
                &mut event,
                json!({"kind":kind,"key":q["key"],"index":indices.first(),"indices":indices,"label":answer,"labels":labels,"values":indices.iter().map(V::to_string).collect::<Vec<_>>(),"text":typed}),
            );
            m["answer"] = json!(answer);
        }
        m["closed"] = json!(true);
        if !m["reminder"].is_null() {
            let index = b["indices"][0].as_u64().ok_or(fail(400, "invalid input"))?;
            let said =
                self.reminder_answered(&m["reminder"], index as usize, commitments::clock())?;
            m["answer"] = json!(said);
            return Ok(());
        }
        if !m["setting"].is_null() {
            m["answer"] = json!(self.setting_undo(&m["setting"])?);
            return Ok(());
        }
        if let Some(id) = m["action"].as_str() {
            let index = b["indices"][0].as_u64().ok_or(fail(400, "invalid input"))?;
            let said = self.action_answered(id, index)?;
            if let Some(work) = self.action_work(id)? {
                m["works"] = json!([work]);
            }
            m["answer"] = json!(said);
            return Ok(());
        }
        // The program of an extension reads its own values. The engine is not asked.
        if programs::reserved(&m["form"]) {
            return Ok(());
        }
        self.emit("engine", event)
    }
    fn update_message(
        &self,
        engine: bool,
        room: &str,
        cmd: &str,
        b: &V,
        mut event: V,
    ) -> Result<V> {
        let id = label(&b["messageId"], 100)?;
        event["messageId"] = json!(id);
        let mut m = parse(&self.one(
            "SELECT data FROM messages WHERE id=? AND room=?",
            [id, room],
        )?)?;
        match cmd {
            "edit" => {
                check(
                    if engine {
                        m["author"] == "engine" || self.c.transcript(room) && m["author"] == room
                    } else {
                        m["author"] == "owner"
                    },
                    403,
                )?;
                check(
                    !text(&b["text"])?.is_empty() && b.get("clear").is_none_or(V::is_boolean),
                    400,
                )?;
                m["text"] = b["text"].clone();
                remove(&mut m, "blocks htmlCards");
                m["edited"] = json!(true);
                if flag(&b["clear"]) {
                    m["closed"] = json!(true);
                    if engine && !m["answer"].is_null() {
                        self.stop(room, None)?
                    }
                }
                if !engine {
                    merge(&mut event, json!({"kind":"edit","text":m["text"]}));
                    self.emit("engine", event)?
                }
            }
            "react" => {
                let emoji = label(&b["emoji"], 100)?;
                let mut a = items(m.get("engineReactions").unwrap_or(&m["reactions"])).to_vec();
                let mut o = items(&m["ownerReactions"]).to_vec();
                if engine {
                    if !a.iter().any(|x| x == emoji) {
                        a.push(json!(emoji))
                    }
                    let seq = self.scalar("SELECT coalesce(max(seq),0) FROM deliveries WHERE audience='engine' AND json_extract(data,'$.channelId')=? AND json_extract(data,'$.kind') IN ('message','button','select','modal','login','form') AND coalesce(json_extract(data,'$.id'),json_extract(data,'$.messageId'))=?", [room, id])?;
                    self.stop(room, Some(seq))?
                } else {
                    let removed = o.iter().any(|x| x == emoji);
                    if removed {
                        o.retain(|x| x != emoji)
                    } else {
                        o.push(json!(emoji))
                    }
                    merge(
                        &mut event,
                        json!({"kind":"reaction","emoji":emoji,"removed":removed}),
                    );
                    self.emit("engine", event)?
                }
                let mut all = a.clone();
                for e in &o {
                    if !all.contains(e) {
                        all.push(e.clone())
                    }
                }
                merge(
                    &mut m,
                    json!({"reactions":all,"ownerReactions":o,"engineReactions":a}),
                );
            }
            _ => self.answer(&mut m, b, event)?,
        }
        self.save_message(room, &m)?;
        Ok(json!({"status":if cmd=="react"{204}else{200},"id":id}))
    }
    pub fn command(
        &mut self,
        engine: bool,
        room: &str,
        cmd: &str,
        b: &V,
        files: Vec<(String, Vec<u8>)>,
    ) -> Result<V> {
        check(valid_id(room) && b.is_object(), 400)?;
        let spoken = match b.get("call").filter(|_| engine && cmd == "send") {
            Some(call) => {
                check(room == room::MAIN, 403)?;
                Some(spoken::room(&call::record(call)?)?)
            }
            None => None,
        };
        let room = spoken.as_deref().unwrap_or(room);
        if spoken::is(room) && spoken.is_none() {
            // Only the hub writes here.
            check(!engine && files.is_empty(), 403)?;
            check(matches!(cmd, "stop" | "read"), 403)?;
            if cmd == "stop" {
                return self.call_stop(room);
            }
        }
        if self.c.transcript(room) {
            check(
                engine && matches!(cmd, "send" | "edit") && files.is_empty(),
                403,
            )?
        }
        if !engine && matches!(cmd, "stop" | "archive") {
            check(files.is_empty(), 400)?;
            return match cmd {
                "stop" => self.thread_stop(room),
                _ => self.thread_archive(room, b),
            };
        }
        if !engine {
            check(
                matches!(cmd, "send" | "answer" | "read")
                    || matches!(cmd, "edit" | "react") && !works::is(room),
                403,
            )?;
            check(
                matches!(cmd, "send" | "answer" | "edit" | "react" | "read")
                    && (cmd == "read" || !flag(&self.c.channel(room)["readOnly"])),
                403,
            )?
        } else {
            check(!matches!(cmd, "answer" | "read"), 403)?
        }
        check(
            files.is_empty() || matches!(cmd, "send" | "forum-post"),
            400,
        )?;
        // The store mutex covers lookup, upload and transactional insertion.
        // Replaying a request after a lost acknowledgement must not emit twice.
        if !engine && cmd == "send" && b.get("clientId").is_some() {
            let id = send_id(b)?;
            if let Some((existing_room, data)) = self
                .query_row("SELECT room,data FROM messages WHERE id=?", [&id], |r| {
                    Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
                })
                .optional()?
            {
                let old: V = serde_json::from_str(&data)?;
                check(
                    existing_room == room
                        && old["author"] == "owner"
                        && old["text"] == b["text"]
                        && old["replyTo"] == b["replyTo"]
                        && items(&old["attachments"]).len() == files.len(),
                    409,
                )?;
                return Ok(json!({"status":200,"id":id,"attachments":files.len()}));
            }
        }
        let read_before = if cmd == "read" {
            self.scalar(
                "SELECT coalesce(max(readSeq),0) FROM owner_reads WHERE room=?",
                [room],
            )?
        } else {
            0
        };
        let mut uploads = content::Uploads::new(
            self,
            files,
            // Spoken words are never shown as an HTML page.
            if engine && cmd == "send" && !self.c.transcript(room) && b.get("call").is_none() {
                s(&b["text"])
            } else {
                ""
            },
        )?;
        let result = self.transactionally(|| {
            let v = self.apply(engine, room, cmd, b, &uploads)?;
            if !engine && works::is(room) && matches!(cmd, "send" | "answer") {
                self.thread_spoke(room, cmd, s(&v["id"]))?;
            }
            if engine && !flag(&v["ignored"]) {
                self.change(room, "chat.updated")?
            }
            Ok(v)
        })?;
        uploads.saved = true;
        if matches!(
            cmd,
            "forum-post" | "send" | "edit" | "tag" | "ask" | "form" | "answer"
        ) {
            let thread = result["threadId"].as_str().unwrap_or(room);
            if let Some(forum) =
                self.query_row("SELECT forum FROM rooms WHERE id=?", [thread], |r| {
                    r.get::<_, Option<String>>(0)
                })?
            {
                self.posts_changed(&forum, Some(thread))?
            }
        }
        let read = cmd == "read";
        if (read && self.clears(room, read_before, n(&result["readSeq"]))?)
            || engine
                && matches!(cmd, "ask" | "login" | "form" | "send")
                && self.reaches_phone(room, cmd != "send" || flag(&result["question"]))?
                && b.get("call")
                    .filter(|_| cmd == "send")
                    .map_or(Ok(true), |r| self.call_rings(r))?
        {
            let signal = if read {
                push::Signal::Reads
            } else {
                push::Signal::Message
            };
            let _ = self.wake_phones(signal, json!({"id":result["id"],"read":read}));
        }
        Ok(result)
    }
    fn apply(&self, engine: bool, room: &str, cmd: &str, b: &V, u: &content::Uploads) -> Result<V> {
        let thread = uid();
        let room = if cmd == "forum-post" {
            let title = label(&b["title"], 100)?;
            let tags = tags(&b["tags"], 0)?;
            self.stop(room, None)?;
            self.execute(
                "INSERT INTO rooms(id,title,forum,tags) VALUES(?,?,?,?)",
                params![thread, title, room, json!(tags)],
            )?;
            &thread
        } else {
            room
        };
        if engine && matches!(cmd, "send" | "ask" | "login" | "form" | "typing-start") {
            self.execute(
                "INSERT OR IGNORE INTO rooms(id,title,tags) VALUES(?,?,'[]')",
                [room, room],
            )?;
        }
        let r = self.one("SELECT forum FROM rooms WHERE id=?", [room])?;
        let time = now();
        let mut event = json!({"channelId":room,"forum":r["forum"],"timestamp":time});
        if !r["forum"].is_null() {
            event["threadId"] = json!(room)
        }
        match cmd {
            "read" => {
                let seq = positive(&b["seq"])?;
                self.one("SELECT seq FROM messages WHERE room=? AND seq=? AND json_extract(data,'$.author')='engine'", params![room, seq])?;
                if self.execute("INSERT INTO owner_reads VALUES(?,?) ON CONFLICT(room) DO UPDATE SET readSeq=excluded.readSeq WHERE readSeq<excluded.readSeq", params![room, seq])? > 0 {
                    self.change(room, "chat.updated")?
                }
                return self.one("SELECT readSeq FROM owner_reads WHERE room=?", [room]);
            }
            "status" => return self.status(room, b),
            "typing-start" => {
                let sec = b["maxSec"].as_f64().unwrap_or_default();
                check(sec > 0. && sec <= 86400., 400)?;
                self.execute(
                    "UPDATE rooms SET typingUntil=max(typingUntil,?) WHERE id=?",
                    params![ms() + (sec * 1000.) as i64, room],
                )?;
                return Ok(json!({"typing":"started","channelId":room,"maxSec":b["maxSec"]}));
            }
            "typing-stop" => {
                self.stop(room, None)?;
                return Ok(json!({"typing":"stopped","channelId":room}));
            }
            "tag" => {
                check(!r["forum"].is_null(), 400)?;
                let mut tags = tags(&b["tags"], 1)?;
                let mut seen = HashSet::new();
                tags.retain(|t| seen.insert(t.clone()));
                self.execute(
                    "UPDATE rooms SET tags=? WHERE id=?",
                    params![json!(tags), room],
                )?;
                return Ok(json!({"status":200,"threadId":room,"applied_tags":tags}));
            }
            "edit" | "react" | "answer" => return self.update_message(engine, room, cmd, b, event),
            "ask" | "login" | "form" | "send" | "forum-post" => (),
            _ => return Err(fail(400, "invalid action")),
        }
        let id = if !engine && cmd == "send" && b.get("clientId").is_some() {
            send_id(b)?
        } else {
            uid()
        };
        let mut m = json!({"id":id,"channelId":room,"author":if engine{"engine"}else{"owner"},"timestamp":time,"attachments":u.meta,"reactions":[]});
        // The start of the message being replied to, for the engine.
        let mut replying = None;
        if !u.cards.is_empty() {
            m["htmlCards"] = json!(u.cards)
        }
        match cmd {
            "ask" => {
                m["text"] = json!(text(&b["question"])?);
                m["question"] = question(b, false)?
            }
            "login" | "form" => {
                check(
                    !text(&b["title"])?.is_empty() && s(&b["title"]).encode_utf16().count() <= 2000,
                    400,
                )?;
                m["text"] = b["title"].clone();
                if cmd == "form" {
                    m["form"] = input::form(b)?;
                    m["login"] = input::fallback(&m["form"]);
                } else {
                    m["login"] = input::login(b)?;
                }
            }
            _ => {
                m["text"] = json!(text(&b["text"])?);
                if let Some(record) = b.get("call") {
                    check(engine && cmd == "send" && spoken::is(room), 403)?;
                    check(b.get("blocks").is_none() && u.meta.is_empty(), 400)?;
                    m["call"] = call::record(record)?;
                    // The agent of a call writes down the owner's words too.
                    let author = b.get("author").map_or("engine", s);
                    check(matches!(author, "owner" | "engine"), 403)?;
                    m["author"] = json!(author);
                    self.call_line(room, record)?;
                } else if let Some(a) = b.get("author") {
                    check(
                        engine
                            && self.c.transcript(room)
                            && (a == room
                                || a == "engine"
                                || a == &self.c.settings["legacyAuthor"] && a.is_string()),
                        403,
                    )?;
                    if a == room {
                        m["author"] = json!(room)
                    }
                }
                if let Some(blocks) = b.get("blocks") {
                    check(engine && !self.c.transcript(room), 403)?;
                    check(cmd == "send" && s(&m["text"]).trim().is_empty(), 400)?;
                    content::blocks(&mut m, blocks, &|id| {
                        let doc = self
                            .widget_doc(id)
                            .map_err(|_| fail(400, "unknown widget"))?;
                        Ok(s(&doc["title"]).to_owned())
                    })?;
                }
                if let Some(reply) = b.get("replyTo") {
                    let reply = label(reply, 100)?;
                    let p = parse(&self.one(
                        "SELECT data FROM messages WHERE id=? AND room=?",
                        [reply, room],
                    )?)?;
                    m["replyTo"] = json!(reply);
                    replying = Some(replied(&p));
                    m["replyPreview"] = json!(
                        [
                            s(&p["text"]),
                            s(&p["attachments"][0]["filename"]),
                            "첨부 파일"
                        ]
                        .into_iter()
                        .find(|t| !t.is_empty())
                        .unwrap()
                        .chars()
                        .take(160)
                        .collect::<String>()
                    );
                }
            }
        }
        let question = !m["question"].is_null() || !m["login"].is_null();
        check(!question || !flag(&self.c.channel(room)["readOnly"]), 400)?;
        check(!s(&m["text"]).trim().is_empty() || !u.meta.is_empty(), 400)?;
        for f in u.meta.iter().chain(&u.posters) {
            self.execute(
                "INSERT INTO attachments VALUES(?,?)",
                params![s(&f["id"]), f],
            )?;
        }
        let seq = self.execute_insert(&id, room, &m)?;
        self.execute(
            "UPDATE rooms SET activity=?,version=? WHERE id=?",
            params![seq, uid(), room],
        )?;
        if engine {
            let mut event =
                json!({"channelId":room,"messageId":id,"messageSeq":seq,"question":question});
            if m["call"].is_null() {
                self.stop(room, None)?;
            } else {
                // Not an answer to what the owner wrote in the chat: that is still being worked on.
                event["call"] = m["call"].clone();
            }
            // What the owner hears in the call needs no alert.
            if self.reaches_phone(room, question)?
                && (m["call"].is_null() || self.call_rings(&m["call"])?)
            {
                self.emit("phone", event)?
            }
        }
        let asked = m["author"] == "owner"
            && m["call"]["kind"] == "turn"
            && self.calls.on(s(&m["call"]["id"]));
        if !engine || asked {
            merge(
                &mut event,
                json!({"kind":"message","id":id,"text":m["text"],"content":m["text"],"attachments":u.meta}),
            );
            if !m["replyTo"].is_null() {
                event["replyTo"] = m["replyTo"].clone()
            }
            if let Some(r) = replying {
                event["replyingTo"] = r
            }
            if asked {
                // The assistant of the chat is the one on the phone.
                event["channelId"] = json!(room::MAIN);
                event["call"] = m["call"].clone()
            }
            if let Some(first) = s(&m["text"])
                .split_whitespace()
                .next()
                .and_then(|v| v.strip_prefix('/'))
            {
                for ext in &self.c.extensions {
                    if extensions::inactive(ext) {
                        continue;
                    }
                    if items(&ext["commands"]).iter().any(|v| v == first) {
                        event["command"] = json!(first);
                        event["extensionId"] = ext["id"].clone();
                        break;
                    }
                }
            }
            self.emit("engine", event)?
        }
        if cmd == "forum-post" {
            return Ok(json!({"status":201,"threadId":room,"messageId":id}));
        }
        let mut result = json!({"status":200,"id":id,"attachments":u.meta.len()});
        if question && !m["blocks"].is_null() {
            result["question"] = json!(true)
        }
        if asked {
            result["asked"] = json!(true)
        }
        Ok(result)
    }
    pub(super) fn execute_insert(&self, id: &str, room: &str, m: &V) -> Result<i64> {
        self.execute(
            "INSERT INTO messages(id,room,data) VALUES(?,?,?)",
            params![id, room, m],
        )?;
        Ok(self.last_insert_rowid())
    }
}
