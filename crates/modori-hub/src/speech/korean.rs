//! Turns Korean text into the tokens of PulipTTS.
//!
//! A port of `examples/korean_g2p.py` from PulipTTS (Apache-2.0), with the same rules
//! and words. Changes: counts of three digits and more, such as `100개`, are read whole,
//! and `10개월` is read as months.
use fancy_regex::{Captures, Regex};
use serde::Deserialize;
use std::{collections::HashMap, sync::LazyLock};

#[derive(Deserialize)]
struct Words {
    acronyms: HashMap<String, String>,
    loanwords: HashMap<String, String>,
    letters: HashMap<String, String>,
}
static WORDS: LazyLock<Words> =
    LazyLock::new(|| serde_json::from_str(include_str!("words.json")).expect("words"));

const BOS: i32 = 1;
const EOS: i32 = 2;
const SPACE: i32 = 3;
/// The marks have the numbers from 5.
const MARKS: &str = ",.?!;:\"'()—…";
/// First consonants without the silent ㅇ, then vowels, then final consonants.
const JAMO: i32 = 76;
const SILENT: usize = 11;

const DIGITS: [&str; 10] = ["영", "일", "이", "삼", "사", "오", "육", "칠", "팔", "구"];
const TENS: [&str; 10] = [
    "", "열", "스물", "서른", "마흔", "쉰", "예순", "일흔", "여든", "아흔",
];
const ONES: [&str; 10] = [
    "", "한", "두", "세", "네", "다섯", "여섯", "일곱", "여덟", "아홉",
];

fn digit(c: char) -> usize {
    c as usize - '0' as usize
}

fn digits(s: &str) -> String {
    s.chars().map(|c| DIGITS[digit(c)]).collect()
}

fn sino(num: &str) -> String {
    let clean = num.replace(',', "");
    let clean = clean.trim_start_matches('0');
    if clean.is_empty() {
        return "영".into();
    }
    if clean.len() > 16 {
        return digits(clean);
    }
    let mut parts = vec![];
    let bytes = clean.as_bytes();
    for (at, group) in bytes.rchunks(4).enumerate().rev() {
        let mut out = String::new();
        for (i, c) in group.iter().enumerate() {
            let (d, place) = ((c - b'0') as usize, group.len() - 1 - i);
            if d > 0 {
                if d > 1 || place == 0 {
                    out += DIGITS[d];
                }
                out += ["", "십", "백", "천"][place];
            }
        }
        if !out.is_empty() {
            if at == 1 && group == b"1" {
                out.clear();
            }
            parts.push(out + ["", "만", "억", "조"][at]);
        }
    }
    parts.join(" ")
}

fn native(n: usize) -> String {
    match n {
        20 => "스무".into(),
        1..=99 => format!("{}{}", TENS[n / 10], ONES[n % 10]),
        _ => sino(&n.to_string()),
    }
}

fn number(s: &str) -> String {
    match s.split_once('.') {
        Some((whole, rest)) => format!("{} 점 {}", sino(whole), digits(rest)),
        None => sino(s),
    }
}

fn phone(s: &str) -> String {
    digits(s).replace('영', "공")
}

fn english(word: &str) -> String {
    let w = &*WORDS;
    let (upper, lower) = (word.to_ascii_uppercase(), word.to_ascii_lowercase());
    if let Some(v) = w.acronyms.get(&upper).or_else(|| w.loanwords.get(&lower)) {
        return v.clone();
    }
    // friends
    if lower.len() > 3
        && let Some(base) = lower.strip_suffix('s').and_then(|v| w.loanwords.get(v))
    {
        let last = base.chars().last().unwrap_or(' ');
        if "스즈츠치쉬트크프".contains(last) {
            return base.clone();
        }
        let hard = split(last).is_some_and(|s| matches!(s[2], 1 | 17 | 19 | 24 | 25 | 26));
        return format!("{base}{}", if hard { "스" } else { "즈" });
    }
    upper
        .chars()
        .filter_map(|c| w.letters.get(c.encode_utf8(&mut [0; 4]) as &str))
        .map(String::as_str)
        .collect()
}

type Say = Box<dyn Fn(&Captures) -> String + Send + Sync>;

