//! The picture behind a widget's components: SVG text written by the assistant. The hub
//! fills in data values and checks the drawing. The phone draws it at its exact size, fills
//! in the colors of the current theme and keeps a copy for offline use.
use super::{widgets::*, *};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::{collections::BTreeMap, sync::LazyLock, sync::mpsc};

/// Colors the phone fills in for light and dark.
const COLORS: [&str; 5] = ["surface", "text", "muted", "accent", "line"];
static TOKEN: LazyLock<regex::Regex> =
    LazyLock::new(|| regex::Regex::new(r"\{\{([A-Za-z][A-Za-z0-9_-]*)\}\}").unwrap());

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Art {
    /// Absent once saved. The source then lives in `space_html`.
    #[serde(default)]
    svg: Option<String>,
    /// Read aloud by a screen reader. Empty for pure decoration.
    alt: V,
    #[serde(default)]
    when: Option<V>,
    #[serde(default)]
    values: BTreeMap<String, V>,
}
impl Art {
    pub(super) fn validate(&self) -> Result<()> {
        check(self.alt.is_string() || path_of(&self.alt).is_some(), 400)?;
        binding(&self.alt)?;
        if let Some(svg) = &self.svg {
            check(!svg.is_empty() && svg.len() <= modori_art::MAX_SVG, 400)?;
        }
        if let Some(v) = &self.when {
            when(v)?
        }
        check(self.values.len() <= 40, 400)?;
        for (name, v) in &self.values {
            check(valid_id(name) && !COLORS.contains(&name.as_str()), 400)?;
            if v["map"].is_object() {
                fields(v, "path map")?;
                check(s(&v["path"]).starts_with('/'), 400)?;
                check(
                    v["map"].as_object().unwrap().values().all(V::is_string),
                    400,
                )?;
                check(v.to_string().len() <= 4000, 400)?;
            } else {
                binding(v)?
            }
        }
        Ok(())
    }
}

/// `map` turns a state into a color or number. `*` covers every other value.
fn value(v: &V, data: &V) -> String {
    let plain = |v: &V| match clip(v, 200) {
        V::String(t) => t,
        V::Null => String::new(),
        other => other.to_string(),
    };
    let Some(map) = v["map"].as_object() else {
        return plain(bound(v, data));
    };
    let key = plain(bound(&json!({"path":v["path"]}), data));
    plain(map.get(&key).or_else(|| map.get("*")).unwrap_or(&V::Null))
}
fn values(art: &V, data: &V) -> BTreeMap<String, String> {
    let list = art["values"].as_object();
    list.into_iter()
        .flatten()
        .map(|(k, v)| (k.clone(), value(v, data)))
        .collect()
}
/// Data stays text: it cannot add elements, attributes or another token.
fn escape(text: &str) -> String {
    let mut out = String::new();
    for c in text.chars() {
        match c {
            '&' => out += "&amp;",
            '<' => out += "&lt;",
            '>' => out += "&gt;",
            '"' => out += "&quot;",
            '\'' => out += "&apos;",
            '{' | '}' => {}
            c if c.is_control() => {}
            c => out.push(c),
        }
    }
    out
}
fn fill(svg: &str, values: &BTreeMap<String, String>) -> String {
    TOKEN
        .replace_all(svg, |m: &regex::Captures| {
            values
                .get(&m[1])
                .map_or_else(|| m[0].to_owned(), |v| escape(v))
        })
        .into_owned()
}
fn colored(svg: &str, dark: bool) -> String {
    let colors = if dark {
        ["#151515", "#F0EFEC", "#96958D", "#D97757", "#292929"]
    } else {
        ["#FCFAF7", "#141414", "#6B6862", "#D97757", "#E5E2DC"]
    };
    let values = COLORS.iter().zip(colors);
    fill(
        svg,
        &values.map(|(k, v)| (k.to_string(), v.into())).collect(),
    )
}

/// Draws on its own thread, so a slow or broken drawing cannot hold up the hub.
fn draw(svg: String, width: f32, height: f32) -> Result<Vec<u8>> {
    let (send, result) = mpsc::channel();
    std::thread::spawn(move || {
        let png = modori_art::check(&svg).and_then(|()| {
            modori_art::render(&svg, &modori_art::Fonts::system(), width, height, 2.0)?.png()
        });
        let _ = send.send(png);
    });
    result
        .recv_timeout(Duration::from_secs(3))
        .map_err(|_| fail(400, "the SVG takes too long to draw"))?
        .map_err(|e| fail(400, &format!("{e:#}")))
}

