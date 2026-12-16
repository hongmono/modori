//! Phone home-screen widgets. A widget is a `spaces` row with kind "widget", so it
//! shares data patches, revisions, archive and change events with spaces. Its component
//! tree uses the channel-screen binding syntax. Values are resolved here, and a phone
//! never receives the rest of a source space. An app can only name a declared action.
//! The picture behind the components is in `widget_art`.
use super::*;
use modori_protocol::ScreenComponent;
use serde::Deserialize;
use serde_json::Map;
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, HashSet};

/// A command that has not changed the real state by then is withdrawn and reported as failed.
pub(super) const ACTION_MS: i64 = 20_000;
const FAILURE_MS: i64 = 60_000;
const REQUEST_MS: i64 = 10_000;
const PUSH_MS: i64 = 3_000;
const MAX_WIDGETS: i64 = 20;

#[derive(Default)]
pub(super) struct Signal {
    hash: Option<[u8; 32]>,
    sent: i64,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Definition {
    title: String,
    components: Vec<ScreenComponent>,
    /// An HTML space that holds the data and receives commands. Own data when absent.
    #[serde(default)]
    source: Option<String>,
    #[serde(default)]
    actions: BTreeMap<String, Rule>,
    /// A true value marks the content as old, for example when a device bridge is offline.
    #[serde(default)]
    stale: Option<V>,
    /// Data key that asks the extension behind the source for fresh values.
    #[serde(default)]
    request: Option<String>,
    /// Room opened by a tap outside the buttons.
    #[serde(default)]
    open: Option<String>,
    #[serde(default)]
    style: Style,
    /// Pictures drawn behind the components. The first one that fits the size is used.
    #[serde(default)]
    art: Vec<widget_art::Art>,
}
#[derive(Deserialize, Default)]
#[serde(deny_unknown_fields, default)]
struct Style {
    /// Opacity of the card in percent. The picture keeps its own transparency.
    background: Option<u8>,
    #[allow(dead_code)]
    text: Option<Tone>,
    /// A faint panel behind text, for a transparent widget over a photo.
    #[allow(dead_code)]
    backing: bool,
}
#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Tone {
    Auto,
    Light,
    Dark,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields, tag = "type", rename_all = "lowercase")]
enum Rule {
    /// Same contract as HTML spaces: write commands.<key>, then read done.<key> and errors.<key>.
    Command { key: String, values: Map<String, V> },
}

