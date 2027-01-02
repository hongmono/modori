//! Keeps the chat from telling what it does not know. The model writes the kind
//! of its answer first and a source behind each fact. The hub checks here that
//! the source is there and holds the numbers of the sentence, before the user
//! sees it. What fails is not shown: the user reads that it will be looked up,
//! and the foreman gets the question.
//!
//! It does not find everything. A wrong fact without a number, a day or a word
//! such as "done" passes when the model calls it small talk.
//!
//! Tried on 2026-12-29 with 30 questions whose answer was nowhere and 30 lines of
//! small talk that the rules were not made with: Opus 5.6 and Sonnet 5.6 made up
//! none, and one line of small talk was held back.
use chrono::{Datelike, Local, NaiveDate};
use regex::{Captures, Regex};
use std::collections::{BTreeMap, HashSet};
use std::sync::LazyLock;

/// What the user reads instead of a sentence that failed.
pub const LOOK: &str = "찾아볼게요.";

/// How the chat is told to answer.
pub const RULE: &str = r#"

The first line of every reply that is not a JSON object is its kind alone. The user does not see it.
- `talk`: greetings, sympathy, opinions, ideas, what everybody knows, and what you only repeat from the user's last message. Nothing about the user's plans, people, things or how far something is.
- `fact`: what a source says. Behind each sentence goes its source in brackets, such as [m3] or [s12]. Sources are the numbered lines of <memory>, the `source` of a tool's result, [file] for a file you opened, and [said] for what was said in this conversation or came with the event. Say only what is there. The user does not see the brackets either.
- `look`: you were asked for something that no source tells, that may have changed since, or that has to be done. First write this line and one sentence that you will look or do it, never a result. The user sees it at once. Then call `work_start`, and after it return only {"action":"none"}. When you called it without that sentence, write the line and the sentence after it instead: the user must never be left without an answer.
When you are not entirely sure, it is `look`. A reply without a kind, or a number, day or result without its source, is not shown."#;

static NUMBER: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"\d[\d,]*").unwrap());
static WEEKDAY: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"[월화수목금토일]요일").unwrap());
/// In small talk only these count: "rest for 10 minutes" is no fact.
static DATED: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"\d+월|\d+일|(?:오전|오후|아침|저녁|밤|새벽)\s*\d+시|\d+시|\d[\d,]*\s*(?:만\s*)?원|[월화수목금토일]요일").unwrap()
});
/// What makes a number of days or hours a length instead of a date.
static LENGTH: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"^(?:간|\w*\s*(?:동안|정도|쯤))").unwrap());
static DONE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(
        r"끝났|끝냈|완료|마쳤|보냈|올렸|배포했|예약했|처리했|확인했|저장했|등록했|잘 됐|성공했",
    )
    .unwrap()
});
static SOURCE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"\s*\[((?:m\d+|s\d+|said|file)(?:\s*,\s*(?:m\d+|s\d+|said|file))*)\]").unwrap()
});
static DATE: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2}))?").unwrap());
static CLOCK: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"\b(\d{1,2}):(\d{2})\b").unwrap());
static MONTH_DAY: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"(\d{1,2})월\s*(\d{1,2})일").unwrap());
/// A date as it is written: the whole of it, its month or its day alone.
static WRITTEN: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(concat!(
        r"(?:(?<y1>\d{4})년\s*)?(?<m1>\d{1,2})월\s*(?<d1>\d{1,2})일",
        r"|(?<y2>\d{4})-(?<m2>\d{2})-(?<d2>\d{2})",
        r"|(?<m3>\d{1,2})/(?<d3>\d{1,2})\s*\([월화수목금토일]\)",
        r"|(?<y4>\d{4})년(?:\s*(?<m4>\d{1,2})월)?",
        r"|(?<m5>\d{1,2})월",
        r"|(?:(?<from>\d{1,2})\s*[~-]\s*)?(?<d6>\d{1,2})일",
    ))
    .unwrap()
});
/// What makes a day alone a number of days, such as "3일 전" and "3일 걸려요".
static COUNTED: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^(?:간|째|치|씩|\s*(?:동안|정도|쯤|전(?:\W|에|까|부|이|$)|후|뒤|안에|안으|내로|내에|이내|만에|만이|남았|남은|남아|걸려|걸리|걸렸|걸릴|더|연속|내내))").unwrap()
});
static LISTED: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"^\s*\d+[.)]\s*$").unwrap());
static LIST: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"^\s*\d+[.)]\s+").unwrap());

