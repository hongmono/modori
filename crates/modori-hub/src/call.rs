//! Voice calls over the owner's own LiveKit server. Its key and secret stay in a file on this
//! computer. An app gets a token that opens one new room, and the agent of that server joins it.
use super::*;
use base64::{Engine as _, engine::general_purpose::URL_SAFE_NO_PAD};
use ring::hmac;
use tokio::sync::mpsc;

/// How long an app may take to join with its token. A call that is on goes on after it.
const JOIN_SECONDS: i64 = 600;

/// The call that is on, kept in memory only: it lasts as long as the agent holds `GET /calls/<id>`
/// open. What the owner says in it is a message to the assistant, and the answer goes back there.
#[derive(Clone, Default)]
pub struct Calls(Arc<Mutex<Option<On>>>);
struct On {
    id: String,
    out: mpsc::UnboundedSender<V>,
}
impl Calls {
    fn now(&self) -> std::sync::MutexGuard<'_, Option<On>> {
        self.0.lock().unwrap_or_else(|e| e.into_inner())
    }
    /// There is one owner, so a new call ends the one before.
    pub fn open(&self, id: &str) -> mpsc::UnboundedReceiver<V> {
        let (out, heard) = mpsc::unbounded_channel();
        let id = id.to_owned();
        if let Some(old) = self.now().replace(On { id, out }) {
            let _ = old.out.send(json!({"type":"replaced"}));
        }
        heard
    }
    pub fn on(&self, id: &str) -> bool {
        self.now()
            .as_ref()
            .is_some_and(|c| c.id == id && !c.out.is_closed())
    }
    pub fn any(&self) -> bool {
        self.now().as_ref().is_some_and(|c| !c.out.is_closed())
    }
    /// Has the agent end this call. False when it is not on.
    pub fn hang_up(&self, room: &str) -> bool {
        self.now().as_ref().is_some_and(|c| {
            let same = c.id == room || room.strip_prefix("call-") == Some(&c.id);
            same && c.out.send(json!({"type":"replaced"})).is_ok()
        })
    }
    /// What the assistant says to `event`. `kind` is writing, said or over.
    pub fn tell(&self, event: &V, kind: &str, text: &str) {
        let answer = event["call"].is_object();
        if !answer && event["kind"] != "work" {
            return;
        }
        if let Some(call) = self.now().as_ref()
            && (!answer || event["call"]["id"] == *call.id)
        {
            let to = answer.then(|| &event["id"]);
            let _ = call.out.send(json!({"type":kind,"for":to,"text":text}));
        }
    }
}
/// Added to the event when the owner says it in a call.
pub const SPOKEN: &str = "\nThe user said this on a phone call with you, and your reply is read aloud to them at once. A computer wrote down what it heard, so read past words that it got wrong. Reply as one speaks: one or two short sentences without lists, links, emoji or signs, and no JSON object other than {\"action\":\"none\"}. Ask a question in words, not with buttons. When they want to hang up, only say goodbye: the call ends by itself after it. `call.heard`, when it is there, is all they heard of your last reply before they cut in.";

struct Server {
    url: String,
    key: String,
    secret: String,
}
/// `call.url` and `call.keyFile` in the settings. The file is read on every use, so a key
/// that is replaced needs no restart.
fn server(c: &Config) -> Option<Server> {
    let set = &c.settings["call"];
    let url = s(&set["url"]);
    if !url.starts_with("wss://") && !url.starts_with("ws://") {
        return None;
    }
    let text = fs::read_to_string(set["keyFile"].as_str()?).ok()?;
    let mut words = text.split_whitespace();
    match (words.next(), words.next(), words.next()) {
        (Some(key), Some(secret), None) => Some(Server {
            url: url.into(),
            key: key.into(),
            secret: secret.into(),
        }),
        _ => None,
    }
}
pub fn available(c: &Config) -> bool {
    !c.dev && server(c).is_some()
}

/// `phone: true` in the settings: the agent of the calls may operate the owner's Android phone.
pub fn operates_phone(c: &Config) -> bool {
    c.settings["phone"] == true && available(c)
}

/// What an app needs to start one call.
pub fn session(c: &Config) -> Result<V> {
    let Server { url, key, secret } = server(c).ok_or_else(|| fail(404, "call unavailable"))?;
    let room = format!("call-{}", uuid::Uuid::new_v4());
    let now = chrono::Utc::now().timestamp();
    let part = |v: V| URL_SAFE_NO_PAD.encode(v.to_string());
    let body = format!(
        "{}.{}",
        part(json!({"alg":"HS256","typ":"JWT"})),
        part(
            json!({"iss":key,"sub":"owner","nbf":now,"exp":now + JOIN_SECONDS,
            "video":{"room":room,"roomJoin":true,"canPublish":true,"canSubscribe":true}})
        )
    );
    let sign = hmac::sign(
        &hmac::Key::new(hmac::HMAC_SHA256, secret.as_bytes()),
        body.as_bytes(),
    );
    let token = format!("{body}.{}", URL_SAFE_NO_PAD.encode(sign));
    Ok(json!({"url":url,"token":token,"room":room}))
}

/// The `call` of a message that the agent wrote down: which call, and what of it.
pub fn record(v: &V) -> Result<V> {
    fields(v, "id kind seconds interrupted heard")?;
    label(&v["id"], 100)?;
    let kind = s(&v["kind"]);
    check(matches!(kind, "turn" | "start" | "end"), 400)?;
    if let Some(seconds) = v.get("seconds") {
        check(kind == "end" && seconds.is_u64(), 400)?
    }
    if let Some(interrupted) = v.get("interrupted") {
        check(kind == "turn" && interrupted.is_boolean(), 400)?
    }
    if let Some(heard) = v.get("heard") {
        check(kind == "turn" && heard.is_string(), 400)?;
        check(s(heard).chars().count() <= 4000, 400)?
    }
    Ok(v.clone())
}
impl Store {
    /// The owner is on the call and hears what is said. Only a result that comes after the end rings.
    pub(super) fn call_rings(&self, record: &V) -> Result<bool> {
        Ok(record["kind"] == "turn"
            && self.scalar(
                "SELECT count(*) FROM messages WHERE json_extract(data,'$.call.id')=? AND json_extract(data,'$.call.kind')='end'",
                [s(&record["id"])],
            )? > 0)
    }
}

#[cfg(test)]
#[path = "tests/call.rs"]
mod tests;
