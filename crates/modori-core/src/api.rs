//! The Flutter boundary accepts operations, never arbitrary request paths or headers.
use crate::{
    events,
    storage::Database,
    transport::{bounded, Transport},
    voice,
};
use anyhow::{ensure, Result};
use flutter_rust_bridge::frb;
use modori_protocol as wire;
use serde::Deserialize;
use serde_json::{json, Value};
use std::time::Duration;

#[frb(opaque)]
pub struct Store(pub(crate) Database);

impl Store {
    pub fn open(path: String, legacy: String) -> Result<Store> {
        Ok(Store(Database::open(&path, &legacy)?))
    }
    pub fn snapshot(&self) -> Result<String> {
        self.0.snapshot()
    }
    pub fn put(&self, key: String, value: String) -> Result<()> {
        self.0.put(&key, &value)
    }
    #[frb(sync)]
    pub fn connect(&self, base: String, mac: bool) -> Result<Hub> {
        Ok(Hub(Transport::new(base, mac, self.0.clone())?))
    }
}

#[frb(opaque)]
pub struct Hub(pub(crate) Transport);

pub enum Resource {
    Commands,
    Engine,
    Engines,
    Health,
    Profile,
    Capabilities,
    Watchers,
    Dashboard,
    Requests,
    Directory,
    Tasks,
    Sessions,
    Spaces,
    Schedules,
    Usage,
    Latest,
    Today,
    Machine,
}
pub struct Upload {
    pub name: String,
    pub path: Option<String>,
    pub bytes: Option<Vec<u8>>,
}

fn model<T: serde::de::DeserializeOwned + serde::Serialize>(value: Value) -> Result<String> {
    Ok(serde_json::to_string(&serde_json::from_value::<T>(value)?)?)
}

impl Hub {
    #[frb(sync)]
    pub fn close(&self) {
        self.0.closed.cancel()
    }

    pub async fn hub_update(&self, version: Option<String>) -> Result<String> {
        let h = &self.0;
        let get = version.is_none();
        let result = h
            .request(
                h.url(&["hub-update"])?,
                version.map(|v| json!({"version":v})),
                200,
                get,
            )
            .await?;
        if get
            && !h.message_ids.swap(
                result["messageIds"] == true,
                std::sync::atomic::Ordering::AcqRel,
            )
            && result["messageIds"] == true
        {
            let hub = h.clone();
            tokio::spawn(async move {
                let _ = hub.flush_messages().await;
            });
        }
        Ok(result.to_string())
    }
    pub async fn fetch(&self, resource: Resource) -> Result<String> {
        use Resource::*;
        let h = &self.0;
        let path = match resource {
            Commands => "commands",
            Engine => "engine",
            Engines => "engines",
            Health => "health",
            Profile => "profile",
            Capabilities => "capabilities",
            Watchers => "watchers",
            Dashboard => "dashboard",
            Requests => "requests",
            Directory => "rooms",
            Tasks => "tasks",
            Sessions => "sessions",
            Spaces => "spaces",
            Schedules => "schedules",
            Usage => "usage",
            Latest => "app",
            Today => "today",
            Machine => "machine",
        };
        let mut url = h.url(&[path])?;
        if matches!(resource, Latest) {
            url.path_segments_mut().unwrap().push("latest");
            if h.mac {
                url.set_query(Some("platform=macos"));
            }
        }
        let public = matches!(resource, Latest)
            .then(crate::media::public_releases)
            .flatten();
        let public_source = public.is_some();
        let mut data = match public {
            Some(base) => crate::media::public_release(&base, h.mac).await?,
            None => {
                h.request(
                    url,
                    None,
                    200,
                    matches!(
                        resource,
                        Latest | Profile | Capabilities | Commands | Engines | Today | Machine
                    ),
                )
                .await?
            }
        };
        if data.is_null() {
            return Ok("null".into());
        }
        match resource {
            Commands | Engine | Engines | Watchers | Today | Machine => Ok(data.to_string()),
            Health => Ok((data["ok"] == true).to_string()),
            Profile => model::<wire::AssistantProfile>(data),
            Capabilities => {
                let caps: wire::Capabilities = serde_json::from_value(data)?;
                ensure!(
                    caps.assistant_id == caps.profile.assistant_id,
                    "비서 정보가 일치하지 않아요."
                );
                Ok(serde_json::to_string(&caps)?)
            }
            Dashboard => model::<wire::Dashboard>(data),
            Usage => model::<wire::Usage>(data),
            Requests => model::<Vec<wire::AssistantRequest>>(data["requests"].take()),
            Tasks => model::<Vec<wire::Task>>(data["tasks"].take()),
            Schedules => Ok(data["items"].to_string()),
            Sessions => Ok(data.to_string()),
            Latest => latest(data, h.mac, public_source),
            Spaces => {
                // Older hubs omit roomId on detached spaces.
                if let Ok(index) = serde_json::from_value::<wire::Spaces>(data.clone()) {
                    return Ok(serde_json::to_string(&index.spaces)?);
                }
                Ok(data["spaces"].to_string())
            }
            Directory => {
                let hub = h.clone();
                tokio::spawn(async move {
                    let _ = hub.flush_messages().await;
                    let _ = hub.flush().await;
                });
                // Pre-cursor hubs omit channels/readSeq. Retain their nullable contract.
                if let Ok(dir) = serde_json::from_value::<wire::Directory>(data.clone()) {
                    return Ok(serde_json::to_string(&dir)?);
                }
                Ok(data.to_string())
            }
        }
    }