pub(super) fn path_of(v: &V) -> Option<&str> {
    let o = v.as_object().filter(|o| o.len() == 1)?;
    o.get("path")?.as_str()
}
/// JSON Pointer, plus `field=value` to select one object of an array regardless of its order.
fn resolve<'a>(data: &'a V, path: &str) -> &'a V {
    let mut at = data;
    for part in path.split('/').skip(1) {
        let part = part.replace("~1", "/").replace("~0", "~");
        at = match at {
            V::Array(list) => match part.split_once('=') {
                Some((field, value)) => list.iter().find(|x| x[field] == value),
                None => part.parse::<usize>().ok().and_then(|i| list.get(i)),
            },
            V::Object(map) => map.get(&part),
            _ => None,
        }
        .unwrap_or(&V::Null);
    }
    at
}
pub(super) fn bound<'a>(v: &'a V, data: &'a V) -> &'a V {
    path_of(v).map_or(v, |path| resolve(data, path))
}
fn event(v: &V) -> Option<&str> {
    v["event"]["name"].as_str()
}
fn on(v: &V) -> bool {
    v == true || v == "on"
}
pub(super) fn clip(v: &V, max: usize) -> V {
    match v {
        V::String(t) => json!(t.chars().take(max).collect::<String>()),
        V::Number(_) | V::Bool(_) => v.clone(),
        _ => V::Null,
    }
}
fn allowed(kind: &str) -> Option<&'static str> {
    Some(match kind {
        "Column" | "Row" | "Canvas" => "children",
        "Heading" | "Text" => "text size align color",
        "KeyValue" => "key value",
        "Progress" => "label value",
        "List" => "items title detail start end day max empty skip",
        "Countdown" => "label items title start value empty day size align color",
        "Toggle" => "label value enabled on off look icon",
        "Button" => "label action look primary",
        _ => return None,
    })
}
pub(super) fn binding(v: &V) -> Result<()> {
    if v.is_object() {
        let path = path_of(v).ok_or(fail(400, "invalid binding"))?;
        check(path.starts_with('/') && path.len() <= 300, 400)?;
    } else {
        check(!v.is_array() && v.to_string().len() <= 2000, 400)?;
    }
    Ok(())
}
/// Width and height limits in dp, so one definition can suit a folded and an unfolded phone.
pub(super) fn when(v: &V) -> Result<()> {
    fields(v, "minWidth maxWidth minHeight maxHeight")?;
    check(
        v.as_object()
            .unwrap()
            .values()
            .all(|v| v.as_u64().is_some_and(|n| n <= 2000)),
        400,
    )
}
/// Left, top, width and height in percent of the widget.
fn frame(v: &V) -> Result<()> {
    let b: Vec<f64> = items(v).iter().filter_map(V::as_f64).collect();
    check(
        b.len() == 4
            && items(v).len() == 4
            && b.iter().all(|n| (0.0..=100.0).contains(n))
            && b[0] + b[2] <= 100.0
            && b[1] + b[3] <= 100.0
            && b[2] > 0.0
            && b[3] > 0.0,
        400,
    )
}

