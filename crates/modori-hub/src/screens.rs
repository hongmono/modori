//! Owner-authored channel screens. Never evaluate commands from a file or request.
use super::*;
use modori_protocol::{ScreenAction, ScreenComponent};
use serde::Deserialize;
use serde_json::Map;
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet, HashSet};

pub(super) type Hashes = BTreeMap<String, [u8; 32]>;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Definition {
    id: String,
    title: String,
    #[serde(default)]
    description: String,
    root: String,
    components: Vec<ScreenComponent>,
    data: Map<String, V>,
    #[serde(default = "default_size")]
    page_size: usize,
    #[serde(default)]
    actions: BTreeMap<String, Rule>,
}
fn default_size() -> usize {
    50
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields, tag = "type", rename_all = "lowercase")]
enum Rule {
    /// Adds a row. An object row gets an `id`, which the other rules look for.
    Append { row: Row },
    /// Changes the row whose `id` the button sends.
    Update { set: BTreeMap<String, Cell> },
    /// Removes the row whose `id` the button sends.
    Delete {},
    /// Hands the values to the assistant, which does what `prompt` says.
    Ask { prompt: String },
}
#[derive(Deserialize)]
#[serde(untagged)]
enum Row {
    List(Vec<Cell>),
    Object(BTreeMap<String, Cell>),
}
impl Rule {
    /// The values a button must send, no more and no less. The assistant takes any.
    fn inputs(&self) -> Option<BTreeSet<&str>> {
        let cells: Vec<&Cell> = match self {
            Rule::Append {
                row: Row::List(row),
            } => row.iter().collect(),
            Rule::Append {
                row: Row::Object(row),
            }
            | Rule::Update { set: row } => row.values().collect(),
            Rule::Delete {} => vec![],
            Rule::Ask { .. } => return None,
        };
        let fields = cells.into_iter().filter_map(|c| match c {
            Cell::Input { field, .. } => Some(field.as_str()),
            _ => None,
        });
        let row = matches!(self, Rule::Update { .. } | Rule::Delete {}).then_some("id");
        Some(fields.chain(row).collect())
    }
    fn valid(&self) -> bool {
        let cell = |c: &Cell| match c {
            Cell::Input { field, .. } => key(field),
            // There is no row yet to count on or to read.
            Cell::Add { .. } | Cell::Write { .. } => matches!(self, Rule::Update { .. }),
            _ => true,
        };
        let object = |m: &BTreeMap<String, Cell>| {
            (1..=32).contains(&m.len()) && m.iter().all(|(k, c)| key(k) && k != "id" && cell(c))
        };
        match self {
            Rule::Append {
                row: Row::List(row),
            } => (1..=32).contains(&row.len()) && row.iter().all(cell),
            Rule::Append {
                row: Row::Object(row),
            }
            | Rule::Update { set: row } => object(row),
            Rule::Delete {} => true,
            Rule::Ask { prompt } => !prompt.trim().is_empty() && prompt.len() <= 8000,
        }
    }
}
#[derive(Deserialize)]
#[serde(untagged, deny_unknown_fields)]
enum Cell {
    Constant(String),
    Number(serde_json::Number),
    Switch(bool),
    Input {
        field: String,
        #[serde(rename = "type")]
        kind: Kind,
    },
    /// Counts up, or down with a number below zero.
    Add {
        add: f64,
        min: Option<f64>,
        max: Option<f64>,
    },
    /// Text in which `{name}` stands for a value of the changed row.
    Write {
        text: String,
    },
}
#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Kind {
    Integer,
    Number,
    Boolean,
    Text,
}

