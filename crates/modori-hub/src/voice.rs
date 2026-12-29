//! Voice input. The long-lived Soniox key stays in a file on this computer. An app gets a key
//! that opens one stream, and sends its microphone to Soniox itself.
use super::*;

const API: &str = "https://api.soniox.com";
const STREAM: &str = "wss://stt-rt.soniox.com/transcribe-websocket";
const MODEL: &str = "stt-rt-v6";
const LANGUAGES: [&str; 2] = ["ko", "en"];
/// How long an app may take to open the stream with its key.
const KEY_SECONDS: u32 = 60;
/// Soniox ends a stream after this. A forgotten microphone must not cost money all day.
const STREAM_SECONDS: u32 = 600;
/// Soniox refuses a start message with more than about 10,000 characters of context.
const TERM_CHARACTERS: usize = 6000;

/// Only the test build talks to a service on this computer.
fn address(name: &str, real: &str) -> String {
    if cfg!(feature = "test-serve") {
        setting(name).unwrap_or_else(|| real.into())
    } else {
        real.into()
    }
}

/// `MODORI_SONIOX_KEY_FILE`, `voice.keyFile` in the settings, or `secrets/soniox.key` in the
/// hub's folder. Versions before 0.3.2 looked in `~/.config/<slug>`, which still counts.
fn key_file(c: &Config) -> Result<PathBuf> {
    if let Some(path) = setting("SONIOX_KEY_FILE")
        .or_else(|| c.settings["voice"]["keyFile"].as_str().map(String::from))
    {
        return Ok(path.into());
    }
    let key = c.dir.join("secrets/soniox.key");
    // A test must never find the key of the person who runs it.
    if cfg!(test) || key.try_exists()? {
        return Ok(key);
    }
    let old = place::old_key(&home()?);
    Ok(if old.try_exists()? { old } else { key })
}
/// Read on every use, so a key that is added or replaced needs no restart.
fn key(c: &Config) -> Option<String> {
    let text = fs::read_to_string(key_file(c).ok()?).ok()?;
    let key = text.trim();
    (!key.is_empty()).then(|| key.to_owned())
}
pub fn available(c: &Config) -> bool {
    !c.dev && key(c).is_some()
}

/// Names and words that the owner uses, from `voice.terms` in the settings.
fn terms(settings: &V) -> Vec<&str> {
    let mut left = TERM_CHARACTERS;
    items(&settings["voice"]["terms"])
        .iter()
        .map(|t| s(t).trim())
        .filter(|t| !t.is_empty())
        .take_while(|t| {
            let size = t.chars().count();
            let fits = size <= left;
            left = left.saturating_sub(size);
            fits
        })
        .collect()
}

/// What an app needs to open one stream.
pub async fn session(c: &Config) -> Result<V> {
    session_at(c, &address("SONIOX_API", API)).await
}
async fn session_at(c: &Config, api: &str) -> Result<V> {
    let key = key(c).ok_or_else(|| fail(404, "voice unavailable"))?;
    let failed = |why: String| {
        eprintln!("voice key refused: {why}");
        fail(502, "voice service failed")
    };
    let answer = reqwest::Client::builder()
        .redirect(reqwest::redirect::Policy::none())
        .timeout(Duration::from_secs(6))
        .build()?
        .post(format!("{api}/v1/auth/temporary-api-key"))
        .bearer_auth(key)
        .json(&json!({
            "usage_type":"transcribe_websocket",
            "expires_in_seconds":KEY_SECONDS,
            "single_use":true,
            "max_session_duration_seconds":STREAM_SECONDS,
        }))
        .send()
        .await
        .map_err(|e| failed(e.without_url().to_string()))?;
    let status = answer.status().as_u16();
    if status != 201 {
        return Err(failed(format!("status {status}")));
    }
    let answer: V = answer
        .json()
        .await
        .map_err(|_| failed("unreadable answer".into()))?;
    let temporary = s(&answer["api_key"]);
    if temporary.is_empty() {
        return Err(failed("no key in the answer".into()));
    }
    let mut start = json!({"model":MODEL,"language_hints":LANGUAGES});
    let terms = terms(&c.settings);
    if !terms.is_empty() {
        start["context"] = json!({"terms":terms});
    }
    Ok(json!({"key":temporary,"url":address("SONIOX_STREAM", STREAM),"start":start}))
}

#[cfg(test)]
#[path = "tests/voice.rs"]
mod tests;
