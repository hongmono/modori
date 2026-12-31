//! A fake relay on this computer. Nothing here reaches another machine.
use super::*;
use crate::tests::{USER, fixture, hub, req};
use axum::{Router, body::Bytes, extract::State, http::HeaderMap, http::Uri, response::Response};

const PHONE: &str = "11111111-1111-4111-8111-111111111111";
const OLD: &str = "22222222-2222-4222-8222-222222222222";
const MINUTE: Duration = Duration::from_millis(150);

type Seen = Arc<Mutex<Vec<(String, String, HeaderMap)>>>;
type Reply = Arc<Mutex<(u16, Option<&'static str>)>>;
#[derive(Clone, Default)]
struct Relay {
    seen: Seen,
    reply: Reply,
}
impl Relay {
    async fn start() -> (Self, String) {
        let relay = Self::default();
        relay.answers(204, None);
        let listener = tokio::net::TcpListener::bind(("127.0.0.1", 0))
            .await
            .unwrap();
        let url = format!("http://{}", listener.local_addr().unwrap());
        let app = Router::new()
            .fallback(
                async |State(r): State<Relay>, uri: Uri, h: HeaderMap, body: Bytes| {
                    let body = String::from_utf8(body.to_vec()).unwrap();
                    r.seen.lock().unwrap().push((uri.to_string(), body, h));
                    let (status, wait) = *r.reply.lock().unwrap();
                    let mut answer = Response::builder().status(status);
                    if let Some(wait) = wait {
                        answer = answer.header("retry-after", wait);
                    }
                    answer
                        .body(axum::body::Body::from("private answer"))
                        .unwrap()
                },
            )
            .with_state(relay.clone());
        tokio::spawn(async move { axum::serve(listener, app).await });
        (relay, url)
    }
    fn answers(&self, status: u16, wait: Option<&'static str>) {
        *self.reply.lock().unwrap() = (status, wait);
    }
    fn paths(&self) -> Vec<String> {
        let seen = self.seen.lock().unwrap();
        seen.iter().map(|r| r.0.replace("/v1/wake/", "")).collect()
    }
    async fn wait(&self, count: usize) -> Vec<String> {
        for _ in 0..200 {
            if self.paths().len() >= count {
                break;
            }
            tokio::time::sleep(Duration::from_millis(10)).await;
        }
        self.paths()
    }
}
fn connect(mut st: Store, url: &str) -> Hub {
    st.push.relay = url.into();
    st.push.minute = MINUTE;
    let h = hub(st);
    tokio::spawn(run(h.clone()));
    h
}
async fn post(h: &Hub, path: &str, body: V) -> (u16, V) {
    req(h, path, USER, true, Some(body)).await
}
async fn register(h: &Hub, handle: &str) -> V {
    let (code, body) = post(h, "devices", json!({"device":PHONE,"handle":handle})).await;
    assert_eq!(code, 200, "{body}");
    body
}
async fn say(h: &Hub, text: &'static str) {
    h.run(move |st| st.command(true, "chat", "send", &json!({"text":text}), vec![]))
        .await
        .unwrap();
}
async fn phone(h: &Hub) -> V {
    // The answer is saved just after the relay sent it.
    tokio::time::sleep(Duration::from_millis(40)).await;
    req(h, "push", USER, true, None).await.1["phones"][0].clone()
}

#[tokio::test]
async fn a_signal_is_the_handle_and_nothing_else() {
    let (relay, url) = Relay::start().await;
    let (_tmp, st) = fixture();
    let h = connect(st, &url);
    assert_eq!(register(&h, "sealed-handle_1").await, json!({"ok":true}));
    say(&h, "secret words").await;
    assert_eq!(relay.wait(1).await, ["message"]);
    post(&h, "rooms/chat/read", json!({"seq":1})).await;
    assert_eq!(relay.wait(2).await, ["message", "reads"]);
    h.run(|st| st.wake_phones(Widgets, json!({})))
        .await
        .unwrap();
    assert_eq!(relay.wait(3).await, ["message", "reads", "widgets"]);
    for (_, body, headers) in relay.seen.lock().unwrap().iter() {
        assert_eq!(body, "sealed-handle_1");
        let mut names: Vec<_> = headers.keys().map(|k| k.as_str()).collect();
        names.sort();
        assert_eq!(names, ["accept", "content-length", "host"]);
    }
    let state = phone(&h).await;
    assert!(state["at"].is_string() && state["problem"].is_null());
    let info = req(&h, "push", USER, true, None).await.1;
    assert_eq!(
        (&info["enabled"], &info["projectId"], s(&info["relay"])),
        (&json!(true), &json!(""), url.as_str())
    );
    assert!(!info.to_string().contains("sealed"));
    let status = h.run(|st| Ok(st.push_status()?.to_string())).await.unwrap();
    assert!(!status.contains("sealed") && !status.contains(PHONE));
}

#[tokio::test]
async fn what_is_read_at_once_wakes_no_phone() {
    let (relay, url) = Relay::start().await;
    let (_tmp, mut st) = fixture();
    st.push.relay = url;
    // The owner gets 200 ms here.
    st.push.minute = Duration::from_millis(200) * GRACE;
    let h = hub(st);
    tokio::spawn(run(h.clone()));
    register(&h, "handle").await;
    let messages = |relay: &Relay| relay.paths().iter().filter(|p| *p == "message").count();
    say(&h, "one").await;
    post(&h, "rooms/chat/read", json!({"seq":1})).await;
    tokio::time::sleep(Duration::from_millis(400)).await;
    assert_eq!(messages(&relay), 0);
    // One of two was read.
    say(&h, "two").await;
    say(&h, "three").await;
    post(&h, "rooms/chat/read", json!({"seq":2})).await;
    assert_eq!(messages(&relay), 0);
    tokio::time::sleep(Duration::from_millis(400)).await;
    assert_eq!(messages(&relay), 1);
}

#[tokio::test]
async fn without_a_relay_address_everything_stays_as_before() {
    let (_tmp, st) = fixture();
    assert_eq!(st.push.relay, env!("BRAND_PUSH_RELAY"));
    let h = connect(st, "");
    assert_eq!(
        req(&h, "push", USER, true, None).await.1,
        json!({"enabled":false})
    );
    for body in [
        json!({"device":PHONE,"handle":"abc"}),
        json!({"device":PHONE,"token":"abc"}),
    ] {
        assert_eq!(post(&h, "devices", body).await.0, 403);
    }
    say(&h, "hello").await;
    let (pending, status) = h
        .run(|st| Ok((st.push.pending.len(), st.push_status()?)))
        .await
        .unwrap();
    assert_eq!((pending, status), (0, V::Null));
}

#[tokio::test]
async fn a_dead_handle_is_dropped_and_the_app_must_renew() {
    for status in [400, 410] {
        let (relay, url) = Relay::start().await;
        let (_tmp, st) = fixture();
        let h = connect(st, &url);
        register(&h, "first").await;
        relay.answers(status, None);
        say(&h, "one").await;
        relay.wait(1).await;
        assert_eq!(phone(&h).await["problem"], "expired");
        say(&h, "two").await;
        tokio::time::sleep(MINUTE * 2).await;
        assert_eq!(relay.paths().len(), 1);
        assert_eq!(
            register(&h, "first").await,
            json!({"ok":false,"renew":true})
        );
        relay.answers(204, None);
        assert_eq!(register(&h, "second").await, json!({"ok":true}));
        assert!(phone(&h).await["problem"].is_null());
        say(&h, "three").await;
        relay.wait(2).await;
        assert_eq!(relay.seen.lock().unwrap()[1].1, "second");
    }
}

#[tokio::test]
async fn a_limit_is_waited_out_and_the_missed_signal_follows() {
    let (relay, url) = Relay::start().await;
    let (_tmp, st) = fixture();
    let h = connect(st, &url);
    register(&h, "handle").await;
    relay.answers(429, Some("1"));
    for text in ["one", "two", "three"] {
        say(&h, text).await;
        tokio::time::sleep(MINUTE).await;
    }
    assert_eq!(relay.paths().len(), 1, "nothing is sent before Retry-After");
    assert_eq!(phone(&h).await["problem"], "limit");
    relay.answers(204, None);
    assert_eq!(relay.wait(2).await.len(), 2);
    assert!(phone(&h).await["problem"].is_null());
}

#[tokio::test]
async fn an_outage_is_retried_once_and_the_chat_does_not_wait() {
    let (relay, url) = Relay::start().await;
    let (_tmp, st) = fixture();
    let h = connect(st, &url);
    register(&h, "handle").await;
    relay.answers(503, None);
    say(&h, "one").await;
    relay.wait(2).await;
    tokio::time::sleep(MINUTE * 3).await;
    assert_eq!(relay.paths().len(), 2);
    assert_eq!(phone(&h).await["problem"], "unreachable");
    // A relay that takes the connection and never answers must not hold up a message.
    let silent = tokio::net::TcpListener::bind(("127.0.0.1", 0))
        .await
        .unwrap();
    let (_tmp, st) = fixture();
    let h = connect(st, &format!("http://{}", silent.local_addr().unwrap()));
    register(&h, "handle").await;
    let start = std::time::Instant::now();
    for text in ["one", "two"] {
        say(&h, text).await;
        tokio::time::sleep(Duration::from_millis(50)).await;
    }
    assert_eq!(
        req(&h, "rooms/chat/messages", USER, true, None).await.0,
        200
    );
    assert!(start.elapsed() < Duration::from_secs(5));
}

#[tokio::test]
async fn redirects_are_not_followed() {
    let (relay, url) = Relay::start().await;
    let (_tmp, st) = fixture();
    let h = connect(st, &url);
    register(&h, "handle").await;
    relay.answers(307, None);
    say(&h, "one").await;
    relay.wait(1).await;
    assert_eq!(phone(&h).await["problem"], "unreachable");
}

#[test]
fn quiet_signals_are_grouped_and_a_waiting_one_is_not_lost() {
    let minute = Duration::from_secs(60);
    let start = Instant::now();
    for (signal, wait) in [(Message, 0), (Reads, 60), (Widgets, 1800)] {
        let mut slot = Slot::new(start);
        slot.ask(start);
        assert_eq!(slot.due, Some(start));
        slot.answered(&Answer::Sent, signal, start, minute);
        assert_eq!(slot.due, None);
        slot.ask(start);
        assert_eq!(slot.due, Some(start + Duration::from_secs(wait)));
    }
}

#[tokio::test]
async fn turning_alerts_off_forgets_the_phone() {
    let (relay, url) = Relay::start().await;
    let (_tmp, st) = fixture();
    let h = connect(st, &url);
    register(&h, "handle").await;
    for body in [
        json!({"device":"x","handle":null}),
        json!({"device":PHONE,"handle":"with space"}),
        json!({"device":PHONE,"handle":""}),
        json!({"device":PHONE,"handle":"a".repeat(2049)}),
        json!({"device":PHONE,"handle":"a","title":"x"}),
    ] {
        assert_eq!(post(&h, "devices", body).await.0, 400);
    }
    assert_eq!(
        post(&h, "devices", json!({"device":PHONE,"handle":null}))
            .await
            .0,
        200
    );
    assert!(phone(&h).await.is_null());
    say(&h, "one").await;
    tokio::time::sleep(MINUTE).await;
    assert!(relay.paths().is_empty());
}

/// The owner's hub: an extension with a Firebase of its own next to the relay.
fn with_extension(push: &str) -> (tempfile::TempDir, Store, PathBuf) {
    let (tmp, st) = fixture();
    let log = tmp.path().join("calls.log");
    let script = format!(
        r#"while read -r line; do
  case "$line" in
    *'"method":"push"'*) echo '{push}';;
    *'"method":"notify"'*|*'"method":"devices"'*) echo "$line" >> '{}'; echo '{{"result":{{}}}}';;
    *) echo '{{"result":[]}}';;
  esac
