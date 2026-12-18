use crate::storage::Database;
use anyhow::{anyhow, bail, ensure, Result};
use modori_protocol::{API_PREFIX, APP_HEADER};
use reqwest::{redirect::Policy, Client, RequestBuilder, Response, Url};
use serde_json::json;
use std::{sync::Arc, time::Duration};
use tokio::sync::Mutex;
use tokio_util::sync::CancellationToken;

#[derive(Clone)]
pub(crate) struct Transport {
    pub base: String,
    pub mac: bool,
    pub client: Client,
    pub db: Database,
    pub closed: CancellationToken,
    pub pages: Arc<std::sync::Mutex<crate::pages::Pages>>,
    flushing: Arc<Mutex<()>>,
    pub(crate) message_ids: Arc<std::sync::atomic::AtomicBool>,
    pub(crate) sending: Arc<Mutex<()>>,
}
pub(crate) fn client() -> Result<Client> {
    Ok(Client::builder()
        .redirect(Policy::none())
        .connect_timeout(Duration::from_secs(8))
        .build()?)
}

pub(crate) fn validate(url: &Url) -> Result<()> {
    ensure!(
        url.username().is_empty()
            && url.password().is_none()
            && (url.scheme() == "https"
                || (url.scheme() == "http"
                    && matches!(url.host_str(), Some("localhost" | "127.0.0.1" | "[::1]")))),
        "허브 주소를 확인해 주세요."
    );
    Ok(())
}
impl Transport {
    pub fn new(base: String, mac: bool, db: Database) -> Result<Self> {
        Ok(Self {
            base: base.trim_end_matches('/').into(),
            mac,
            client: client()?,
            db,
            closed: CancellationToken::new(),
            pages: Default::default(),
            flushing: Default::default(),
            message_ids: Default::default(),
            sending: Default::default(),
        })
    }

    pub fn url(&self, parts: &[&str]) -> Result<Url> {
        let mut url = Url::parse(&self.base).map_err(|_| anyhow!("허브 주소를 확인해 주세요."))?;
        validate(&url)?;
        ensure!(
            url.query().is_none() && url.fragment().is_none(),
            "허브 주소를 확인해 주세요."
        );
        {
            let mut path = url
                .path_segments_mut()
                .map_err(|_| anyhow!("허브 주소를 확인해 주세요."))?;
            path.pop_if_empty().push(&API_PREFIX[1..]);
            for part in parts {
                ensure!(!matches!(*part, "" | "." | ".."), "잘못된 요청이에요.");
                path.push(part);
            }
        }
        Ok(url)
    }

    pub async fn send(
        &self,
        req: RequestBuilder,
        retry_get: bool,
        seconds: u64,
    ) -> Result<Response> {
        let mut req = req.header(APP_HEADER, "1").build()?;
        for attempt in 0..=1 {
            let retry = attempt == 0 && retry_get && req.method() == reqwest::Method::GET;
            let next = if retry { req.try_clone() } else { None };
            let result = tokio::select! {
                _=self.closed.cancelled()=>bail!("취소됐어요."),
                res=tokio::time::timeout(Duration::from_secs(seconds),self.client.execute(req))=>res,
            };
            let transient = match &result {
                Ok(Ok(r)) => matches!(r.status().as_u16(), 502..=504),
                Ok(Err(e)) => e.is_timeout() || e.is_connect() || e.is_request(),
                Err(_) => true,
            };
            if let Some(again) = next.filter(|_| transient) {
                req = again;
                tokio::time::sleep(Duration::from_millis(250)).await;
                continue;
            }
            let res=match result {
                Ok(Ok(r))=>r,
                Ok(Err(e)) if !e.is_timeout()=>bail!("허브에 연결할 수 없어요. {}의 Tailscale이 켜져 있는지, 허브 주소가 맞는지 확인해 주세요.",if self.mac{"Mac"}else{"폰"}),
                _=>bail!("허브가 응답하지 않아요. Tailscale 연결이나 허브 실행 상태를 확인해 주세요."),
            };
            ensure!(
                res.status() != 401,
                "허브가 이 기기의 계정을 확인하지 못했어요 (401)."
            );
            return Ok(res);
        }
        unreachable!()
    }

    pub async fn request(
        &self,
        url: Url,
        body: Option<serde_json::Value>,
        ok: u16,
        optional: bool,
    ) -> Result<serde_json::Value> {
        let req = match body {
            Some(data) => self.client.post(url).json(&data),
            None => self.client.get(url),
        };
        let res = self
            .send(req.timeout(Duration::from_secs(8)), true, 8)
            .await?;
        let status = res.status().as_u16();
        if optional && status == 404 {
            return Ok(serde_json::Value::Null);
        }
        ensure!(status == ok, "허브 오류 {status}");
        let bytes = bounded(res, 32 * 1024 * 1024, false).await?;
        Ok(serde_json::from_slice(&bytes)?)
    }
    pub async fn flush(&self) -> Result<()> {
        let _guard = self.flushing.lock().await;
        let mut failure = None;
        for (room, seq) in self.db.pending(&self.base)? {
            let response = self
                .request(
                    self.url(&["rooms", &room, "read"])?,
                    Some(json!({"seq":seq})),
                    200,
                    false,
                )
                .await;
            match response {
                Ok(_) => self.db.acknowledge(&self.base, &room, seq)?,
                Err(error) => {
                    // One inaccessible room must not block later receipts.
                    failure = Some(error);
                    if self.closed.is_cancelled() {
                        break;
                    }
                }
            }
        }
        failure.map_or(Ok(()), Err)
    }
}

pub(crate) async fn bounded(mut res: Response, limit: usize, truncate: bool) -> Result<Vec<u8>> {
    let mut data = Vec::new();
    while let Some(bytes) = res
        .chunk()
        .await
        .map_err(|_| anyhow!("허브 응답을 읽지 못했어요."))?
    {
        if truncate && data.len() + bytes.len() >= limit {
            data.extend_from_slice(&bytes[..limit - data.len()]);
            break;
        }
        ensure!(
            data.len() + bytes.len() <= limit,
            "허브 응답 용량이 너무 커요."
        );
        data.extend_from_slice(&bytes);
    }
    Ok(data)
}
