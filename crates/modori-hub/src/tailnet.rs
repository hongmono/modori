//! Who is asking? The only place that decides whether a request is the owner's.
//!
//! Tailscale Serve names the caller in headers, but any local program can send
//! the same headers to the loopback port. A request is the owner's only when
//!   1. tailscaled itself opened the connection (see peer.rs),
//!   2. Serve, and not Funnel or a raw TCP forward, leads to this port,
//!   3. the request names the host that Serve publishes, and
//!   4. tailscaled says the calling device belongs to the owner.
//!
//! Asking for the address alone is not enough: the address is a header too.
//! When Tailscale cannot answer, the request is refused and the reason is sent.
use super::*;
use axum::{
    extract::connect_info::Connected,
    http::{HeaderMap, HeaderName},
    serve::IncomingStream,
};
use modori_protocol::LOGIN_HEADER;
use std::{
    collections::HashMap,
    net::{IpAddr, SocketAddr},
    time::Instant,
};
use tokio::sync::{Mutex as AsyncMutex, OnceCell};

#[cfg(all(feature = "test-serve", not(debug_assertions)))]
compile_error!("test-serve trusts every local program and must not be released");

/// How long answers stay valid. The check repeats every CHECK, so a request
/// normally finds a fresh one. A refusal is asked again soon after a repair.
pub(super) const CHECK: Duration = Duration::from_secs(30);
const ROUTE: Duration = Duration::from_secs(90);
const REFUSED: Duration = Duration::from_secs(2);
const DEVICE: Duration = Duration::from_secs(60);

const FUNNEL: &str = "funnel enabled";
const FORWARD: &str = "tcp forward to hub";
const MISSING: &str = "serve route missing";
const SILENT: &str = "tailscale unavailable";
const DIRECT: &str = "serve required";
const HOST: &str = "unknown host";
const ORIGIN: &str = "web origin refused";

/// Sent next to the code so that a client can show the reason as is.
pub(super) fn explain(code: &str) -> Option<&'static str> {
    Some(match code {
        FUNNEL => {
            "Tailscale Funnel이 켜져 있어 허브가 인터넷에 열려 있어요. 허브 컴퓨터에서 Funnel을 꺼 주세요."
        }
        FORWARD => {
            "Tailscale의 TCP 전달이 허브를 가리키고 있어요. 허브 컴퓨터에서 그 설정을 지워 주세요."
        }
        MISSING => {
            "Tailscale Serve가 이 허브에 연결되어 있지 않아요. 허브 컴퓨터에서 확인해 주세요."
        }
        SILENT => {
            "허브가 Tailscale에 누구의 요청인지 확인하지 못했어요. 허브 컴퓨터의 Tailscale을 확인해 주세요."
        }
        DIRECT => "Tailscale Serve를 거친 요청만 받아요.",
        HOST => "이 허브의 주소가 아니에요.",
        ORIGIN => "웹 페이지에서 보낸 요청은 받지 않아요.",
        _ => return None,
    })
}

/// One connection to the loopback port. Serve reuses connections, so the
/// question who opened it is answered once for each.
#[derive(Clone)]
pub(super) struct Conn {
    peer: SocketAddr,
    hub: SocketAddr,
    served: Arc<OnceCell<bool>>,
}
impl Conn {
    async fn served(&self) -> Result<bool> {
        self.served
            .get_or_try_init(|| peer::is_tailscaled(self.peer, self.hub))
            .await
            .copied()
    }
    #[cfg(test)]
    pub(super) fn test(served: bool) -> Self {
        let any = SocketAddr::from(([127, 0, 0, 1], PORT));
        Self {
            peer: any,
            hub: any,
            served: Arc::new(OnceCell::new_with(Some(served))),
        }
    }
}
impl Conn {
    fn new(peer: SocketAddr, socket: &tokio::net::TcpStream) -> Self {
        Self {
            peer,
            // An unknown address never matches a connection of tailscaled.
            hub: socket.local_addr().unwrap_or(peer),
            served: Default::default(),
        }
    }
}
impl Connected<IncomingStream<'_, door::Door>> for Conn {
    fn connect_info(stream: IncomingStream<'_, door::Door>) -> Self {
        Self::new(*stream.remote_addr(), stream.io())
    }
}
#[cfg(test)]
impl Connected<IncomingStream<'_, tokio::net::TcpListener>> for Conn {
    fn connect_info(stream: IncomingStream<'_, tokio::net::TcpListener>) -> Self {
        Self::new(*stream.remote_addr(), stream.io())
    }
}

