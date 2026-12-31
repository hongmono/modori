//! Names and pictures of sidebar rows. The assistant profile is a separate value:
//! renaming the main row must not rename the assistant, and older apps keep
//! reading `channels` and `surfaces` unchanged.
use super::*;
use image::{AnimationDecoder, ImageDecoder, ImageFormat, imageops::FilterType};
use sha2::{Digest, Sha256};
use std::collections::{HashMap, HashSet};
use std::io::Cursor;

const IMAGE_LIMIT: usize = 10 << 20;
/// Rows draw at most 32 dp. Stills are stored once at four times that and more.
const STILL: u32 = 256;
const MAX_FRAMES: usize = 600;
const CANVAS: u64 = 1 << 21;
const FRAME_PIXELS: u64 = 300_000_000;
/// Of a PNG that an extension uses or the assistant draws.
pub(super) const ICON_FILE: u64 = 64 * 1024;

pub(super) struct Icon {
    /// Of the file as it came, so the same one is kept once.
    hash: String,
    kind: &'static str,
    data: Vec<u8>,
}

fn hash(data: &[u8]) -> String {
    Sha256::digest(data)
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}
/// The picture inside a manifest. None for a symbol name.
fn embedded(icon: &V) -> Option<Vec<u8>> {
    use base64::Engine as _;
    base64::engine::general_purpose::STANDARD
        .decode(s(icon).strip_prefix("data:image/png;base64,")?)
        .ok()
}
/// The drawings the assistant keeps for the owner, oldest first.
pub(super) fn drawings(c: &Config) -> Vec<PathBuf> {
    let mut files: Vec<_> = fs::read_dir(c.workspace().join("extensions/icons"))
        .into_iter()
        .flatten()
        .flatten()
        .filter(|e| {
            let name = e.file_name();
            let name = name.to_string_lossy();
            name.ends_with(".png")
                && !name.starts_with('.')
                && e.file_type().is_ok_and(|t| t.is_file())
        })
        .map(|e| (e.metadata().and_then(|m| m.modified()).ok(), e.path()))
        .collect();
    files.sort();
    files.into_iter().map(|(_, path)| path).collect()
}

fn broken<E>(_: E) -> anyhow::Error {
    fail(400, "icon broken")
}
fn large(ok: bool) -> Result<()> {
    if ok {
        Ok(())
    } else {
        Err(fail(400, "icon too large"))
    }
}

/// Read from the header, before any pixel is allocated.
fn dimensions(data: &[u8]) -> Result<u64> {
    let (w, h) = image::ImageReader::new(Cursor::new(data))
        .with_guessed_format()?
        .into_dimensions()
        .map_err(broken)?;
    Ok(u64::from(w) * u64::from(h))
}

/// Decode everything before anything is stored. Runs outside the database lock.
pub(super) fn prepare(data: Vec<u8>) -> Result<Icon> {
    let hash = hash(&data);
    if data.starts_with(b"RIVE") {
        rive(&data)?;
        return Ok(Icon {
            hash,
            kind: "riv",
            data,
        });
    }
    large(data.len() <= IMAGE_LIMIT)?;
    let kind = profile::image_type(&data).map_err(|_| fail(400, "icon unsupported"))?;
    if matches!(kind, "gif" | "webp") && animated(kind, &data)? {
        return Ok(Icon { hash, kind, data });
    }
    // A still keeps its orientation but not its location or camera metadata.
    large(dimensions(&data)? <= 36_000_000)?;
    let mut img = character::rig::decode(&data, true).map_err(broken)?;
    if img.width().max(img.height()) > STILL {
        img = img.resize(STILL, STILL, FilterType::Lanczos3);
    }
    let mut out = Cursor::new(Vec::new());
    img.into_rgba8().write_to(&mut out, ImageFormat::Png)?;
    Ok(Icon {
        hash,
        kind: "png",
        data: out.into_inner(),
    })
}

fn animated(kind: &str, data: &[u8]) -> Result<bool> {
    let limits = |size: (u32, u32)| -> Result<(u64, image::Limits)> {
        let pixels = u64::from(size.0) * u64::from(size.1);
        large(pixels <= 36_000_000)?;
        let mut limits = image::Limits::default();
        limits.max_alloc = Some(512 << 20);
        Ok((pixels, limits))
    };
    let input = Cursor::new(data);
    let (pixels, frames) = if kind == "gif" {
        let mut decoder = image::codecs::gif::GifDecoder::new(input).map_err(broken)?;
        let (pixels, limits) = limits(decoder.dimensions())?;
        decoder.set_limits(limits).map_err(broken)?;
        (pixels, decoder.into_frames())
    } else {
        let mut decoder = image::codecs::webp::WebPDecoder::new(input).map_err(broken)?;
        if !decoder.has_animation() {
            return Ok(false);
        }
        let (pixels, limits) = limits(decoder.dimensions())?;
        decoder.set_limits(limits).map_err(broken)?;
        (pixels, decoder.into_frames())
    };
    let mut count = 0;
    for frame in frames {
        frame.map_err(broken)?;
        count += 1;
        if count > 1 {
            large(
                pixels <= CANVAS && count <= MAX_FRAMES && pixels * count as u64 <= FRAME_PIXELS,
            )?;
        }
    }
    if count == 0 {
        return Err(broken(()));
    }
    Ok(count > 1)
}