/// What the chat can know: its sources by name.
#[derive(Clone, Default)]
pub struct Sources {
    pub by: BTreeMap<String, String>,
    /// What was said in the conversation, and the event that is answered.
    pub said: String,
    /// A tool of the hub did something in this turn, so "done" may be true.
    pub did: bool,
}
/// How a reply is read.
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Mode {
    /// The answer to the user.
    Answer,
    /// It passes on a report. The report is its only source and needs no brackets.
    Report,
}
#[derive(Debug, PartialEq)]
pub struct Judged {
    pub text: String,
    /// Something has to be looked up: the model said so, or a sentence failed.
    pub look: bool,
    /// A sentence failed.
    pub failed: bool,
}

/// The numbers and weekdays of a text, with what follows from its dates.
fn known(text: &str, today: NaiveDate) -> HashSet<String> {
    let mut out: HashSet<String> = numbers(text).collect();
    out.extend(WEEKDAY.find_iter(text).map(|m| m.as_str().to_owned()));
    let hour = |h: &str| {
        h.parse::<u32>()
            .ok()
            .map(|h| ((h + 11) % 12 + 1).to_string())
    };
    for c in DATE.captures_iter(text) {
        let part = |i: usize| c.get(i).map_or("", |m| m.as_str());
        if let (Ok(y), Ok(m), Ok(d)) = (part(1).parse(), part(2).parse(), part(3).parse())
            && let Some(day) = NaiveDate::from_ymd_opt(y, m, d)
        {
            out.insert(weekday(day));
        }
        out.extend(hour(part(4)));
    }
    out.extend(CLOCK.captures_iter(text).filter_map(|c| hour(&c[1])));
    for c in MONTH_DAY.captures_iter(text) {
        let (Ok(m), Ok(d)) = (c[1].parse(), c[2].parse()) else {
            continue;
        };
        // Without a year it is the one closest to now.
        let near = (-1..=1)
            .filter_map(|y| NaiveDate::from_ymd_opt(today.year() + y, m, d))
            .min_by_key(|day| (*day - today).num_days().abs());
        out.extend(near.map(weekday));
    }
    out
}
fn weekday(day: NaiveDate) -> String {
    let name =
        ["월", "화", "수", "목", "금", "토", "일"][day.weekday().num_days_from_monday() as usize];
    format!("{name}요일")
}
/// Today and the days beside it, which everybody can work out.
fn beside(today: NaiveDate) -> Vec<NaiveDate> {
    [today.pred_opt(), Some(today), today.succ_opt()]
        .into_iter()
        .flatten()
        .collect()
}
/// The text without the dates of these days. They need no source, and only as
/// dates: on the 2nd the 3rd is known, but not a meeting at three.
fn undated(text: &str, days: &[NaiveDate]) -> String {
    WRITTEN
        .replace_all(text, |c: &Captures| {
            let whole = c.get(0).unwrap();
            let part = |names: &[&str]| {
                let found = names.iter().find_map(|n| c.name(n));
                found.and_then(|m| m.as_str().parse::<u32>().ok())
            };
            let year = part(&["y1", "y2", "y4"]);
            let month = part(&["m1", "m2", "m3", "m4", "m5"]);
            let holds = |day: Option<u32>| {
                days.iter().any(|x| {
                    year.is_none_or(|y| x.year() as u32 == y)
                        && month.is_none_or(|m| x.month() == m)
                        && day.is_none_or(|d| x.day() == d)
                })
            };
            let length = c.name("d6").is_some() && COUNTED.is_match(&text[whole.end()..]);
            match !length && holds(part(&["d1", "d2", "d3", "d6"])) && holds(part(&["from"])) {
                true => " ".into(),
                false => whole.as_str().to_owned(),
            }
        })
        .into_owned()
}
/// Without separators and leading zeros, so that 09 is 9 and 45,000 is 45000.
fn numbers(text: &str) -> impl Iterator<Item = String> + '_ {
    NUMBER.find_iter(text).map(|m| {
        let all = m.as_str().replace(',', "");
        let short = all.trim_start_matches('0');
        if short.is_empty() {
            "0".into()
        } else {
            short.to_owned()
        }
    })
}
fn claims(text: &str, all: bool) -> Vec<String> {
    let of = |text: &str| -> Vec<String> {
        numbers(text)
            .chain(WEEKDAY.find_iter(text).map(|m| m.as_str().to_owned()))
            .collect()
    };
    if all {
        return of(text);
    }
    DATED
        .find_iter(text)
        .filter(|m| {
            let days = m.as_str().ends_with(['일', '시']) && !m.as_str().ends_with("요일");
            !(days && LENGTH.is_match(&text[m.end()..]))
        })
        .flat_map(|m| of(m.as_str()))
        .collect()
}
/// The sentences of a text with what separates them. `end` is false while more
/// may come: then the last one is left out until it is certain that it is over.
fn sentences(text: &str, end: bool) -> Vec<&str> {
    let mut out = vec![];
    let mut start = 0;
    let chars: Vec<(usize, char)> = text.char_indices().collect();
    let mut i = 0;
    while i < chars.len() {
        let (at, c) = chars[i];
        i += 1;
        let line = c == '\n';
        if !line && !matches!(c, '.' | '!' | '?' | '…') {
            continue;
        }
        let mut next = i;
        if !line {
            while next < chars.len() && matches!(chars[next].1, '.' | '!' | '?' | '…') {
                next += 1;
            }
            // "3.14" and "1. first" go on.
            let after = chars.get(next).map(|c| c.1);
            if after.is_some_and(|c| !c.is_whitespace()) || LISTED.is_match(&text[start..=at]) {
                continue;
            }
        }
        while next < chars.len() && chars[next].1.is_whitespace() {
            next += 1;
        }
        // The source of a sentence can come after its full stop.
        if chars.get(next).is_some_and(|c| c.1 == '[') {
            match text[chars[next].0..].find(']') {
                Some(close) => {
                    let to = chars[next].0 + close + 1;
                    next = chars.partition_point(|c| c.0 < to);
                    while next < chars.len() && chars[next].1.is_whitespace() {
                        next += 1;
                    }
                }
                None if end => (),
                None => return out,
            }
        }
        if next == chars.len() && !end {
            return out;
        }
        let stop = chars.get(next).map_or(text.len(), |c| c.0);
        out.push(&text[start..stop]);
        start = stop;
        i = next;
    }
    if end && start < text.len() {
        out.push(&text[start..]);
    }
    out
}
/// The kind of the reply and its text. Nothing before the first line is whole.
fn kind(raw: &str, end: bool) -> Option<(&str, &str)> {
    let raw = raw.trim_start();
    let (head, body) = match raw.split_once('\n') {
        Some(v) => v,
        None if end => (raw, ""),
        None => return None,
    };
    let head = head.trim().trim_matches(['*', '`', ':']);
    let found = ["talk", "fact", "look"]
        .into_iter()
        .find(|k| head.eq_ignore_ascii_case(k));
    // Without one it is read as facts, which need the most.
    Some(found.map_or(("fact", raw), |k| (k, body)))
}
/// What of a reply the user may see. `end` is false while it is still written:
/// then only sentences that are whole come back.
pub fn judge(raw: &str, end: bool, sources: &Sources, mode: Mode) -> Judged {
    judge_on(Local::now().date_naive(), raw, end, sources, mode)
}
fn judge_on(today: NaiveDate, raw: &str, end: bool, sources: &Sources, mode: Mode) -> Judged {
    let mut out = Judged {
        text: String::new(),
        look: false,
        failed: false,
    };
    let Some((kind, body)) = kind(raw, end) else {
        return out;
    };
    out.look = kind == "look" && mode == Mode::Answer;
    let strict = kind == "fact" && mode == Mode::Answer;
    let days = beside(today);
    let mut said = known(&sources.said, today);
    said.extend(days.iter().copied().map(weekday));
    // Sentences without a source that wait for one that has it.
    let mut held = String::new();
    let mut sourced = false;
    for sentence in sentences(body, end) {
        let ids: Vec<String> = SOURCE
            .captures_iter(sentence)
            .flat_map(|c| {
                c[1].split(',')
                    .map(|x| x.trim().to_owned())
                    .collect::<Vec<_>>()
            })
            .collect();
        let plain = SOURCE.replace_all(sentence, "").into_owned();
        let bare = LIST.replace(&plain, "").into_owned();
        let texts: Option<Vec<&str>> = ids
            .iter()
            .filter(|id| *id != "said")
            .map(|id| sources.by.get(id).map(String::as_str))
            .collect();
        let mut have = said.clone();
        if bare.contains("지금") {
            have.extend(known(&Local::now().format("%H:%M").to_string(), today));
        }
        for text in texts.iter().flatten() {
            have.extend(known(text, today));
        }
        let wanted = claims(
            &undated(&bare, &days),
            strict || !ids.is_empty() || mode == Mode::Report,
        );
        let numbers = wanted.iter().all(|c| have.contains(c));
        let done = !DONE.is_match(&bare)
            || !ids.is_empty()
            || sources.did
            || mode == Mode::Report
            || DONE.is_match(&sources.said);
        if texts.is_none() || !numbers || !done {
            out.failed = true;
            break;
        }
        if strict && ids.is_empty() && !sourced && bare.trim().chars().count() > 15 {
            held += &plain;
            continue;
        }
        sourced |= !ids.is_empty();
        out.text += &std::mem::take(&mut held);
        out.text += &plain;
    }
    out.failed |= end && !held.is_empty();
    if mode == Mode::Answer && (out.failed || end && out.look && out.text.trim().is_empty()) {
        out.look = true;
        let before = out.text.trim_end();
        out.text = match before.is_empty() {
            true => LOOK.into(),
            false => format!("{before} {LOOK}"),
        };
    }
    out.text = out.text.trim().to_owned();
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    fn sources() -> Sources {
        Sources {
            by: [
                ("m1", "치과 예약은 1월 6일 오후 3시, 강남역 앞 밝은치과다."),
                ("m2", "고양이 이름은 보리이고 7살이다."),
                (
                    "s1",
                    r#"{"title":"회의","due":"2027-01-04T15:30","price":"45000"}"#,
                ),
            ]
            .map(|(k, v)| (k.to_owned(), v.to_owned()))
            .into(),
            said: "점심에 2만원 썼어".into(),
            did: false,
        }
    }
    fn day(text: &str) -> NaiveDate {
        text.parse().unwrap()
    }
    fn answer_on(today: NaiveDate, raw: &str) -> Judged {
        judge_on(today, raw, true, &sources(), Mode::Answer)
    }
    fn answer(raw: &str) -> Judged {
        answer_on(day("2026-12-29"), raw)
    }
    /// Every day of two years, so that no month, its end or a leap day is left out.
    fn every_day() -> impl Iterator<Item = NaiveDate> {
        day("2027-01-01").iter_days().take(731)
    }
    #[test]
    fn a_fact_needs_a_source_that_holds_its_numbers() {
        let good = answer("fact\n치과는 1월 6일 오후 3시예요. [m1] 보리는 7살이에요 [m2].");
        assert_eq!(good.text, "치과는 1월 6일 오후 3시예요. 보리는 7살이에요.");
        assert!(!good.look && !good.failed);
        for bad in [
            "fact\n치과는 1월 7일이에요. [m1]",
            "fact\n보리는 연어 맛 사료를 아주 좋아하는 고양이예요.",
            "fact\n보리는 7살이에요. [m9]",
            "fact\n치과는 3시예요. [m2]",
            "치과 전화번호는 1234예요.",
        ] {
            let v = answer(bad);
            assert_eq!((v.text.as_str(), v.look), (LOOK, true), "{bad}");
        }
    }
    #[test]
    fn the_calendar_speaks_only_for_dates_on_every_day() {
        for today in every_day() {
            for bad in [
                "fact\n치과는 3시예요. [m2]",
                "look\n3시에 온 메일이 있어요.",
                "talk\n회의는 5시예요.",
                "fact\n보리는 9살이에요. [m2]",
                "fact\n메일이 31개 왔어요. [m2]",
                "fact\n값은 2,027원이에요. [m2]",
                "fact\n1일 전에 왔어요. [m2]",
                "fact\n28일 남았어요. [m2]",
            ] {
                let v = answer_on(today, bad);
                assert!(v.look && v.text == LOOK, "{today} {bad} {v:?}");
            }
            for (n, name) in ["어제", "오늘", "내일"].into_iter().enumerate() {
                let d = beside(today)[n];
                let (y, m, date, week) = (d.year(), d.month(), d.day(), weekday(d));
                for good in [
                    format!("{name}은 {y}년 {m}월 {date}일 {week}이에요."),
                    format!("{name}은 {m}월 {date}일이에요."),
                    format!("{name}은 {date}일이에요."),
                    format!("{name}은 {d}이에요."),
                    format!("{name}은 {m}/{date}({})이에요.", &week[..3]),
                    format!("{name}은 {y}년 {m}월이에요."),
                ] {
                    for kind in ["talk", "fact"] {
                        let source = if kind == "fact" { " [said]" } else { "" };
                        let v = answer_on(today, &format!("{kind}\n{good}{source}"));
                        assert!(!v.failed && v.text == good, "{today} {good} {v:?}");
                    }
                }
                // Right as a date, and still nothing for the hour behind it.
                let v = answer_on(today, &format!("talk\n{m}월 {date}일 5시에 봐요."));
                assert!(v.failed, "{today} {v:?}");
            }
        }
    }
    #[test]
    fn a_date_is_known_as_a_whole() {
        let on = |today: &str, text: &str| !answer_on(day(today), &format!("talk\n{text}")).failed;
        assert!(on("2026-12-31", "내일은 2027년 1월 1일 금요일이에요."));
        assert!(on("2027-01-01", "어제는 2026년 12월 31일이었어요."));
        assert!(on("2027-02-28", "내일은 3월 1일이에요."));
        assert!(on("2028-02-28", "내일은 2월 29일이에요."));
        assert!(on("2027-01-02", "1월 2~3일은 주말이에요."));
        assert!(!on("2026-12-31", "12월 1일이에요."));
        assert!(!on("2027-01-01", "2027년 12월 31일이에요."));
        assert!(!on("2028-02-28", "3월 1일이에요."));
        assert!(!on("2027-01-02", "1월 2~9일이에요."));
        // What a source holds counts as before, also on the same numbers.
        assert!(!answer_on(day("2027-01-02"), "fact\n치과는 3시예요. [m1]").failed);
    }
    #[test]
    fn dates_of_the_machine_are_read_as_people_say_them() {
        let v = answer("fact\n회의는 1월 4일 월요일 오후 3시 30분이고 45,000원이에요. [s1]");
        assert!(!v.failed, "{v:?}");
    }
    #[test]
    fn small_talk_is_free_until_it_claims_something() {
        for good in [
            "talk\n10분만 쉬세요. 물은 100도에서 끓어요!",
            "talk\n점심에 2만원이면 괜찮죠.",
            "talk\n3일 정도면 익숙해질 거예요.",
            "talk\n계란은 7분 삶아 보세요 😊",
        ] {
            let v = answer(good);
            assert!(!v.look, "{good} {v:?}");
        }
        for bad in [
            "talk\n회의는 5시예요.",
            "talk\n메일은 제가 보냈어요.",
            "talk\n목요일에 만나기로 하셨죠.",
        ] {
            // Yesterday, today and tomorrow are known, and on this Saturday none is a Thursday.
            assert!(answer_on(day("2027-01-02"), bad).failed, "{bad}");
        }
        let v = judge(
            "talk\n저장했어요.",
            true,
            &Sources {
                did: true,
                ..sources()
            },
            Mode::Answer,
        );
        assert!(!v.failed);
    }
    #[test]
    fn looking_keeps_its_own_words() {
        let v = answer("look\n메일함을 볼게요, 잠시만요.");
        assert_eq!(
            (v.text.as_str(), v.look, v.failed),
            ("메일함을 볼게요, 잠시만요.", true, false)
        );
        assert_eq!(answer("look").text, LOOK);
        assert_eq!(answer("look\n3시에 온 메일이 있어요.").text, LOOK);
    }
    #[test]
    fn only_whole_sentences_are_shown_while_it_is_written() {
        let raw = "fact\n치과는 1월 6일이에요. [m1] 보리는 7살이에요. [m2]";
        let mut last = String::new();
        for (at, _) in raw.char_indices() {
            let v = judge(&raw[..at], false, &sources(), Mode::Answer);
            assert!(!v.failed, "{}", &raw[..at]);
            assert!(v.text.starts_with(&last), "{last} -> {}", v.text);
            assert!(!v.text.contains('[') && !v.text.contains("fact"));
            last = v.text;
        }
        assert_eq!(last, "치과는 1월 6일이에요.");
    }
    #[test]
    fn a_report_keeps_the_numbers_it_got() {
        let sources = Sources {
            said: "194.4GB가 남았어요. 1. 정리 2. 백업".into(),
            ..Default::default()
        };
        let v = judge(
            "fact\n194.4GB 남았어요 [said]\n1. 정리\n2. 백업",
            true,
            &sources,
            Mode::Report,
        );
        assert_eq!(
            (v.text.as_str(), v.failed),
            ("194.4GB 남았어요\n1. 정리\n2. 백업", false)
        );
        assert!(judge("194.6GB 남았어요", true, &sources, Mode::Report).failed);
    }
}
