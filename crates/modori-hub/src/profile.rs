use super::*;
use std::io::Read;

const AVATAR_LIMIT: usize = 10 * 1024 * 1024;
pub(super) fn image_type(data: &[u8]) -> Result<&'static str> {
    if data.starts_with(b"\x89PNG\r\n\x1a\n") {
        Ok("png")
    } else if data.starts_with(b"\xff\xd8\xff") {
        Ok("jpeg")
    } else if data.starts_with(b"GIF87a") || data.starts_with(b"GIF89a") {
        Ok("gif")
    } else if data.starts_with(b"RIFF") && data.get(8..12) == Some(b"WEBP") {
        Ok("webp")
    } else {
        Err(fail(400, "invalid action"))
    }
}

impl Config {
    pub(super) fn load_profile(&mut self, db: &Connection) -> Result<()> {
        let saved: Option<String> = db
            .query_row(
                "SELECT data FROM assistant_profiles WHERE id=?",
                [&self.profile.assistant_id],
                |r| r.get(0),
            )
            .optional()?;
        if let Some(data) = saved {
            let profile: AssistantProfile = serde_json::from_str(&data)?;
            ensure!(
                profile.assistant_id == self.profile.assistant_id,
                "invalid saved profile"
            );
            self.apply_profile(profile);
        }
        Ok(())
    }

    pub(super) fn apply_profile(&mut self, profile: AssistantProfile) {
        // Render from the original templates even after several renames.
        for channel in &mut self.channels {
            if channel["id"] == "chat" {
                channel["title"] = json!(profile.name);
            } else if let Some(source) = items(&self.settings["extensions"])
                .iter()
                .flat_map(|ext| items(&ext["channels"]))
                .find(|c| c["id"] == channel["id"])
            {
                channel["title"] = json!(s(&source["title"]).replace("{name}", &profile.name));
            }
        }
        for ext in &mut self.extensions {
            if let Some(channels) = ext["channels"].as_array_mut() {
                for ch in channels {
                    if let Some(rendered) = self.channels.iter().find(|c| c["id"] == ch["id"]) {
                        ch["title"] = rendered["title"].clone();
                    }
                }
            }
        }
        self.profile = profile;
    }
}

impl Store {
    pub(super) fn upload_avatar(&mut self, mut files: Vec<(String, Vec<u8>)>) -> Result<V> {
        check(files.len() == 1, 400)?;
        let (_, data) = files.pop().unwrap();
        check(data.len() <= AVATAR_LIMIT, 400)?;
        let kind = image_type(&data)?;
        let id = self.save_upload(format!("avatar.{kind}"), data)?;
        Ok(json!({"avatar":format!("/v1/files/{id}")}))
    }
    /// Store one checked file without a message.
    pub(super) fn save_upload(&mut self, name: String, data: Vec<u8>) -> Result<String> {
        let mut upload = content::Uploads::new(self, vec![(name, data)], "")?;
        let meta = &upload.meta[0];
        let id = s(&meta["id"]).to_owned();
        self.execute(
            "INSERT INTO attachments(id,data) VALUES(?,?)",
            params![id, meta],
        )?;
        upload.saved = true;
        Ok(id)
    }
    fn validate_avatar(&self, url: &str) -> Result<()> {
        let invalid = || fail(400, "invalid action");
        let id = url.strip_prefix("/v1/files/").ok_or_else(invalid)?;
        check(
            id.len() == 36 && id.bytes().all(|b| b.is_ascii_hexdigit() || b == b'-'),
            400,
        )?;
        let mime: Option<String> = self
            .query_row(
                "SELECT json_extract(data,'$.contentType') FROM attachments WHERE id=?",
                [id],
                |r| r.get(0),
            )
            .optional()?;
        let mime = mime.ok_or_else(invalid)?;
        let file =
            fs::File::open(self.c.dir.join("attachments").join(id)).map_err(|_| invalid())?;
        check(file.metadata()?.len() <= AVATAR_LIMIT as u64, 400)?;
        let mut buf = Vec::new();
        file.take(12).read_to_end(&mut buf)?;
        check(mime == format!("image/{}", image_type(&buf)?), 400)
    }
    pub(super) fn save_profile(&mut self, patch: V) -> Result<V> {
        fields(&patch, "name address avatar tone color receiptIcon")?;
        check(patch.as_object().is_some_and(|o| !o.is_empty()), 400)?;
        let mut next = json!(self.c.profile);
        let avatar_changed = patch.get("avatar").is_some();
        merge(&mut next, patch);
        let mut profile: AssistantProfile =
            serde_json::from_value(next).map_err(|_| fail(400, "invalid action"))?;
        profile.name = profile.name.trim().to_owned();
        profile.address = profile.address.trim().to_owned();
        profile.tone = profile.tone.trim().to_owned();
        check(!profile.name.is_empty(), 400)?;
        for line in [&profile.name, &profile.address] {
            check(
                line.encode_utf16().count() <= 100
                    && !line.contains(['\u{2028}', '\u{2029}'])
                    && !line.bytes().any(|b| b.is_ascii_control()),
                400,
            )?;
        }
        check(
            profile.tone.encode_utf16().count() <= 2000
                && !profile
                    .tone
                    .bytes()
                    .any(|b| b.is_ascii_control() && !matches!(b, b'\n' | b'\r' | b'\t')),
            400,
        )?;
        check(
            matches!(
                profile.receipt_icon.as_str(),
                "paw" | "check" | "heart" | "spark" | "avatar"
            ),
            400,
        )?;
        if let Some(color) = &profile.color {
            check(
                color.len() == 7
                    && color.starts_with('#')
                    && color[1..].bytes().all(|b| b.is_ascii_hexdigit()),
                400,
            )?;
        }
        if avatar_changed && let Some(url) = &profile.avatar {
            self.validate_avatar(url)?;
        }
        let data = json!(profile);
        if profile != self.c.profile {
            self.transactionally(|| {
                self.execute(
                    "INSERT OR REPLACE INTO assistant_profiles(id,data) VALUES(?,?)",
                    params![profile.assistant_id, data],
                )?;
                self.emit(
                    "engine",
                    json!({
                        "kind":"profile_changed", "channelId":"chat", "timestamp":now(),
                        "text":format!("[이벤트 앱] 비서 프로필 변경: {}", profile.name),
                        "profile":data, "wake":true
                    }),
                )?;
                self.change("navigation", "chat.updated")
            })?;
            self.c.apply_profile(profile);
        }
        Ok(data)
    }
}
