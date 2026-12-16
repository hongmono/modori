use super::*;
use crate::tests::{USER, fixture, hub};
use axum::{
    body::{Body, to_bytes},
    extract::ConnectInfo,
    http::Request,
};
use modori_protocol::APP_HEADER;
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
use tower::ServiceExt;

pub(crate) const HOST: &str = "hub.example.ts.net:17862";
pub(crate) const DEVICE: &str = "192.0.2.1";

fn route() -> V {
    json!({"TCP":{"17862":{"HTTPS":true}},
        "Web":{HOST:{"Handlers":{"/":{"Proxy":"http://127.0.0.1:17862"}}}}})
}
fn answer(args: &[&str], serve: &V) -> Result<String> {
    Ok(match args {
        ["serve", "status", "--json"] => serve.to_string(),
        ["whois", "--json", DEVICE] => {
            json!({"UserProfile":{"LoginName":USER},"Node":{"StableID":"phone"}}).to_string()
        }
        ["whois", "--json", "192.0.2.2"] => {
            json!({"UserProfile":{"LoginName":"guest@example.invalid"}}).to_string()
        }
        _ => anyhow::bail!("not found"),
    })
}
pub(crate) fn fake() -> Arc<Tailnet> {
    Arc::new(Tailnet::new(|args| answer(args, &route())))
}
async fn get(
    tailnet: &Arc<Tailnet>,
    conn: Option<Conn>,
    path: &str,
    headers: &[(&str, &str)],
) -> (u16, V) {
    let (_tmp, st) = fixture();
    let mut h = hub(st);
    h.tailnet = tailnet.clone();
    let mut r = Request::builder().uri(format!("/v1/{path}"));
    for (k, v) in headers {
        r = r.header(*k, *v);
    }
    let mut r = r.body(Body::empty()).unwrap();
    if let Some(conn) = conn {
        r.extensions_mut().insert(ConnectInfo(conn));
    }
    let resp = http::router(h, false, None).oneshot(r).await.unwrap();
    let code = resp.status().as_u16();
    let body = to_bytes(resp.into_body(), usize::MAX).await.unwrap();
    (code, serde_json::from_slice(&body).unwrap_or_default())
}
const GOOD: [(&str, &str); 4] = [
    ("host", HOST),
    (LOGIN_HEADER, USER),
    (APP_HEADER, "1"),
    ("x-forwarded-for", DEVICE),
];
fn with(key: &str, value: Option<&'static str>) -> Vec<(&'static str, &'static str)> {
    GOOD.iter()
        .filter_map(|(k, v)| {
            if *k == key {
                value.map(|v| (*k, v))
            } else {
                Some((*k, *v))
            }
        })
        .collect()
}
fn code(r: &(u16, V)) -> (u16, &str) {
    (r.0, s(&r.1["error"]))
}