fn key(name: &str) -> bool {
    (1..=80).contains(&name.len())
        && name
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'-'))
}
fn whole(number: f64) -> V {
    if number.fract() == 0. && number.abs() < 1e15 {
        json!(number as i64)
    } else {
        json!(number)
    }
}
/// The part of a change that depends on what the row holds now.
fn derive(row: &mut V, set: &BTreeMap<String, Cell>) -> Result<()> {
    for (name, cell) in set {
        if let Cell::Add { add, min, max } = cell {
            let now = match &row[name] {
                V::Null => 0.,
                held => held
                    .as_f64()
                    .ok_or_else(|| fail(409, "the row holds no number"))?,
            };
            let mut next = ((now + add) * 1e6).round() / 1e6;
            next = min.map_or(next, |least| next.max(least));
            row[name] = whole(max.map_or(next, |most| next.min(most)));
        }
    }
    for (name, cell) in set {
        if let Cell::Write { text } = cell {
            let mut text = text.clone();
            for (other, held) in row.as_object().into_iter().flatten() {
                let held = held.as_str().map_or_else(|| held.to_string(), String::from);
                text = text.replace(&format!("{{{other}}}"), &held);
            }
            row[name] = json!(text.chars().take(500).collect::<String>());
        }
    }
    Ok(())
}
/// The hub folder wins over a screen of the same name in the working folder.
fn folders(c: &Config) -> [PathBuf; 2] {
    [c.dir.join("screens"), c.workspace().join("screens")]
}
fn load(dir: &Path, id: &str) -> Result<(Definition, [u8; 32]), String> {
    if !key(id) || matches!(id, "chat" | "t3" | "__proto__") {
        return Err("파일 이름은 영문·숫자·-·_ 80자 이하".into());
    }
    let path = dir.join(format!("{id}.json"));
    if !path.symlink_metadata().is_ok_and(|m| m.is_file()) {
        return Err("일반 파일이 아님".into());
    }
    let raw = files::read_limited(&path, 1048576)?;
    let mut doc: Definition =
        serde_json::from_slice(&raw).map_err(|e| format!("형식 오류: {e}"))?;
    doc.title = doc.title.trim().to_string();
    let mut ids = HashSet::new();
    if doc.id != id
        || doc.root != "root"
        || !(1..=120).contains(&doc.title.encode_utf16().count())
        || !(1..=100).contains(&doc.page_size)
        || doc.components.len() > 500
        || doc.data.get("rows").is_some_and(|rows| !rows.is_array())
        || !doc
            .components
            .iter()
            .all(|c| key(&c.id) && key(&c.component) && ids.insert(c.id.as_str()))
        || !ids.contains("root")
        || !doc
            .actions
            .iter()
            .all(|(name, rule)| key(name) && rule.valid())
    {
        return Err("id는 파일 이름과, root는 \"root\"와 같아야 하고 컴포넌트 id는 겹치지 않아야 하며 actions 규칙이 맞아야 함".into());
    }
    Ok((doc, Sha256::digest(&raw).into()))
}
const COMPONENTS: &[&str] = &[
    "Heading",
    "Text",
    "Table",
    "BarChart",
    "LineChart",
    "PieChart",
    "Diagram",
    "Progress",
    "Checklist",
    "KeyValue",
    "Divider",
    "Column",
    "Row",
    "List",
    "Card",
    "Tabs",
    "ButtonGroup",
    "Reveal",
    "Button",
    "TextField",
    "Select",
    "ChoicePicker",
    "Toggle",
    "Date",
    "Tag",
    "Badge",
    "Empty",
    "Image",
    "Gallery",
];
/// Mistakes that still open a screen, but not the one that was meant.
fn lint(doc: &Definition) -> Vec<String> {
    let ids: HashSet<_> = doc.components.iter().map(|c| c.id.as_str()).collect();
    let mut out = vec![];
    for c in &doc.components {
        if !COMPONENTS.contains(&c.component.as_str()) {
            out.push(format!("`{}`의 component `{}`는 없음", c.id, c.component))
        }
        let v = serde_json::to_value(c).unwrap_or_default();
        let children = match &v["children"] {
            V::Null => vec![],
            V::Array(list) => list.iter().map(s).collect(),
            template => {
                if !template["path"].is_string() {
                    out.push(format!(
                        "`{}`의 children은 id 배열이거나 {{\"componentId\",\"path\"}}",
                        c.id
                    ))
                }
                vec![s(&template["componentId"])]
            }
        };
        for child in children {
            if !ids.contains(child) {
                out.push(format!("`{}`의 children에 없는 id `{child}`", c.id))
            }
        }
        if let Some(name) = v["action"]["event"]["name"].as_str() {
            match doc.actions.get(name) {
                None => out.push(format!(
                    "`{}`가 부르는 동작 `{name}`이 actions에 없음",
                    c.id
                )),
                Some(rule) => {
                    let sent: BTreeSet<_> = v["action"]["event"]["context"]
                        .as_object()
                        .into_iter()
                        .flat_map(|m| m.keys().map(String::as_str))
                        .collect();
                    if let Some(wanted) = rule.inputs() {
                        for name in wanted.difference(&sent) {
                            out.push(format!("`{}`의 context에 `{name}`이 없음", c.id))
                        }
                        for name in sent.difference(&wanted) {
                            out.push(format!(
                                "`{}`의 context에 있는 `{name}`을 동작이 쓰지 않음. 빼야 함",
                                c.id
                            ))
                        }
                    }
                }
            }
        } else if v.get("action").is_some() {
            out.push(format!(
                "`{}`의 action은 {{\"event\":{{\"name\",\"context\"}}}} 형식",
                c.id
            ))
        }
    }
    out
}
fn definitions(c: &Config) -> impl Iterator<Item = (Definition, [u8; 32])> {
    let mut seen = HashSet::new();
    folders(c)
        .into_iter()
        .flat_map(|dir| {
            fs::read_dir(&dir)
                .into_iter()
                .flatten()
                .filter_map(move |entry| {
                    let name = entry.ok()?.file_name();
                    load(&dir, name.to_str()?.strip_suffix(".json")?).ok()
                })
                .collect::<Vec<_>>()
        })
        .filter(move |(d, _)| seen.insert(d.id.clone()))
}
pub(super) fn titles(c: &Config) -> std::collections::HashMap<String, String> {
    definitions(c).map(|(d, _)| (d.id, d.title)).collect()
}
/// Screens of the working folder that do not open, or not as meant.
pub(super) fn problems(c: &Config) -> Vec<String> {
    let mut out = vec![];
    for (id, _) in files::json_files(&c.workspace().join("screens"), 200) {
        let mut list = match load(&c.workspace().join("screens"), &id) {
            Ok((doc, _)) => lint(&doc),
            Err(why) => vec![why],
        };
        if let Some(Err(why)) = kept(c, &id) {
            out.push(format!("data/{id}.json: {why}"))
        }
        list.truncate(8);
        out.extend(
            list.into_iter()
                .map(|why| format!("screens/{id}.json: {why}")),
        );
    }
    out
}
/// Values and rows of a screen, kept beside the working folder's other data so
/// that the assistant and its programs can read and change them.
fn kept(c: &Config, id: &str) -> Option<Result<Map<String, V>, String>> {
    let path = data::file(c, id);
    if matches!(id, "tasks" | "usage") || !path.is_file() {
        return None;
    }
    Some(files::read_limited(&path, 4 * 1048576).and_then(|raw| {
        match serde_json::from_slice(&raw) {
            Ok(V::Object(map)) if map.get("rows").is_none_or(V::is_array) => Ok(map),
            Ok(_) => Err("{\"rows\":[...]} 형식의 객체여야 함".into()),
            Err(e) => Err(format!("형식 오류: {e}")),
        }
    }))
}