fn validate(def: &Definition) -> Result<()> {
    let bad = |text: &str| fail(400, text);
    check(def.style.background.is_none_or(|n| n <= 100), 400)?;
    check(def.art.len() <= 4, 400)?;
    for art in &def.art {
        art.validate()?;
    }
    label(&json!(def.title), 60)?;
    check((1..=40).contains(&def.components.len()), 400)?;
    check(def.actions.len() <= 20, 400)?;
    for (name, Rule::Command { key, values }) in &def.actions {
        check(valid_id(name) && (1..=80).contains(&key.len()), 400)?;
        check(
            !matches!(key.as_str(), "prototype" | "__proto__" | "constructor"),
            400,
        )?;
        // The hub adds the command ID. Nested or null values cannot pass through a merge patch.
        check(
            values.len() <= 8
                && !values.contains_key("id")
                && values
                    .values()
                    .all(|v| !v.is_null() && !v.is_object() && !v.is_array())
                && json!(values).to_string().len() <= 1000,
            400,
        )?;
    }
    if let Some(stale) = &def.stale {
        path_of(stale).ok_or_else(|| bad("stale needs a path"))?;
        binding(stale)?;
    }
    for id in def.open.iter().chain(&def.request).chain(&def.source) {
        check(valid_id(id), 400)?;
    }
    let mut nodes = BTreeMap::new();
    for c in &def.components {
        check(
            valid_id(&c.id) && nodes.insert(c.id.as_str(), c).is_none(),
            400,
        )?;
        let keys = allowed(&c.component).ok_or_else(|| bad("unsupported component"))?;
        let extra = json!(c.extra);
        fields(&extra, &format!("{keys} when box"))?;
        let action = |v: &V| -> Result<()> {
            let name = event(v).ok_or_else(|| bad("invalid action"))?;
            def.actions
                .contains_key(name)
                .then_some(())
                .ok_or_else(|| bad("undeclared action"))
        };
        for (k, v) in &c.extra {
            match (c.component.as_str(), k.as_str()) {
                (_, "children") => check(items(v).iter().all(V::is_string), 400)?,
                (_, "action" | "on" | "off") => action(v)?,
                ("List" | "Countdown", "title" | "detail" | "start" | "end") => {
                    check(valid_id(s(v)), 400)?
                }
                (_, "items") => check(v.is_array() || path_of(v).is_some(), 400)?,
                (_, "skip") => check(v == "next", 400)?,
                (_, "icon") => check(matches!(s(v), "light" | "power"), 400)?,
                (_, "primary") => check(v.is_boolean(), 400)?,
                (_, "day") => check(v == "today", 400)?,
                (_, "max") => check((1..=20).contains(&n(v)), 400)?,
                (_, "when") => {
                    check(c.id != "root", 400)?;
                    when(v)?
                }
                (_, "box") => frame(v)?,
                (_, "size") => check((10..=72).contains(&n(v)), 400)?,
                (_, "align") => check(matches!(s(v), "start" | "center" | "end"), 400)?,
                (_, "look") => check(matches!(s(v), "card" | "area"), 400)?,
                (_, "color") => check(
                    s(v).len() == 7
                        && s(v).starts_with('#')
                        && s(v)[1..].bytes().all(|b| b.is_ascii_hexdigit()),
                    400,
                )?,
                _ => binding(v)?,
            }
        }
        let has = |list: &str| list.split_whitespace().all(|k| c.extra.contains_key(k));
        check(
            has(match c.component.as_str() {
                "Column" | "Row" | "Canvas" => "children",
                "List" => "items title",
                "Toggle" => "label value on off",
                "Button" => "label action",
                "KeyValue" => "key value",
                "Progress" => "label value",
                "Countdown" => "",
                _ => "text",
            }),
            400,
        )?;
        check(
            c.component != "Countdown" || has("value") || has("items start"),
            400,
        )?;
    }
    fn walk<'a>(
        id: &'a str,
        nodes: &BTreeMap<&'a str, &'a ScreenComponent>,
        seen: &mut HashSet<&'a str>,
        depth: usize,
    ) -> Result<()> {
        let node = nodes.get(id).ok_or(fail(400, "missing component"))?;
        check(depth <= 4 && seen.insert(id), 400)?;
        let canvas = node.component == "Canvas";
        check(!canvas || depth == 0, 400)?;
        for child in node.extra.get("children").map(items).unwrap_or_default() {
            let placed = nodes
                .get(s(child))
                .is_some_and(|c| c.extra.contains_key("box"));
            (placed == canvas)
                .then_some(())
                .ok_or(fail(400, "a box belongs to each child of a Canvas"))?;
            walk(s(child), nodes, seen, depth + 1)?;
        }
        Ok(())
    }
    let mut seen = HashSet::new();
    walk("root", &nodes, &mut seen, 0)?;
    check(seen.len() == nodes.len(), 400)
}
pub(super) fn validate_doc(doc: &V) -> Result<()> {
    let mut input = json!({});
    for k in [
        "title",
        "components",
        "source",
        "actions",
        "stale",
        "request",
        "open",
        "style",
        "art",
    ] {
        if let Some(v) = doc.get(k) {
            input[k] = v.clone();
        }
    }
    let def = serde_json::from_value(input.clone()).map_err(|_| fail(400, "invalid widget"))?;
    validate(&def)?;
    // Pictures have their own limits.
    remove(&mut input, "art");
    check(input.to_string().len() <= 131072, 400)
}

/// What the button did, judged from the source data rather than from the request.
fn progress(request: &V, data: &V, shown: Option<&V>) -> &'static str {
    if request.is_null() {
        return "idle";
    }
    let age = ms() - n(&request["at"]);
    if flag(&request["failed"]) {
        return if age < ACTION_MS + FAILURE_MS {
            "failed"
        } else {
            "idle"
        };
    }
    let key = s(&request["key"]);
    let finished = data["done"][key] == request["id"];
    if finished && data["errors"][key].as_str().is_some_and(|e| !e.is_empty()) {
        return if age < ACTION_MS + FAILURE_MS {
            "failed"
        } else {
            "idle"
        };
    }
    let reached = match (request["want"].as_bool(), shown) {
        (Some(want), Some(value)) => on(value) == want,
        _ => true,
    };
    if finished && reached {
        "idle"
    } else if age < ACTION_MS {
        "pending"
    } else if finished && age >= ACTION_MS + FAILURE_MS {
        "idle"
    } else {
        "failed"
    }
}