fn key(doc: &V, at: usize, values: &BTreeMap<String, String>) -> String {
    let seed = json!([doc["id"], doc["artVersion"], at, values]).to_string();
    let hash = Sha256::digest(seed);
    hash.iter().take(16).map(|b| format!("{b:02x}")).collect()
}
/// What a phone needs to choose a picture. The key changes with the drawing or its values.
pub(super) fn feed(doc: &V, data: &V) -> V {
    let list = items(&doc["art"]).iter().enumerate();
    list.map(|(at, art)| {
        json!({"key":key(doc, at, &values(art, data)),"when":art["when"],"alt":clip(bound(&art["alt"], data), 500)})
    })
    .collect()
}

impl Store {
    /// Moves the SVG texts out of the document, which is read on every change.
    pub(super) fn widget_art_save(&self, id: &str, doc: &mut V) -> Result<()> {
        let Some(list) = doc.get("art").and_then(V::as_array).cloned() else {
            return Ok(());
        };
        if list.is_empty() {
            return Ok(());
        }
        let data = self.widget_data(doc).unwrap_or_default();
        let mut sources = vec![];
        for (at, art) in list.iter().enumerate() {
            let svg = art["svg"]
                .as_str()
                .ok_or(fail(400, "art needs svg"))?
                .to_owned();
            for name in TOKEN.captures_iter(&svg).map(|m| m[1].to_owned()) {
                let known = COLORS.contains(&name.as_str()) || !art["values"][&name].is_null();
                known
                    .then_some(())
                    .ok_or_else(|| fail(400, &format!("{{{{{name}}}}} has no value")))?;
            }
            let sample = colored(&fill(&svg, &values(art, &data)), false);
            (!sample.contains("{{"))
                .then_some(())
                .ok_or(fail(400, "write tokens as {{name}} without spaces"))?;
            draw(sample, 400.0, 200.0)?;
            remove(&mut doc["art"][at], "svg");
            sources.push(svg);
        }
        doc["artVersion"] = json!(self.save_html(id, &json!(sources).to_string())?);
        Ok(())
    }
    fn widget_art_list(&self, doc: &V) -> Result<V> {
        let r = self.one(
            "SELECT source FROM space_html WHERE id=? AND version=?",
            params![s(&doc["id"]), n(&doc["artVersion"])],
        )?;
        Ok(serde_json::from_str(s(&r["source"]))?)
    }
    pub(super) fn widget_art_sources(&self, doc: &mut V) -> Result<()> {
        if items(&doc["art"]).is_empty() {
            return Ok(());
        }
        let sources = self.widget_art_list(doc)?;
        for (at, svg) in items(&sources).iter().enumerate() {
            doc["art"][at]["svg"] = svg.clone();
        }
        Ok(())
    }
    /// One picture with its values. Only the key of the current values is served.
    pub(super) fn widget_art(&self, id: &str, wanted: &str) -> Result<V> {
        let doc = self.widget_doc(id)?;
        let data = self.widget_data(&doc).unwrap_or_default();
        for (at, art) in items(&doc["art"]).iter().enumerate() {
            let values = values(art, &data);
            if key(&doc, at, &values) == wanted {
                let sources = self.widget_art_list(&doc)?;
                return Ok(json!({"svg":fill(s(&sources[at]), &values)}));
            }
        }
        Err(fail(404, "not found"))
    }
    /// The picture alone, for the assistant to look at before the owner does.
    pub(super) fn widget_art_preview(&self, id: &str, q: &V) -> Result<V> {
        let mut doc = self.widget_doc(id)?;
        self.widget_art_sources(&mut doc)?;
        let data = self.widget_data(&doc).unwrap_or_default();
        let side = |k: &str, or: f64| q[k].as_str().and_then(|t| t.parse().ok()).unwrap_or(or);
        let (w, h) = (side("width", 340.0), side("height", 170.0));
        check(
            (40.0..=1000.0).contains(&w) && (40.0..=1000.0).contains(&h),
            400,
        )?;
        let fits = |art: &&V| {
            let limit = |k: &str, or: f64| art["when"][k].as_f64().unwrap_or(or);
            w >= limit("minWidth", 0.0)
                && w <= limit("maxWidth", 9999.0)
                && h >= limit("minHeight", 0.0)
                && h <= limit("maxHeight", 9999.0)
        };
        let art = items(&doc["art"])
            .iter()
            .find(fits)
            .ok_or(fail(404, "no picture for this size"))?;
        let svg = colored(&fill(s(&art["svg"]), &values(art, &data)), q["dark"] == "1");
        use base64::Engine;
        let png = draw(svg, w as f32, h as f32)?;
        Ok(json!({"png":base64::engine::general_purpose::STANDARD.encode(png)}))
    }
}