done"#,
        log.display()
    );
    let mut c = st.c.clone();
    drop(st);
    c.settings = json!({"extensions":[{"id":"own","program":"sh","args":["-c",script]}]});
    fs::write(&log, "").unwrap();
    (tmp, Store::open(c).unwrap(), log)
}
fn notified(log: &Path) -> Vec<V> {
    fs::read_to_string(log)
        .unwrap()
        .lines()
        .map(|l| serde_json::from_str::<V>(l).unwrap())
        .filter(|v| v["method"] == "notify")
        .map(|mut v| v["params"].take())
        .collect()
}
const OWN: &str = r#"{"result":{"enabled":true,"projectId":"own-project"}}"#;

#[tokio::test]
async fn one_phone_with_both_apps_rings_once_and_other_phones_ring_as_before() {
    let (relay, url) = Relay::start().await;
    let (_tmp, st, log) = with_extension(OWN);
    let h = connect(st, &url);
    let info = req(&h, "push", USER, true, None).await.1;
    assert_eq!(
        info["projectId"], "own-project",
        "the older app still finds its own project"
    );
    assert_eq!(s(&info["relay"]), url);
    // Before the new app arrives, the extension is told exactly what it was told before.
    assert_eq!(
        post(&h, "devices", json!({"device":OLD,"token":"t"}))
            .await
            .0,
        200
    );
    say(&h, "one").await;
    let calls = notified(&log);
    assert_eq!(calls.len(), 1);
    assert!(calls[0].get("skip").is_none());
    // Both apps on one phone: the relay rings, the extension leaves that phone out.
    register(&h, "handle").await;
    say(&h, "two").await;
    relay.wait(1).await;
    assert_eq!(notified(&log)[1]["skip"], json!([OLD]));
    // Reading elsewhere still clears what the older app shows.
    post(&h, "rooms/chat/read", json!({"seq":2})).await;
    assert!(notified(&log)[2].get("skip").is_none() && notified(&log)[2]["read"] == true);
    // The relay fails: the older app rings once for each message, and the relay does not ring
    // for the same one later, even if it works again.
    let messages = || relay.paths().iter().filter(|p| *p == "message").count();
    for (status, wait) in [(503, None), (429, Some("1"))] {
        relay.answers(status, wait);
        let (before, tried) = (notified(&log).len(), messages());
        for text in ["three", "four"] {
            say(&h, text).await;
            tokio::time::sleep(MINUTE / 2).await;
        }
        relay.answers(204, None);
        tokio::time::sleep(MINUTE * 8).await;
        let calls = notified(&log).split_off(before);
        assert_eq!(calls.len(), 4, "{calls:?}");
        for pair in calls.chunks(2) {
            assert_eq!(
                (&pair[0]["skip"], &pair[1]["only"]),
                (&json!([OLD]), &json!([OLD]))
            );
        }
        // Over the limit the relay is not even asked the second time.
        let asked = if status == 503 { 2 } else { 1 };
        assert_eq!(messages(), tried + asked);
    }
    // It works again: only the relay rings.
    let before = notified(&log).len();
    say(&h, "five").await;
    tokio::time::sleep(MINUTE).await;
    let calls = notified(&log).split_off(before);
    assert_eq!((calls.len(), &calls[0]["skip"]), (1, &json!([OLD])));
    assert!(phone(&h).await["problem"].is_null());
    // Another phone with only the older app is never left out.
    h.run(|st| {
        st.execute("UPDATE push_direct SET node='other phone'", [])?;
        assert!(st.rung_by_relay()?.is_empty());
        Ok(())
    })
    .await
    .unwrap();
}

