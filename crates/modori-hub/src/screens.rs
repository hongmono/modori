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
    Append { row: Vec<Cell> },
}
#[derive(Deserialize)]
#[serde(untagged, deny_unknown_fields)]
enum Cell {
    Constant(String),
    Input {
        field: String,
        #[serde(rename = "type")]
        kind: Kind,
    },
}
#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Kind {
    Integer,
    Text,
}

fn key(name: &str) -> bool {
    (1..=80).contains(&name.len())
        && name
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'-'))
}
/// The hub folder wins over a screen of the same name in the working folder.
fn folders(c: &Config) -> [PathBuf; 2] {
    [c.dir.join("screens"), c.workspace().join("screens")]
}
fn load(dir: &Path, id: &str) -> Option<(Definition, [u8; 32])> {
    if !key(id) || matches!(id, "chat" | "t3" | "__proto__") {
        return None;
    }
    let path = dir.join(format!("{id}.json"));
    let meta = path.symlink_metadata().ok()?;
    if !meta.is_file() || meta.len() > 1048576 {
        return None;
    }
    let raw = fs::read(path).ok()?;
    let mut doc: Definition = serde_json::from_slice(&raw).ok()?;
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
        || !doc.actions.iter().all(|(name, Rule::Append { row })| {
            key(name)
                && (1..=32).contains(&row.len())
                && row.iter().all(|cell| match cell {
                    Cell::Constant(_) => true,
                    Cell::Input { field, .. } => key(field),
                })
        })
    {
        return None;
    }
    Some((doc, Sha256::digest(&raw).into()))
}

fn value(input: &V, kind: &Kind) -> Result<V> {
    match kind {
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
impl Store {
    fn definitions(&self) -> impl Iterator<Item = (Definition, [u8; 32])> {
        let mut seen = HashSet::new();
        folders(&self.c)
            .into_iter()
            .flat_map(|dir| {
                fs::read_dir(&dir)
                    .into_iter()
                    .flatten()
                    .filter_map(move |entry| {
                        let name = entry.ok()?.file_name();
                        load(&dir, name.to_str()?.strip_suffix(".json")?)
                    })
                    .collect::<Vec<_>>()
            })
            .filter(move |(d, _)| seen.insert(d.id.clone()))
    }
    pub(super) fn screen_list(&self) -> Vec<V> {
        let mut screens: Vec<_> = self
            .definitions()
            .map(|(d, _)| json!({"id":d.id,"title":d.title,"description":d.description}))
            .collect();
        screens.sort_by(|a, b| s(&a["id"]).cmp(s(&b["id"])));
        screens
    }
    pub(super) fn screen_signatures(&self) -> Hashes {
        self.definitions().map(|(d, h)| (d.id, h)).collect()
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
    fn definition(&self, id: &str) -> Result<Definition> {
        folders(&self.c)
            .iter()
            .find_map(|dir| load(dir, id))
            .map(|(d, _)| d)
            .ok_or_else(|| fail(404, "not found"))
    }
    pub(super) fn screen_page(&self, id: &str, cursor: &str) -> Result<V> {
        let mut doc = self.definition(id)?;
        let invalid = || fail(400, "invalid cursor");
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
        if rows.len() <= size
            && self.scalar(
                "SELECT count(*) FROM sqlite_master WHERE type='table' AND name='screen_rows'",
                [],
            )? != 0
        {
            let start = offset.saturating_sub(seed_rows.map_or(0, Vec::len));
            for row in self.rows(
                "SELECT payload FROM screen_rows WHERE screen=? ORDER BY seq LIMIT ? OFFSET ?",
                params![id, (size + 1 - rows.len()) as i64, start as i64],
            )? {
                rows.push(serde_json::from_str(s(&row["payload"]))?)
            }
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
        let doc = self.definition(id)?;
        let invalid = || fail(400, "invalid action");
        check(body.is_object(), 400)?;
        let ScreenAction { action, values } =
            serde_json::from_value(body.clone()).map_err(|_| invalid())?;
        let Rule::Append { row } = doc.actions.get(&action).ok_or_else(invalid)?;
        let mut used = HashSet::new();
        let mut output = vec![];
        for cell in row {
            output.push(match cell {
                Cell::Constant(text) => json!(text),
                Cell::Input { field, kind } => {
                    used.insert(field);
                    value(values.get(field).ok_or_else(invalid)?, kind)?
                }
            });
        }
        check(used.len() == values.len(), 400)?;
        self.transactionally(|| {
            self.execute_batch("CREATE TABLE IF NOT EXISTS screen_rows(seq INTEGER PRIMARY KEY, screen TEXT NOT NULL, payload TEXT NOT NULL);
                CREATE INDEX IF NOT EXISTS screen_rows_page ON screen_rows(screen,seq)")?;
            self.execute(
                "INSERT INTO screen_rows(screen,payload) VALUES(?,?)",
                params![id, V::Array(output)],
            )?;
            self.change(id, "space.updated")?;
            Ok(json!({"ok":true}))
        })
    }
}