/// Replace bindings with values. The result is all a client needs to draw the widget.
fn render(doc: &V, data: &V) -> Vec<V> {
    let mut out = vec![];
    for c in items(&doc["components"]) {
        let mut node = c.clone();
        let kind = s(&c["component"]);
        if matches!(kind, "List" | "Countdown") && c.get("items").is_some() {
            let rows: Vec<V> = items(bound(&c["items"], data))
                .iter()
                .take(50)
                .map(|row| {
                    let mut item = json!({});
                    for field in ["title", "detail", "start", "end"] {
                        if let Some(name) = c[field].as_str() {
                            item[field] = clip(&row[name], 200);
                        }
                    }
                    item
                })
                .collect();
            remove(&mut node, "title detail start end");
            node["items"] = json!(rows);
        }
        for key in ["text", "label", "key", "value", "empty", "enabled"] {
            if let Some(v) = c.get(key) {
                node[key] = clip(bound(v, data), 500);
            }
        }
        let request = |v: &V| {
            let key = &doc["actions"][event(v).unwrap_or_default()]["key"];
            &doc["requests"][s(key)]
        };
        if kind == "Toggle" {
            node["state"] = json!(progress(request(&c["on"]), data, Some(&node["value"])));
            node["value"] = json!(on(&node["value"]));
            node["enabled"] = json!(node["enabled"] != false);
            node["on"] = json!(event(&c["on"]));
            node["off"] = json!(event(&c["off"]));
        } else if kind == "Button" {
            // Another control may use the same command key. Only show this button's own request.
            let req = request(&c["action"]);
            let mine = req["action"].as_str() == event(&c["action"]);
            let state = if mine {
                progress(req, data, None)
            } else {
                "idle"
            };
            node["state"] = json!(state);
            node["action"] = json!(event(&c["action"]));
        }
        out.push(node);
    }
    out
}

impl Store {
    fn widget_rows(&self) -> Result<Vec<V>> {
        self.rows("SELECT data,contentVersion FROM spaces WHERE archived=0 AND json_extract(data,'$.kind')='widget' ORDER BY rowid", [])?
            .iter()
            .map(|r| {
                let mut d: V = serde_json::from_str(s(&r["data"]))?;
                d["contentVersion"] = r["contentVersion"].clone();
                Ok(d)
            })
            .collect()
    }
    pub(super) fn widget_doc(&self, id: &str) -> Result<V> {
        let r = self.one("SELECT data,contentVersion FROM spaces WHERE archived=0 AND id=? AND json_extract(data,'$.kind')='widget'", [id])?;
        let mut d: V = serde_json::from_str(s(&r["data"]))?;
        d["contentVersion"] = r["contentVersion"].clone();
        Ok(d)
    }
    /// The row that owns this widget's data and commands.
    pub(super) fn widget_data(&self, doc: &V) -> Result<V> {
        let Some(id) = doc["source"].as_str() else {
            return Ok(doc["data"].clone());
        };
        let r = self.one("SELECT json_extract(data,'$.data') data FROM spaces WHERE archived=0 AND id=? AND json_extract(data,'$.kind')='html'", [id])?;
        Ok(serde_json::from_str(r["data"].as_str().unwrap_or("{}"))?)
    }
    /// Merge into the data owner through the same limits and version counter as `space data`.
    fn widget_write(&self, doc: &V, delta: &V) -> Result<()> {
        let id = doc["source"].as_str().unwrap_or(s(&doc["id"]));
        let row = self.one("SELECT data FROM spaces WHERE archived=0 AND id=?", [id])?;
        let mut owner: V = serde_json::from_str(s(&row["data"]))?;
        spaces::patch(&mut owner["data"], delta)?;
        spaces::bounded(&owner["data"], 65536)?;
        self.execute(
            "UPDATE spaces SET data=?,contentVersion=contentVersion+1 WHERE id=?",
            params![owner, id],
        )?;
        self.change(id, "space.updated")
    }
    fn widget_source(&self, doc: &V) -> Result<()> {
        if let Some(id) = doc["source"].as_str() {
            check(!self.c.managed(id), 400)?;
            check(doc.get("data").is_none_or(|d| d == &json!({})), 400)?;
            self.widget_data(doc)
                .map_err(|_| fail(400, "source needs an HTML space"))?;
        }
        Ok(())
    }

