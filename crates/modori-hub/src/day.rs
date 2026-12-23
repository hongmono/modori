//! The user's day at a glance, for a briefing. One tool instead of five keeps a
//! planned turn short, and nothing is forgotten when a prompt does not name it.
use super::*;
use chrono::{Datelike, Days, NaiveDate};

/// How many days ahead a birthday is worth a word.
const AHEAD: i64 = 14;

/// Days until the next birthday, for a date of the solar calendar.
fn until(birthday: &str, today: NaiveDate) -> Option<(i64, Option<i32>)> {
    let (year, rest) = match birthday.strip_prefix("--") {
        Some(rest) => (None, rest),
        None => (birthday.get(..4)?.parse::<i32>().ok(), birthday.get(5..)?),
    };
    let (month, day) = rest.split_once('-')?;
    let (month, day): (u32, u32) = (month.parse().ok()?, day.parse().ok()?);
    let next = (0..=8).find_map(|n| {
        let date = NaiveDate::from_ymd_opt(today.year() + n, month, day)?;
        (date >= today).then_some(date)
    })?;
    Some(((next - today).num_days(), year.map(|y| next.year() - y)))
}
/// What the assistant can do by itself, offered once. Each is an ordinary
/// schedule afterwards, which the assistant makes, changes and removes.
const OFFER: &str = "제가 먼저 할 수 있는 일도 있어요. 필요한 걸 골라 주시면 정해 둘게요. 시간이나 내용은 언제든 말로 바꾸면 돼요.";
const OFFERS: [&str; 4] = [
    "매일 아침 8시에 오늘 브리핑",
    "매일 저녁 9시에 하루 어땠는지 물어보기",
    "하루 두 번쯤 먼저 말 걸기",
    "지금은 괜찮아요",
];
impl Store {
    /// Asks once, after the first few messages and not in the middle of a talk.
    pub(super) fn offer(&mut self) -> Result<bool> {
        if !assistant::on(&self.c) || self.c.settings["offers"] == false || !self.builtin_library()
        {
            return Ok(false);
        }
        let done = self.scalar("SELECT count(*) FROM file_state WHERE key='offered'", [])?;
        if done != 0 {
            return Ok(false);
        }
        let owner = self.scalar(
            "SELECT count(*) FROM messages WHERE room='chat' AND json_extract(data,'$.author')='owner'",
            [],
        )?;
        let calm = (chrono::Utc::now() - chrono::Duration::minutes(2))
            .to_rfc3339_opts(SecondsFormat::Millis, true);
        let last = self.scalar(
            "SELECT count(*) FROM (SELECT data FROM messages WHERE room='chat' ORDER BY seq DESC LIMIT 1)
             WHERE json_extract(data,'$.author')='engine' AND json_extract(data,'$.timestamp')<?
             AND (json_extract(data,'$.question') IS NULL OR json_extract(data,'$.answer') IS NOT NULL)",
            [calm],
        )?;
        if owner < 3 || last == 0 {
            return Ok(false);
        }
        self.execute("INSERT INTO file_state VALUES('offered','1')", [])?;
        let (list, problems) = library::load(&self.c);
        if !list.is_empty() || !problems.is_empty() {
            return Ok(false);
        }
        self.command(
            true,
            "chat",
            "ask",
            &json!({"key":uid(),"question":OFFER,"options":OFFERS,"multi":true,"other":true}),
            vec![],
        )?;
        Ok(true)
    }
    pub(super) fn today(&self, b: &V) -> Result<V> {
        fields(b, "")?;
        let now = commitments::clock();
        let today = now.date();
        let tomorrow = today + Days::new(1);
        let mut plans = json!({"overdue":[],"today":[],"tomorrow":[]});
        let list = self.commitment_list(&json!({"to":tomorrow.to_string()}), now)?;
        for c in items(&list["commitments"]) {
            let day = s(&c["due"]).get(..10).unwrap_or_default();
            let key = if flag(&c["overdue"]) || day < today.to_string().as_str() {
                "overdue"
            } else if day == today.to_string() {
                "today"
            } else {
                "tomorrow"
            };
            plans[key]
                .as_array_mut()
                .into_iter()
                .for_each(|l| l.push(c.clone()));
        }
        plans["withoutTime"] = json!(self.scalar(
            "SELECT count(*) FROM commitments WHERE state='open' AND due IS NULL",
            []
        )?);
        let mut birthdays = vec![];
        for r in self.rows(
            "SELECT p.name,p.relation,f.value FROM person_facts f JOIN people p ON p.id=f.person WHERE f.field='birthday' AND f.state='active' AND f.until IS NULL",
            [],
        )? {
            let value = s(&r["value"]);
            if value.starts_with("lunar:") {
                // The hub has no lunar calendar. The AI can tell when that is.
                birthdays.push(json!({"name":r["name"],"relation":r["relation"],"birthday":value}));
            } else if let Some((days, age)) = until(value, today).filter(|(d, _)| *d <= AHEAD) {
                birthdays.push(json!({"name":r["name"],"relation":r["relation"],"birthday":value,"inDays":days,"turns":age}));
            }
        }
        let since = (chrono::Utc::now() - chrono::Duration::days(1))
            .to_rfc3339_opts(SecondsFormat::Millis, true);
        let works = self.rows(
            "SELECT id,title,state,substr(result,1,300) result FROM works WHERE state='working' OR updated>? ORDER BY updated DESC LIMIT 10",
            [since],
        )?;
        let guesses = self.rows(
            "SELECT id,text FROM memories WHERE state='proposed' ORDER BY seq DESC LIMIT 5",
            [],
        )?;
        let mut out = json!({"now":now.format("%Y-%m-%dT%H:%M (%a)").to_string(),"commitments":plans,"birthdays":birthdays,"works":works});
        if !guesses.is_empty() {
            out["notYetConfirmed"] = json!(guesses);
        }
        // What an extension or a program noted for today, such as the weather.
        let noted = self.file_today();
        if noted.as_object().is_some_and(|o| !o.is_empty()) {
            out["noted"] = noted;
        }
        Ok(out)
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn a_birthday_comes_round() {
        let day = |t: &str| NaiveDate::parse_from_str(t, "%Y-%m-%d").unwrap();
        let on = |b: &str, t: &str| until(b, day(t));
        assert_eq!(on("1994-03-04", "2026-03-04"), Some((0, Some(32))));
        assert_eq!(on("--01-02", "2026-12-31"), Some((2, None)));
        assert_eq!(on("2000-02-29", "2026-03-01").unwrap().1, Some(28));
        assert_eq!(on("lunar", "2026-03-01"), None);
    }
}
