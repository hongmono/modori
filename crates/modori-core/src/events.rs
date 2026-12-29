use crate::transport::Transport;
use anyhow::{ensure, Result};
use futures_util::{SinkExt, StreamExt};
use modori_protocol::{DeliveryBatch, APP_HEADER};
use tokio::{
    sync::{mpsc, Mutex},
    time::{sleep, timeout, Duration},
};
use tokio_tungstenite::{
    connect_async,
    tungstenite::{client::IntoClientRequest, Message},
};
use tokio_util::sync::CancellationToken;

/// Before the JSON of a reply that is being written. An empty object ends them all.
const WRITING: &str = "writing ";

pub(crate) struct Receiver {
    pub cancel: CancellationToken,
    pub ack: mpsc::Sender<bool>,
    rx: Mutex<mpsc::Receiver<String>>,
}
impl Receiver {
    pub async fn next(&self) -> Option<String> {
        tokio::select! {_=self.cancel.cancelled()=>None, msg=async{self.rx.lock().await.recv().await}=>msg}
    }
}
impl Drop for Receiver {
    fn drop(&mut self) {
        self.cancel.cancel();
    }
}

pub(crate) fn subscribe(h: Transport, alerts: bool) -> Receiver {
    let cancel = h.closed.child_token();
    let stop = cancel.clone();
    let (tx, rx) = mpsc::channel(32);
    let (ack, mut confirmations) = mpsc::channel(1);
    tokio::spawn(async move {
        let mut delay = 1;
        let mut cursor = None;
        loop {
            tokio::select! {
                _=stop.cancelled()=>return,
                _=async {
                    if alerts {websocket(&h,&tx,&mut confirmations,&mut delay).await}
                    else {sse(&h,&tx,&mut cursor,&mut delay).await}
                }=>{}
            }
            tokio::select! {
                _=stop.cancelled()=>return,
                _=sleep(Duration::from_secs(delay))=>{}
            }
            delay = (delay * 2).min(30);
        }
    });
    Receiver {
        cancel,
        ack,
        rx: Mutex::new(rx),
    }
}

async fn sse(
    h: &Transport,
    tx: &mpsc::Sender<String>,
    cursor: &mut Option<i64>,
    delay: &mut u64,
) -> Result<()> {
    let mut url = h.url(&["stream"])?;
    url.query_pairs_mut().append_pair(
        "since",
        &cursor
            .map(|v| v.to_string())
            .unwrap_or_else(|| "latest".into()),
    );
    let mut res = h.send(h.client.get(url), false, 18).await?;
    ensure!(res.status() == 200, "stream");
    let mut line = Vec::new();
    let (mut event, mut id, mut data) = (String::new(), None, String::new());
    while let Some(chunk) = timeout(Duration::from_secs(55), res.chunk()).await?? {
        for b in chunk {
            if b != b'\n' {
                ensure!(line.len() < 1024 * 1024, "oversize event");
                line.push(b);
                continue;
            }
            let field = std::str::from_utf8(&line)?.trim_end_matches('\r');
            if field.is_empty() {
                *delay = 1;
                if event == "ready" {
                    *cursor = data.parse().ok();
                    // What was being written when the connection was lost is told anew.
                    tx.send(format!("{WRITING}{{}}")).await?;
                    tx.send("spaces".into()).await?;
                    if h.mac {
                        tx.send("chat".into()).await?;
                    }
                } else if event == "chat.writing" {
                    tx.send(format!("{WRITING}{data}")).await?;
                } else if !matches!((*cursor,id),(Some(old),Some(n)) if n<=old) {
                    if id.is_some() {
                        *cursor = id;
                    }
                    let change = match event.as_str() {
                        "space.updated" => Some("spaces"),
                        "chat.updated" => {
                            // Navigation has its own capability order, independent of message history.
                            if serde_json::from_str::<serde_json::Value>(&data)
                                .is_ok_and(|item| item["subject"] == "navigation")
                            {
                                tx.send("spaces".into()).await?;
                            }
                            Some("chat")
                        }
                        e if e.starts_with("task.") => Some("tasks"),
                        e if e.starts_with("session.") => Some("sessions"),
                        e if e.starts_with("request.") => Some("requests"),
                        _ => None,
                    };
                    if let Some(kind) = change {
                        tx.send(kind.into()).await?;
                    }
                }
                event.clear();
                data.clear();
                id = None;
            } else if let Some((k, v)) = field.split_once(':') {
                let v = v.trim_start();
                match k {
                    "event" => event = v.into(),
                    "id" => id = Some(v.parse::<i64>()?),
                    "data" => data = v.into(),
                    _ => {}
                }
            }
            line.clear();
        }
    }
    Ok(())
}

async fn websocket(
    h: &Transport,
    tx: &mpsc::Sender<String>,
    ack: &mut mpsc::Receiver<bool>,
    delay: &mut u64,
) -> Result<()> {
    let mut url = h.url(&["alerts"])?;
    let secure = url.scheme() == "https" && url.host_str().is_some_and(|s| s.ends_with(".ts.net"));
    ensure!(
        secure || (cfg!(test) && url.host_str() == Some("127.0.0.1")),
        "alerts host"
    );
    url.set_scheme(if secure { "wss" } else { "ws" }).unwrap();
    let key = format!("macCursor.{}", h.base);
    let mut cursor = if h.mac { h.db.cursor(&key)? } else { None };
    if let Some(n) = cursor {
        url.query_pairs_mut().append_pair("since", &n.to_string());
    }
    let mut req = url.as_str().into_client_request()?;
    req.headers_mut().insert(APP_HEADER, "1".parse()?);
    let (mut socket, _) = timeout(Duration::from_secs(18), connect_async(req)).await??;
    let mut ping = tokio::time::interval(Duration::from_secs(15));
    ping.tick().await;
    let mut last = tokio::time::Instant::now();
    loop {
        let frame = tokio::select! {
            _=ping.tick()=>{
                ensure!(last.elapsed()<Duration::from_secs(60),"idle");
                socket.send(Message::Ping(Default::default())).await?;
                continue;
            }
            msg=socket.next()=>msg,
        };
        let Some(frame) = frame else { break };
        let frame = frame?;
        last = tokio::time::Instant::now();
        let Message::Text(text) = frame else {
            continue;
        };
        let mut batch: DeliveryBatch = serde_json::from_str(&text)?;
        *delay = 1;
        if cursor.is_some_and(|n| batch.cursor < n) {
            continue;
        }
        batch.events.sort_by_key(|e| e.seq);
        batch.events.dedup_by_key(|e| e.seq);
        batch
            .events
            .retain(|e| e.seq > cursor.unwrap_or(-1) && e.seq <= batch.cursor);
        // Equal cursors can carry read/badge changes. Only deduplicate deliveries.
        tx.send(serde_json::to_string(&batch)?).await?;
        ensure!(ack.recv().await == Some(true), "delivery failed");
        if h.mac {
            h.db.put(&key, &batch.cursor.to_string())?;
        }
        cursor = Some(batch.cursor);
    }
    Ok(())
}
