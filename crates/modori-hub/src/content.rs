use super::*;
use regex::Regex;
use std::collections::{HashMap, HashSet};

fn cell(v: &V) -> Result<String> {
    check(
        !v.is_array() && !v.is_object() && s(v).encode_utf16().count() <= 4096,
        400,
    )?;
    Ok(if v.is_null() {
        String::new()
    } else if v.is_string() {
        s(v).to_owned()
    } else {
        v.to_string()
    })
}
fn labels(v: &V, max: usize) -> Result<Vec<&str>> {
    check((1..=max).contains(&items(v).len()), 400)?;
    items(v).iter().map(|x| label(x, 240)).collect()
}
/// Checks boxes and the arrows between them. Returns the same in words.
fn diagram(b: &V) -> Result<String> {
    fields(b, "type title nodes edges fallback")?;
    let (nodes, edges) = (items(&b["nodes"]), items(&b["edges"]));
    check(
        (1..=30).contains(&nodes.len())
            && edges.len() <= 60
            && b.get("edges").is_none_or(V::is_array),
        400,
    )?;
    let mut names = HashMap::new();
    let mut out = vec![];
    if let Some(t) = b.get("title") {
        out.push(label(t, 240)?.to_owned())
    }
    for n in nodes {
        fields(n, "id label note")?;
        let mut name = label(&n["label"], 60)?.to_owned();
        if let Some(note) = n.get("note") {
            name += &format!(" ({})", label(note, 120)?)
        }
        check(names.insert(label(&n["id"], 60)?, name).is_none(), 400)?;
    }
    let mut used = HashSet::new();
    let mut arrows = vec![];
    for e in edges {
        fields(e, "from to label")?;
        let (from, to) = (label(&e["from"], 60)?, label(&e["to"], 60)?);
        check(from != to && used.insert((from, to)), 400)?;
        let name = |id| names.get(id).ok_or(fail(400, "unknown node"));
        let mut line = format!("{} → {}", name(from)?, name(to)?);
        if let Some(t) = e.get("label") {
            line += &format!(": {}", label(t, 60)?)
        }
        arrows.push(line)
    }
    // A box without an arrow is in no line below.
    for n in nodes {
        let id = s(&n["id"]).trim();
        if !used.iter().any(|(from, to)| *from == id || *to == id) {
            out.push(names[id].clone())
        }
    }
    out.extend(arrows);
    Ok(out.join("\n"))
}
/// Checks days and what is on them. Returns the same in words.
fn calendar(b: &mut V) -> Result<String> {
    fields(b, "type title day days fallback")?;
    let day = |v: &V| {
        let date = chrono::NaiveDate::parse_from_str(s(v), "%Y-%m-%d");
        date.map_err(|_| fail(400, "invalid date"))
    };
    let time = |v: &V| {
        let ok = v.is_null()
            || s(v).len() == 5 && chrono::NaiveTime::parse_from_str(s(v), "%H:%M").is_ok();
        check(ok, 400)
    };
    let days = items(&b["days"]);
    check((1..=14).contains(&days.len()), 400)?;
    let mut out = vec![];
    if let Some(t) = b.get("title") {
        out.push(label(t, 240)?.to_owned())
    }
    let mut before = None;
    for d in days {
        fields(d, "date events")?;
        let date = day(&d["date"])?;
        check(before.replace(date).is_none_or(|b| b < date), 400)?;
        let events = items(&d["events"]);
        check(d["events"].is_array() && events.len() <= 30, 400)?;
        if events.is_empty() {
            continue;
        }
        use chrono::Datelike;
        let name = ["월", "화", "수", "목", "금", "토", "일"]
            [date.weekday().num_days_from_monday() as usize];
        out.push(format!("{}월 {}일 ({name})", date.month(), date.day()));
        for e in events {
            fields(e, "start end title place state")?;
            time(&e["start"])?;
            time(&e["end"])?;
            check(!e["start"].is_null() || e["end"].is_null(), 400)?;
            check(
                e.get("state")
                    .is_none_or(|v| matches!(s(v), "new" | "clash")),
                400,
            )?;
            let mut line = match (s(&e["start"]), s(&e["end"])) {
                ("", _) => "하루 종일".to_owned(),
                (from, "") => from.into(),
                (from, to) => format!("{from}~{to}"),
            };
            line += &format!(" {}", label(&e["title"], 240)?);
            if let Some(place) = e.get("place") {
                line += &format!(" ({})", label(place, 240)?)
            }
            match s(&e["state"]) {
                "new" => line += " · 새 일정",
                "clash" => line += " · 겹침",
                _ => (),
            }
            out.push(line)
        }
    }
    let first = days[0]["date"].clone();
    if let Some(shown) = b.get("day") {
        check(days.iter().any(|d| d["date"] == *shown), 400)?;
    } else {
        b["day"] = first;
    }
    if out.is_empty() {
        out.push("일정이 없어요".into())
    }
    Ok(out.join("\n"))
}
/// `widget` names a home-screen widget by ID and returns its title, or fails when there is none.
pub fn blocks(m: &mut V, input: &V, widget: &dyn Fn(&str) -> Result<String>) -> Result<()> {
    let mut list = items(input).to_vec();
    check(
        (1..=64).contains(&list.len()) && input.to_string().len() <= 131072,
        400,
    )?;
    let mut lines = vec![];
    for b in &mut list {
        let kind = label(&b["type"], 240)?.to_owned();
        let line = match kind.as_str() {
            "text" | "heading" => {
                label(&b["text"], if kind == "text" { 32000 } else { 240 })?.to_owned()
            }
            "divider" => continue,
            // The app draws the widget's current definition. The title is the text for older apps.
            "widget" => {
                fields(b, "type id")?;
                let id = label(&b["id"], 100)?.to_owned();
                let title = widget(&id)?;
                merge(b, json!({"id":id,"title":title}));
                title
            }
            "image" => {
                let i = b["file"].as_u64().ok_or(fail(400, "invalid image"))?;
                check(
                    i < 10 && s(&m["attachments"][i as usize]["contentType"]).starts_with("image/"),
                    400,
                )?;
                b.get("alt")
                    .map(|v| label(v, 240))
                    .transpose()?
                    .unwrap_or("사진")
                    .into()
            }
            "progress" => {
                let x = b["value"].as_f64().unwrap_or(-1.);
                check((0.0..=100.).contains(&x), 400)?;
                format!("{} {x}%", label(&b["label"], 240)?)
            }
            "key_value" => format!(
                "{}  {}",
                label(&b["key"], 240)?,
                if b["value"].is_null() {
                    "—".into()
                } else {
                    cell(&b["value"])?
                }
            ),
            "buttons" => {
                check(m["question"].is_null(), 400)?;
                let card = chat::question(b, true)?;
                merge(b, card.clone());
                m["question"] = card;
                labels(&b["options"], 25)?.join(" · ")
            }
            "table" => {
                let cols = labels(&b["columns"], 12)?;
                check(b["rows"].is_array() && items(&b["rows"]).len() <= 100, 400)?;
                if let Some(a) = b.get("align") {
                    check(
                        a.is_array()
                            && items(a).len() <= 12
                            && items(a)
                                .iter()
                                .all(|v| matches!(s(v), "left" | "center" | "right")),
                        400,
                    )?
                }
                let mut rows = vec![cols.join(" · ")];
                for r in items(&b["rows"]) {
                    check(items(r).len() == cols.len(), 400)?;
                    rows.push(
                        items(r)
                            .iter()
                            .map(cell)
                            .collect::<Result<Vec<_>>>()?
                            .join(" · "),
                    )
                }
                rows.join("\n")
            }
            "line_chart" | "bar_chart" => {
                if b.get("unit").is_none() {
                    b["unit"] = json!("")
                }
                let mut out = vec![];
                if let Some(t) = b.get("title") {
                    out.push(label(t, 240)?.into())
                }
                let labels = labels(&b["labels"], 60)?;
                let vals = items(&b["values"]);
                check(
                    vals.len() == labels.len()
                        && b["unit"].is_string()
                        && s(&b["unit"]).encode_utf16().count() <= 24,
                    400,
                )?;
                for (l, x) in labels.iter().zip(vals) {
                    check(x.as_f64().is_some_and(|v| v.abs() <= 1e15), 400)?;
                    out.push(format!("{l} {x}{}", s(&b["unit"])))
                }
                out.join(" · ")
            }
            "diagram" => {
                let text = diagram(b)?;
                // Apps from before this block show its fallback.
                b["fallback"] = json!(text);
                text
            }
            "calendar" => {
                let text = calendar(b)?;
                b["fallback"] = json!(text);
                text
            }
            "checklist" => {
                let mut out = vec![];
                check((1..=80).contains(&items(&b["items"]).len()), 400)?;
                for i in b["items"].as_array_mut().unwrap() {
                    label(&i["text"], 240)?;
                    if i.get("done").is_none() {
                        i["done"] = json!(false)
                    }
                    check(i["done"].is_boolean(), 400)?;
                    out.push(format!(
                        "{} {}",
                        if flag(&i["done"]) { "✓" } else { "○" },
                        s(&i["text"])
                    ))
                }
                out.join("\n")
            }
            _ => {
                let fallback = format!("[{kind}]");
                let t = ["text", "fallback", "label", "title"]
                    .iter()
                    .map(|k| s(&b[k]))
                    .find(|t| !t.trim().is_empty())
                    .unwrap_or(&fallback)
                    .chars()
                    .take(4096)
                    .collect::<String>();
                *b = json!({"type":"text","text":t});
                t
            }
        };
        lines.push(line)
    }
    check(!lines.is_empty(), 400)?;
    m["blocks"] = json!(list);
    m["text"] = json!(lines.join("\n"));
    Ok(())
}
pub fn preview(m: &V) -> String {
    let private = m["form"].is_null()
        || items(&m["form"]["fields"])
            .iter()
            .any(|f| f["type"] == "secret");
    if !m["login"].is_null() && private {
        return "로그인 확인이 필요해요.".into();
    }
    let mut t = s(&m["text"]).to_owned();
    if !m["blocks"].is_null() {
        t.retain(|c| !"*_~\x60".contains(c))
    }
    let text = [
        s(&m["htmlCards"][0]["title"]),
        &t,
        s(&m["attachments"][0]["htmlPreview"]["title"]),
    ]
    .into_iter()
    .find(|v| !v.trim().is_empty())
    .unwrap_or("")
    .split_whitespace()
    .collect::<Vec<_>>()
    .join(" ");
    if text.chars().count() > 80 {
        return text.chars().take(79).collect::<String>() + "…";
    }
    if !text.is_empty() {
        return text;
    }
    let files = items(&m["attachments"]);
    let pics = files
        .iter()
        .filter(|v| s(&v["contentType"]).starts_with("image/"))
        .count();
    let mut out = vec![];
    if pics > 0 {
        out.push(format!("사진 {pics}장"))
    }
    if files.len() > pics {
        out.push(format!("파일 {}개", files.len() - pics))
    }
    if out.is_empty() {
        "새 메시지가 왔어요.".into()
    } else {
        out.join(" · ")
    }
}
pub struct Uploads {
    pub meta: Vec<V>,
    pub cards: Vec<V>,
    pub posters: Vec<V>,
    pub saved: bool,
    paths: Vec<PathBuf>,
}
impl Drop for Uploads {
    fn drop(&mut self) {
        if !self.saved {
            for p in &self.paths {
                let _ = fs::remove_file(p);
            }
        }
    }
}
impl Uploads {
    pub fn new(st: &mut Store, files: Vec<(String, Vec<u8>)>, text: &str) -> Result<Self> {
        check(
            files.len() <= 10
                && files.iter().map(|(_, d)| d.len()).sum::<usize>() <= 110 * 1024 * 1024,
            400,
        )?;
        let mut u = Self {
            meta: vec![],
            cards: vec![],
            posters: vec![],
            saved: false,
            paths: vec![],
        };
        if text.contains('<') || text.contains("\x60\x60\x60html") {
            let re = Regex::new(r"(?ims)^\x60{3}html[ \t]*\n(.*?)\n\x60{3}[ \t]*$")?;
            let docs: Vec<_> =
                if Regex::new(r"(?i)^\s*(?:<!doctype html|<html[\s>])")?.is_match(text) {
                    vec![text]
                } else {
                    re.captures_iter(text)
                        .take(8)
                        .map(|c| c.get(1).unwrap().as_str())
                        .collect()
                };
            for doc in docs {
                let card = u.describe(st, doc, "HTML")?;
                u.cards.push(card)
            }
        }
        for (file, data) in files {
            let file = file
                .rsplit(['/', '\\'])
                .next()
                .unwrap_or("")
                .chars()
                .take(240)
                .map(|c| if c.is_control() { '_' } else { c })
                .collect::<String>();
            let mime = mime_guess::from_path(&file)
                .first_or_octet_stream()
                .to_string();
            let mut f = u.write(st, &file, &mime, &data)?;
            if data.len() <= 1048576 && mime == "text/html" {
                f["htmlPreview"] = u.describe(st, &String::from_utf8_lossy(&data), &file)?
            }
            u.meta.push(f)
        }
        Ok(u)
    }
    fn write(&mut self, st: &Store, name: &str, mime: &str, d: &[u8]) -> Result<V> {
        let id = uid();
        let path = st.c.dir.join("attachments").join(&id);
        atomic(&path, d)?;
        self.paths.push(path);
        Ok(json!({"id":id,"filename":name,"size":d.len(),"contentType":mime}))
    }
    fn describe(&mut self, st: &mut Store, doc: &str, fallback: &str) -> Result<V> {
        if st.provided("preview") {
            let mut response = st.rpc("preview", json!({"doc":doc,"fallback":fallback}))?;
            if let Some(image) = response["image"].as_str() {
                use base64::Engine;
                let f = self.write(
                    st,
                    "preview.png",
                    "image/png",
                    &base64::engine::general_purpose::STANDARD.decode(image)?,
                )?;
                response["preview"]["thumbnail"] = f["id"].clone();
                self.posters.push(f)
            }
            return Ok(response["preview"].take());
        }
        let tags = Regex::new("(?s)<[^>]*>")?;
        let plain = |v: &str, len| {
            tags.replace_all(v, " ")
                .split_whitespace()
                .collect::<Vec<_>>()
                .join(" ")
                .replace("&amp;", "&")
                .chars()
                .take(len)
                .collect::<String>()
        };
        let mut title = String::new();
        for tag in ["title", "h1"] {
            if let Some(c) =
                Regex::new(&format!("(?is)<{tag}\\b[^>]*>(.*?)</{tag}>"))?.captures(doc)
            {
                title = plain(&c[1], 100);
                break;
            }
        }
        let mut body = doc.to_owned();
        for tag in ["title", "h1", "script", "style", "svg", "template"] {
            body = Regex::new(&format!("(?is)<{tag}\\b[^>]*>.*?</{tag}>"))?
                .replace_all(&body, " ")
                .into_owned()
        }
        Ok(json!({"title":if title.is_empty(){fallback}else{&title},"summary":plain(&body,160)}))
    }
}