#[tokio::test]
async fn an_extension_without_a_relay_address_sees_no_difference() {
    let (_tmp, st, log) = with_extension(OWN);
    let h = connect(st, "");
    let info = req(&h, "push", USER, true, None).await.1;
    assert_eq!(info, json!({"enabled":true,"projectId":"own-project"}));
    assert_eq!(
        post(&h, "devices", json!({"device":OLD,"token":"t"}))
            .await
            .0,
        200
    );
    say(&h, "one").await;
    let calls = notified(&log);
    assert_eq!(calls.len(), 1);
    assert_eq!(calls[0].as_object().unwrap().len(), 2);
    let rows = h
        .run(|st| st.scalar("SELECT count(*) FROM push_direct", []))
        .await;
    assert_eq!(rows.unwrap(), 0);
}

#[tokio::test]
async fn an_extension_without_push_leaves_phones_to_the_relay() {
    for push in [
        r#"{"result":{"enabled":false}}"#,
        r#"{"status":404,"error":"unknown"}"#,
    ] {
        let (relay, url) = Relay::start().await;
        let (_tmp, st, _log) = with_extension(push);
        let h = connect(st, &url);
        let info = req(&h, "push", USER, true, None).await.1;
        assert_eq!(
            (&info["enabled"], &info["projectId"]),
            (&json!(true), &json!(""))
        );
        register(&h, "handle").await;
        say(&h, "one").await;
        assert_eq!(relay.wait(1).await, ["message"]);
    }
}