    pub async fn send_request(&self, text: String) -> Result<String> {
        let h = &self.0;
        let mut out = h
            .request(
                h.url(&["requests"])?,
                Some(json!({"text":text})),
                201,
                false,
            )
            .await?;
        model::<wire::AssistantRequest>(out["request"].take())
    }

    #[frb(sync)]
    pub fn cached_messages(&self, room: String, version: String) -> Option<String> {
        self.0.pages.lock().unwrap().get(&room, &version)
    }
    pub async fn messages(
        &self,
        room: String,
        before: Option<i64>,
        version: Option<String>,
    ) -> Result<String> {
        let h = &self.0;
        let mut url = h.url(&["rooms", &room, "messages"])?;
        if let Some(n) = before {
            url.query_pairs_mut().append_pair("before", &n.to_string());
        }
        let mut page: wire::MessagePage =
            serde_json::from_value(h.request(url, None, 200, false).await?)?;
        page.messages.sort_by_key(|m| std::cmp::Reverse(m.seq));
        let mut seen = std::collections::HashSet::new();
        page.messages
            .retain(|m| m.message.channel_id == room && seen.insert(m.message.id.clone()));
        let raw = serde_json::to_string(&page)?;
        if let Some(revision) = version.filter(|_| before.is_none() && page.messages.len() <= 50) {
            h.pages.lock().unwrap().save(room, revision, &raw);
        }
        Ok(raw)
    }

    pub async fn mark_read(&self, room: String, seq: i64) -> Result<()> {
        let h = &self.0;
        h.db.enqueue(&h.base, &room, seq)?;
        h.flush().await
    }

    pub async fn action(
        &self,
        room: String,
        command: String,
        body: String,
        files: Vec<Upload>,
    ) -> Result<()> {
        let h = &self.0;
        let url = h.url(&["rooms", &room, &command])?;
        h.pages.lock().unwrap().evict(&room);
        if command == "send" && h.message_ids.load(std::sync::atomic::Ordering::Acquire) {
            return h.deliver_message(&room, body, files).await;
        }
        if files.is_empty() {
            h.request(url, Some(serde_json::from_str(&body)?), 200, false)
                .await?;
        } else {
            crate::media::upload(h, url, body, files).await?;
        }
        Ok(())
    }

    pub async fn task(&self, id: String) -> Result<String> {
        let h = &self.0;
        model::<wire::Task>(h.request(h.url(&["tasks", &id])?, None, 200, false).await?)
    }

    pub async fn library(&self, query: String, document: bool) -> Result<String> {
        let h = &self.0;
        let (path, key, field) = if document {
            ("memory", "file", "body")
        } else {
            ("memories", "q", "items")
        };
        let mut url = h.url(&[path])?;
        url.query_pairs_mut().append_pair(key, &query);
        Ok(h.request(url, None, 200, false).await?[field].to_string())
    }

    /// What the assistant knows about the owner, or one change of it.
    pub async fn knowledge(
        &self,
        change: Option<String>,
        params: std::collections::HashMap<String, String>,
    ) -> Result<String> {
        let h = &self.0;
        let mut url = h.url(&["knowledge"])?;
        if !params.is_empty() {
            url.query_pairs_mut().extend_pairs(params);
        }
        let change = change.as_deref().map(serde_json::from_str).transpose()?;
        Ok(h.request(url, change, 200, false).await?.to_string())
    }

