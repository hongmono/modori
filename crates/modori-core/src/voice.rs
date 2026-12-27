//! One spoken entry: the hub names a key for one stream, the microphone goes straight to the
//! speech service, and words come back while they are spoken.
use crate::{
    api::{Heard, VoiceEnd},
    transport::Transport,
};
use anyhow::{ensure, Result};
use futures_util::{SinkExt, StreamExt};
use reqwest::Url;
use serde::Deserialize;
use serde_json::{json, Value};
use tokio::{
    sync::{mpsc, Mutex},
    time::{interval, sleep_until, timeout, Duration, Instant},
};
use tokio_tungstenite::{
    connect_async,
    tungstenite::{client::IntoClientRequest, Message},
};
use tokio_util::sync::CancellationToken;

/// What every microphone of the app delivers: 16-bit little-endian mono.
const SAMPLE_RATE: u32 = 16000;
const CONNECT: Duration = Duration::from_secs(10);
const SEND: Duration = Duration::from_secs(10);
const PING: Duration = Duration::from_secs(5);
/// Without any frame for this long, the connection is gone.
const SILENCE: Duration = Duration::from_secs(15);
/// How long the last words may take after the microphone has stopped.
const LAST_WORDS: Duration = Duration::from_secs(5);
/// Pieces of a tenth of a second that wait while the stream opens or the network is slow.
const WAITING: usize = 300;

enum Input {
    Audio(Vec<u8>),
    Finish,
}

pub(crate) struct Session {
    pub cancel: CancellationToken,
    input: mpsc::Sender<Input>,
    heard: Mutex<mpsc::Receiver<Heard>>,
}
impl Session {
    pub fn audio(&self, pcm: Vec<u8>) {
        // A full queue means a network that no longer carries the speech. The stream
        // notices that itself.
        let _ = self.input.try_send(Input::Audio(pcm));
    }
    pub fn finish(&self) {
        if self.input.try_send(Input::Finish).is_err() {
            self.cancel.cancel();
        }
    }
    pub async fn next(&self) -> Option<Heard> {
        tokio::select! {_=self.cancel.cancelled()=>None, heard=async{self.heard.lock().await.recv().await}=>heard}
    }
}
impl Drop for Session {
    fn drop(&mut self) {
        self.cancel.cancel();
    }
}

pub(crate) fn open(h: Transport) -> Session {
    let cancel = h.closed.child_token();
    let stop = cancel.clone();
    let (input, mut audio) = mpsc::channel(WAITING);
    let (tx, heard) = mpsc::channel(32);
    tokio::spawn(async move {
        tokio::select! {
            _=stop.cancelled()=>{}
            _=async {
                // No key is asked for before the microphone works.
                let Some(first @ Input::Audio(_)) = audio.recv().await else { return };
                let end = listen(&h, first, &mut audio, &tx).await;
                let _ = tx.send(said([], Some(end))).await;
            }=>{}
        }
    });
    Session {
        cancel,
        input,
        heard: Mutex::new(heard),
    }
}

#[derive(Deserialize)]
struct Ticket {
    key: String,
    url: String,
    start: serde_json::Map<String, Value>,
}

type Socket =
    tokio_tungstenite::WebSocketStream<tokio_tungstenite::MaybeTlsStream<tokio::net::TcpStream>>;

async fn connect(h: &Transport) -> Result<Socket> {
    let answer = h
        .request(h.url(&["voice"])?, Some(json!({})), 200, false)
        .await?;
    let mut ticket: Ticket = serde_json::from_value(answer)?;
    let url = Url::parse(&ticket.url)?;
    ensure!(
        url.scheme() == "wss"
            || (cfg!(debug_assertions)
                && url.scheme() == "ws"
                && url.host_str() == Some("127.0.0.1")),
        "voice address"
    );
    let mut request = url.as_str().into_client_request()?;
    // The key belongs to the connection. In the start message it is refused from 2027-01-15.
    request
        .headers_mut()
        .insert("authorization", format!("Bearer {}", ticket.key).parse()?);
    let (mut socket, _) = connect_async(request).await?;
    for (name, value) in [
        ("audio_format", json!("pcm_s16le")),
        ("sample_rate", json!(SAMPLE_RATE)),
        ("num_channels", json!(1)),
    ] {
        ticket.start.insert(name.into(), value);
    }
    let start = Value::Object(ticket.start).to_string();
    socket.send(Message::Text(start.into())).await?;
    Ok(socket)
}