    pub(super) fn widget_show(&self, id: &str) -> Result<V> {
        let mut d = self.widget_doc(id)?;
        let data = self.widget_data(&d).unwrap_or_default();
        d["preview"] = json!(render(&d, &data));
        self.widget_art_sources(&mut d)?;
        remove(
            &mut d,
            "kind attached forum placement schedule refresh requests artVersion",
        );
        Ok(d)
    }
    pub(super) fn widget_index(&self, archived: bool) -> Result<V> {
        let rows = self.rows("SELECT id,json_extract(data,'$.title') title,json_extract(data,'$.revision') revision,json_extract(data,'$.source') source FROM spaces WHERE archived=? AND json_extract(data,'$.kind')='widget' ORDER BY rowid", [archived])?;
        Ok(json!({"widgets":rows}))
    }
    pub(super) fn widget_create(&self, b: &V) -> Result<V> {
        self.transactionally(|| {
            check(
                self.scalar("SELECT count(*) FROM spaces WHERE archived=0 AND json_extract(data,'$.kind')='widget'", [])? < MAX_WIDGETS,
                409,
            )?;
            let id = format!("widget-{}", uid());
            // Attached without a forum: no room, drawer entry or pinned tab is created.
            let mut d = json!({"data":{}});
            check(b.is_object(), 400)?;
            merge(&mut d, b.clone());
            fields(
                &d,
                "title components data source actions stale request open style art",
            )?;
            check(d["data"].is_object(), 400)?;
            spaces::bounded(&d["data"], 65536)?;
            validate_doc(&d)?;
            self.widget_source(&d)?;
            self.widget_art_save(&id, &mut d)?;
            merge(&mut d, json!({"id":id,"revision":1,"kind":"widget","attached":true,"forum":false,"placement":"hidden","schedule":null,"refresh":null}));
            self.execute("INSERT INTO spaces(id,data) VALUES(?,?)", params![id, d])?;
            self.change(&id, "space.updated")?;
            self.widget_show(&id)
        })
    }
    /// Replaces the definition and keeps the saved data unless new data is given.
    fn widget_set(&self, id: &str, b: &V) -> Result<()> {
        fields(
            b,
            "revision title components data source actions stale request open style art",
        )?;
        let old = self.widget_doc(id)?;
        check(old["revision"] == positive(&b["revision"])?, 409)?;
        let mut d = b.clone();
        if d.get("data").is_none() {
            d["data"] = if d["source"].is_string() {
                json!({})
            } else {
                old["data"].clone()
            };
        }
        check(d["data"].is_object(), 400)?;
        spaces::bounded(&d["data"], 65536)?;
        validate_doc(&d)?;
        self.widget_source(&d)?;
        self.widget_art_save(id, &mut d)?;
        merge(
            &mut d,
            json!({"id":id,"requests":old["requests"],"revision":n(&old["revision"]) + 1,"kind":"widget","attached":true,"forum":false,"placement":"hidden","schedule":null,"refresh":null}),
        );
        self.execute("UPDATE spaces SET data=? WHERE id=?", params![d, id])?;
        self.change(id, "space.updated")
    }
    pub(super) fn widget_edit(&mut self, id: &str, cmd: &str, b: &V) -> Result<V> {
        if cmd == "restore" {
            let row = self.one(
                "SELECT json_extract(data,'$.kind') kind FROM spaces WHERE id=?",
                [id],
            )?;
            check(row["kind"] == "widget", 404)?;
            check(
                items(&self.widget_index(false)?["widgets"]).len() < MAX_WIDGETS as usize,
                409,
            )?;
        } else {
            let doc = self.widget_doc(id)?;
            // Data of a shared source is edited with `space data` by its owner.
            check(cmd != "data" || doc["source"].is_null(), 409)?;
        }
        match cmd {
            "set" => self.transactionally(|| self.widget_set(id, b))?,
            "data" | "restore" => {
                self.edit_space(id, cmd, b, true, false)?;
            }
            "archive" => return self.edit_space(id, cmd, b, true, false),
            _ => return Err(fail(404, "not found")),
        }
        self.widget_show(id)
    }