    /// Appointments and things to do, or one change of them.
    pub async fn commitments(&self, change: Option<String>) -> Result<String> {
        let h = &self.0;
        let change = change.as_deref().map(serde_json::from_str).transpose()?;
        let url = h.url(&["commitments"])?;
        Ok(h.request(url, change, 200, false).await?.to_string())
    }

    /// What this device can be set to and what was changed on it. The hub answers
    /// with what was chosen for it.
    pub async fn settings(&self, change: String) -> Result<String> {
        let h = &self.0;
        let url = h.url(&["settings"])?;
        let change = serde_json::from_str(&change)?;
        Ok(h.request(url, Some(change), 200, false).await?.to_string())
    }

    pub async fn space(
        &self,
        id: String,
        command: Option<String>,
        body: Option<String>,
        params: std::collections::HashMap<String, String>,
    ) -> Result<String> {
        let h = &self.0;
        let mut parts = vec!["spaces", &id];
        if let Some(cmd) = &command {
            parts.push(cmd);
        }
        let mut url = h.url(&parts)?;
        if !params.is_empty() {
            url.query_pairs_mut().extend_pairs(params);
        }
        let result = h
            .request(
                url,
                body.map(|b| serde_json::from_str(&b)).transpose()?,
                200,
                false,
            )
            .await?;
        if let Ok(space) = serde_json::from_value::<wire::Space>(result.clone()) {
            return Ok(serde_json::to_string(&space)?);
        }
        Ok(result.to_string())
    }

    pub async fn upload_avatar(&self, file: Upload) -> Result<String> {
        crate::media::avatar(&self.0, file).await
    }
    /// Returns the picture to save with `update_channel`, as JSON.
    pub async fn upload_icon(&self, file: Upload) -> Result<String> {
        crate::media::icon(&self.0, file).await
    }
    pub async fn update_channel(&self, id: String, body: String) -> Result<()> {
        let h = &self.0;
        h.request(
            h.url(&["channels", &id])?,
            Some(serde_json::from_str(&body)?),
            200,
            false,
        )
        .await?;
        Ok(())
    }
    pub async fn character(&self, body: Option<String>) -> Result<String> {
        let h = &self.0;
        let change = body.as_deref().map(serde_json::from_str).transpose()?;
        let optional = change.is_none();
        Ok(h.request(h.url(&["character"])?, change, 200, optional)
            .await?
            .to_string())
    }

    pub async fn update_profile(&self, body: String) -> Result<()> {
        let h = &self.0;
        let result = h
            .request(
                h.url(&["profile"])?,
                Some(serde_json::from_str(&body)?),
                200,
                false,
            )
            .await?;
        ensure!(result["name"].is_string(), "프로필을 저장하지 못했어요.");
        Ok(())
    }

    pub async fn choose_engine(&self, id: String) -> Result<()> {
        let h = &self.0;
        h.request(h.url(&["engines"])?, Some(json!({"engine":id})), 200, false)
            .await?;
        Ok(())
    }

    pub async fn screen(&self, id: String, cursor: Option<String>) -> Result<String> {
        let h = &self.0;
        let mut url = h.url(&["screens", &id])?;
        if let Some(cursor) = cursor {
            url.query_pairs_mut().append_pair("cursor", &cursor);
        }
        let page = h.request(url, None, 200, false).await?;
        ensure!(
            page["id"] == id && page["components"].is_array(),
            "잘못된 채널 화면이에요."
        );
        Ok(page.to_string())
    }

    pub async fn screen_action(&self, id: String, action: String, values: String) -> Result<()> {
        let h = &self.0;
        let url = h.url(&["screens", &id, "actions"])?;
        let values: serde_json::Value = serde_json::from_str(&values)?;
        ensure!(values.is_object(), "입력 값을 확인해 주세요.");
        let body = serde_json::json!({"action":action, "values":values});
        let reply = h.request(url, Some(body), 200, false).await?;
        ensure!(reply["ok"] == true, "요청을 처리하지 못했어요.");
        Ok(())
    }