#[derive(Deserialize)]
struct Token {
    text: String,
    #[serde(default)]
    is_final: bool,
}
#[derive(Deserialize)]
struct Answer {
    #[serde(default)]
    tokens: Vec<Token>,
    #[serde(default)]
    finished: bool,
    error_code: Option<i64>,
    error_type: Option<String>,
}
impl Answer {
    fn end(&self, understood: bool) -> Option<VoiceEnd> {
        if self.finished {
            return Some(VoiceEnd::Finished);
        }
        let code = self.error_code?;
        Some(match (code, self.error_type.as_deref()) {
            (_, Some("temp_api_key_session_expired")) | (413, _) => VoiceEnd::Limit,
            (402, _) => VoiceEnd::Quota,
            _ if understood => VoiceEnd::Dropped,
            _ => VoiceEnd::Unavailable,
        })
    }
}
/// Final tokens come once. The others are a guess that replaces the previous guess.
fn said(tokens: impl IntoIterator<Item = Token>, end: Option<VoiceEnd>) -> Heard {
    let (mut settled, mut pending) = (String::new(), String::new());
    for token in tokens {
        let words = if token.is_final {
            &mut settled
        } else {
            &mut pending
        };
        words.push_str(&token.text);
    }
    Heard {
        settled,
        pending,
        end,
    }
}

async fn listen(
    h: &Transport,
    first: Input,
    audio: &mut mpsc::Receiver<Input>,
    tx: &mpsc::Sender<Heard>,
) -> VoiceEnd {
    let Ok(Ok(socket)) = timeout(CONNECT, connect(h)).await else {
        return VoiceEnd::Unavailable;
    };
    let (mut out, mut frames) = socket.split();
    let mut next = Some(first);
    let mut understood = false;
    let mut finish: Option<Instant> = None;
    let mut ping = interval(PING);
    let mut last = Instant::now();
    loop {
        let message = match next.take() {
            Some(Input::Audio(pcm)) => Some(Message::Binary(pcm.into())),
            // An empty text frame ends the speech. An empty binary one does not.
            Some(Input::Finish) => {
                finish = Some(Instant::now() + LAST_WORDS);
                Some(Message::Text("".into()))
            }
            None => None,
        };
        if let Some(message) = message {
            if !matches!(timeout(SEND, out.send(message)).await, Ok(Ok(()))) {
                return VoiceEnd::Dropped;
            }
        }
        tokio::select! {
            input = audio.recv(), if finish.is_none() => next = Some(input.unwrap_or(Input::Finish)),
            _ = sleep_until(finish.unwrap_or_else(Instant::now)), if finish.is_some() => return VoiceEnd::Dropped,
            _ = ping.tick() => {
                if last.elapsed() > SILENCE || !matches!(timeout(SEND, out.send(Message::Ping(Default::default()))).await, Ok(Ok(()))) {
                    return VoiceEnd::Dropped;
                }
            }
            frame = frames.next() => {
                let Some(Ok(frame)) = frame else { return VoiceEnd::Dropped };
                last = Instant::now();
                let Message::Text(text) = frame else { continue };
                let Ok(answer) = serde_json::from_str::<Answer>(&text) else { return VoiceEnd::Dropped };
                if let Some(end) = answer.end(understood) {
                    return end;
                }
                understood = true;
                // An answer without words still takes back the last guess.
                if tx.send(said(answer.tokens, None)).await.is_err() {
                    return VoiceEnd::Dropped;
                }
            }
        }
    }
}
