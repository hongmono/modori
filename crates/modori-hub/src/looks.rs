//! Names and pictures of sidebar rows. The assistant profile is a separate value:
//! renaming the main row must not rename the assistant, and older apps keep
//! reading `channels` and `surfaces` unchanged.
use super::*;
use image::{AnimationDecoder, ImageDecoder, ImageFormat, imageops::FilterType};
use std::io::Cursor;

const IMAGE_LIMIT: usize = 10 << 20;
/// Rows draw at most 32 dp. Stills are stored once at four times that and more.
const STILL: u32 = 256;
const MAX_FRAMES: usize = 600;
const CANVAS: u64 = 1 << 21;
const FRAME_PIXELS: u64 = 300_000_000;

pub(super) struct Icon {
    kind: &'static str,
    data: Vec<u8>,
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
    if data.starts_with(b"RIVE") {
        rive(&data)?;
        return Ok(Icon { kind: "riv", data });
    }
    large(data.len() <= IMAGE_LIMIT)?;
    let kind = profile::image_type(&data).map_err(|_| fail(400, "icon unsupported"))?;
    if matches!(kind, "gif" | "webp") && animated(kind, &data)? {
        return Ok(Icon { kind, data });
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
        let id = self.save_upload(format!("icon.{}", icon.kind), icon.data)?;
        Ok(json!({"icon":{"file":format!("/v1/files/{id}"),"type":icon.kind}}))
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
        let name: Option<String> = self
            .query_row(
                "SELECT json_extract(data,'$.filename') FROM attachments WHERE id=?",
                [id],
                |r| r.get(0),
            )
            .optional()?;
        // Only files that went through prepare have this name and a hub-made id.
        check(
            icon["type"].is_string()
                && name.as_deref() == Some(&format!("icon.{}", s(&icon["type"])))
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
        self.execute(
            "DELETE FROM channel_looks WHERE title IS NULL AND icon IS NULL AND original IS NULL",
            [],
        )?;
        self.change("navigation", "chat.updated")?;
        Ok(json!({"saved":true}))
    }
}