    pub async fn set_extension(&self, id: String, enabled: bool) -> Result<()> {
        self.control("extensions", serde_json::json!({"id":id,"enabled":enabled}))
            .await
    }
    pub async fn delete_extension(&self, id: String, deleted: bool) -> Result<()> {
        self.control("extensions", serde_json::json!({"id":id,"deleted":deleted}))
            .await
    }
    pub async fn order_extensions(&self, order: Vec<String>) -> Result<()> {
        self.control("extensions", serde_json::json!({"order":order}))
            .await
    }
    pub async fn update_watcher(&self, id: String, enabled: Option<bool>) -> Result<()> {
        let change = match enabled {
            Some(flag) => serde_json::json!({"id":id,"enabled":flag}),
            None => serde_json::json!({"id":id,"run":true}),
        };
        self.control("watchers", change).await
    }
    async fn control(&self, path: &str, change: serde_json::Value) -> Result<()> {
        let h = &self.0;
        let result = h.request(h.url(&[path])?, Some(change), 200, false).await?;
        ensure!(result["ok"] == true, "설정을 변경하지 못했어요.");
        Ok(())
    }
    pub async fn save_navigation(&self, body: String) -> Result<()> {
        let h = &self.0;
        let result = h
            .request(
                h.url(&["navigation"])?,
                Some(serde_json::from_str(&body)?),
                200,
                false,
            )
            .await?;
        ensure!(result["saved"] == true, "변경 내용을 저장하지 못했어요.");
        Ok(())
    }
    pub async fn html(&self, id: String, version: i64) -> Result<String> {
        let h = &self.0;
        let mut url = h.url(&["spaces", &id, "html"])?;
        url.query_pairs_mut()
            .append_pair("version", &version.to_string());
        let res = h
            .send(h.client.get(url).timeout(Duration::from_secs(10)), true, 10)
            .await?;
        ensure!(
            res.status() == 200
                && res
                    .headers()
                    .get("content-type")
                    .and_then(|v| v.to_str().ok())
                    .and_then(|v| v.split(';').next())
                    == Some("text/html"),
            "HTML을 가져오지 못했어요."
        );
        Ok(String::from_utf8(bounded(res, 1048576, false).await?)?)
    }

    /// Every widget with its values filled in, as a home screen receives them.
    pub async fn widgets(&self) -> Result<String> {
        let h = &self.0;
        let feed = h.request(h.url(&["widgets"])?, None, 200, false).await?;
        ensure!(feed["widgets"].is_array(), "위젯을 불러오지 못했어요.");
        Ok(feed.to_string())
    }
    /// The picture layer of a widget as SVG text. Its key changes with the values drawn in it.
    pub async fn widget_art(&self, id: String, key: String) -> Result<String> {
        let h = &self.0;
        let art = h
            .request(h.url(&["widgets", &id, "art", &key])?, None, 200, false)
            .await?;
        let svg = art["svg"].as_str().unwrap_or_default();
        ensure!(!svg.is_empty(), "그림을 불러오지 못했어요.");
        Ok(svg.to_owned())
    }
    /// Names one of the widget's declared actions, as a tap on the home screen does.
    pub async fn widget_action(&self, id: String, action: String) -> Result<()> {
        let h = &self.0;
        let url = h.url(&["widgets", &id, "actions"])?;
        let reply = h
            .request(url, Some(json!({"action":action})), 200, false)
            .await?;
        ensure!(reply["ok"] == true, "요청을 처리하지 못했어요.");
        Ok(())
    }

    pub async fn subscribe(&self, alerts: bool) -> Result<Feed> {
        Ok(Feed(events::subscribe(self.0.clone(), alerts)))
    }
}

#[frb(opaque)]
pub struct Feed(events::Receiver);
impl Feed {
    pub async fn next_event(&self) -> Option<String> {
        self.0.next().await
    }
    #[frb(sync)]
    pub fn stop(&self) {
        self.0.cancel.cancel()
    }
    pub async fn confirm(&self, success: bool) {
        let _ = self.0.ack.send(success).await;
    }
}

/// Why a spoken entry is over.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum VoiceEnd {
    /// Every word has arrived.
    Finished,
    /// It never began: no answer from the hub, or the speech service refused.
    Unavailable,
    /// The longest time for one entry has passed.
    Limit,
    /// The account at the speech service has nothing left.
    Quota,
    /// The connection broke.
    Dropped,
}
/// What was understood since the last one.
#[derive(Clone, Debug, PartialEq)]
pub struct Heard {
    /// Words that will not change any more.
    pub settled: String,
    /// The present guess for what follows them. It replaces the previous guess.
    pub pending: String,
    pub end: Option<VoiceEnd>,
}