fn rive(data: &[u8]) -> Result<()> {
    let mut pixels = 0;
    for image in modori_protocol::rive::check(data).map_err(|reason| fail(400, reason))? {
        pixels += dimensions(image)?;
        large(pixels <= 16 << 20)?;
    }
    Ok(())
}

impl Store {
    pub(super) fn save_icon(&mut self, icon: Icon) -> Result<V> {
        let id = match self.icon_id(&icon.hash)? {
            Some(id) => id,
            None => {
                let id = self.save_upload(format!("icon.{}", icon.kind), icon.data)?;
                self.execute(
                    "INSERT OR REPLACE INTO icons(hash,id,type) VALUES(?,?,?)",
                    params![icon.hash, id, icon.kind],
                )?;
                id
            }
        };
        Ok(json!({"icon":{"file":format!("/v1/files/{id}"),"type":icon.kind}}))
    }
    fn icon_id(&self, hash: &str) -> Result<Option<String>> {
        Ok(self
            .query_row("SELECT id FROM icons WHERE hash=?", [hash], |r| r.get(0))
            .optional()?
            .flatten())
    }

    /// Pictures that rows used before there was a list of icons.
    pub(super) fn adopt_icons(&self) -> Result<()> {
        for row in self.rows(
            "SELECT DISTINCT substr(json_extract(icon,'$.file'),11) id, json_extract(icon,'$.type') type FROM channel_looks
             WHERE json_extract(icon,'$.file') IS NOT NULL AND substr(json_extract(icon,'$.file'),11) NOT IN (SELECT id FROM icons WHERE id IS NOT NULL)",
            [],
        )? {
            if let Ok(data) = fs::read(self.c.dir.join("attachments").join(s(&row["id"]))) {
                let (hash, id) = (hash(&data), s(&row["id"]));
                if let Some(first) = self.icon_id(&hash)? {
                    // The same picture was uploaded for another row before.
                    self.execute(
                        "UPDATE channel_looks SET icon=json_set(icon,'$.file',?) WHERE json_extract(icon,'$.file')=?",
                        params![format!("/v1/files/{first}"), format!("/v1/files/{id}")],
                    )?;
                } else {
                    self.execute(
                        "INSERT OR REPLACE INTO icons(hash,id,type) VALUES(?,?,?)",
                        params![hash, id, s(&row["type"])],
                    )?;
                }
            }
        }
        Ok(())
    }

    /// Adds what was drawn into the working folder. A file that is there again
    /// after its icon was deleted counts as new.
    pub(super) fn collect_drawings(&mut self) -> Result<Vec<String>> {
        let mut problems = vec![];
        for path in drawings(&self.c) {
            let name = path.file_name().unwrap_or_default().to_string_lossy();
            let icon = match files::read_limited(&path, ICON_FILE) {
                Ok(data) if self.icon_id(&hash(&data))?.is_some() => continue,
                Ok(data) => prepare(data).map_err(|_| "그림을 열 수 없음".to_owned()),
                Err(why) => Err(why),
            };
            match icon {
                Ok(icon) => {
                    self.save_icon(icon)?;
                }
                Err(why) => problems.push(format!("extensions/icons/{name}: {why}")),
            }
        }
        Ok(problems)
    }

