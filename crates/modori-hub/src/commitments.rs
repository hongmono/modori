//! Appointments and things to do, and their reminders. The assistant keeps them
//! with its tools and the owner in the app. The hub itself rings, without any AI:
//! a reminder comes also when the AI is signed out, busy or another one.
//!
//! - Times are the clock on the wall, `2026-12-25T15:00`, or a day alone. An
//!   appointment at three stays at three when the computer changes its zone.
//! - What rang is written down together with its message, so nothing rings twice.
//! - A reminder that was missed comes once, late, and says so.
use super::*;
use chrono::{Datelike, Days, Duration as Span, Local, Months, NaiveDate, NaiveDateTime, Weekday};
use knowledge::{Asked, short, wrong};

const MINUTE: &str = "%Y-%m-%dT%H:%M";
const REPEATS: [&str; 5] = ["daily", "weekdays", "weekly", "monthly", "yearly"];
/// Minutes before the time, and nine o'clock on a day without one.
const BEFORE: i64 = -60;
const MORNING: i64 = 9 * 60;
/// Later than this, a reminder says that it is late.
const LATE: i64 = 10;
/// What the owner can press under a reminder.
const DONE: &str = "완료";
const ANSWERS: [&str; 3] = [DONE, "1시간 뒤", "내일"];

pub(super) fn clock() -> NaiveDateTime {
    Local::now().naive_local()
}
fn stamp(at: NaiveDateTime) -> String {
    at.format(MINUTE).to_string()
}
/// A moment, and whether it is a day without a time.
fn moment(text: &str) -> Result<(NaiveDateTime, bool)> {
    let text = text.trim();
    if let Ok(day) = NaiveDate::parse_from_str(text, "%Y-%m-%d") {
        return Ok((day.and_time(Default::default()), true));
    }
    if let Ok(at) = chrono::DateTime::parse_from_rfc3339(text) {
        return Ok((at.with_timezone(&Local).naive_local(), false));
    }
    [MINUTE, "%Y-%m-%dT%H:%M:%S"]
        .iter()
        .find_map(|f| NaiveDateTime::parse_from_str(text, f).ok())
        .map(|at| (at, false))
        .ok_or_else(|| {
            wrong("a time is YYYY-MM-DDTHH:MM in the user's own time, a day is YYYY-MM-DD")
        })
}
fn stored(due: &V) -> Option<(NaiveDateTime, bool)> {
    moment(due.as_str()?).ok()
}
/// The first time after `now` of what began at `start`. A month without that day
/// has it on its last one.
fn next(
    start: NaiveDateTime,
    repeat: &str,
    all_day: bool,
    now: NaiveDateTime,
) -> Option<NaiveDateTime> {
    let ahead = |at: &NaiveDateTime| {
        if all_day {
            at.date() > now.date()
        } else {
            *at > now
        }
    };
    if let "monthly" | "yearly" = repeat {
        let step = if repeat == "monthly" { 1 } else { 12 };
        return (0..2400)
            .map_while(|i| start.checked_add_months(Months::new(i * step)))
            .find(ahead);
    }
    let from = start.date().max(now.date());
    (0..15)
        .filter_map(|i| from.checked_add_days(Days::new(i)))
        .filter(|day| match repeat {
            "daily" => true,
            "weekdays" => !matches!(day.weekday(), Weekday::Sat | Weekday::Sun),
            _ => day.weekday() == start.weekday(),
        })
        .map(|day| day.and_time(start.time()))
        .find(ahead)
}
/// As the owner reads it: `내일 오후 3:00`.
fn spoken(at: NaiveDateTime, all_day: bool, now: NaiveDateTime) -> String {
    let day = match (at.date() - now.date()).num_days() {
        0 => "오늘".to_owned(),
        1 => "내일".to_owned(),
        -1 => "어제".to_owned(),
        _ => {
            let week = ["월", "화", "수", "목", "금", "토", "일"]
                [at.weekday().num_days_from_monday() as usize];
            let year = if at.year() == now.year() {
                String::new()
            } else {
                format!("{}년 ", at.year())
            };
            format!("{year}{}월 {}일({week})", at.month(), at.day())
        }
    };
    if all_day {
        return day;
    }
    format!("{day} {}", hour(at))
}
fn hour(at: NaiveDateTime) -> String {
    let half = if at.format("%P").to_string() == "am" {
        "오전"
    } else {
        "오후"
    };
    format!("{half} {}", at.format("%-I:%M"))
}
fn left(minutes: i64) -> String {
    match minutes {
        ..=0 => "지금".into(),
        m if m < 60 => format!("{m}분 뒤"),
        m if m < 24 * 60 && m % 60 == 0 => format!("{}시간 뒤", m / 60),
        m if m < 24 * 60 => format!("{}시간 {}분 뒤", m / 60, m % 60),
        _ => String::new(),
    }
}
/// For the model, which is not good at weekdays.
fn weekday(text: &str) -> String {
    moment(text).map_or(text.to_owned(), |(at, _)| {
        format!("{text} ({})", at.format("%a"))
    })
}