/// The order of the rules matters.
static RULES: LazyLock<Vec<(Regex, Say)>> = LazyLock::new(|| {
    const NUM: &str = r"([0-9][0-9,]*(?:\.[0-9]+)?)";
    let mut rules: Vec<(Regex, Say)> = vec![];
    let mut say = |pattern: &str, f: Say| rules.push((Regex::new(pattern).expect(pattern), f));
    fn to(text: &'static str) -> Say {
        Box::new(move |_| text.into())
    }
    say("[‘’‚‛`´]", to("'"));
    say("[“”„‟«»]", to("\""));
    say(r"[–—―]|\s*[()]\s*", to(", "));
    say(
        &format!(r"{NUM}\s*[~〜]\s*{NUM}"),
        Box::new(|m| format!("{}에서 {}", &m[1], &m[2])),
    );
    say("[~〜]", to(" "));
    say(r"\s+", to(" "));
    say(r"^ | $", to(""));
    say(
        r"(?<![A-Za-z0-9_])(0[0-9]{1,2})-([0-9]{3,4})-([0-9]{4})(?![A-Za-z0-9_])",
        Box::new(|m| format!("{} {} {}", phone(&m[1]), phone(&m[2]), phone(&m[3]))),
    );
    say(
        r"([0-9]+)\s*/\s*([0-9]+)",
        Box::new(|m| format!("{} 분의 {}", sino(&m[2]), sino(&m[1]))),
    );
    say(
        r"([0-9]{1,2}):([0-9]{2})(?=\s|$|[.,!?가-힣])",
        Box::new(|m| {
            let (h, min): (usize, usize) = (m[1].parse().unwrap(), m[2].parse().unwrap());
            if min >= 60 || h > 24 {
                return format!("{} 대 {}", sino(&m[1]), sino(&m[2]));
            }
            let hour = if h == 0 { "영".into() } else { native(h) };
            match min {
                0 => format!("{hour} 시"),
                _ => format!("{hour} 시 {} 분", sino(&m[2])),
            }
        }),
    );
    say(
        r"([0-9]{1,2})\s*월",
        Box::new(|m| match m[1].parse().unwrap() {
            6 => "유월".into(),
            10 => "시월".into(),
            n => format!("{}월", sino(&usize::to_string(&n))),
        }),
    );
    say(
        r"(?<![0-9,.])([0-9]{1,2})\s*(시|개(?!월)|명|잔|병|권|마리|장|살|달|곳|가지|그릇|조각|송이|자루|켤레|채|곡|편)",
        Box::new(|m| format!("{} {}", native(m[1].parse().unwrap()), &m[2])),
    );
    say(
        &format!(r"([₩$€¥])\s*{NUM}"),
        Box::new(|m| {
            let money = match &m[1] {
                "₩" => "원",
                "$" => "달러",
                "€" => "유로",
                _ => "엔",
            };
            format!("{} {money}", number(&m[2]))
        }),
    );
    say(
        &format!(r"{NUM}\s*(?:℃|°C|°)"),
        Box::new(|m| format!("{} 도", number(&m[1]))),
    );
    for (unit, spoken) in [
        ("원", " 원"),
        ("점", " 점"),
        ("분", " 분"),
        ("초", " 초"),
        ("일", "일"),
        ("년", " 년"),
        ("도", " 도"),
        ("층", " 층"),
        ("호", " 호"),
        ("배", " 배"),
        ("번", " 번"),
        ("회", " 회"),
        ("위", " 위"),
        ("등", " 등"),
        ("세", " 세"),
        ("MB", " 메가바이트"),
        ("GB", " 기가바이트"),
        ("KB", " 킬로바이트"),
        ("TB", " 테라바이트"),
        ("ms", " 밀리초"),
        ("Hz", " 헤르츠"),
        ("kHz", " 킬로헤르츠"),
        ("MHz", " 메가헤르츠"),
        ("GHz", " 기가헤르츠"),
        ("dB", " 데시벨"),
        ("cm", " 센티미터"),
        ("mm", " 밀리미터"),
        ("km", " 킬로미터"),
        ("m[lL]", " 밀리리터"),
        ("kg", " 킬로그램"),
        ("mg", " 밀리그램"),
        ("kV", " 킬로볼트"),
        ("m", " 미터"),
        ("g", " 그램"),
        ("L", " 리터"),
    ] {
        say(
            &format!(r"{NUM}\s*{unit}(?![a-zA-Z])"),
            Box::new(move |m| number(&m[1]) + spoken),
        );
    }
    say(
        &format!(r"{NUM}\s*%"),
        Box::new(|m| format!("{} 퍼센트", number(&m[1]))),
    );
    say(
        r"([0-9][0-9,]*)\.([0-9]+)",
        Box::new(|m| format!("{} 점 {}", sino(&m[1]), digits(&m[2]))),
    );
    say(r"(?<![0-9])1\s*\+\s*1(?![0-9])", to("원 플러스 원"));
    say(r"(?<![0-9])2\s*\+\s*1(?![0-9])", to("투 플러스 원"));
    say(
        r"([0-9][0-9,]*)\s*\+\s*([0-9][0-9,]*)",
        Box::new(|m| format!("{} 더하기 {}", sino(&m[1]), sino(&m[2]))),
    );
    say(
        r"([0-9][0-9,]*)\s*×\s*([0-9][0-9,]*)",
        Box::new(|m| format!("{} 곱하기 {}", sino(&m[1]), sino(&m[2]))),
    );
    say(r"\+", to(" 플러스 "));
    say("&", to(" 앤 "));
    say("=", to(" 는 "));
    say("[A-Za-z][A-Za-z0-9]*", Box::new(|m| english(&m[0])));
    say("[0-9][0-9,]*", Box::new(|m| sino(&m[0])));
    say(r",\s*(?=[.,!?]|$)", to(""));
    say(r"([!?])\.", Box::new(|m| m[1].into()));
    say(r"(?:,\s*){2,}", to(", "));
    say(r"^\s*,\s*", to(""));
    say(r"\s+,", to(","));
    // What people type for a word in a chat.
    for (short, spoken) in [
        ("ㄱㅅ", " 감사 "),
        ("ㅈㅅ", " 죄송 "),
        ("ㅊㅋ", " 추카 "),
        ("ㅎㅇ", " 하이 "),
        ("ㅂㅂ", " 바이바이 "),
        ("ㅃㅃ", " 바이바이 "),
        ("ㅇㅇ", " 응 "),
        ("ㄴㄴ", " 노노 "),
        ("ㅇㅈ", " 인정 "),
        ("ㄱㅊ", " 갠춘 "),
        ("ㅁㄹ", " 몰라 "),
        ("ㄱㄷ", " 기다려 "),
        ("ㄷ{2,}", " 덜덜 "),
        ("ㅋ{3,}", " 크크크 "),
        ("ㅋㅋ", " 크크 "),
        ("ㅋ", " 크 "),
        ("ㅎ{2,}", " 흐흐 "),
        ("ㅎ", " 흐 "),
        ("ㅠ{2,}", " 유유 "),
        ("ㅠ", " 유 "),
        ("ㅜ{2,}", " 우우 "),
        ("ㅜ", " 우 "),
    ] {
        say(short, to(spoken));
    }
    say(r"\s+([,.?!;:])", Box::new(|m| m[1].into()));
    say(r"\s+", to(" "));
    for (word, spoken) in [
        ("풀잎", "풀립"),
        ("나뭇잎", "나문닙"),
        ("깻잎", "깬닙"),
        ("색연필", "생년필"),
        ("한여름", "한녀름"),
        ("맑고", "말꼬"),
        ("읽고", "일꼬"),
        ("맑게", "말께"),
        ("읽게", "일께"),
    ] {
        say(word, to(spoken));
    }
    say(r#"[^가-힣\s,.?!;:'"()—…]"#, to(" "));
    say(r"\s+", to(" "));
    say(r"^ | $", to(""));
    rules
});

/// Writes numbers, signs and English as the Korean words that are said.
fn normalize(raw: &str) -> String {
    RULES.iter().fold(raw.to_owned(), |text, (rule, say)| {
        rule.replace_all(&text, |m: &Captures| say(m)).into_owned()
    })
}

type Syllable = [usize; 3];

fn split(c: char) -> Option<Syllable> {
    let n = (c as usize).checked_sub(0xac00)?;
    (n <= 11171).then_some([n / 588, n % 588 / 28, n % 28])
}

/// The one sound that remains of two final consonants.
fn single(j: usize) -> usize {
    match j {
        3 | 9 => 1,
        5 | 6 => 4,
        10 => 16,
        11..=13 | 15 => 8,
        14 | 18 => 17,
        _ => j,
    }
}

fn neutral(j: usize) -> usize {
    match j {
        2 | 24 => 1,
        19 | 20 | 22 | 23 | 25 | 27 => 7,
        26 => 17,
        _ => j,
    }
}

/// The final consonant that stays and the first consonant that moves on.
fn carry(j: usize) -> Option<(usize, usize)> {
    Some(match j {
        3 => (1, 10),
        5 => (4, 12),
        6 => (4, 11),
        9 => (8, 0),
        10 => (8, 6),
        11 => (8, 7),
        12 => (8, 10),
        13 => (8, 16),
        14 => (8, 17),
        15 => (8, 11),
        18 => (17, 10),
        1 => (0, 0),
        2 => (0, 1),
        4 => (0, 2),
        7 => (0, 3),
        8 => (0, 5),
        16 => (0, 6),
        17 => (0, 7),
        19 => (0, 9),
        20 => (0, 10),
        22 => (0, 12),
        23 => (0, 14),
        24 => (0, 15),
        25 => (0, 16),
        26 => (0, 17),
        27 => (0, 18),
        _ => return None,
    })
}

/// What two neighbouring syllables do to each other.
fn meet(cur: &mut Syllable, next: &mut Syllable) {
    let (j, c, v) = (cur[2], next[0], next[1]);
    if matches!(j, 7 | 13 | 25) && c == 11 && matches!(v, 6 | 20) {
        next[0] = if j == 7 { 12 } else { 14 };
        cur[2] = if j == 13 { 8 } else { 0 };
        return;
    }
    if matches!(j, 6 | 15 | 27) {
        if c == 11 {
            cur[2] = 0;
            match j {
                6 => next[0] = 2,
                15 => next[0] = 5,
                _ => (),
            }
            return;
        }
        let strong = match c {
            0 => 15,
            3 => 16,
            7 => 17,
            12 => 14,
            9 => 10,
            _ => 0,
        };
        if strong > 0 {
            next[0] = strong;
            cur[2] = match j {
                6 => 4,
                15 => 8,
                _ => 0,
            };
            return;
        }
    }
    if c == 18 {
        let strong = match single(j) {
            1 | 2 | 24 => 15,
            7 | 19 | 20 | 22 | 23 | 25 => 16,
            17 | 26 => 17,
            _ => 0,
        };
        if strong > 0 {
            cur[2] = 0;
            next[0] = strong;
            return;
        }
    }
    if c == 11
        && let Some((stays, moves)) = carry(j)
    {
        cur[2] = stays;
        next[0] = moves;
        return;
    }
    let j = neutral(single(j));
    cur[2] = j;
    let nasal = |j| match j {
        1 => 21,
        7 => 4,
        17 => 16,
        _ => j,
    };
    match (j, c) {
        (1 | 7 | 17, 2 | 6) => cur[2] = nasal(j),
        (4, 5) => cur[2] = 8,
        (8, 2) => next[0] = 5,
        (1 | 16 | 17 | 21, 5) => {
            next[0] = 2;
            cur[2] = nasal(j);
        }
        (1 | 7 | 17, 0 | 3 | 7 | 9 | 12) => next[0] = c + 1,
        _ => (),
    }
}

/// The syllables as they sound. Anything else stays and separates words.
fn pronounce(text: &str) -> Vec<(char, Option<Syllable>)> {
    let mut all: Vec<_> = text.chars().map(|c| (c, split(c))).collect();
    for i in 0..all.len() {
        let Some(mut cur) = all[i].1 else { continue };
        if let Some(next) = all.get_mut(i + 1).and_then(|n| n.1.as_mut()) {
            meet(&mut cur, next);
        } else {
            cur[2] = neutral(single(cur[2]));
        }
        all[i].1 = Some(cur);
    }
    all
}

/// Empty when there is no word to say.
pub fn tokens(text: &str) -> Vec<i32> {
    let mut ids = vec![BOS];
    for (c, syllable) in pronounce(&normalize(text)) {
        if let Some([first, vowel, last]) = syllable {
            if first != SILENT {
                ids.push(JAMO + first as i32 - i32::from(first > SILENT));
            }
            ids.push(JAMO + 18 + vowel as i32);
            if last > 0 {
                ids.push(JAMO + 18 + 21 + last as i32 - 1);
            }
        } else if let Some(at) = MARKS.chars().position(|m| m == c) {
            ids.push(5 + at as i32);
        } else if ids.last() != Some(&SPACE) {
            ids.push(SPACE);
        }
    }
    if ids.iter().all(|id| *id < JAMO) {
        return vec![];
    }
    ids.push(EOS);
    ids
}

#[cfg(test)]
mod tests {
    use super::*;

    fn said(text: &str) -> String {
        pronounce(&normalize(text))
            .into_iter()
            .map(|(c, s)| match s {
                Some([a, b, j]) => char::from_u32((0xac00 + a * 588 + b * 28 + j) as u32).unwrap(),
                None => c,
            })
            .collect()
    }

    #[test]
    fn numbers_and_english_are_said_in_korean() {
        for (text, spoken) in [
            (
                "예약 금액은 15,400원입니다.",
                "예약 그매근 만 오천사백 워님니다.",
            ),
            ("오전 10시와 오후 3:30", "오전 열 시와 오후 세 시 삼십 분"),
            ("AI와 XQ", "에이아이와 엑쓰큐"),
            ("같이 읽고 좋아해요", "가치 일꼬 조아해요"),
            ("100개와 10개월", "백깨와 십깨월"),
            ("🙂", ""),
        ] {
            assert_eq!(said(text), spoken, "{text}");
        }
    }

    /// Sentences and the tokens that the original program makes of them.
    #[test]
    fn tokens_are_those_of_the_original() {
        let cases: Vec<(String, Vec<i32>)> =
            serde_json::from_str(include_str!("cases.json")).unwrap();
        for (text, expected) in cases {
            assert_eq!(tokens(&text), expected, "{text}");
        }
    }
}