    /// Adds the pictures that extensions bring and takes the deleted ones out of
    /// their manifests, so the app shows the default of the channel.
    pub(super) fn collect_manifests(&mut self, extensions: &mut V) -> Result<()> {
        let mut named = HashSet::new();
        for ext in extensions.as_array_mut().into_iter().flatten() {
            let Some(data) = embedded(&ext["icon"]) else {
                continue;
            };
            let hash = hash(&data);
            let known: Option<Option<String>> = self
                .query_row("SELECT id FROM icons WHERE hash=?", [&hash], |r| r.get(0))
                .optional()?;
            match known {
                Some(None) => remove(ext, "icon"),
                // The app may still draw what cannot be kept here, so this never fails the list.
                None if !self.c.dev && !self.unkept_icons.contains(&hash) => {
                    let kept = large(data.len() as u64 <= ICON_FILE)
                        .and_then(|()| prepare(data))
                        .and_then(|icon| self.save_icon(icon));
                    if kept.is_err() {
                        self.unkept_icons.insert(hash.clone());
                    }
                }
                _ => (),
            }
            named.insert(hash);
        }
        if self.c.dev {
            return Ok(());
        }
        for row in self.rows("SELECT hash FROM icons WHERE id IS NULL", [])? {
            if !named.contains(s(&row["hash"])) {
                self.execute("DELETE FROM icons WHERE hash=?", [s(&row["hash"])])?;
            }
        }
        Ok(())
    }

    /// The owner's own icons, newest first, each with the channels that show it.
    pub(super) fn icons(&mut self) -> Result<V> {
        let caps = self.capabilities()?;
        let looks = self.looks()?;
        let main = looks["chat"]["title"].as_str().unwrap_or("대화").to_owned();
        let mut seen = HashSet::from([String::from("chat")]);
        // Every channel with its title and the picture its extension gives it.
        let mut shown = vec![(String::from("chat"), main, None)];
        let directory = self.directory(false)?;
        let titles: HashMap<_, _> = items(&directory["channels"])
            .iter()
            .map(|c| (s(&c["id"]), s(&c["title"])))
            .collect();
        for ext in items(&caps["extensions"]) {
            let own = embedded(&ext["icon"]).map(|data| hash(&data));
            // The rest only counts for a provider that names no surfaces.
            let keys: &[&str] = if ext["surfaces"].is_array() {
                &["surfaces"]
            } else {
                &["channels", "spaces"]
            };
            for v in keys.iter().flat_map(|key| items(&ext[key])) {
                let id = v.as_str().unwrap_or(s(&v["id"]));
                if seen.insert(id.to_owned()) && !flag(&ext["deleted"]) {
                    let title = titles
                        .get(id)
                        .copied()
                        .or_else(|| v["title"].as_str())
                        .unwrap_or(s(&ext["name"]));
                    shown.push((id.to_owned(), title.to_owned(), own.clone()));
                }
            }
        }
        for (id, title) in titles {
            if seen.insert(id.to_owned()) {
                shown.push((id.to_owned(), title.to_owned(), None));
            }
        }
        let list: Vec<_> = self
            .rows(
                "SELECT hash,id,type FROM icons WHERE id IS NOT NULL ORDER BY rowid DESC",
                [],
            )?
            .iter()
            .map(|icon| {
                let file = format!("/v1/files/{}", s(&icon["id"]));
                let users: Vec<_> = shown
                    .iter()
                    .filter(|(id, _, own)| match &looks[id]["icon"] {
                        V::Null => own.as_deref() == icon["hash"].as_str(),
                        chosen => chosen["file"] == file,
                    })
                    .map(|(id, title, _)| json!({"id":id,"title":title}))
                    .collect();
                json!({"file":file,"type":icon["type"],"usedBy":users})
            })
            .collect();
        Ok(json!({"icons":list}))
    }

    /// `usedBy` holds the channels the owner was told about. Refused when another
    /// one shows the icon by now.
    pub(super) fn delete_icon(&mut self, id: &str, b: &V) -> Result<V> {
        fields(b, "usedBy")?;
        let file = format!("/v1/files/{id}");
        let list = self.icons()?;
        let icon = items(&list["icons"])
            .iter()
            .find(|icon| icon["file"] == file)
            .ok_or_else(|| fail(404, "not found"))?;
        check(
            items(&icon["usedBy"])
                .iter()
                .all(|c| items(&b["usedBy"]).contains(&c["id"])),
            409,
        )?;
        let known: String =
            self.query_row("SELECT hash FROM icons WHERE id=?", [id], |r| r.get(0))?;
        // Left in the folder, it would come back.
        for path in drawings(&self.c) {
            if files::read_limited(&path, ICON_FILE).is_ok_and(|data| hash(&data) == known) {
                fs::remove_file(path)?;
            }
        }
        self.transactionally(|| {
            self.execute(
                "UPDATE channel_looks SET icon=NULL WHERE json_extract(icon,'$.file')=?",
                [&file],
            )?;
            self.drop_empty_looks()?;
            self.execute("UPDATE icons SET id=NULL WHERE id=?", [id])?;
            self.execute("DELETE FROM attachments WHERE id=?", [id])?;
            self.change("navigation", "chat.updated")
        })?;
        let _ = fs::remove_file(self.c.dir.join("attachments").join(id));
        Ok(json!({"deleted":true,"usedBy":icon["usedBy"]}))
    }
    fn drop_empty_looks(&self) -> Result<()> {
        self.execute(
            "DELETE FROM channel_looks WHERE title IS NULL AND icon IS NULL AND original IS NULL",
            [],
        )?;
        Ok(())
    }