impl Store {
    fn commitment(&self, id: &str) -> Result<V> {
        self.rows("SELECT * FROM commitments WHERE id=?", [id])?
            .into_iter()
            .next()
            .ok_or_else(|| wrong("no commitment has this id"))
    }
    fn commitment_row(&self, c: &V, now: NaiveDateTime) -> Result<V> {
        let mut out = json!({"id":c["id"],"title":c["title"],"kind":c["kind"],"state":c["state"]});
        for key in ["due", "repeat", "person", "place"] {
            if !c[key].is_null() {
                out[key] = c[key].clone();
            }
        }
        let ahead = self.rows(
            "SELECT at FROM reminders WHERE commitment=? AND sent IS NULL AND at>? ORDER BY at",
            params![s(&c["id"]), stamp(now)],
        )?;
        out["remind"] = ahead.iter().map(|r| r["at"].clone()).collect();
        Ok(out)
    }
    fn told_commitment(&self, c: &V, now: NaiveDateTime) -> Result<V> {
        let mut out = self.commitment_row(c, now)?;
        if let Some(due) = c["due"].as_str() {
            out["due"] = json!(weekday(due));
            if c["state"] == "open"
                && let Some((at, all_day)) = stored(&c["due"])
                && (if all_day {
                    at.date() < now.date()
                } else {
                    at < now
                })
            {
                out["overdue"] = json!(true);
            }
        }
        out["remind"] = items(&out["remind"])
            .iter()
            .map(|r| weekday(s(r)))
            .collect();
        Ok(out)
    }
    /// Reminders for the time that is stored now. Those of an earlier time go.
    fn plan(&self, id: &str, now: NaiveDateTime) -> Result<()> {
        self.execute(
            "DELETE FROM reminders WHERE commitment=? AND sent IS NULL",
            [id],
        )?;
        self.add_reminders(id, now)
    }
    fn add_reminders(&self, id: &str, now: NaiveDateTime) -> Result<()> {
        let c = self.commitment(id)?;
        let Some((due, _)) = stored(&c["due"]) else {
            return Ok(());
        };
        let offsets: Vec<i64> = serde_json::from_str(s(&c["remind"]))?;
        for minutes in offsets {
            let at = due + Span::minutes(minutes);
            if at > now {
                self.remind(id, at, s(&c["due"]))?;
            }
        }
        Ok(())
    }
    fn remind(&self, id: &str, at: NaiveDateTime, due: &str) -> Result<()> {
        self.execute(
            "INSERT OR IGNORE INTO reminders(commitment,at,due) VALUES(?,?,?)",
            params![id, stamp(at), due],
        )?;
        Ok(())
    }
    /// The open ones first, by time. `past` adds what is over, the latest first.
    pub(super) fn commitment_list(&self, b: &V, now: NaiveDateTime) -> Result<V> {
        fields(b, "from to past").map_err(|_| wrong("fields are from, to and past"))?;
        let day = |v: &V| -> Result<Option<NaiveDate>> {
            v.as_str().map(|t| Ok(moment(t)?.0.date())).transpose()
        };
        let (from, to) = (day(&b["from"])?, day(&b["to"])?);
        let inside = |c: &V| match stored(&c["due"]) {
            Some((at, _)) => {
                from.is_none_or(|f| at.date() >= f) && to.is_none_or(|t| at.date() <= t)
            }
            None => from.is_none() && to.is_none(),
        };
        let mut rows = self.rows(
            "SELECT * FROM commitments WHERE state='open' ORDER BY due IS NULL, due, created",
            [],
        )?;
        if flag(&b["past"]) {
            rows.extend(self.rows(
                "SELECT * FROM commitments WHERE state<>'open' ORDER BY coalesce(due,updated) DESC LIMIT 500",
                [],
            )?);
        }
        rows.retain(inside);
        let more = rows.len() > 60;
        let list = rows
            .iter()
            .take(60)
            .map(|c| self.told_commitment(c, now))
            .collect::<Result<Vec<_>>>()?;
        let mut out = json!({"commitments":list});
        if more {
            out["note"] = json!("there are more; give a shorter range of dates");
        }
        Ok(out)
    }
    /// Adds one, or changes the one with this `id`. `before` are its reminders in
    /// minutes from `due`, as the app gives them, instead of the times in `remind`.
    pub(super) fn commitment_save(
        &self,
        b: &V,
        before: Option<Vec<i64>>,
        asked: &Asked,
        now: NaiveDateTime,
    ) -> Result<V> {
        fields(b, "id title kind due remind repeat person place done cancel delete").map_err(|_| {
            wrong("fields are id, title, kind, due, remind, repeat, person, place, done, cancel and delete")
        })?;
        if !asked.told {
            return Err(wrong(
                "appointments and tasks are only changed when the user says so",
            ));
        }
        let old = match b["id"].as_str() {
            Some(id) => self.commitment(id)?,
            None => V::Null,
        };
        if let Some(id) = old["id"].as_str() {
            if flag(&b["delete"]) {
                self.commitment_close(id, "deleted", now)?;
                return Ok(json!({"deleted":true}));
            }
            for (key, state) in [("done", "done"), ("cancel", "cancelled")] {
                if flag(&b[key]) {
                    self.commitment_close(id, state, now)?;
                    let row = self.told_commitment(&self.commitment(id)?, now)?;
                    return Ok(json!({"saved":true,"commitment":row}));
                }
            }
        } else if ["done", "cancel", "delete"].iter().any(|k| flag(&b[*k])) {
            return Err(wrong("give the id from commitment_list"));
        }
        let title = match &b["title"] {
            V::Null if !old.is_null() => s(&old["title"]),
            v => short(v, "title", 100)?,
        };
        let kind = b["kind"]
            .as_str()
            .or(old["kind"].as_str())
            .unwrap_or("todo");
        if !["appointment", "todo"].contains(&kind) {
            return Err(wrong("kind is appointment or todo"));
        }
        // An empty text takes a value away.
        let text = |key: &str| -> Result<Option<String>> {
            match &b[key] {
                V::Null => Ok(old[key].as_str().map(str::to_owned)),
                v if s(v).trim().is_empty() => Ok(None),
                v => Ok(Some(short(v, key, 100)?.to_owned())),
            }
        };
        let (person, place, repeat) = (text("person")?, text("place")?, text("repeat")?);
        if repeat.as_deref().is_some_and(|r| !REPEATS.contains(&r)) {
            return Err(wrong(
                "repeat is daily, weekdays, weekly, monthly or yearly",
            ));
        }
        let mut due = text("due")?.map(|t| moment(&t)).transpose()?;
        let mut start = due.map(|(at, _)| at);
        let moved = !b["due"].is_null() || b["repeat"].is_string();
        if let (Some(rule), Some((at, all_day))) = (&repeat, due)
            && moved
        {
            // The rule decides, also for the first one: "weekdays" said on a Saturday.
            let before = if all_day { now - Span::days(1) } else { now };
            let first =
                next(at, rule, all_day, before).ok_or_else(|| wrong("this never happens again"))?;
            due = Some((first, all_day));
        } else if !moved && !old.is_null() {
            start = old["start"]
                .as_str()
                .and_then(|t| moment(t).ok())
                .map(|(at, _)| at);
        }
        if repeat.is_some() && due.is_none() {
            return Err(wrong("something that repeats needs `due`, its first time"));
        }
        if let Some((at, all_day)) = due
            && moved
            && (if all_day {
                at.date() < now.date()
            } else {
                at < now
            })
        {
            return Err(wrong(&format!(
                "due is in the past; now it is {}",
                weekday(&stamp(now))
            )));
        }
        let show = |(at, all_day): (NaiveDateTime, bool)| {
            if all_day {
                at.date().to_string()
            } else {
                stamp(at)
            }
        };
        let was = stored(&old["due"]);
        let offsets: Vec<i64> = match (&b["remind"], due) {
            _ if before.is_some() => before.unwrap_or_default(),
            (V::Array(list), Some((at, _))) => {
                if list.len() > 10 {
                    return Err(wrong("at most 10 reminders"));
                }
                let mut offsets = vec![];
                for r in list {
                    let (ring, day_only) = moment(s(r))?;
                    if day_only || ring <= now && repeat.is_none() {
                        return Err(wrong(&format!(
                            "a reminder is a coming YYYY-MM-DDTHH:MM; now it is {}",
                            stamp(now)
                        )));
                    }
                    // Given for the first time as it was said, or as the rule has it.
                    let from = |due: NaiveDateTime| (ring - due).num_minutes();
                    let given = start.filter(|_| moved).map_or(from(at), from);
                    offsets.push(if given.abs() < from(at).abs() {
                        given
                    } else {
                        from(at)
                    });
                }
                offsets
            }
            (V::Array(list), None) if !list.is_empty() => {
                return Err(wrong(
                    "a reminder needs `due`; use the time of the reminder when there is no other",
                ));
            }
            (V::Null | V::Array(_), None) => vec![],
            // As long before the new time as before the old one.
            (V::Null, Some((_, all_day))) if was.is_some_and(|(_, day)| day == all_day) => {
                serde_json::from_str(s(&old["remind"]))?
            }
            (V::Null, Some((_, true))) => vec![MORNING],
            (V::Null, Some((at, false))) => {
                // Said shortly before, it still rings.
                let minutes = [BEFORE, -10, 0]
                    .into_iter()
                    .find(|m| repeat.is_some() || at + Span::minutes(*m) > now);
                minutes.into_iter().collect()
            }
            _ => return Err(wrong("remind is a list of times")),
        };
        let due_text = due.map(show);
        if old.is_null() {
            let same = self.rows(
                "SELECT * FROM commitments WHERE state='open' AND title=? AND due IS ? AND repeat IS ?",
                params![title, due_text, repeat],
            )?;
            if let Some(same) = same.first() {
                return Ok(
                    json!({"saved":true,"note":"already there","commitment":self.told_commitment(same, now)?}),
                );
            }
        }
        let id = old["id"]
            .as_str()
            .map_or_else(|| format!("c_{}", &uid()[..8]), str::to_owned);
        self.execute(
            "INSERT INTO commitments(id,title,kind,person,place,due,start,repeat,remind,state,message,created,updated)
             VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,'open',?10,?11,?11)
             -- A new time opens one that was over, a new name does not.
             ON CONFLICT(id) DO UPDATE SET title=?2,kind=?3,person=?4,place=?5,due=?6,start=?7,repeat=?8,remind=?9,state=CASE WHEN ?12 THEN 'open' ELSE state END,updated=?11",
            params![id, title, kind, person, place, due_text, start.map(stamp), repeat,
                json!(offsets), asked.messages.last(), super::now(), moved],
        )?;
        self.plan(&id, now)?;
        self.commitments_changed()?;
        let mut out =
            json!({"saved":true,"commitment":self.told_commitment(&self.commitment(&id)?, now)?});
        if let Some((at, _)) = due {
            if items(&out["commitment"]["remind"]).is_empty() {
                out["note"] =
                    json!("nothing will ring for this; say so, or ask for a time to remind at");
            }
            let near = self.rows(
                "SELECT title,due FROM commitments WHERE state='open' AND id<>? AND substr(due,1,10)=? ORDER BY due LIMIT 10",
                params![id, at.date().to_string()],
            )?;
            if !near.is_empty() {
                out["sameDay"] = json!(near);
            }
        }
        Ok(out)
    }
    fn commitments_changed(&self) -> Result<()> {
        self.change("navigation", "space.updated")
    }
    /// `done` with a repeating one is about this time only.
    fn commitment_close(&self, id: &str, state: &str, now: NaiveDateTime) -> Result<()> {
        let c = self.commitment(id)?;
        let again = (state == "done" && c["state"] == "open")
            .then(|| self.following(&c, now))
            .flatten();
        self.settle(id, if state == "done" { DONE } else { "취소됨" })?;
        if let Some(due) = again {
            self.execute(
                "DELETE FROM reminders WHERE commitment=? AND sent IS NULL",
                [id],
            )?;
            self.execute(
                "UPDATE commitments SET due=?,updated=? WHERE id=?",
                params![due, super::now(), id],
            )?;
            self.add_reminders(id, now)?;
        } else if state == "deleted" {
            self.execute("DELETE FROM reminders WHERE commitment=?", [id])?;
            self.execute("DELETE FROM commitments WHERE id=?", [id])?;
        } else {
            self.execute(
                "DELETE FROM reminders WHERE commitment=? AND sent IS NULL",
                [id],
            )?;
            self.execute(
                "UPDATE commitments SET state=?,updated=? WHERE id=?",
                params![state, super::now(), id],
            )?;
        }
        self.commitments_changed()
    }
    /// The time after the stored one, which may still be ahead.
    fn following(&self, c: &V, now: NaiveDateTime) -> Option<String> {
        let (due, all_day) = stored(&c["due"])?;
        let start = c["start"]
            .as_str()
            .and_then(|t| moment(t).ok())
            .map_or(due, |(at, _)| at);
        let after = next(start, c["repeat"].as_str()?, all_day, due.max(now))?;
        Some(if all_day {
            after.date().to_string()
        } else {
            stamp(after)
        })
    }
    /// Reminders in the chat that wait for an answer no longer do.
    fn settle(&self, id: &str, answer: &str) -> Result<()> {
        for r in self.rows(
            "SELECT m.room,m.data FROM reminders r JOIN messages m ON m.id=r.message WHERE r.commitment=?",
            [id],
        )? {
            let mut m: V = serde_json::from_str(s(&r["data"]))?;
            if flag(&m["closed"]) {
                continue;
            }
            m["closed"] = json!(true);
            m["answer"] = json!(answer);
            self.save_message(s(&r["room"]), &m)?;
            self.change(s(&r["room"]), "chat.updated")?;
        }
        Ok(())
    }
    /// The owner pressed a button under a reminder. No AI is asked. Returns what
    /// the message says then.
    pub(super) fn reminder_answered(
        &self,
        about: &V,
        index: usize,
        now: NaiveDateTime,
    ) -> Result<String> {
        let id = s(&about["id"]);
        let Ok(c) = self.commitment(id) else {
            return Ok("지워진 약속이에요".into());
        };
        if index == 0 {
            // A repeating one may already stand at its next time.
            if c["state"] == "open" && (c["repeat"].is_null() || c["due"] == about["due"]) {
                self.commitment_close(id, "done", now)?;
            } else {
                self.execute(
                    "DELETE FROM reminders WHERE commitment=? AND due=? AND sent IS NULL",
                    params![id, s(&about["due"])],
                )?;
            }
            return Ok(DONE.into());
        }
        let at = if index == 1 {
            now + Span::hours(1)
        } else {
            let (rang, _) = moment(s(&about["at"]))?;
            (now.date() + Days::new(1)).and_time(rang.time())
        };
        // An appointment that was over is asked about again.
        self.execute("UPDATE commitments SET state='open' WHERE id=?", [id])?;
        self.remind(id, at, s(&about["due"]))?;
        self.commitments_changed()?;
        Ok(format!("{}에 다시 알려 드려요", spoken(at, false, now)))
    }
    /// Rings what is due. Each round of the hub's clock calls this.
    pub(super) fn ring(&mut self, now: NaiveDateTime) -> Result<bool> {
        if self.c.dev {
            return Ok(false);
        }
        let mut rang = vec![];
        let changed = self.transactionally(|| {
            let due = self.rows(
                "SELECT r.at,r.due occurrence,c.* FROM reminders r JOIN commitments c ON c.id=r.commitment WHERE r.sent IS NULL AND r.at<=? AND c.state='open' ORDER BY r.at",
                [stamp(now)],
            )?;
            for (i, r) in due.iter().enumerate() {
                // Of several that were missed only the last one comes.
                if due[i + 1..].iter().any(|later| later["id"] == r["id"]) {
                    self.execute(
                        "UPDATE reminders SET sent=? WHERE commitment=? AND at=?",
                        params![super::now(), s(&r["id"]), s(&r["at"])],
                    )?;
                    continue;
                }
                let (room, id) = self.ring_one(r, now)?;
                rang.push((room, id));
            }
            let over = self.pass(now)?;
            Ok(over || !due.is_empty())
        })?;
        for (room, id) in rang {
            if self.reaches_phone(&room, true)? {
                let _ = self.wake_phones(push::Signal::Message, json!({"id":id,"read":false}));
            }
        }
        Ok(changed)
    }
    fn ring_one(&self, r: &V, now: NaiveDateTime) -> Result<(String, String)> {
        let (at, _) = moment(s(&r["at"]))?;
        let (due, all_day) = moment(s(&r["occurrence"]))?;
        let late = (now - at).num_minutes() > LATE;
        let mut about = vec![spoken(due, all_day, now)];
        about.extend(
            ["place", "person"]
                .iter()
                .filter_map(|k| r[*k].as_str().map(str::to_owned)),
        );
        if !all_day {
            // The clock may be read some seconds after the full minute.
            let minutes = (due - now).num_seconds().div_euclid(60)
                + i64::from((due - now).num_seconds() % 60 > 0);
            if minutes >= -LATE {
                about.push(left(minutes));
            }
        }
        about.retain(|x| !x.is_empty());
        let mut text = format!(
            "{} {}\n{}",
            if late { "⏰ 늦은 알림:" } else { "⏰" },
            s(&r["title"]),
            about.join(" · ")
        );
        if late {
            text += "\n허브가 쉬고 있어서 제때 알리지 못했어요.";
        }
        // Where it was agreed on, if the owner can still answer there.
        let room: Option<String> = self
            .query_row(
                "SELECT m.room FROM messages m JOIN rooms r ON r.id=m.room WHERE m.id=? AND m.room NOT IN (SELECT id FROM hidden_rooms)",
                [r["message"].as_str().unwrap_or_default()],
                |r| r.get(0),
            )
            .optional()?;
        let room = room
            .filter(|room| {
                !self.c.transcript(room)
                    && !flag(&self.c.channel(room)["readOnly"])
                    && self.reaches_phone(room, true).unwrap_or(false)
            })
            .unwrap_or_else(|| "chat".into());
        let id = uid();
        let time = super::now();
        let m = json!({"id":id,"channelId":room,"author":"engine","timestamp":time,"attachments":[],"reactions":[],"text":text,
            "question":{"key":"reminder","options":ANSWERS,"multi":false,"other":false},
            "reminder":{"id":r["id"],"due":r["occurrence"],"at":r["at"]}});
        // Not the way of the engine's own messages: those end the work in progress.
        let seq = self.execute_insert(&id, &room, &m)?;
        self.execute(
            "UPDATE rooms SET activity=?,version=? WHERE id=?",
            params![seq, uid(), room],
        )?;
        self.execute(
            "UPDATE reminders SET sent=?,message=? WHERE commitment=? AND at=?",
            params![time, id, s(&r["id"]), s(&r["at"])],
        )?;
        if self.reaches_phone(&room, true)? {
            self.emit(
                "phone",
                json!({"channelId":room,"messageId":id,"messageSeq":seq,"question":true}),
            )?;
        }
        self.change(&room, "chat.updated")?;
        Ok((room, id))
    }
    /// A repeating one goes on to its next time. An appointment that is over is
    /// done some hours later. A task stays until the owner says that it is done.
    fn pass(&self, now: NaiveDateTime) -> Result<bool> {
        let mut changed = false;
        for c in self.rows(
            "SELECT * FROM commitments WHERE state='open' AND due<=? AND (repeat IS NOT NULL OR kind='appointment')",
            [stamp(now)],
        )? {
            let (id, Some((due, all_day))) = (s(&c["id"]), stored(&c["due"])) else {
                continue;
            };
            if !c["repeat"].is_null() {
                // The whole day belongs to one without a time.
                if all_day && due.date() >= now.date() {
                    continue;
                }
                let Some(due) = self.following(&c, now) else {
                    continue;
                };
                self.execute("UPDATE commitments SET due=? WHERE id=?", params![due, id])?;
                self.add_reminders(id, now)?;
            } else {
                let over = if all_day { due + Span::days(1) } else { due + Span::hours(3) };
                let waits = self.scalar("SELECT count(*) FROM reminders WHERE commitment=? AND sent IS NULL", [id])?;
                if over > now || waits != 0 {
                    continue;
                }
                self.execute("UPDATE commitments SET state='done',updated=? WHERE id=?", params![super::now(), id])?;
            }
            changed = true;
        }
        if changed {
            self.commitments_changed()?;
        }
        Ok(changed)
    }

    /// `GET /v1/commitments`: all that is open, and the last hundred that are over.
    pub(super) fn commitments(&self, now: NaiveDateTime) -> Result<V> {
        let list = |which: &str| -> Result<Vec<V>> {
            self.rows(
                &format!("SELECT c.*,m.room,m.seq FROM commitments c LEFT JOIN messages m ON m.id=c.message WHERE {which}"),
                [],
            )?
            .iter()
            .map(|c| {
                let mut row = self.commitment_row(c, now)?;
                row["before"] = serde_json::from_str(s(&c["remind"]))?;
                if !c["room"].is_null() {
                    row["at"] = json!({"room":c["room"],"seq":c["seq"]});
                }
                Ok(row)
            })
            .collect()
        };
        Ok(
            json!({"open":list("c.state='open' ORDER BY c.due IS NULL, c.due, c.created")?,
            "past":list("c.state<>'open' ORDER BY coalesce(c.due,c.updated) DESC LIMIT 100")?}),
        )
    }
    /// `POST /v1/commitments`: `save`, `done`, `cancel`, `reopen` or `delete`.
    pub(super) fn change_commitment(&self, b: &V, now: NaiveDateTime) -> Result<V> {
        let mut b = b.clone();
        let action = s(&b["action"]).to_owned();
        let told = Asked {
            told: true,
            messages: vec![],
        };
        b.as_object_mut()
            .ok_or_else(|| fail(400, "invalid input"))?
            .remove("action");
        let minutes = |list: &V| -> Result<Vec<i64>> {
            check(list.is_array() && items(list).len() <= 10, 400)?;
            let year = 366 * 24 * 60;
            items(list)
                .iter()
                .map(|m| {
                    m.as_i64()
                        .filter(|m| m.abs() <= year)
                        .ok_or(fail(400, "invalid minutes"))
                })
                .collect()
        };
        self.transactionally(|| {
            match action.as_str() {
                "save" => {
                    fields(&b, "id title kind due before repeat person place")?;
                    let before = match b.as_object_mut().and_then(|b| b.remove("before")) {
                        None | Some(V::Null) => None,
                        Some(list) => Some(minutes(&list)?),
                    };
                    self.commitment_save(&b, before, &told, now)?;
                }
                "done" | "cancel" | "delete" | "reopen" => {
                    fields(&b, "id")?;
                    let id = label(&b["id"], 100)?;
                    check(
                        self.scalar("SELECT count(*) FROM commitments WHERE id=?", [id])? == 1,
                        404,
                    )?;
                    match action.as_str() {
                        "done" => self.commitment_close(id, "done", now)?,
                        "cancel" => self.commitment_close(id, "cancelled", now)?,
                        "delete" => self.commitment_close(id, "deleted", now)?,
                        _ => {
                            self.execute(
                                "UPDATE commitments SET state='open',updated=? WHERE id=?",
                                params![super::now(), id],
                            )?;
                            self.plan(id, now)?;
                            self.commitments_changed()?;
                        }
                    }
                }
                _ => return Err(fail(400, "unknown action")),
            }
            Ok(json!({"ok":true}))
        })
    }
    /// Tells the app to offer the screen once there is something on it, and how
    /// many are for today or late.
    pub(super) fn offers_commitments(&self) -> Result<V> {
        let any = self.scalar("SELECT EXISTS(SELECT 1 FROM commitments)", [])? != 0;
        if self.c.dev || !any {
            return Ok(V::Null);
        }
        let today = self.scalar(
            "SELECT count(*) FROM commitments WHERE state='open' AND substr(due,1,10)<=?",
            [clock().date().to_string()],
        )?;
        Ok(json!({"today":today}))
    }
}