fn value(input: &V, kind: &Kind) -> Result<V> {
    match kind {
        Kind::Boolean => match input {
            V::Bool(on) => Ok(json!(on)),
            V::String(text) if matches!(text.as_str(), "true" | "false") => {
                Ok(json!(text == "true"))
            }
            _ => Err(fail(400, "invalid action")),
        },
        Kind::Number => {
            let number = input
                .as_f64()
                .or_else(|| s(input).trim().parse::<f64>().ok())
                .filter(|n| n.is_finite())
                .ok_or_else(|| fail(400, "invalid action"))?;
            Ok(whole(number))
        }
        Kind::Text => {
            label(input, 500)?;
            Ok(input.clone())
        }
        Kind::Integer => {
            let number = if let Some(s) = input.as_str() {
                check(
                    (1..=15).contains(&s.len())
                        && !s.starts_with('0')
                        && s.bytes().all(|b| b.is_ascii_digit()),
                    400,
                )?;
                s.parse::<u64>()?
            } else {
                input.as_u64().unwrap_or_default()
            };
            check((1..=999_999_999_999_999).contains(&number), 400)?;
            Ok(json!(number))
        }
    }
}
impl Kind {
    fn word(&self) -> &'static str {
        match self {
            Kind::Integer => "a whole number above zero",
            Kind::Number => "a number",
            Kind::Boolean => "true or false",
            Kind::Text => "text up to 500 characters",
        }
    }
}
impl Rule {
    /// What the assistant has to give. Nothing for a button that only asks the assistant.
    fn needs(&self) -> Option<V> {
        let cells: Vec<&Cell> = match self {
            Rule::Append {
                row: Row::List(row),
            } => row.iter().collect(),
            Rule::Append {
                row: Row::Object(row),
            }
            | Rule::Update { set: row } => row.values().collect(),
            Rule::Delete {} => vec![],
            Rule::Ask { .. } => return None,
        };
        let mut out = json!({});
        for c in cells {
            if let Cell::Input { field, kind } = c {
                out[field] = json!(kind.word());
            }
        }
        if matches!(self, Rule::Update { .. } | Rule::Delete {}) {
            out["id"] = json!("the `id` of the row");
        }
        Some(out)
    }
    fn does(&self) -> &'static str {
        match self {
            Rule::Append { .. } => "adds a row",
            Rule::Update { .. } => "changes a row",
            Rule::Delete {} => "removes a row",
            Rule::Ask { .. } => "",
        }
    }
}
/// The assistant's tools for the screens.
impl Store {
    pub(super) fn screen_get(&self, b: &V) -> Result<V> {
        const ROWS: usize = 60;
        fields(b, "id")?;
        let Some(id) = b["id"].as_str() else {
            return Ok(json!({"screens":self.screen_list()}));
        };
        let (doc, hub) = self
            .definition(id)
            .map_err(|_| knowledge::wrong("no such screen; without `id` you get the list"))?;
        let mut data = doc.data;
        let own = if hub { None } else { kept(&self.c, id) };
        let own = own.transpose().map_err(|e| knowledge::wrong(&e))?;
        let whole = own.as_ref().is_some_and(|f| f.contains_key("rows"));
        data.extend(own.unwrap_or_default());
        let mut rows = match data.remove("rows") {
            Some(V::Array(rows)) => rows,
            _ => vec![],
        };
        if !whole {
            rows.extend(self.added_rows(id, -1, 0)?);
        }
        let total = rows.len();
        let mut last = rows.split_off(total.saturating_sub(ROWS));
        // A few long rows are worth more than none.
        while last.len() > 1 && json!(last).to_string().len() > 40_000 {
            last.remove(0);
        }
        let actions: Map<String, V> = doc
            .actions
            .iter()
            .filter_map(|(name, rule)| {
                Some((
                    name.clone(),
                    json!({"does":rule.does(),"needs":rule.needs()?}),
                ))
            })
            .collect();
        let mut out = json!({"id":id,"title":doc.title,"description":doc.description,"rows":last,"total":total,"actions":actions});
        if json!(data).to_string().len() <= 20_000 {
            out["values"] = V::Object(data);
        }
        Ok(out)
    }
    pub(super) fn screen_act(&self, b: &V) -> Result<V> {
        fields(b, "id action values")?;
        let id = s(&b["id"]);
        let wrong = knowledge::wrong;
        let (doc, _) = self
            .definition(id)
            .map_err(|_| wrong("no such screen; see screen_get"))?;
        let needs = doc.actions.get(s(&b["action"])).and_then(Rule::needs);
        let needs = needs.ok_or_else(|| {
            let names: Vec<_> = doc
                .actions
                .iter()
                .filter(|(_, r)| r.needs().is_some())
                .map(|(n, _)| n.as_str())
                .collect();
            wrong(&format!(
                "the actions of this screen are: {}",
                names.join(", ")
            ))
        })?;
        let values = if b["values"].is_null() {
            json!({})
        } else {
            b["values"].clone()
        };
        self.screen_action(id, &json!({"action":b["action"],"values":values}))
            .map_err(|e| match e.downcast_ref::<Failure>() {
                Some(f) if f.0 == 400 => {
                    wrong(&format!("not done; `values` has to be exactly {needs}"))
                }
                Some(_) => wrong(&format!("not done: {e}")),
                None => e,
            })
    }
}
impl Store {
    pub(super) fn screen_list(&self) -> Vec<V> {
        let mut screens: Vec<_> = definitions(&self.c)
            .map(|(d, _)| json!({"id":d.id,"title":d.title,"description":d.description}))
            .collect();
        screens.sort_by(|a, b| s(&a["id"]).cmp(s(&b["id"])));
        screens
    }
    pub(super) fn screen_signatures(&self) -> Hashes {
        // The menu buttons are not a screen, but the app hears of both alike.
        let buttons = fs::read(self.c.workspace().join("buttons.json"))
            .ok()
            .map(|text| ("navigation".into(), Sha256::digest(text).into()));
        definitions(&self.c)
            .map(|(d, h)| {
                let data = fs::read(data::file(&self.c, &d.id)).unwrap_or_default();
                let hash = Sha256::new().chain_update(h).chain_update(data).finalize();
                (d.id, hash.into())
            })
            .chain(buttons)
            .collect()
    }
    pub(super) fn poll_screens(&mut self) -> Result<()> {
        let next = self.screen_signatures();
        for id in self
            .screen_hashes
            .keys()
            .chain(next.keys())
            .collect::<BTreeSet<_>>()
        {
            if next.get(id) != self.screen_hashes.get(id) {
                self.change(id, "space.updated")?;
            }
        }
        self.screen_hashes = next;
        Ok(())
    }
    /// The screen, and whether it belongs to the hub folder instead of the
    /// assistant's.
    fn definition(&self, id: &str) -> Result<(Definition, bool)> {
        folders(&self.c)
            .iter()
            .zip([true, false])
            .find_map(|(dir, hub)| Some((load(dir, id).ok()?.0, hub)))
            .ok_or_else(|| fail(404, "not found"))
    }
    fn added_rows(&self, id: &str, limit: i64, start: i64) -> Result<Vec<V>> {
        if self.scalar(
            "SELECT count(*) FROM sqlite_master WHERE type='table' AND name='screen_rows'",
            [],
        )? == 0
        {
            return Ok(vec![]);
        }
        self.rows(
            "SELECT payload FROM screen_rows WHERE screen=? ORDER BY seq LIMIT ? OFFSET ?",
            params![id, limit, start],
        )?
        .iter()
        .map(|row| Ok(serde_json::from_str(s(&row["payload"]))?))
        .collect()
    }
    pub(super) fn screen_page(&self, id: &str, cursor: &str) -> Result<V> {
        let (mut doc, hub) = self.definition(id)?;
        let invalid = || fail(400, "invalid cursor");
        let file = if hub { None } else { kept(&self.c, id) }.and_then(Result::ok);
        let own = file.as_ref().is_some_and(|f| f.contains_key("rows"));
        doc.data.extend(file.unwrap_or_default());
        let offset = cursor.parse::<usize>().map_err(|_| invalid())?;
        if cursor.len() > 9 || cursor != offset.to_string() {
            return Err(invalid());
        }
        let size = doc.page_size;
        let seed = doc.data.remove("rows");
        let seed_rows = seed.as_ref().and_then(V::as_array);
        let mut rows: Vec<_> = seed_rows
            .into_iter()
            .flatten()
            .skip(offset)
            .take(size + 1)
            .cloned()
            .collect();
        if rows.len() <= size && !own {
            let start = offset.saturating_sub(seed_rows.map_or(0, Vec::len));
            rows.extend(self.added_rows(id, (size + 1 - rows.len()) as i64, start as i64)?);
        }
        if offset > 0 {
            if rows.is_empty() {
                return Err(invalid());
            }
            doc.data.clear();
        }
        let next = (rows.len() > size).then(|| (offset + size).to_string());
        if seed.is_some() || !rows.is_empty() {
            rows.truncate(size);
            doc.data.insert("rows".into(), V::Array(rows));
        }
        Ok(
            json!({"id":id,"title":doc.title,"root":doc.root,"components":doc.components,"data":doc.data,"next":next}),
        )
    }
    pub(super) fn screen_action(&self, id: &str, body: &V) -> Result<V> {
        let (doc, hub) = self.definition(id)?;
        let invalid = || fail(400, "invalid action");
        check(body.is_object(), 400)?;
        let ScreenAction { action, values } =
            serde_json::from_value(body.clone()).map_err(|_| invalid())?;
        let rule = doc.actions.get(&action).ok_or_else(invalid)?;
        let mut used = HashSet::new();
        let mut cell = |cell: &Cell| -> Result<V> {
            Ok(match cell {
                Cell::Constant(text) => json!(text),
                Cell::Number(n) => json!(n),
                Cell::Switch(on) => json!(on),
                Cell::Add { .. } | Cell::Write { .. } => return Err(invalid()),
                Cell::Input { field, kind } => {
                    used.insert(field.clone());
                    value(values.get(field).ok_or_else(invalid)?, kind)?
                }
            })
        };
        let mut object = |cells: &BTreeMap<String, Cell>| -> Result<Map<String, V>> {
            cells
                .iter()
                .filter(|(_, c)| !matches!(c, Cell::Add { .. } | Cell::Write { .. }))
                .map(|(k, c)| Ok((k.clone(), cell(c)?)))
                .collect()
        };
        if let Rule::Ask { prompt } = rule {
            check(
                values.len() <= 32
                    && values
                        .iter()
                        .all(|(k, v)| key(k) && v.to_string().len() <= 8000),
                400,
            )?;
            self.emit("engine", json!({"kind":"screen","screenId":id,"title":doc.title,"action":action,"channelId":"chat",
                "text":prompt,"values":values,"timestamp":now(),"wake":true}))?;
            return Ok(json!({"ok":true}));
        }
        let change = match rule {
            Rule::Append {
                row: Row::List(row),
            } => V::Array(row.iter().map(&mut cell).collect::<Result<_>>()?),
            Rule::Append {
                row: Row::Object(row),
            } => {
                let mut row = object(row)?;
                row.insert("id".into(), json!(uid()));
                V::Object(row)
            }
            Rule::Update { set } => V::Object(object(set)?),
            _ => V::Null,
        };
        let target = matches!(rule, Rule::Update { .. } | Rule::Delete {}).then(|| &values["id"]);
        check(target.is_none_or(|v| v.is_string() || v.is_number()), 400)?;
        check(
            used.len() + usize::from(target.is_some() && !used.contains("id")) == values.len(),
            400,
        )?;
        if hub {
            check(matches!(rule, Rule::Append { .. }), 400)?;
            return self.transactionally(|| {
                self.execute_batch("CREATE TABLE IF NOT EXISTS screen_rows(seq INTEGER PRIMARY KEY, screen TEXT NOT NULL, payload TEXT NOT NULL);
                    CREATE INDEX IF NOT EXISTS screen_rows_page ON screen_rows(screen,seq)")?;
                self.execute(
                    "INSERT INTO screen_rows(screen,payload) VALUES(?,?)",
                    params![id, change],
                )?;
                self.change(id, "space.updated")?;
                Ok(json!({"ok":true}))
            });
        }
        let mut data = match kept(&self.c, id) {
            Some(Ok(data)) => data,
            // The assistant may be in the middle of writing it.
            Some(Err(_)) => return Err(fail(409, "data file is not readable")),
            None => Map::new(),
        };
        // The first change copies what the screen shows now, with rows that an
        // earlier hub kept in its database.
        if !data.contains_key("rows") {
            let mut rows = items(doc.data.get("rows").unwrap_or(&V::Null)).to_vec();
            rows.extend(self.added_rows(id, -1, 0)?);
            data.insert("rows".into(), json!(rows));
        }
        let rows = data["rows"].as_array_mut().ok_or_else(invalid)?;
        if let Some(target) = target {
            let at = rows
                .iter()
                .position(|r| r["id"] == *target)
                .ok_or_else(|| fail(409, "row is gone"))?;
            if matches!(rule, Rule::Delete {}) {
                rows.remove(at);
            } else {
                merge(&mut rows[at], change);
                if let Rule::Update { set } = rule {
                    derive(&mut rows[at], set)?;
                }
            }
        } else {
            check(rows.len() < 5000, 409)?;
            rows.push(change);
        }
        atomic(&data::file(&self.c, id), &serde_json::to_vec_pretty(&data)?)?;
        self.change(id, "space.updated")?;
        Ok(json!({"ok":true}))
    }
}