/// One spoken entry. Nothing leaves the device before the first audio.
#[frb(opaque)]
pub struct Dictation(voice::Session);
impl Hub {
    pub async fn dictate(&self) -> Dictation {
        Dictation(voice::open(self.0.clone()))
    }
}
impl Dictation {
    /// 16-bit little-endian mono at 16 kHz.
    #[frb(sync)]
    pub fn audio(&self, pcm: Vec<u8>) {
        self.0.audio(pcm)
    }
    /// The microphone has stopped. The last words still come.
    #[frb(sync)]
    pub fn finish(&self) {
        self.0.finish()
    }
    #[frb(sync)]
    pub fn close(&self) {
        self.0.cancel.cancel()
    }
    /// None once it was closed.
    pub async fn next_heard(&self) -> Option<Heard> {
        self.0.next().await
    }
}

/// One room of the call service and the key that lets this app into it.
#[derive(Deserialize)]
pub struct CallTicket {
    pub url: String,
    pub token: String,
    pub room: String,
}
impl Hub {
    pub async fn call(&self) -> Result<CallTicket> {
        let h = &self.0;
        let answer = h
            .request(h.url(&["call"])?, Some(json!({})), 200, false)
            .await?;
        let ticket: CallTicket = serde_json::from_value(answer)?;
        let url = reqwest::Url::parse(&ticket.url)?;
        ensure!(matches!(url.scheme(), "ws" | "wss"), "call address");
        Ok(ticket)
    }
}

pub async fn attachment(url: String, excerpt: bool, limit: u32) -> Result<Vec<u8>> {
    let res = crate::media::attachment(url, excerpt).await?;
    bounded(res, limit.min(110 * 1024 * 1024) as usize, excerpt).await
}

#[frb(opaque)]
pub struct AttachmentStream(tokio::sync::Mutex<reqwest::Response>);
pub async fn open_attachment(url: String) -> Result<AttachmentStream> {
    Ok(AttachmentStream(tokio::sync::Mutex::new(
        crate::media::attachment(url, false).await?,
    )))
}
impl AttachmentStream {
    pub async fn next_chunk(&self) -> Result<Option<Vec<u8>>> {
        Ok(self
            .0
            .lock()
            .await
            .chunk()
            .await
            .map_err(|e| e.without_url())?
            .map(|bytes| bytes.to_vec()))
    }
}

/// Why the renderer must not be given this file, or null if it may try.
pub fn check_rive(bytes: Vec<u8>) -> Option<String> {
    let code = modori_protocol::rive::check(&bytes).err()?;
    crate::media::refusal(code).map(str::to_owned)
}

/// What the app makes of a release description. A hub serves one list for every platform and
/// marks the Mac one; a public release keeps the Mac one in its own file, release-macos.json.
#[frb(ignore)]
pub(crate) fn latest(data: serde_json::Value, mac: bool, public: bool) -> Result<String> {
    let platform = data.get("platform");
    let other = match platform {
        Some(p) => mac && p != "macos",
        None => mac && !public,
    };
    if data.get("versionCode").is_none() || other {
        return Ok("null".into());
    }
    // Early manifests did not include build provenance.
    if data.get("commit").is_some() && data.get("builtAt").is_some() {
        return model::<wire::AppRelease>(data);
    }
    Ok(data.to_string())
}

pub async fn verify_release(path: String, expected: String) -> Result<()> {
    crate::media::verify(&path, &expected).await
}

impl Hub {
    /// `version` is the one [Resource::Latest] told. A hub has only one package and ignores it.
    pub async fn download(
        &self,
        version: String,
        path: String,
        sink: crate::frb_generated::StreamSink<(i64, Option<i64>)>,
    ) -> Result<()> {
        let tmp = format!("{path}.part");
        let result = crate::media::download(&self.0, &version, &tmp, |got, total| {
            sink.add((got, total))
                .map_err(|_| anyhow::anyhow!("취소됐어요."))
        })
        .await;
        if let Err(e) = result {
            let _ = tokio::fs::remove_file(&tmp).await;
            return Err(e);
        }
        tokio::fs::rename(tmp, path).await?;
        Ok(())
    }
}

/// Fonts for the text in widget pictures, loaded once from the app's own font files.
#[frb(opaque)]
pub struct ArtFonts(modori_art::Fonts);
impl ArtFonts {
    pub fn load(files: Vec<Vec<u8>>) -> ArtFonts {
        ArtFonts(modori_art::Fonts::new(files))
    }
}

/// Draws a widget picture as PNG with the same renderer as the Android home screen.
/// Nothing here reads a file or the network.
pub fn draw_art(
    svg: String,
    fonts: &ArtFonts,
    width: f32,
    height: f32,
    scale: f32,
) -> Result<Vec<u8>> {
    modori_art::render(&svg, &fonts.0, width, height, scale)?.png()
}