#[derive(Clone)]
struct Device {
    login: String,
    /// Stays the same when the address changes between IPv4 and IPv6.
    node: String,
}
type Ask = Box<dyn Fn(&[&str]) -> Result<String> + Send + Sync>;
type Route = std::result::Result<Vec<String>, &'static str>;
pub(super) struct Tailnet {
    /// The `tailscale` command. It finds the running Tailscale on every system,
    /// while the socket behind it differs for each macOS version and Windows.
    ask: Ask,
    route: AsyncMutex<Option<(Instant, Route)>>,
    devices: Mutex<HashMap<IpAddr, (Instant, Device)>>,
    /// The last answer each device got, for the log.
    answers: Mutex<HashMap<String, String>>,
}
impl Tailnet {
    pub(super) fn new(ask: impl Fn(&[&str]) -> Result<String> + Send + Sync + 'static) -> Self {
        Self {
            ask: Box::new(ask),
            route: Default::default(),
            devices: Default::default(),
            answers: Default::default(),
        }
    }
    async fn ask(self: &Arc<Self>, args: &[&str]) -> Result<V> {
        let this = self.clone();
        let args: Vec<String> = args.iter().map(|a| a.to_string()).collect();
        let text = tokio::task::spawn_blocking(move || {
            (this.ask)(&args.iter().map(String::as_str).collect::<Vec<_>>())
        })
        .await??;
        Ok(serde_json::from_str(&text)?)
    }
    /// The host names Serve publishes for this hub, or why it must not answer.
    async fn route(self: &Arc<Self>, port: u16, recheck: bool) -> Route {
        let mut seen = self.route.lock().await;
        if let Some((at, route)) = &*seen
            && !recheck
            && at.elapsed() < if route.is_ok() { ROUTE } else { REFUSED }
        {
            return route.clone();
        }
        let route = match self.ask(&["serve", "status", "--json"]).await {
            Ok(status) => hosts(&status, port),
            Err(_) => Err(SILENT),
        };
        let old = seen.replace((Instant::now(), route.clone()));
        if old.map(|o| o.1.err()) != Some(route.as_ref().err().copied()) {
            match &route {
                Ok(_) => eprintln!("app access: ready"),
                Err(code) => eprintln!("app access refused: {code}"),
            }
        }
        route
    }
    /// Funnel can be switched on long after the hub started.
    pub(super) async fn watch(self: Arc<Self>, port: u16, every: Duration) {
        loop {
            let _ = self.route(port, true).await;
            tokio::time::sleep(every).await;
        }
    }
    async fn device(self: &Arc<Self>, ip: IpAddr) -> Result<Device> {
        if let Some((at, device)) = self.devices.lock().unwrap().get(&ip)
            && at.elapsed() < DEVICE
        {
            return Ok(device.clone());
        }
        let who = self.ask(&["whois", "--json", &ip.to_string()]).await?;
        let device = Device {
            login: s(&who["UserProfile"]["LoginName"]).to_owned(),
            node: s(&who["Node"]["StableID"]).to_owned(),
        };
        let mut devices = self.devices.lock().unwrap();
        devices.retain(|_, v| v.0.elapsed() < DEVICE);
        devices.insert(ip, (Instant::now(), device.clone()));
        Ok(device)
    }
    /// The Tailscale device behind a request that `admit` has passed. None when unknown.
    pub(super) async fn node(self: &Arc<Self>, h: &HeaderMap) -> Option<String> {
        if cfg!(feature = "test-serve") {
            return None;
        }
        let ip = one(h, "x-forwarded-for")?.parse().ok()?;
        let node = self.device(ip).await.ok()?.node;
        (!node.is_empty()).then_some(node)
    }
    /// Passes the owner, or anyone in the read-only development mode. `open`
    /// is the health check, which anyone may read under the right name.
    pub(super) async fn admit(
        self: &Arc<Self>,
        c: &Config,
        conn: Option<&Conn>,
        h: &HeaderMap,
        open: bool,
    ) -> Result<()> {
        let result = self.check(c, conn, h, open).await;
        if !open && !c.dev && !cfg!(feature = "test-serve") {
            self.note(conn, h, result.as_ref().err());
        }
        result
    }
    /// Logs a device when its answer changes, so that a locked-out phone can be
    /// told from one that never called. Tells nothing about the request itself.
    fn note(&self, conn: Option<&Conn>, h: &HeaderMap, error: Option<&anyhow::Error>) {
        // Only Serve's own word on the address is worth writing down.
        let served = conn.and_then(|c| c.served.get()) == Some(&true);
        let ip = one(h, "x-forwarded-for").and_then(|v| v.parse::<IpAddr>().ok());
        let who = match ip.filter(|_| served) {
            Some(ip) => format!("device {ip}"),
            None => "without Serve".into(),
        };
        let answer = match error {
            None => "accepted".to_owned(),
            Some(e) => format!("refused: {e}"),
        };
        let mut answers = self.answers.lock().unwrap();
        if answers.get(&who) == Some(&answer) {
            return;
        }
        if answers.len() >= 64 {
            answers.clear();
        }
        eprintln!("app access {who} {answer}");
        answers.insert(who, answer);
    }
    async fn check(
        self: &Arc<Self>,
        c: &Config,
        conn: Option<&Conn>,
        h: &HeaderMap,
        open: bool,
    ) -> Result<()> {
        // The apps are not web pages. A browser adds this to other sites' requests.
        ensure!(!h.contains_key("origin"), fail(403, ORIGIN));
        let name = one(h, "host").and_then(host).unwrap_or_default();
        if matches!(name.as_str(), "127.0.0.1" | "localhost") && (open || c.dev) {
            return Ok(());
        }
        ensure!(!c.dev, fail(403, HOST));
        let unauthorized = || fail(401, "unauthorized");
        if !open {
            let login = one(h, LOGIN_HEADER).filter(|v| !v.is_empty());
            ensure!(login == Some(c.owner.as_str()), unauthorized());
        }
        if cfg!(feature = "test-serve") {
            return Ok(());
        }
        let conn = conn.ok_or_else(|| fail(401, DIRECT))?;
        if !open {
            let served = conn.served().await.map_err(|_| fail(503, SILENT))?;
            ensure!(served, fail(401, DIRECT));
        }
        let hosts = self.route(conn.hub.port(), false).await;
        let hosts = hosts.map_err(|code| fail(503, code))?;
        ensure!(hosts.contains(&name), fail(403, HOST));
        if !open {
            let ip = one(h, "x-forwarded-for")
                .and_then(|v| v.parse().ok())
                .ok_or_else(unauthorized)?;
            let device = self.device(ip).await.map_err(|_| fail(503, SILENT))?;
            ensure!(device.login == c.owner, unauthorized());
        }
        Ok(())
    }
}
/// A header that was sent exactly once.
fn one<K: TryInto<HeaderName>>(h: &HeaderMap, key: K) -> Option<&str> {
    let mut all = h.get_all(key.try_into().ok()?).iter();
    let value = all.next()?.to_str().ok()?;
    all.next().is_none().then_some(value)
}
/// The lower-case name in `name:port`.
fn host(v: &str) -> Option<String> {
    let name = match v.rsplit_once(':') {
        Some((name, port)) => {
            port.parse::<u16>().ok()?;
            name
        }
        None => v,
    };
    Some(name.trim_end_matches('.').to_ascii_lowercase())
}
/// Does a Serve target such as `http://127.0.0.1:17862` reach this port?
fn reaches(target: &V, port: u16) -> bool {
    let target = s(target);
    let target = target.split_once("://").map_or(target, |t| t.1);
    let target = target.split('/').next().unwrap_or_default();
    let (name, to) = target.rsplit_once(':').unwrap_or(("", target));
    to.parse() == Ok(port)
        && (matches!(name, "" | "localhost" | "0.0.0.0" | "[::1]") || name.starts_with("127."))
}
fn hosts(status: &V, port: u16) -> Route {
    let entries = |v: &V| {
        v.as_object()
            .into_iter()
            .flatten()
            .map(|(k, v)| (k.clone(), v.clone()))
            .collect::<Vec<_>>()
    };
    // Commands without --bg and Tailscale Services keep blocks of their own.
    let mut blocks = vec![status.clone()];
    for group in ["Foreground", "Services"] {
        blocks.extend(entries(&status[group]).into_iter().map(|b| b.1));
    }
    let mut names = vec![];
    for block in &blocks {
        if entries(&block["TCP"])
            .iter()
            .any(|(_, t)| reaches(&t["TCPForward"], port))
        {
            return Err(FORWARD);
        }
        for (key, web) in entries(&block["Web"]) {
            if entries(&web["Handlers"])
                .iter()
                .any(|(_, h)| reaches(&h["Proxy"], port))
            {
                names.push(key)
            }
        }
    }
    if names
        .iter()
        .any(|key| blocks.iter().any(|b| flag(&b["AllowFunnel"][key])))
    {
        return Err(FUNNEL);
    }
    let names: Vec<_> = names.iter().filter_map(|k| host(k)).collect();
    if names.is_empty() {
        return Err(MISSING);
    }
    Ok(names)
}

#[cfg(test)]
pub(super) const PORT: u16 = 17862;
#[cfg(test)]
#[path = "tests/tailnet.rs"]
pub(super) mod tests;