    fn widget_view(&self, doc: &V) -> Result<V> {
        let data = self.widget_data(doc);
        let missing = data.is_err();
        let data = data.unwrap_or_default();
        Ok(
            json!({"id":doc["id"],"title":doc["title"],"root":"root","components":render(doc,&data),
            "style":doc["style"],"art":widget_art::feed(doc,&data),"open":doc["open"],"stale":missing || flag(bound(&doc["stale"], &data))}),
        )
    }
    /// All widgets for the owner's devices. `refresh` also asks extensions for current values.
    pub(super) fn widget_feed(&mut self, refresh: bool) -> Result<V> {
        self.widget_expire()?;
        let mut refreshing = false;
        if refresh {
            let mut asked = HashSet::new();
            for doc in self.widget_rows()? {
                let Some(key) = doc["request"].as_str() else {
                    continue;
                };
                let owner = doc["source"].as_str().unwrap_or(s(&doc["id"])).to_owned();
                if !asked.insert((owner.clone(), key.to_owned())) {
                    continue;
                }
                let slot = format!("{owner}/{key}");
                let recent = self
                    .widget_requests
                    .get(&slot)
                    .is_some_and(|at| ms() - at < REQUEST_MS);
                if recent
                    || self
                        .transactionally(|| self.widget_write(&doc, &json!({key:uid()})))
                        .is_err()
                {
                    continue;
                }
                self.widget_requests.insert(slot, ms());
                refreshing = true;
            }
        }
        let widgets = self
            .widget_rows()?
            .iter()
            .map(|d| self.widget_view(d))
            .collect::<Result<Vec<_>>>()?;
        Ok(json!({"at":now(),"refreshing":refreshing,"widgets":widgets}))
    }
    /// The owner may change the background from the app. Everything else belongs to the assistant.
    pub(super) fn widget_style(&self, id: &str, b: &V) -> Result<V> {
        fields(b, "background")?;
        self.transactionally(|| {
            let mut doc = self.widget_doc(id)?;
            remove(&mut doc, "contentVersion");
            let mut style = doc["style"].clone();
            if !style.is_object() {
                style = json!({});
            }
            let old = s(&style["text"]).to_owned();
            style["background"] = match s(&b["background"]) {
                "paper" => json!(100),
                "half" => json!(80),
                "clear" => json!(0),
                _ => return Err(fail(400, "invalid background")),
            };
            // Over a photo, theme colors can vanish. On a card they are right again.
            style["text"] = match (s(&b["background"]), old.as_str()) {
                ("clear", "dark") => json!("dark"),
                ("clear", _) => json!("light"),
                _ => json!("auto"),
            };
            doc["style"] = style;
            doc["revision"] = json!(n(&doc["revision"]) + 1);
            self.execute("UPDATE spaces SET data=? WHERE id=?", params![doc, id])?;
            self.change(id, "space.updated")?;
            Ok(json!({"ok":true}))
        })
    }
    pub(super) fn widget_action(&mut self, id: &str, b: &V) -> Result<V> {
        fields(b, "action")?;
        self.widget_expire()?;
        self.transactionally(|| {
            let mut doc = self.widget_doc(id)?;
            let name = s(&b["action"]).to_owned();
            let rule = doc["actions"]
                .get(&name)
                .cloned()
                .ok_or(fail(400, "invalid action"))?;
            let Rule::Command { key, values } = serde_json::from_value(rule)?;
            let data = self.widget_data(&doc)?;
            let mut want = V::Null;
            for c in items(&doc["components"]) {
                let is = |v: &V| event(v) == Some(&name);
                if c["component"] != "Toggle" || !(is(&c["on"]) || is(&c["off"])) {
                    continue;
                }
                check(
                    c.get("enabled")
                        .is_none_or(|v| bound(v, &data) != &json!(false)),
                    409,
                )?;
                want = json!(is(&c["on"]));
            }
            // One command per device at a time, across every widget and phone.
            for other in self.widget_rows()? {
                let same = other["source"] == doc["source"]
                    && (doc["source"].is_string() || other["id"] == doc["id"]);
                let req = &other["requests"][&key];
                let busy = !req.is_null()
                    && !flag(&req["failed"])
                    && data["done"][&key] != req["id"]
                    && ms() - n(&req["at"]) < ACTION_MS;
                check(!(same && busy), 409)?;
            }
            let command = uid();
            let mut body = json!(values);
            body["id"] = json!(command);
            // Null first: a merge patch would otherwise keep fields of the previous command.
            self.widget_write(&doc, &json!({"commands":{&key:null}}))?;
            self.widget_write(&doc, &json!({"commands":{&key:body}}))?;
            if doc["source"].is_null() {
                doc = self.widget_doc(id)?;
            }
            remove(&mut doc, "contentVersion");
            doc["requests"][&key] =
                json!({"id":command,"key":key,"action":name,"want":want,"at":ms()});
            self.execute("UPDATE spaces SET data=? WHERE id=?", params![doc, id])?;
            self.change(id, "space.updated")?;
            Ok(json!({"ok":true}))
        })
    }
    /// Withdraw commands nobody picked up, so a light never changes long after the tap.
    pub(super) fn widget_expire(&self) -> Result<()> {
        for doc in self.widget_rows()? {
            let Some(requests) = doc["requests"].as_object() else {
                continue;
            };
            for (key, req) in requests {
                if flag(&req["failed"]) || ms() - n(&req["at"]) < ACTION_MS {
                    continue;
                }
                let data = self.widget_data(&doc).unwrap_or_default();
                if data["done"][key] == req["id"] {
                    continue;
                }
                self.transactionally(|| {
                    if data["commands"][key]["id"] == req["id"] {
                        self.widget_write(&doc, &json!({"commands":{key:null}}))?;
                    }
                    let id = s(&doc["id"]);
                    let mut next = self.widget_doc(id)?;
                    remove(&mut next, "contentVersion");
                    next["requests"][key]["failed"] = json!(true);
                    self.execute("UPDATE spaces SET data=? WHERE id=?", params![next, id])?;
                    self.change(id, "space.updated")
                })?;
            }
        }
        Ok(())
    }
    /// Push only when something a phone draws has changed. The message carries no content.
    pub(super) fn widget_signal(&mut self) -> Result<()> {
        if self.plugin.is_none() {
            return Ok(());
        }
        let views = self
            .widget_rows()?
            .iter()
            .map(|d| self.widget_view(d))
            .collect::<Result<Vec<_>>>()?;
        let hash: [u8; 32] = Sha256::digest(json!(views).to_string()).into();
        let Some(last) = self.widget_push.hash else {
            self.widget_push.hash = Some(hash);
            return Ok(());
        };
        // Within the interval keep the old hash. The poll loop sends the latest state.
        if last == hash || ms() - self.widget_push.sent < PUSH_MS {
            return Ok(());
        }
        self.widget_push = Signal {
            hash: Some(hash),
            sent: ms(),
        };
        self.rpc("notify", json!({"widgets":true}))?;
        Ok(())
    }
}