    /// Present even when empty, which tells the app that this hub can save them.
    pub(super) fn looks(&self) -> Result<V> {
        let mut looks = json!({});
        for row in self.rows(
            "SELECT id,title,icon FROM channel_looks WHERE title IS NOT NULL OR icon IS NOT NULL",
            [],
        )? {
            let mut look = json!({});
            if row["title"].is_string() {
                look["title"] = row["title"].clone();
            }
            if let Some(icon) = row["icon"].as_str() {
                look["icon"] = serde_json::from_str(icon)?;
            }
            looks[s(&row["id"])] = look;
        }
        Ok(looks)
    }

    fn valid_icon(&self, icon: &V) -> Result<()> {
        if icon.is_null() {
            return Ok(());
        }
        if icon.get("name").is_some() {
            // The app owns the artwork and shows its default for a name it lacks.
            fields(icon, "name")?;
            let name = s(&icon["name"]);
            return check(
                (1..=40).contains(&name.len())
                    && name
                        .bytes()
                        .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_'),
                400,
            );
        }
        fields(icon, "file type")?;
        let id = s(&icon["file"]).strip_prefix("/v1/files/").unwrap_or("");
        // Only files that went through prepare are listed.
        let kind: Option<String> = self
            .query_row("SELECT type FROM icons WHERE id=?", [id], |r| r.get(0))
            .optional()?;
        check(
            kind.is_some()
                && icon["type"].as_str() == kind.as_deref()
                && self.c.dir.join("attachments").join(id).is_file(),
            400,
        )
    }

    pub(super) fn save_look(&mut self, id: &str, b: &V) -> Result<V> {
        fields(b, "title icon revision")?;
        let (title, icon) = (b.get("title"), b.get("icon"));
        check(valid_id(id) && (title.is_some() || icon.is_some()), 400)?;
        let title = title
            .map(|v| -> Result<_> {
                if v.is_null() {
                    return Ok(None);
                }
                let t = label(v, 60)?;
                check(!t.chars().any(char::is_control), 400)?;
                Ok(Some(t.to_owned()))
            })
            .transpose()?;
        if let Some(icon) = icon {
            self.valid_icon(icon)?;
        }
        let listed = |rows: &V| items(rows).iter().any(|c| c["id"] == id);
        check(
            listed(&self.directory(false)?["channels"])
                || items(&self.capabilities()?["extensions"])
                    .iter()
                    .any(|e| listed(&e["surfaces"])),
            404,
        )?;
        // Channel names stay where older apps and the owner plugin read them.
        if let Some(title) = title {
            let space = self
                .rows(
                    "SELECT json_extract(data,'$.title') title FROM spaces WHERE id=? AND archived=0
                     AND (json_extract(data,'$.forum')=1 OR json_extract(data,'$.attached')=0)",
                    [id],
                )?
                .pop();
            if id == "chat" {
                self.execute("INSERT INTO channel_looks(id,title) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET title=excluded.title", params![id, title])?;
            } else if let Some(space) = space {
                // A space stores only its current name. Keep the one it had first.
                let original: Option<String> = self
                    .query_row("SELECT original FROM channel_looks WHERE id=?", [id], |r| {
                        r.get(0)
                    })
                    .optional()?
                    .flatten();
                let reset = title.is_none();
                let current = s(&space["title"]).to_owned();
                let title = title
                    .or_else(|| original.clone())
                    .unwrap_or_else(|| current.clone());
                if space["title"] != title {
                    self.edit_space(
                        id,
                        "patch",
                        &json!({"revision":b["revision"],"title":title}),
                        false,
                        false,
                    )?;
                    let original = (!reset).then(|| original.unwrap_or(current));
                    self.execute("INSERT INTO channel_looks(id,original) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET original=excluded.original", params![id, original])?;
                }
            } else {
                self.execute("INSERT INTO navigation(id,label) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET label=excluded.label", params![id, title])?;
            }
        }
        if let Some(icon) = icon {
            let icon = (!icon.is_null()).then(|| icon.to_string());
            self.execute("INSERT INTO channel_looks(id,icon) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET icon=excluded.icon", params![id, icon])?;
        }
        self.drop_empty_looks()?;
        self.change("navigation", "chat.updated")?;
        Ok(json!({"saved":true}))
    }
}
