//! Voice calls over the owner's own LiveKit server. Its key and secret stay in a file on this
//! computer. An app gets a token that opens one new room, and the agent of that server joins it.
use super::*;
use base64::{Engine as _, engine::general_purpose::URL_SAFE_NO_PAD};
use ring::hmac;

/// How long an app may take to join with its token. A call that is on goes on after it.
const JOIN_SECONDS: i64 = 600;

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
    fields(v, "id kind seconds interrupted")?;
    label(&v["id"], 100)?;
    let kind = s(&v["kind"]);
    check(matches!(kind, "turn" | "start" | "end"), 400)?;
    if let Some(seconds) = v.get("seconds") {
        check(kind == "end" && seconds.is_u64(), 400)?
    }
    if let Some(interrupted) = v.get("interrupted") {
        check(kind == "turn" && interrupted.is_boolean(), 400)?
    }
    Ok(v.clone())
}
impl Store {
    /// The owner is on the call and hears what is said. Only a result that comes after the end rings.
    pub(super) fn call_rings(&self, record: &V) -> Result<bool> {
        Ok(record["kind"] == "turn"
            && self.scalar(
                "SELECT count(*) FROM messages WHERE room='chat' AND json_extract(data,'$.call.id')=? AND json_extract(data,'$.call.kind')='end'",
                [s(&record["id"])],
            )? > 0)
    }
}

#[cfg(test)]
#[path = "tests/call.rs"]
mod tests;