#[tokio::test]
async fn every_path_needs_the_owner_through_serve() {
    let t = fake();
    let served = || Some(Conn::test(true));
    assert_eq!(get(&t, served(), "rooms", &GOOD).await.0, 200);
    // Every kind of route, including those with their own branch.
    for path in [
        "rooms",
        "rooms/chat/messages",
        "deliveries",
        "stream",
        "files/x",
        "spaces",
        "profile",
        "character",
        "capabilities",
        "app/latest",
        "alerts",
        "hub-update",
        "session-requests",
        "unknown",
    ] {
        for conn in [None, Some(Conn::test(false))] {
            let r = get(&t, conn, path, &GOOD).await;
            assert_eq!(code(&r), (401, DIRECT), "{path}");
        }
        let guest = with("x-forwarded-for", Some("192.0.2.2"));
        for headers in [
            with(LOGIN_HEADER, None),
            with(LOGIN_HEADER, Some("guest@example.invalid")),
            // The header and tailscaled must agree.
            guest,
            with("x-forwarded-for", None),
            with("x-forwarded-for", Some("--socket=/tmp/x")),
            with("x-forwarded-for", Some("192.0.2.1, 192.0.2.2")),
        ] {
            let r = get(&t, served(), path, &headers).await;
            assert_eq!(code(&r), (401, "unauthorized"), "{path} {headers:?}");
        }
        let mut twice = GOOD.to_vec();
        twice.push((LOGIN_HEADER, USER));
        assert_eq!(get(&t, served(), path, &twice).await.0, 401);
        for name in [
            "evil.example:17862",
            "127.0.0.1:17862",
            "hub.example.ts.net:x",
        ] {
            let r = get(&t, served(), path, &with("host", Some(name))).await;
            assert_eq!(code(&r), (403, super::HOST), "{path} {name}");
        }
        let mut web = GOOD.to_vec();
        web.push(("origin", "https://evil.example"));
        assert_eq!(get(&t, served(), path, &web).await.0, 403);
    }
    // Names are not case sensitive, and the port may be left out.
    for name in ["HUB.example.ts.net", "hub.example.ts.net.:17862"] {
        let r = get(&t, served(), "rooms", &with("host", Some(name))).await;
        assert_eq!(r.0, 200, "{name}");
    }
}
#[tokio::test]
async fn a_silent_tailscale_and_funnel_refuse_with_a_reason() {
    let down = Arc::new(Tailnet::new(|_| anyhow::bail!("not running")));
    let half = Arc::new(Tailnet::new(|args| {
        ensure!(args[0] == "serve", "no answer");
        Ok(route().to_string())
    }));
    let mut open = route();
    open["AllowFunnel"] = json!({HOST:true});
    let funnel = Arc::new(Tailnet::new(move |args| answer(args, &open)));
    let none = Arc::new(Tailnet::new(|args| answer(args, &json!({}))));
    for (t, why) in [
        (&down, SILENT),
        (&half, SILENT),
        (&funnel, FUNNEL),
        (&none, MISSING),
    ] {
        let r = get(t, Some(Conn::test(true)), "rooms", &GOOD).await;
        assert_eq!(code(&r), (503, why));
        assert_eq!(r.1["message"], explain(why).unwrap());
    }
}
#[tokio::test]
async fn funnel_is_noticed_while_the_hub_runs() {
    let on = Arc::new(std::sync::atomic::AtomicBool::new(false));
    let seen = on.clone();
    let t = Arc::new(Tailnet::new(move |args| {
        let mut v = route();
        if seen.load(Relaxed) {
            v["AllowFunnel"] = json!({HOST:true})
        }
        answer(args, &v)
    }));
    let watch = tokio::spawn(t.clone().watch(PORT, Duration::from_millis(10)));
    while t.route.lock().await.is_none() {
        tokio::task::yield_now().await
    }
    assert!(t.route(PORT, false).await.is_ok());
    on.store(true, Relaxed);
    // No request comes in. The check itself has to find it.
    for _ in 0..1000 {
        tokio::time::sleep(Duration::from_millis(10)).await;
        if t.route.lock().await.as_ref().unwrap().1.is_err() {
            break;
        }
    }
    assert_eq!(t.route(PORT, false).await, Err(FUNNEL));
    watch.abort()
}
#[tokio::test]
async fn answers_are_reused_for_a_while() {
    let asked = Arc::new(AtomicUsize::new(0));
    let count = asked.clone();
    let t = Arc::new(Tailnet::new(move |args| {
        count.fetch_add(1, Relaxed);
        answer(args, &route())
    }));
    for _ in 0..20 {
        assert_eq!(get(&t, Some(Conn::test(true)), "rooms", &GOOD).await.0, 200);
    }
    assert_eq!(asked.load(Relaxed), 2);
    // Strangers do not make the hub start commands.
    for _ in 0..20 {
        get(&t, Some(Conn::test(false)), "rooms", &GOOD).await;
    }
    assert_eq!(asked.load(Relaxed), 2);
}
#[test]
fn serve_settings_that_expose_the_hub_are_found_in_every_block() {
    assert_eq!(hosts(&route(), PORT), Ok(vec!["hub.example.ts.net".into()]));
    // Another program's routes do not matter, not even a public one.
    let mut other = route();
    other["Web"]["hub.example.ts.net:443"] =
        json!({"Handlers":{"/":{"Proxy":"http://127.0.0.1:3000"}}});
    other["AllowFunnel"] = json!({"hub.example.ts.net:443":true});
    other["TCP"]["2222"] = json!({"TCPForward":"127.0.0.1:22"});
    assert!(hosts(&other, PORT).is_ok());
    // A second name for this hub, published by a command without --bg.
    for target in [
        "http://localhost:17862",
        "127.0.0.1:17862",
        "17862",
        "https+insecure://127.0.0.1:17862/v1",
    ] {
        let mut v = route();
        v["Foreground"] = json!({"id":{
            "Web":{"hub.example.ts.net:443":{"Handlers":{"/x":{"Proxy":target}}}},
            "AllowFunnel":{"hub.example.ts.net:443":true}}});
        assert_eq!(hosts(&v, PORT), Err(FUNNEL), "{target}");
    }
    for block in [
        json!({"TCP":{"9000":{"TCPForward":"127.0.0.1:17862"}}}),
        json!({"Foreground":{"id":{"TCP":{"9000":{"TCPForward":"localhost:17862"}}}}}),
        json!({"Services":{"svc:x":{"TCP":{"9000":{"TCPForward":"127.0.0.1:17862"}}}}}),
    ] {
        let mut v = route();
        merge(&mut v, block);
        assert_eq!(hosts(&v, PORT), Err(FORWARD));
    }
    assert_eq!(hosts(&json!({}), PORT), Err(MISSING));
    assert_eq!(hosts(&route(), 17861), Err(MISSING));
}