#[tokio::test]
async fn a_channel_that_is_off_or_deleted_wakes_no_phone_either_way() {
    let (relay, url) = Relay::start().await;
    let (_tmp, mut st, log) = with_extension(OWN);
    let room = json!({"kind":"chat","id":"inbox","title":"Inbox","notify":true});
    st.c.extensions
        .push(json!({"id":"reader","name":"Reader","channels":[room.clone()],"enabled":true}));
    st.c.channels.push(room);
    let h = connect(st, &url);
    post(&h, "devices", json!({"device":OLD,"token":"t"})).await;
    register(&h, "handle").await;
    let change = async |body: V| {
        let (code, answer) = post(&h, "extensions", body).await;
        assert_eq!(code, 200, "{answer}");
    };
    // Counts what the extension and the relay were told after one message and one question.
    let woken = async || {
        let before = (notified(&log).len(), relay.paths().len());
        for (cmd, body) in [
            ("send", json!({"text":"late"})),
            (
                "ask",
                json!({"question":"Which?","key":"q","options":["a","b"],"multi":false,"other":false}),
            ),
        ] {
            h.run(move |st| st.command(true, "inbox", cmd, &body, vec![]))
                .await
                .unwrap();
            tokio::time::sleep(MINUTE).await;
        }
        (
            notified(&log).len() - before.0,
            relay.paths().len() - before.1,
        )
    };
    assert_eq!(woken().await, (2, 2));
    for (stop, resume) in [
        (
            json!({"id":"reader","enabled":false}),
            json!({"id":"reader","enabled":true}),
        ),
        (
            json!({"id":"reader","deleted":true}),
            json!({"id":"reader","deleted":false}),
        ),
    ] {
        change(stop).await;
        assert_eq!(woken().await, (0, 0));
        // The main chat still rings.
        let before = relay.paths().len();
        say(&h, "hello").await;
        assert_eq!(relay.wait(before + 1).await.len(), before + 1);
        change(resume).await;
        assert_eq!(woken().await, (2, 2));
    }
}
