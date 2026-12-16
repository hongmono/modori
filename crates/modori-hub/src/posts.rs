//! Posts of a forum channel kept as files: `posts/<channel>/<post>.json`.
//!
//! The file decides what the post shows. The hub keeps the conversation under
//! the post, the owner's check marks and the owner's memo. A file named after
//! the id of a post that exists already describes that post and leaves its
//! messages alone.
use super::*;
use files::{Channel, Kind, json_files, read_limited};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;

const LIMIT: u64 = 1048576;
const FILES: usize = 1000;
const PAGE: usize = 12;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Post {
    title: String,
    #[serde(default)]
    tags: Vec<String>,
    date: Option<String>,
    #[serde(default)]
    text: String,
    image: Option<String>,
    video: Option<String>,
    #[serde(default)]
    fields: BTreeMap<String, V>,
    #[serde(default)]
    items: Vec<Item>,
    #[serde(default)]
    steps: Vec<Step>,
    #[serde(default)]
    links: Vec<String>,
    status: Option<Panel>,
    #[serde(default)]
    platforms: Vec<Platform>,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Platform {
    name: String,
    status: String,
    url: Option<String>,
}
#[derive(Deserialize)]
#[serde(untagged, deny_unknown_fields)]
enum Item {
    Text(String),
    Full { text: String, group: Option<String> },
}
#[derive(Deserialize)]
#[serde(untagged, deny_unknown_fields)]
enum Step {
    Text(String),
    Full {
        text: String,
        seconds: Option<u32>,
        image: Option<String>,
    },
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Panel {
    title: Option<String>,
    /// Plain values the panel shows too.
    #[serde(default)]
    replaces: Vec<String>,
    rows: Vec<Row>,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Row {
    label: String,
    status: Option<String>,
    tone: Option<String>,
    time: Option<String>,
    value: Option<V>,
    url: Option<String>,
    /// The same time as the heading, which a list leaves out.
    #[serde(default)]
    repeated: bool,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Summary {
    title: Option<String>,
    groups: Vec<Group>,
    #[serde(default)]
    notes: Vec<Note>,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Group {
    title: String,
    icon: Option<String>,
    tone: Option<String>,
    empty: Option<String>,
    rows: Vec<Line>,
    /// Heading and empty text of the larger view.
    detail: Option<Large>,
}
#[derive(Deserialize, serde::Serialize)]
#[serde(deny_unknown_fields)]
struct Large {
    title: Option<String>,
    empty: Option<String>,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Line {
    title: String,
    value: V,
    detail: Option<String>,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Note {
    text: String,
    tone: Option<String>,
}

fn tone(v: &Option<String>) -> Result<&str, String> {
    let v = v.as_deref().unwrap_or("muted");
    if matches!(v, "link" | "done" | "danger" | "muted") {
        Ok(v)
    } else {
        Err(format!("tone `{v}`는 link, done, danger, muted 중 하나"))
    }
}
fn word(v: &V) -> String {
    v.as_str().map_or_else(
        || {
            if v.is_null() {
                String::new()
            } else {
                v.to_string()
            }
        },
        String::from,
    )
}
fn field_key(k: &str) -> bool {
    k.len() <= 40
        && k.bytes().next().is_some_and(|b| b.is_ascii_alphabetic())
        && k.bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'-'))
}
/// The board and post page. Every part a post leaves out is not drawn.
pub(super) fn layout(c: &Channel) -> V {
    if let Some(doc) = &c.layout {
        let mut doc = doc.clone();
        if doc.is_object() && doc.get("schemaVersion").is_none() {
            doc["schemaVersion"] = json!(1)
        }
        return doc;
    }
    let label = |key: &str, default: &str| json!(c.labels.get(key).map_or(default, String::as_str));
    let mut blocks = vec![
        json!({"type":"media","field":"media","caption":"caption"}),
        json!({"type":"title","field":"title","caption":"date"}),
        json!({"type":"text","field":"description"}),
    ];
    for (key, name) in &c.labels {
        if !matches!(key.as_str(), "items" | "steps" | "links" | "memo") {
            blocks.push(json!({"type":"text","field":key,"label":name}))
        }
    }
    blocks.extend([
        json!({"type":"checklist","field":"items","label":label("items","목록")}),
        json!({"type":"steps","field":"steps","label":label("steps","순서"),"column":"side"}),
        json!({"type":"links","field":"sources","label":label("links","열기"),"column":"side"}),
        json!({"type":"note","field":"memo","label":label("memo","내 메모"),"column":"side"}),
    ]);
    let mut posts = json!({"id":"posts","type":"posts","label":c.title,
        "layout":c.view.as_deref().unwrap_or("grid"),"sort":c.sort.as_deref().unwrap_or("activity"),
        "fields":c.fields.clone().unwrap_or_else(|| vec!["summary".into()]),"tags":true,"image":true});
    if c.view.as_deref() == Some("timeline") {
        posts["style"] = json!("outlined")
    }
    json!({"schemaVersion":1,"widgets":[posts],"detail":{"layout":"columns","blocks":blocks}})
}

struct Ready {
    title: String,
    tags: Vec<String>,
    text: String,
    meta: V,
    detail: V,
    media: Vec<PathBuf>,
    hash: String,
}
/// A file that a message has already, as `attachment:<id>`.
fn stored(c: &Config, path: &str) -> Result<Option<V>, String> {
    let Some(id) = path.strip_prefix("attachment:") else {
        return Ok(None);
    };
    if !valid_id(id) || !c.dir.join("attachments").join(id).is_file() {
        return Err(format!("`{path}` 첨부가 없음"));
    }
    Ok(Some(json!(id)))
}
fn media(c: &Config, path: &str, kinds: &[&str]) -> Result<PathBuf, String> {
    let full = c.workspace().join(path);
    let size = full
        .metadata()
        .ok()
        .filter(|m| m.is_file())
        .ok_or(format!("`{path}` 파일이 없음(작업 폴더 기준 경로)"))?
        .len();
    if size > 100 * 1024 * 1024 {
        return Err(format!("`{path}`가 100MB보다 큼"));
    }
    let mime = mime_guess::from_path(&full).first_or_octet_stream();
    if !kinds.contains(&mime.type_().as_str()) {
        return Err(format!("`{path}`는 {} 파일이 아님", kinds.join("/")));
    }
    Ok(full)
}
fn parse(c: &Config, raw: &[u8]) -> Result<Ready, String> {
    let p: Post = serde_json::from_slice(raw).map_err(|e| format!("형식 오류: {e}"))?;
    let title = p.title.trim().to_owned();
    if !(1..=100).contains(&title.encode_utf16().count()) {
        return Err("title은 1~100자".into());
    }
    if p.tags.len() > 12
        || p.tags
            .iter()
            .any(|t| t.trim().is_empty() || t.chars().count() > 100)
    {
        return Err("tags는 12개 이하의 글자".into());
    }
    if p.items.len() > 200 || p.steps.len() > 100 || p.links.len() > 30 || p.fields.len() > 40 {
        return Err("items 200, steps 100, links 30, fields 40개까지".into());
    }
    let mut meta = json!({});
    for (k, v) in &p.fields {
        if !field_key(k) || v.is_object() || v.is_array() || word(v).encode_utf16().count() > 4000 {
            return Err(format!(
                "fields.{k}: 이름은 영문으로 시작, 값은 4000자 이하의 글자나 숫자"
            ));
        }
        meta[k] = json!(word(v));
    }
    if let Some(date) = &p.date {
        meta["date"] = json!(date.chars().take(60).collect::<String>());
    }
    let mut files: Vec<PathBuf> = vec![];
    let mut attach = |path: &str, kinds: &[&str]| -> Result<V, String> {
        if let Some(id) = stored(c, path)? {
            return Ok(id);
        }
        let full = media(c, path, kinds)?;
        Ok(json!(files.iter().position(|f| *f == full).unwrap_or_else(
            || {
                files.push(full);
                files.len() - 1
            }
        )))
    };
    let mut detail = json!({});
    // Numbers are replaced with stored file ids once the files are saved.
    if let Some(path) = &p.image {
        detail["media"] = json!({"image":attach(path, &["image"])?});
    }
    if let Some(path) = &p.video {
        detail["media"] = json!({"video":attach(path, &["video"])?});
    }
    let mut seen = std::collections::HashMap::<String, usize>::new();
    let items: Vec<_> = p
        .items
        .iter()
        .map(|i| {
            let (text, group) = match i {
                Item::Text(t) => (t, ""),
                Item::Full { text, group } => (text, group.as_deref().unwrap_or("")),
            };
            // The same line keeps its check mark when the file is written again.
            let same = seen.entry(format!("{group}\n{text}")).or_default();
            *same += 1;
            let id = format!("{:x}", Sha256::digest(format!("{group}\n{text}\n{same}")));
            json!({"id":format!("i{}", &id[..16]),"text":text,"group":group})
        })
        .collect();
    let mut steps = vec![];
    for step in &p.steps {
        steps.push(match step {
            Step::Text(t) => json!({"text":t}),
            Step::Full {
                text,
                seconds,
                image,
            } => {
                let mut v = json!({"text":text});
                if let Some(n) = seconds {
                    v["seconds"] = json!(n)
                }
                if let Some(path) = image {
                    v["image"] = attach(path, &["image"])?
                }
                v
            }
        })
    }
    if !p.platforms.is_empty() {
        if p.platforms.len() > 10 {
            return Err("platforms는 10개까지".into());
        }
        detail["platforms"] = p
            .platforms
            .iter()
            .map(|x| json!({"name":x.name,"status":x.status,"url":x.url}))
            .collect();
    }
    if files.len() > 10 {
        return Err("한 글에 파일은 10개까지".into());
    }
    if p.links.iter().any(|l| !l.starts_with("https://")) {
        return Err("links는 https:// 주소".into());
    }
    if let Some(panel) = &p.status {
        let rows = panel
            .rows
            .iter()
            .take(20)
            .map(|r| {
                Ok(json!({"label":r.label,"status":r.status,"tone":tone(&r.tone)?,"time":r.time,"repeated":r.repeated,
                    "value":r.value.as_ref().map(word),"url":r.url}))
            })
            .collect::<Result<Vec<_>, String>>()?;
        let mut hidden = vec!["platforms"];
        hidden.extend(panel.replaces.iter().take(10).map(String::as_str));
        detail["panel"] = json!({"title":panel.title,"replaces":hidden,"rows":rows});
    }
    merge(
        &mut detail,
        json!({"items":items,"steps":steps,"sources":p.links,"description":p.text}),
    );
    let mut hash = Sha256::new();
    hash.update(raw);
    for f in &files {
        let m = f.metadata().ok();
        hash.update(f.to_string_lossy().as_bytes());
        hash.update(format!(
            "{:?}{:?}",
            m.as_ref().map(|m| m.len()),
            m.and_then(|m| m.modified().ok())
        ));
    }
    Ok(Ready {
        title,
        tags: p.tags,
        text: p.text,
        meta,
        detail,
        media: files,
        hash: format!("{:x}", hash.finalize()),
    })
}
fn summary(raw: &[u8]) -> Result<V, String> {
    let x: Summary = serde_json::from_slice(raw).map_err(|e| format!("형식 오류: {e}"))?;
    if !(1..=4).contains(&x.groups.len()) {
        return Err("groups는 1~4개".into());
    }
    let groups = x
        .groups
        .iter()
        .map(|g| {
            let mut v = json!({"title":g.title,"icon":g.icon,"tone":tone(&g.tone)?,"empty":g.empty.as_deref().unwrap_or("없음"),
                "rows":g.rows.iter().take(20).map(|r| json!({"title":r.title,"value":word(&r.value),"detail":r.detail})).collect::<Vec<_>>()});
            if let Some(large) = &g.detail {
                v["detail"] = json!(large)
            }
            Ok(v)
        })
        .collect::<Result<Vec<_>, String>>()?;
    let notes = x
        .notes
        .iter()
        .map(|n| Ok(json!({"text":n.text,"tone":tone(&n.tone)?})))
        .collect::<Result<Vec<_>, String>>()?;
    Ok(json!({"title":x.title.as_deref().unwrap_or("요약"),"groups":groups,"notes":notes}))
}
/// Rows shown below the posts. Only headings and text, nothing to press.
fn sections(raw: &[u8]) -> Result<V, String> {
    fn plain(v: &V) -> bool {
        items(v)
            .iter()
            .all(|w| w["type"] == "text" || w["type"] == "section" && plain(&w["children"]))
    }
    let v: V = serde_json::from_slice(raw).map_err(|e| format!("형식 오류: {e}"))?;
    if !v.is_array() || !plain(&v) {
        return Err("section과 text로 된 배열이어야 함".into());
    }
    let doc = spaces::checked(json!({"schemaVersion":1,"widgets":v}))
        .map_err(|_| "화면 구성이 잘못됨")?;
    Ok(doc["widgets"].clone())
}
type Read = fn(&[u8]) -> Result<V, String>;
fn special(stem: &str) -> Option<Read> {
    match stem {
        "_summary" => Some(summary),
        "_sections" => Some(sections),
        _ => None,
    }
}
fn folder(c: &Config, channel: &str) -> PathBuf {
    c.workspace().join("posts").join(channel)
}
pub(super) fn faults(c: &Config, channel: &str) -> Vec<String> {
    json_files(&folder(c, channel), FILES)
        .iter()
        .filter_map(|(stem, path)| {
            let why = read_limited(path, LIMIT).and_then(|raw| match special(stem) {
                Some(read) => read(&raw).map(drop),
                None => parse(c, &raw).map(drop),
            });
            why.err()
                .map(|why| format!("posts/{channel}/{stem}.json: {why}"))
        })
        .collect()
}
fn room_id(channel: &str, stem: &str) -> String {
    let hash = format!("{:x}", Sha256::digest(format!("{channel}/{stem}")));
    format!("post-{}", &hash[..24])
}
/// Check marks stay on the same lines when their ids are made in another way.
fn carry(state: &V, old: &V, new: &V) -> V {
    let mut state = state.clone();
    let on = items(&state["checked"]);
    let line = |i: &V| (s(&i["group"]).to_owned(), s(&i["text"]).to_owned());
    let marks: Vec<_> = items(&old["items"])
        .iter()
        .filter(|i| on.contains(&i["id"]))
        .map(line)
        .collect();
    if !on.is_empty() {
        state["checked"] = items(&new["items"])
            .iter()
            .filter(|i| on.contains(&i["id"]) || marks.contains(&line(i)))
            .map(|i| i["id"].clone())
            .collect();
    }
    state
}
/// Puts the stored file ids where `parse` left the position of the file.
fn bind(detail: &mut V, ids: &[V]) {
    let set = |v: &mut V| {
        if let Some(i) = v.as_u64() {
            *v = ids.get(i as usize).cloned().unwrap_or_default()
        }
    };
    if let Some(m) = detail["media"].as_object_mut() {
        m.values_mut().for_each(set)
    }
    for step in detail["steps"].as_array_mut().into_iter().flatten() {
        if let Some(image) = step.get_mut("image") {
            set(image)
        }
    }
}

impl Store {
    pub(super) fn sync_posts(&mut self) -> Result<bool> {
        let forums: Vec<Channel> = self
            .files
            .entries
            .iter()
            .flat_map(|e| &e.channels)
            .filter(|c| c.kind == Kind::Forum)
            .cloned()
            .collect();
        let mut problems = vec![];
        let mut changed = false;
        for c in &forums {
            changed |= self.sync_forum(c, &mut problems)?;
        }
        self.post_problems = problems;
        Ok(changed)
    }
    fn sync_forum(&mut self, c: &Channel, problems: &mut Vec<String>) -> Result<bool> {
        let doc = layout(c);
        let title = c.title.replace("{name}", &self.c.profile.name);
        let applied = json!({"title":title,"doc":doc});
        let key = format!("forum:{}", c.id);
        let exists = self.scalar("SELECT count(*) FROM spaces WHERE id=?", [&c.id])? != 0;
        let mut changed = false;
        if !exists {
            self.insert_space(c.id.clone(), &json!({"title":title,"screen":doc}), false)?;
            changed = true;
        } else if self.state(&key)? != applied {
            let checked = spaces::checked(doc)?;
            // A channel that is taken over keeps the name the owner sees.
            let first =
                self.state(&key)?.is_null() && !self.state(&format!("was:{}", c.id))?.is_null();
            let title = if first { None } else { Some(&title) };
            self.execute(
                "UPDATE spaces SET data=json_set(json_remove(data,'$.kind'),'$.title',coalesce(?2,json_extract(data,'$.title')),'$.screen',json(?3),'$.forum',json('true'),'$.revision',json_extract(data,'$.revision')+1) WHERE id=?1",
                params![c.id, title, checked.to_string()],
            )?;
            changed = true;
        }
        if changed {
            self.set_state(&key, applied)?;
        }
        let files = json_files(&folder(&self.c, &c.id), FILES);
        let known = self.rows(
            "SELECT id,hash,removed FROM file_posts WHERE forum=?",
            [&c.id],
        )?;
        let mut extra = BTreeMap::from([("_summary", V::Null), ("_sections", V::Null)]);
        let rooms: std::collections::HashSet<String> = self
            .rows("SELECT id FROM rooms WHERE forum=?", [&c.id])?
            .iter()
            .map(|r| s(&r["id"]).to_owned())
            .collect();
        let mut present = std::collections::HashSet::new();
        for (stem, path) in &files {
            let place = format!("posts/{}/{stem}.json", c.id);
            let raw = read_limited(path, LIMIT);
            if let Some(read) = special(stem) {
                let value = match raw.and_then(|raw| read(&raw)) {
                    Ok(v) => v,
                    Err(why) => {
                        problems.push(format!("{place}: {why}"));
                        self.state(&format!("{}:{}", &stem[1..], c.id))?
                    }
                };
                extra.insert(
                    if stem == "_summary" {
                        "_summary"
                    } else {
                        "_sections"
                    },
                    value,
                );
                continue;
            }
            let id = if rooms.contains(stem) {
                stem.clone()
            } else {
                room_id(&c.id, stem)
            };
            present.insert(id.clone());
            let post = match raw.and_then(|raw| parse(&self.c, &raw)) {
                Ok(post) => post,
                Err(why) => {
                    problems.push(format!("{place}: {why}"));
                    continue;
                }
            };
            let old = known.iter().find(|r| r["id"] == id);
            if old.is_some_and(|r| r["hash"] == post.hash && r["removed"] == 0) {
                continue;
            }
            // A first import is not news. Later posts are.
            self.put_post(c, &id, &place, post, !known.is_empty())?;
            changed = true;
        }
        for r in &known {
            if r["removed"] == 0 && !present.contains(s(&r["id"])) {
                self.transactionally(|| {
                    self.execute("UPDATE file_posts SET removed=1 WHERE id=?", [s(&r["id"])])?;
                    self.execute(
                        "INSERT OR IGNORE INTO hidden_rooms VALUES(?)",
                        [s(&r["id"])],
                    )?;
                    self.change(&c.id, "chat.updated")
                })?;
                changed = true;
            }
        }
        for (name, value) in extra {
            let key = format!("{}:{}", &name[1..], c.id);
            if self.state(&key)? != value {
                self.set_state(&key, value)?;
                changed = true;
            }
        }
        if changed {
            self.posts_changed(&c.id, None)?;
        }
        Ok(changed)
    }
    fn put_post(
        &mut self,
        c: &Channel,
        id: &str,
        place: &str,
        mut post: Ready,
        news: bool,
    ) -> Result<()> {
        // Its own messages stay as they were written.
        let adopted = place.ends_with(&format!("/{id}.json"));
        if adopted {
            self.keep_post(&c.id, id)?
        }
        let stored = self
            .rows("SELECT data FROM messages WHERE id=?", [id])?
            .first()
            .map(|r| serde_json::from_str::<V>(s(&r["data"])))
            .transpose()?;
        let names: Vec<_> = post.media.iter().map(|p| p.display().to_string()).collect();
        let stamp = json!(
            post.media
                .iter()
                .map(|p| {
                    let m = p.metadata().ok();
                    format!(
                        "{}|{:?}|{:?}",
                        p.display(),
                        m.as_ref().map(|m| m.len()),
                        m.and_then(|m| m.modified().ok())
                    )
                })
                .collect::<Vec<_>>()
        );
        let media_key = format!("media:{id}");
        let saved = self.state(&media_key)?;
        let keep = (stored.is_some() || adopted) && saved["stamp"] == stamp;
        let files = if keep {
            vec![]
        } else {
            names
                .iter()
                .map(|n| Ok((n.clone(), fs::read(n)?)))
                .collect::<Result<Vec<_>>>()?
        };
        let mut uploads = content::Uploads::new(self, files, "")?;
        let attached = if keep {
            saved["files"].clone()
        } else {
            json!(uploads.meta)
        };
        let ids: Vec<V> = items(&attached).iter().map(|a| a["id"].clone()).collect();
        bind(&mut post.detail, &ids);
        let text = if post.text.trim().is_empty() {
            &post.title
        } else {
            &post.text
        };
        let time = now();
        let seq = self.transactionally(|| {
            for f in uploads.meta.iter().chain(&uploads.posters) {
                self.execute("INSERT INTO attachments VALUES(?,?)", params![s(&f["id"]), f])?;
            }
            self.execute("INSERT INTO rooms(id,title,forum,tags) VALUES(?1,?2,?3,?4) ON CONFLICT(id) DO UPDATE SET title=?2,forum=?3,tags=?4",
                params![id, post.title, c.id, json!(post.tags)])?;
            self.execute("DELETE FROM hidden_rooms WHERE id=?", [id])?;
            let mut seq = None;
            if adopted {
                // The memo and the check marks stay with the post.
                let old = self.rows("SELECT data,state FROM post_details WHERE id=?", [id])?.pop();
                if let Some(old) = old {
                    let data: V = serde_json::from_str(s(&old["data"]))?;
                    let state: V = serde_json::from_str(s(&old["state"]))?;
                    self.execute("UPDATE post_details SET state=? WHERE id=?", params![carry(&state, &data, &post.detail), id])?;
                }
            } else if let Some(mut m) = stored {
                m["text"] = json!(text);
                m["attachments"] = attached.clone();
                self.execute("UPDATE messages SET data=? WHERE id=?", params![m, id])?;
            } else {
                let m = json!({"id":id,"channelId":id,"author":"engine","timestamp":time,"attachments":attached.clone(),"reactions":[],"text":text});
                let n = self.execute_insert(id, id, &m)?;
                self.execute("UPDATE rooms SET activity=? WHERE id=?", params![n, id])?;
                if news {
                    seq = Some(n)
                } else {
                    self.execute("INSERT OR REPLACE INTO owner_reads VALUES(?,?)", params![id, n])?;
                }
            }
            self.execute("UPDATE rooms SET version=? WHERE id=?", params![uid(), id])?;
            self.execute("INSERT OR REPLACE INTO post_meta VALUES(?,?)", params![id, post.meta])?;
            self.execute("INSERT INTO post_details(id,data) VALUES(?1,?2) ON CONFLICT(id) DO UPDATE SET data=?2", params![id, post.detail])?;
            self.execute("INSERT OR REPLACE INTO file_posts(id,forum,file,hash,removed) VALUES(?,?,?,?,0)", params![id, c.id, place, post.hash])?;
            self.set_state(&media_key, json!({"stamp":stamp,"files":attached}))?;
            self.change(id, "chat.updated")?;
            Ok(seq)
        })?;
        uploads.saved = true;
        if let Some(seq) = seq
            && c_notifies(self, &c.id)
            && self.reaches_phone(id, true)?
        {
            self.emit(
                "phone",
                json!({"channelId":id,"messageId":id,"messageSeq":seq,"question":false}),
            )?;
            let _ = self.wake_phones(push::Signal::Message, json!({"id":id,"read":false}));
        }
        Ok(())
    }
    /// What the post said before its file, for when the file is gone again.
    fn keep_post(&self, forum: &str, id: &str) -> Result<()> {
        let key = format!("was:{forum}");
        let mut was = self.state(&key)?;
        if !was.is_object() || !was["posts"][id].is_null() {
            return Ok(());
        }
        let row = self.rows(
            "SELECT (SELECT data FROM post_details WHERE id=?1) data,(SELECT meta FROM post_meta WHERE id=?1) meta",
            [id],
        )?;
        was["posts"][id] = row.into_iter().next().unwrap_or_default();
        self.set_state(&key, was)
    }
    pub(super) fn return_post(&self, id: &str, old: &V) -> Result<()> {
        let now = self
            .rows("SELECT data,state FROM post_details WHERE id=?", [id])?
            .pop();
        if let (Some(now), Some(data)) = (now, old["data"].as_str()) {
            let [before, state, after] = [s(&now["data"]), s(&now["state"]), data]
                .map(|v| serde_json::from_str::<V>(v).unwrap_or(json!({})));
            self.execute(
                "UPDATE post_details SET data=?,state=? WHERE id=?",
                params![after, carry(&state, &before, &after), id],
            )?;
        }
        match old["meta"].as_str() {
            Some(meta) => self.execute(
                "INSERT OR REPLACE INTO post_meta VALUES(?,?)",
                params![id, meta],
            )?,
            None => self.execute("DELETE FROM post_meta WHERE id=?", [id])?,
        };
        self.set_state(&format!("media:{id}"), V::Null)
    }
    /// Channels that are one HTML file.
    pub(super) fn sync_pages(&mut self) -> Result<bool> {
        let pages: Vec<Channel> = self
            .files
            .entries
            .iter()
            .flat_map(|e| &e.channels)
            .filter(|c| c.kind == Kind::Page)
            .cloned()
            .collect();
        let mut changed = false;
        for c in pages {
            let name = c.page.as_deref().unwrap_or_default();
            let read = read_limited(&self.c.workspace().join(name), LIMIT).and_then(|raw| {
                String::from_utf8(raw)
                    .ok()
                    .filter(|t| !t.trim().is_empty() && !t.contains('\0'))
                    .ok_or("HTML이 아님".into())
            });
            let html = match read {
                Ok(html) => html,
                Err(why) => {
                    self.post_problems.push(format!("{name}: {why}"));
                    continue;
                }
            };
            let title = c.title.replace("{name}", &self.c.profile.name);
            let key = format!("page:{}", c.id);
            let applied = json!({"title":title,"hash":format!("{:x}", Sha256::digest(&html))});
            let saved = self.state(&key)?;
            if saved == applied {
                continue;
            }
            let row = self
                .rows("SELECT data FROM spaces WHERE id=?", [&c.id])?
                .pop();
            if let Some(row) = row {
                let mut d: V = serde_json::from_str(s(&row["data"]))?;
                let same = d["kind"] == "html"
                    && self
                        .query_row(
                            "SELECT source FROM space_html WHERE id=? AND version=?",
                            params![c.id, n(&d["htmlVersion"])],
                            |r| r.get::<_, String>(0),
                        )
                        .optional()?
                        .is_some_and(|old| old == html);
                // A channel that is taken over keeps the name the owner sees.
                let rename = !saved.is_null() && saved["title"] != applied["title"];
                self.transactionally(|| {
                    if !same {
                        d["kind"] = json!("html");
                        d["htmlVersion"] = json!(self.save_html(&c.id, &html)?);
                        d["screen"] = spaces::fallback();
                        d["refresh"] = V::Null;
                        if d["data"].is_null() {
                            d["data"] = json!({})
                        }
                    }
                    if rename {
                        d["title"] = applied["title"].clone();
                        d["revision"] = json!(n(&d["revision"]) + 1);
                    }
                    self.execute(
                        "UPDATE spaces SET data=?,contentVersion=contentVersion+1 WHERE id=?",
                        params![d, c.id],
                    )?;
                    self.change(&c.id, "space.updated")
                })?;
            } else {
                self.insert_space(c.id.clone(), &json!({"title":title,"html":html}), true)?;
            }
            self.set_state(&key, applied)?;
            changed = true;
        }
        Ok(changed)
    }
    /// The last question in a post that has one answer, for a `review` block.
    fn review(&self, post: &str) -> Result<Option<V>> {
        let row = self
            .rows(
                "SELECT data FROM messages WHERE room=? AND json_extract(data,'$.question') IS NOT NULL
                 AND coalesce(json_extract(data,'$.question.multi'),0)=0 ORDER BY seq DESC LIMIT 1",
                [post],
            )?
            .pop();
        let Some(row) = row else { return Ok(None) };
        let m: V = serde_json::from_str(s(&row["data"]))?;
        let answered = !m["answer"].is_null();
        let closed = flag(&m["closed"]);
        let mut v = json!({"messageId":m["id"],"text":m["text"],"options":m["question"]["options"],
            "closed":closed || answered});
        if answered {
            v["answer"] = m["answer"].clone()
        }
        let state = match (answered, closed) {
            (true, _) => "응답 완료",
            (_, true) => "종료",
            _ => "응답 대기",
        };
        Ok(Some(json!({"review":v,"reviewState":state})))
    }
    /// Adds what the files say to a board that `show_native` has built.
    pub(super) fn fill_board(&self, id: &str, d: &mut V, q: &V) -> Result<()> {
        let Some(c) = self.files.channel(id).filter(|c| c.kind == Kind::Forum) else {
            return Ok(());
        };
        let top = self.state(&format!("summary:{id}"))?;
        if !top.is_null() {
            d["summary"] = top
        }
        let below = self.state(&format!("sections:{id}"))?;
        if let Some(widgets) = d["screen"]["widgets"].as_array_mut() {
            for w in items(&below) {
                match widgets.iter_mut().find(|x| x["id"] == w["id"]) {
                    Some(old) => *old = w.clone(),
                    None => widgets.push(w.clone()),
                }
            }
        }
        let asks = items(&d["screen"]["detail"]["blocks"])
            .iter()
            .any(|b| b["type"] == "review");
        let Some(posts) = d["posts"].as_array_mut() else {
            return Ok(());
        };
        for p in posts.iter_mut() {
            // The app reads these two even when a post has neither.
            for key in ["date", "status"] {
                if p["fields"][key].is_null() {
                    p["fields"][key] = json!("")
                }
            }
            let Some((data, state)) = self
                .query_row(
                    "SELECT data,state FROM post_details WHERE id=?",
                    [s(&p["id"])],
                    |r| Ok((r.get::<_, V>(0)?, r.get::<_, V>(1)?)),
                )
                .optional()?
            else {
                continue;
            };
            let mut detail = data;
            if let Some(panel) = detail["panel"].take().as_object() {
                p["panel"] = json!(panel)
            }
            remove(&mut detail, "panel");
            if asks && let Some(review) = self.review(s(&p["id"]))? {
                merge(&mut detail, review)
            }
            // Plain values can be shown on the post page too.
            for (k, v) in p["fields"].as_object().into_iter().flatten() {
                if detail.get(k).is_none() && v.is_string() {
                    detail[k] = v.clone()
                }
            }
            detail["title"] = p["title"].clone();
            detail["checked"] = json!(items(&state["checked"]));
            detail["memo"] = json!(s(&state["memo"]));
            p["detail"] = detail;
        }
        if q["paged"] != "1" || !c.search {
            return Ok(());
        }
        let (find, tag) = (s(&q["q"]).trim().to_lowercase(), s(&q["tag"]));
        check(find.chars().count() <= 120 && tag.len() <= 400, 400)?;
        let offset = q["offset"]
            .as_str()
            .unwrap_or("0")
            .parse::<usize>()
            .map_err(|_| fail(400, "invalid offset"))?;
        let block = items(&d["screen"]["widgets"])
            .iter()
            .find(|w| w["type"] == "posts")
            .cloned()
            .unwrap_or_default();
        let mut rows = d["posts"].as_array().cloned().unwrap_or_default();
        let all = rows.clone();
        let only = items(&block["filter"]);
        rows.retain(|p| only.is_empty() || items(&p["tags"]).iter().any(|t| only.contains(t)));
        // What the assistant wrote under a post counts too, not only its file.
        let said: std::collections::HashSet<String> = if find.is_empty() {
            Default::default()
        } else {
            self.rows(
                "SELECT DISTINCT m.room id FROM messages m JOIN rooms r ON r.id=m.room WHERE r.forum=?1
                 AND json_extract(m.data,'$.author')='engine' AND json_extract(m.data,'$.login') IS NULL
                 AND json_extract(m.data,'$.question') IS NULL AND instr(lower(json_extract(m.data,'$.text')),?2)",
                [id, find.as_str()],
            )?
            .iter()
            .map(|r| s(&r["id"]).to_owned())
            .collect()
        };
        rows.retain(|p| {
            find.is_empty() || said.contains(s(&p["id"])) || {
                let x = &p["detail"];
                let mut text = format!("{}\n{}", s(&p["title"]), s(&x["description"]));
                for part in items(&x["items"])
                    .iter()
                    .chain(items(&x["steps"]))
                    .map(|i| s(&i["text"]))
                    .chain(
                        p["fields"]
                            .as_object()
                            .into_iter()
                            .flatten()
                            .map(|f| s(f.1)),
                    )
                    .chain(items(&p["tags"]).iter().map(s))
                {
                    text.push('\n');
                    text.push_str(part)
                }
                text.to_lowercase().contains(&find)
            }
        });
        let mut tags: Vec<V> = vec![];
        for t in rows.iter().flat_map(|p| items(&p["tags"])) {
            if !tags.contains(t) {
                tags.push(t.clone())
            }
        }
        rows.retain(|p| tag.is_empty() || items(&p["tags"]).iter().any(|t| t == tag));
        let date = |p: &V| s(&p["fields"]["date"]).to_owned();
        match s(&block["sort"]) {
            "title" => rows.sort_by_key(|p| s(&p["title"]).to_owned()),
            "date" => rows.sort_by_key(|p| (date(p).is_empty(), date(p))),
            "dateDesc" => rows.sort_by_key(|p| std::cmp::Reverse(date(p))),
            _ => (),
        }
        let total = rows.len();
        let page: Vec<_> = rows.into_iter().skip(offset).take(PAGE).collect();
        let next = (offset + page.len() < total).then_some(offset + page.len());
        if let Some(focus) = q["focus"].as_str()
            && !page.iter().any(|p| p["id"] == focus)
            && let Some(p) = all.iter().find(|p| p["id"] == focus)
        {
            d["selected"] = p.clone()
        }
        d["posts"] = json!(page);
        d["page"] = json!({"total":total,"next":next,"tags":tags});
        Ok(())
    }
    /// A check mark or memo the owner left on a post.
    pub(super) fn edit_post(&self, forum: &str, version: &V, b: &V) -> Result<V> {
        fields(b, "revision contentVersion postId widgetId itemId value")?;
        check(b["contentVersion"] == *version, 409)?;
        let post = s(&b["postId"]);
        let row = self.one(
            "SELECT coalesce(d.data,'{}') data,coalesce(d.state,'{}') state FROM rooms r LEFT JOIN post_details d ON d.id=r.id
             WHERE r.id=? AND r.forum=? AND r.id NOT IN (SELECT id FROM hidden_rooms)",
            [post, forum],
        )?;
        let data: V = serde_json::from_str(s(&row["data"]))?;
        let mut state: V = serde_json::from_str(s(&row["state"]))?;
        match s(&b["widgetId"]) {
            "items" => {
                let item = s(&b["itemId"]);
                check(
                    b["value"].is_boolean()
                        && items(&data["items"]).iter().any(|i| i["id"] == item),
                    400,
                )?;
                let mut on: Vec<V> = items(&state["checked"]).to_vec();
                on.retain(|v| v != item);
                if flag(&b["value"]) {
                    on.push(json!(item))
                }
                state["checked"] = json!(on);
            }
            "memo" => {
                check(
                    b["value"].is_string() && s(&b["value"]).encode_utf16().count() <= 8000,
                    400,
                )?;
                state["memo"] = b["value"].clone();
            }
            _ => return Err(fail(400, "invalid action")),
        }
        self.execute(
            "INSERT INTO post_details(id,data,state) VALUES(?1,'{}',?2) ON CONFLICT(id) DO UPDATE SET state=?2",
            params![post, state],
        )?;
        Ok(
            json!({"postId":post,"threadId":post,"widgetId":b["widgetId"],"itemId":b["itemId"],
            "action":if b["widgetId"]=="memo"{"note"}else{"check"},"value":b["value"],"wake":false}),
        )
    }
}
fn c_notifies(st: &Store, forum: &str) -> bool {
    flag(&st.c.channel(forum)["notify"])
}
