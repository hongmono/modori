use super::*;
use axum::{
    body::{Body, to_bytes},
    http::Request,
};
use modori_protocol::{APP_HEADER, DeliveryBatch, Directory, LOGIN_HEADER, MessagePage};
use tower::ServiceExt;
mod looks;
mod widgets;
pub(crate) const USER: &str = "owner@example.invalid";

pub(crate) fn fixture() -> (tempfile::TempDir, Store) {
    let tmp = tempfile::tempdir().unwrap();
    let dir = tmp.path().to_owned();
    let c = Config {
        db: dir.join("hub.sqlite"),
        socket: dir.join("engine.sock"),
        dir,
        owner: USER.into(),
        dev: false,
        port: 0,
        profile: AssistantProfile::default(),
        settings: json!({}),
        channels: vec![json!({"id":"chat","title":"Assistant","kind":"chat"})],
        extensions: vec![],
    };
    (tmp, Store::open(c).unwrap())
}
pub(crate) fn hub(st: Store) -> Hub {
    Hub {
        c: Arc::new(st.c.clone()),
        store: Arc::new(Mutex::new(st)),
        wake: tokio::sync::watch::channel(0).0,
        writes: Default::default(),
        running: Default::default(),
        tailnet: tailnet::tests::fake(),
    }
}
fn send(st: &mut Store, engine: bool, t: &str) -> String {
    let r = st
        .command(engine, "chat", "send", &json!({"text":t}), vec![])
        .unwrap();
    s(&r["id"]).to_owned()
}
/// The app's router behind a working Tailscale Serve. Development mode has
/// none and is opened by its local address.
fn served(h: &Hub) -> axum::Router {
    http::router(h.clone(), false, None)
        .layer(axum::middleware::map_request(if h.c.dev {
            |r| add(r, "127.0.0.1:17862")
        } else {
            |r| add(r, tailnet::tests::HOST)
        }))
        .layer(axum::Extension(axum::extract::ConnectInfo(
            tailnet::Conn::test(true),
        )))
}
fn add(mut r: Request<Body>, host: &'static str) -> std::future::Ready<Request<Body>> {
    let h = r.headers_mut();
    h.insert("host", host.parse().unwrap());
    h.insert("x-forwarded-for", tailnet::tests::DEVICE.parse().unwrap());
    std::future::ready(r)
}
async fn req(h: &Hub, path: &str, user: &str, app: bool, body: Option<V>) -> (u16, V) {
    let mut b = Request::builder().uri(format!("/v1/{path}"));
    if !user.is_empty() {
        b = b.header(LOGIN_HEADER, user)
    }
    if app {
        b = b.header(APP_HEADER, "1")
    }
    let req = if let Some(v) = body {
        b.method("POST").body(Body::from(v.to_string()))
    } else {
        b.body(Body::empty())
    }
    .unwrap();
    let resp = served(h).oneshot(req).await.unwrap();
    let code = resp.status().as_u16();
    let bytes = to_bytes(resp.into_body(), usize::MAX).await.unwrap();
    (code, serde_json::from_slice(&bytes).unwrap_or_default())
}
#[tokio::test]
async fn authentication_and_no_implicit_extensions() {
    let (_tmp, st) = fixture();
    let h = hub(st);
    assert_eq!(req(&h, "health", "", false, None).await.0, 200);
    for user in ["", "foreign"] {
        assert_eq!(req(&h, "rooms", user, true, None).await.0, 401)
    }
    for path in [
        "devices",
        "navigation",
        "rooms/chat/send",
        "spaces/x/archive",
    ] {
        assert_eq!(req(&h, path, USER, false, Some(json!({}))).await.0, 403)
    }
    let d: Directory = serde_json::from_value(req(&h, "rooms", USER, false, None).await.1).unwrap();
    assert_eq!((d.rooms.len(), d.channels.len()), (1, 1));
    assert_eq!(
        req(&h, "capabilities", USER, false, None).await.1["extensions"]
            .as_array()
            .unwrap()
            .iter()
            .map(|e| s(&e["id"]))
            .collect::<Vec<_>>(),
        ["library"]
    );
    assert_eq!(
        req(&h, "spaces", USER, false, None).await.1,
        json!({"spaces":[]})
    );
    assert_eq!(
        req(&h, "requests", USER, false, Some(json!({"text":"hello"})))
            .await
            .0,
        403
    );
    for path in [
        "tasks?state=no",
        "events?since=-1",
        "rooms/chat/messages?before=0",
        "deliveries?since=0.5",
    ] {
        assert_eq!(req(&h, path, USER, false, None).await.0, 400)
    }
    for path in ["app/latest", "app/apk", "app/macos", "watchers", "memory"] {
        assert_eq!(req(&h, path, USER, false, None).await.0, 404)
    }
    assert_eq!(
        req(&h, "dashboard", USER, false, None).await.1["counts"]["active"],
        0
    )
}
#[tokio::test]
async fn dev_is_read_only_and_has_no_previews() {
    let (_tmp, mut st) = fixture();
    st.c.dev = true;
    send(&mut st, true, "private");
    let h = hub(st);
    // Nobody logs in here, so another site's name must not lead to the hub.
    let other = Request::builder()
        .uri("/v1/rooms")
        .header("host", "evil.example:17862")
        .body(Body::empty())
        .unwrap();
    let resp = http::router(h.clone(), false, None).oneshot(other).await;
    assert_eq!(resp.unwrap().status(), 403);
    let r = req(&h, "deliveries?preview=1&since=0", "", true, None).await;
    assert_eq!(r.0, 200);
    assert!(!r.1.to_string().contains("private"));
    for path in [
        "rooms/chat/send",
        "navigation",
        "devices",
        "requests",
        "spaces/x/actions",
    ] {
        assert_eq!(
            req(&h, path, USER, true, Some(json!({"text":"x"}))).await.0,
            403
        )
    }
}
#[test]
fn late_ack_and_reactions_are_scoped_to_consumed_deliveries() {
    let (_tmp, mut st) = fixture();
    send(&mut st, true, "initial");
    st.command(true, "other", "send", &json!({"text":"unrelated"}), vec![])
        .unwrap();
    let a = send(&mut st, false, "one");
    let b = send(&mut st, false, "two");
    assert!(st.received(2, &b, "received").is_err());
    assert_eq!(st.received_chat(3).unwrap()["delivery"], 2);
    st.received(3, &b, "received").unwrap();
    st.command(
        true,
        "chat",
        "react",
        &json!({"messageId":a,"emoji":"👍"}),
        vec![],
    )
    .unwrap();
    assert_eq!(st.rooms().unwrap()[0]["typing"], true);
    let status = |i| json!({"delivery":i,"text":"checking"});
    assert_eq!(
        st.command(true, "chat", "status", &status(2), vec![])
            .unwrap()["ignored"],
        true
    );
    st.command(true, "chat", "status", &status(3), vec![])
        .unwrap();
    assert_eq!(st.rooms().unwrap()[0]["status"], "checking");
    send(&mut st, true, "done");
    st.received(3, &b, "received").unwrap();
    assert_eq!(st.rooms().unwrap()[0]["typing"], false);
    assert_eq!(
        st.command(true, "chat", "status", &status(3), vec![])
            .unwrap()["ignored"],
        true
    );
}
#[test]
fn reading_shows_work_for_ten_minutes_and_expiry_keeps_the_receipt() {
    let (_tmp, mut st) = fixture();
    let id = send(&mut st, false, "question");
    let before = ms();
    st.received(1, &id, "received").unwrap();
    let room = st.rooms().unwrap().remove(0);
    assert!((before + 600_000..before + 605_000).contains(&n(&room["typingUntil"])));
    assert_eq!(room["typing"], true);
    st.execute("UPDATE rooms SET typingUntil=?", [ms() - 1])
        .unwrap();
    let room = st.rooms().unwrap().remove(0);
    assert_eq!(room["typing"], false);
    assert!(room["status"].is_null());
    let page = st.page("chat", 100).unwrap();
    assert!(page["messages"][0]["receivedAt"].is_string());
}
#[test]
fn cursor_and_read_positions_survive_restart() {
    let (_tmp, mut st) = fixture();
    for i in 0..105 {
        send(&mut st, true, &format!("reply {i}"));
    }
    let st2 = Store::open(st.c.clone()).unwrap();
    drop(st);
    let mut st = st2;
    let first: MessagePage = serde_json::from_value(st.page("chat", 9999).unwrap()).unwrap();
    assert_eq!(first.more, Some(56));
    assert_eq!(first.messages.len(), 50);
    assert_eq!(st.page("chat", 56).unwrap()["messages"][0]["seq"], 55);
    let d: DeliveryBatch =
        serde_json::from_value(st.deliveries(false, Some(0), true).unwrap()).unwrap();
    assert_eq!(d.cursor, 100);
    assert_eq!(d.events.len(), 100);
    assert_eq!(st.deliveries(false, None, false).unwrap()["cursor"], 105);
    for seq in [100, 1] {
        assert_eq!(
            st.command(false, "chat", "read", &json!({"seq":seq}), vec![])
                .unwrap()["readSeq"],
            100
        )
    }
    assert_eq!(
        st.deliveries(false, Some(105), false).unwrap()["reads"][0]["badgeCount"],
        5
    );
    assert_eq!(st.events(0).unwrap().len(), 106)
}
#[test]
fn questions_are_atomic_with_delivery_and_secrets_remain_off_db() {
    let (tmp, mut st) = fixture();
    let q = st
        .command(
            true,
            "chat",
            "ask",
            &json!({"question":"pick","key":"q","options":["a","b"],"multi":true,"other":false}),
            vec![],
        )
        .unwrap();
    let answer = |st: &mut Store, b: V| st.command(false, "chat", "answer", &b, vec![]);
    assert!(answer(&mut st, json!({"messageId":q["id"],"indices":[0,0]})).is_err());
    let b = json!({"messageId":q["id"],"indices":[1,0]});
    answer(&mut st, b.clone()).unwrap();
    assert!(answer(&mut st, b).is_err());
    let login = st
        .command(
            true,
            "chat",
            "login",
            &json!({"key":"test","title":"input","fields":[{"name":"value","label":"value"}]}),
            vec![],
        )
        .unwrap();
    let private = uid();
    answer(
        &mut st,
        json!({"messageId":login["id"],"values":{"value":private}}),
    )
    .unwrap();
    let d = st.deliveries(true, Some(0), false).unwrap();
    assert_eq!(d["events"][0]["label"], "b, a");
    assert_eq!(d["events"][1]["kind"], "login");
    assert!(!d.to_string().contains(&private));
    assert_eq!(
        read_json(tmp.path().join("secrets/login/test.json")).unwrap()["value"],
        private
    );
    assert!(!String::from_utf8_lossy(&fs::read(&st.c.db).unwrap()).contains(&private));
}
#[test]
fn event_baseline_order_previous_and_subjects() {
    let (_tmp, st) = fixture();
    let baseline = vec![("task", json!("mcp:1"), json!({"state":"active"}))];
    st.record(baseline).unwrap();
    assert!(st.events(0).unwrap().is_empty());
    let next = vec![
        ("task", json!("mcp:1"), json!({"state":"done"})),
        ("request", json!("r"), json!({})),
        ("service", json!("s"), json!({"ok":true})),
    ];
    st.record(next.clone()).unwrap();
    st.record(next).unwrap();
    let e = st.events(0).unwrap();
    assert_eq!(e[0].data["previous"]["state"], "active");
    assert_eq!(e[0].subject, "mcp:1");
    assert_eq!(
        e.iter().map(|v| v.kind.as_str()).collect::<Vec<_>>(),
        ["task.changed", "request.added", "service.added"]
    );
    assert_eq!(st.events(2).unwrap().len(), 1)
}
#[test]
fn html_history_merge_and_approval_boundaries() {
    let (_tmp, mut st) = fixture();
    let d = st
        .create_space(
            &json!({"title":"a","html":"<b>one","data":{"a":{"b":true}}}),
            true,
        )
        .unwrap();
    let id = s(&d["id"]);
    let edit = |st: &mut Store, b: V| {
        st.edit_space(
            id,
            "data",
            &json!({"revision":1,"contentVersion":0,"patch":b}),
            false,
            false,
        )
    };
    assert!(edit(&mut st, json!({"x":{"__proto__":1}})).is_err());
    assert_eq!(
        edit(&mut st, json!({"a":{"b":null,"c":2}})).unwrap()["data"],
        json!({"a":{"c":2}})
    );
    assert!(edit(&mut st, json!({})).is_err());
    st.edit_space(
        id,
        "send",
        &json!({"revision":1,"name":"click"}),
        false,
        false,
    )
    .unwrap();
    assert_eq!(
        st.deliveries(true, Some(0), false).unwrap()["events"][0]["requiresApproval"],
        true
    );
    for i in 1..=21 {
        st.edit_space(
            id,
            "set-html",
            &json!({"html":format!("v{i}"),"revision":i}),
            true,
            false,
        )
        .unwrap();
    }
    assert!(st.html(id, Some(2)).is_err());
    assert_eq!(st.html(id, None).unwrap(), "v21");
    st.edit_space(id, "archive", &json!({"revision":22}), false, false)
        .unwrap();
    assert!(st.html(id, None).is_err());
    st.edit_space(id, "restore", &json!({"revision":22}), true, false)
        .unwrap();
    assert_eq!(st.html(id, None).unwrap(), "v21")
}
#[test]
fn strict_widgets_pins_overnight_windows_and_quiet_actions() {
    let (_tmp, mut st) = fixture();
    let w = json!({"type":"check","id":"item","label":"check","checked":false});
    let make = |widgets: V| json!({"title":"schedule","placement":"pinned","schedule":{"days":[7],"from":"23:00","to":"02:00"},"screen":{"schemaVersion":1,"widgets":widgets},"refresh":{"kind":"engine","prompt":"go","everyMinutes":30}});
    assert!(st.create_space(&make(json!([w, w])), false).is_err());
    let input = make(json!([w]));
    let d = st.create_space(&input, false).unwrap();
    assert!(spaces::visible(&d, "2026-12-13T15:03:00Z".parse().unwrap()).unwrap());
    assert!(!spaces::visible(&d, "2026-12-13T17:00:00Z".parse().unwrap()).unwrap());
    let id = s(&d["id"]);
    let act = json!({"revision":1,"widgetId":"item","value":true});
    st.edit_space(id, "actions", &act, false, false).unwrap();
    assert!(st.edit_space(id, "actions", &act, false, false).is_err());
    st.execute("UPDATE spaces SET due=0", []).unwrap();
    st.tick().unwrap();
    st.tick().unwrap();
    let e = st.deliveries(true, Some(0), false).unwrap();
    assert_eq!(e["events"][0]["wake"], false);
    assert_eq!(e["events"][1]["action"], "refresh");
    assert_eq!(items(&e["events"]).len(), 2);
    for _ in 0..2 {
        st.create_space(&input, false).unwrap();
    }
    assert!(st.create_space(&input, false).is_err())
}
#[test]
fn only_owned_serve_routes_can_change() {
    let route = json!({"dns":"test.invalid","port":17862});
    let mut status = json!({"Web":{"test.invalid:17862":{"Handlers":{"/":{"Proxy":"http://127.0.0.1:17862"}}}},"TCP":{"17862":{"HTTPS":true}}});
    assert!(setup::owned_route(&status, &route, false).is_err());
    assert!(setup::owned_route(&status, &route, true).unwrap());
    status["Web"]["test.invalid:17862"]["Handlers"]["/app"] = json!({});
    assert!(setup::owned_route(&status, &route, true).is_err());
    assert!(
        setup::owned_route(
            &json!({"AllowFunnel":{"test.invalid:17862":true}}),
            &route,
            false
        )
        .is_err()
    );
}
#[tokio::test]
async fn websocket_requires_app_identity_and_resumes_with_reads() {
    use futures_util::StreamExt;
    use tokio_tungstenite::{connect_async, tungstenite::client::IntoClientRequest};
    let (_tmp, st) = fixture();
    let h = hub(st);
    for user in ["", "foreign"] {
        assert_eq!(req(&h, "alerts", user, true, None).await.0, 401)
    }
    let socket = tokio::net::TcpListener::bind(("127.0.0.1", 0))
        .await
        .unwrap();
    let url = format!("ws://{}/v1/alerts", socket.local_addr().unwrap());
    let app = served(&h);
    let server = tokio::spawn(async move { axum::serve(socket, app).await.unwrap() });
    let connect = |url: String| async move {
        let mut r = url.into_client_request().unwrap();
        r.headers_mut().insert(LOGIN_HEADER, USER.parse().unwrap());
        r.headers_mut().insert(APP_HEADER, "1".parse().unwrap());
        connect_async(r).await.unwrap().0
    };
    let mut ws = connect(url.clone()).await;
    let read = |msg: tokio_tungstenite::tungstenite::Message| {
        serde_json::from_str::<V>(msg.to_text().unwrap()).unwrap()
    };
    assert_eq!(read(ws.next().await.unwrap().unwrap())["cursor"], 0);
    h.run(|st| {
        send(st, true, "message");
        Ok(())
    })
    .await
    .unwrap();
    h.notify();
    let batch = read(ws.next().await.unwrap().unwrap());
    assert_eq!(batch["events"][0]["preview"], "message");
    let mut resumed = connect(url + "?since=0").await;
    assert_eq!(read(resumed.next().await.unwrap().unwrap()), batch);
    req(&h, "rooms/chat/read", USER, true, Some(json!({"seq":1}))).await;
    assert_eq!(
        read(ws.next().await.unwrap().unwrap())["reads"][0]["badgeCount"],
        0
    );
    server.abort()
}

#[test]
fn original_app_contract_round_trips_without_losing_extension_fields() {
    use modori_protocol::{AssistantRequest, Dashboard, Spaces, Task};
    let fixtures = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../app/test/fixtures/hub");
    let get = |name: &str| read_json(fixtures.join(format!("{name}.json"))).unwrap();
    macro_rules! round_trip {
        ($ty:ty,$data:expr) => {{
            let data = $data;
            let parsed: $ty = serde_json::from_value(data.clone()).unwrap();
            assert_eq!(serde_json::to_value(parsed).unwrap(), data);
        }};
    }
    round_trip!(Dashboard, get("dashboard"));
    round_trip!(Vec<Task>, get("tasks")["tasks"].clone());
    round_trip!(Vec<AssistantRequest>, get("requests")["requests"].clone());
    round_trip!(Spaces, get("spaces"));
    let directory = get("conversations");
    round_trip!(Directory, directory.clone());
    for page in directory["pages"].as_object().unwrap().values() {
        round_trip!(MessagePage, page.clone())
    }
}
#[test]
fn registered_extension_slash_command_and_document_do_not_reset_on_restart() {
    let (_tmp, mut st) = fixture();
    st.c.extensions = vec![json!({"id":"tools","commands":["pick"]})];
    st.c.settings = json!({"extensions":[{"id":"tools","documents":[{"id":"board","title":"Board","html":"<p>hello</p>"}]}]});
    st.seed_extensions().unwrap();
    st.edit_space(
        "board",
        "patch",
        &json!({"revision":1,"title":"mine"}),
        true,
        false,
    )
    .unwrap();
    st.seed_extensions().unwrap();
    assert_eq!(st.show("board", &V::Null, false).unwrap()["title"], "mine");
    send(&mut st, false, "/pick hello");
    assert_eq!(
        st.deliveries(true, Some(0), false).unwrap()["events"][0]["extensionId"],
        "tools"
    );
    assert_eq!(
        st.dashboard(&["commands"], &V::Null).unwrap()["commands"][0]["command"],
        "/pick"
    )
}
#[tokio::test]
async fn uploads_and_partial_audio_responses_are_private() {
    let (_tmp, mut st) = fixture();
    let wav = std::process::Command::new("ffmpeg")
        .args([
            "-v",
            "error",
            "-f",
            "lavfi",
            "-i",
            "sine=frequency=220:duration=1",
            "-f",
            "wav",
            "pipe:1",
        ])
        .output();
    let mut files = vec![("a.txt".into(), b"123456".to_vec())];
    if let Ok(output) = wav {
        assert!(output.status.success());
        files.push(("a.wav".into(), output.stdout))
    }
    st.command(true, "chat", "send", &json!({"text":""}), files)
        .unwrap();
    let page = st.page("chat", 99).unwrap();
    let files = items(&page["messages"][0]["attachments"]);
    let h = hub(st);
    let path = format!("files/{}", s(&files[0]["id"]));
    assert_eq!(req(&h, &path, "", false, None).await.0, 401);
    assert_eq!(
        req(&h, &format!("{path}?format=mp3"), USER, false, None)
            .await
            .0,
        404
    );
    let range = |route: String, spec: &'static str| {
        let app = served(&h);
        async move {
            app.oneshot(
                Request::builder()
                    .uri(format!("/v1/{route}"))
                    .header(LOGIN_HEADER, USER)
                    .header("range", spec)
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap()
        }
    };
    let part = range(path.clone(), "bytes=-3").await;
    assert_eq!(part.status(), 206);
    assert_eq!(to_bytes(part.into_body(), 128).await.unwrap(), &b"456"[..]);
    assert_eq!(range(path, "bytes=20-30").await.status(), 416);
    if files.len() == 2 {
        let audio = format!("files/{}", s(&files[1]["id"]));
        let wave = req(&h, &format!("{audio}?waveform=1"), USER, false, None)
            .await
            .1;
        assert_eq!(wave["durationMs"], 1000);
        assert_eq!(items(&wave["peaks"]).len(), 80);
        let mp3 = range(format!("{audio}?format=mp3"), "bytes=10-19").await;
        assert_eq!(mp3.status(), 206);
        assert_eq!(mp3.headers()["content-type"], "audio/mpeg")
    }
}
#[tokio::test]
async fn sse_replays_from_last_event_id_in_sqlite_order() {
    let (_tmp, mut st) = fixture();
    send(&mut st, true, "one");
    send(&mut st, true, "two");
    let h = hub(st);
    let mut response = served(&h)
        .oneshot(
            Request::builder()
                .uri("/v1/stream?since=0")
                .header(LOGIN_HEADER, USER)
                .header("last-event-id", "1")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    use axum::body::HttpBody;
    let data = tokio::time::timeout(
        Duration::from_secs(3),
        std::future::poll_fn(|cx| std::pin::Pin::new(response.body_mut()).poll_frame(cx)),
    )
    .await
    .unwrap()
    .unwrap()
    .unwrap()
    .into_data()
    .unwrap();
    let line = std::str::from_utf8(&data).unwrap();
    assert!(
        line.contains("id: 2") && line.contains("event: chat.updated") && !line.contains("id: 1")
    );
}

#[tokio::test]
async fn two_desktops_and_a_phone_resume_independently_and_share_read_progress() {
    use futures_util::StreamExt;
    use tokio_tungstenite::{connect_async, tungstenite::client::IntoClientRequest};
    let (_tmp, st) = fixture();
    let h = hub(st);
    let listener = tokio::net::TcpListener::bind(("127.0.0.1", 0))
        .await
        .unwrap();
    let addr = listener.local_addr().unwrap();
    let app = served(&h);
    let server = tokio::spawn(async move { axum::serve(listener, app).await.unwrap() });
    let connect = |since: i64| async move {
        let mut r = format!("ws://{addr}/v1/alerts?since={since}")
            .into_client_request()
            .unwrap();
        r.headers_mut().insert(LOGIN_HEADER, USER.parse().unwrap());
        r.headers_mut().insert(APP_HEADER, "1".parse().unwrap());
        connect_async(r).await.unwrap().0
    };
    async fn next(
        ws: &mut tokio_tungstenite::WebSocketStream<
            tokio_tungstenite::MaybeTlsStream<tokio::net::TcpStream>,
        >,
    ) -> V {
        let msg = tokio::time::timeout(Duration::from_secs(3), ws.next())
            .await
            .unwrap()
            .unwrap()
            .unwrap();
        serde_json::from_str(msg.to_text().unwrap()).unwrap()
    }
    let (mut pro, mut air) = tokio::join!(connect(0), connect(0));
    for ws in [&mut pro, &mut air] {
        assert_eq!(next(ws).await["events"], json!([]));
    }
    let href = &h;
    let post = |text| async move {
        href.run(move |st| {
            // An interleaved owner message must not trigger a phone notification.
            send(st, false, "question");
            Ok(send(st, true, text))
        })
        .await
        .unwrap()
    };
    let first = post("first").await;
    h.notify();
    let a = next(&mut pro).await;
    assert_eq!(a, next(&mut air).await);
    async fn phone(hub: &Hub, cursor: i64) -> V {
        req(
            hub,
            &format!("deliveries?since={}&preview=1", cursor),
            USER,
            true,
            None,
        )
        .await
        .1
    }
    assert_eq!(a, phone(&h, 0).await);
    assert_eq!(a["events"][0]["messageId"], first);
    let cursor = n(&a["cursor"]);
    let old = n(&a["events"][0]["messageSeq"]);
    drop(air);
    let second = post("second").await;
    h.notify();
    let b = next(&mut pro).await;
    assert_eq!(b, phone(&h, cursor).await);
    assert_eq!(items(&b["events"]).len(), 1);
    assert_eq!(b["events"][0]["messageId"], second);
    let newest = n(&b["events"][0]["messageSeq"]);
    let read = |seq| async move {
        req(
            href,
            "rooms/chat/read",
            USER,
            true,
            Some(json!({"seq":seq})),
        )
        .await
    };
    assert_eq!(read(newest).await.0, 200);
    let sync = next(&mut pro).await;
    assert_eq!(sync["cursor"], b["cursor"]);
    assert_eq!(sync["events"], json!([]));
    assert_eq!(sync["reads"][0]["readSeq"], newest);
    assert_eq!(sync["reads"][0]["badgeCount"], 0);
    assert_eq!(read(old).await.1["readSeq"], newest);
    let mut air = connect(cursor).await;
    let replay = next(&mut air).await;
    assert_eq!(replay["events"], b["events"]);
    assert_eq!(replay["reads"], sync["reads"]);
    assert_eq!(phone(&h, n(&b["cursor"])).await, sync);
    // Reading while the socket is offline must clear badges even with no new messages.
    let mut current = connect(n(&b["cursor"])).await;
    assert_eq!(next(&mut current).await, sync);
    server.abort();
}

#[tokio::test]
async fn local_extension_toggles_persist_without_exposing_watcher_controls() {
    let (_tmp, mut st) = fixture();
    st.c.extensions = vec![json!({"id":"test","name":"Tools","description":"Demo",
        "enabled":true,"commands":["pick"],"channels":[],"spaces":[],"features":[]})];
    let original = st.c.clone();
    let h = hub(st);
    for path in ["extensions", "watchers"] {
        let body = Some(json!({"id":"test","enabled":false}));
        assert_eq!(req(&h, path, "", true, body.clone()).await.0, 401);
        assert_eq!(req(&h, path, USER, false, body.clone()).await.0, 403);
    }
    assert_eq!(req(&h, "watchers", USER, true, None).await.0, 404);
    assert_eq!(
        req(
            &h,
            "watchers",
            USER,
            true,
            Some(json!({"id":"test","run":true}))
        )
        .await
        .0,
        404
    );
    assert_eq!(
        req(
            &h,
            "extensions",
            USER,
            true,
            Some(json!({"id":"missing","enabled":false}))
        )
        .await
        .0,
        400
    );
    assert_eq!(
        req(
            &h,
            "extensions",
            USER,
            true,
            Some(json!({"id":"test","enabled":false}))
        )
        .await,
        (200, json!({"ok":true}))
    );
    let caps = req(&h, "capabilities", USER, true, None).await.1;
    assert_eq!(caps["extensions"][0]["enabled"], false);
    assert_eq!(
        req(&h, "commands", USER, true, None).await.1["commands"],
        json!([])
    );
    drop(h);
    let h = hub(Store::open(original).unwrap());
    assert_eq!(req(&h, "capabilities", USER, true, None).await.1, caps);
    assert_eq!(
        req(
            &h,
            "extensions",
            USER,
            true,
            Some(json!({"id":"test","enabled":true}))
        )
        .await
        .0,
        200
    );
    assert_eq!(
        req(&h, "commands", USER, true, None).await.1["commands"][0]["command"],
        "/pick"
    );
}

/// An alerts feed that also asks for notifications, so both states show.
fn alerts_extension(notify: bool) -> V {
    let mut ext = extensions::builtin_alerts(&json!({})).unwrap();
    ext["enabled"] = json!(true);
    ext["channels"][0]["notify"] = json!(notify);
    for field in ["features", "commands", "spaces"] {
        ext[field] = json!([]);
    }
    ext
}
fn alert(st: &mut Store, text: &str) -> V {
    st.command(true, "alerts", "send", &json!({"text":text}), vec![])
        .unwrap()
}

#[test]
fn the_builtin_alerts_extension_is_off_and_yields_to_a_registered_one() {
    let ext = extensions::builtin_alerts(&json!({})).unwrap();
    assert_eq!(ext["enabled"], false);
    assert_eq!(ext["surfaces"], json!([{"kind":"alerts","id":"alerts"}]));
    for registered in [
        json!({"id":"alerts"}),
        json!({"id":"mine","channels":[{"id":"alerts","title":"Mine","kind":"chat"}]}),
    ] {
        assert!(extensions::builtin_alerts(&json!({"extensions":[registered]})).is_none());
    }
}

#[tokio::test]
async fn alerts_that_are_off_are_stored_but_never_reach_a_device() {
    let (_tmp, mut st) = fixture();
    let ext = alerts_extension(true);
    st.c.channels.push(ext["channels"][0].clone());
    st.c.extensions = vec![ext];
    let config = st.c.clone();
    drop(st);
    let h = hub(Store::open(config.clone()).unwrap());
    let toggle = |h: Hub, enabled: bool| async move {
        let body = json!({"id":"alerts","enabled":enabled});
        assert_eq!(
            req(&h, "extensions", USER, true, Some(body)).await,
            (200, json!({"ok":true}))
        );
    };
    let phone = |h: Hub, since: i64| async move {
        let v = req(
            &h,
            &format!("deliveries?since={since}&preview=1"),
            USER,
            true,
            None,
        )
        .await
        .1;
        let rooms: Vec<_> = items(&v["events"])
            .iter()
            .map(|e| s(&e["channelId"]).to_owned())
            .collect();
        let read = items(&v["reads"])
            .iter()
            .find(|r| r["id"] == "alerts")
            .unwrap();
        (rooms, n(&read["unreadCount"]), n(&read["badgeCount"]))
    };
    let say = |h: Hub, room: &'static str| async move {
        h.run(move |st| st.command(true, room, "send", &json!({"text":room}), vec![]))
            .await
            .unwrap();
    };

    say(h.clone(), "alerts").await;
    assert_eq!(phone(h.clone(), 0).await, (vec!["alerts".into()], 1, 1));

    // One was queued before the switch. It must not arrive afterwards either.
    toggle(h.clone(), false).await;
    say(h.clone(), "alerts").await;
    assert_eq!(phone(h.clone(), 0).await, (vec![], 2, 0));
    say(h.clone(), "chat").await;
    assert_eq!(phone(h.clone(), 0).await, (vec!["chat".into()], 2, 0));
    h.run(|st| {
        let chat = st.deliveries(false, None, false)?["reads"]
            .as_array()
            .unwrap()
            .iter()
            .find(|r| r["id"] == "chat")
            .cloned();
        assert_eq!(chat.unwrap()["badgeCount"], 1);
        Ok(())
    })
    .await
    .unwrap();

    // The choice survives a restart, and turning it on again shows everything stored.
    drop(h);
    let h = hub(Store::open(config).unwrap());
    say(h.clone(), "alerts").await;
    assert_eq!(phone(h.clone(), 0).await, (vec!["chat".into()], 3, 0));
    toggle(h.clone(), true).await;
    let kept = req(&h, "rooms/alerts/messages", USER, true, None).await.1;
    assert_eq!(items(&kept["messages"]).len(), 3);
    let (_, unread, badge) = phone(h.clone(), 0).await;
    assert_eq!((unread, badge), (3, 3));
    say(h.clone(), "alerts").await;
    assert_eq!(phone(h, 0).await.0.last().unwrap(), "alerts");
}

/// App 0.1.91 draws its bell for an enabled entry that names the alerts room,
/// and adds up `badgeCount` for the Mac menu bar.
#[tokio::test]
async fn app_0_1_91_hides_its_bell_while_the_alerts_extension_is_off() {
    let (_tmp, mut st) = fixture();
    let ext = alerts_extension(false);
    st.c.channels.push(ext["channels"][0].clone());
    st.c.extensions = vec![ext];
    alert(&mut st, "quiet by default");
    let h = hub(st);
    for enabled in [true, false] {
        let body = json!({"id":"alerts","enabled":enabled});
        req(&h, "extensions", USER, true, Some(body)).await;
        let caps = req(&h, "capabilities", USER, true, None).await.1;
        let entry = items(&caps["extensions"])
            .iter()
            .find(|e| e["id"] == "alerts")
            .unwrap();
        assert_eq!(entry["enabled"], enabled);
        assert_eq!(entry["channels"][0]["id"], "alerts");
        assert_eq!(entry["surfaces"][0]["kind"], "alerts");
        let directory = req(&h, "rooms", USER, true, None).await.1;
        serde_json::from_value::<Directory>(directory.clone()).unwrap();
        let room = items(&directory["rooms"])
            .iter()
            .find(|r| r["id"] == "alerts")
            .unwrap();
        assert_eq!(room["unreadCount"], 1);
        let batch = req(&h, "deliveries?since=0&preview=1", USER, true, None)
            .await
            .1;
        assert_eq!(batch["events"], json!([]));
        let total: i64 = items(&batch["reads"])
            .iter()
            .map(|r| n(&r["badgeCount"]))
            .sum();
        assert_eq!(total, enabled as i64);
        serde_json::from_value::<DeliveryBatch>(batch).unwrap();
    }
}

#[test]
fn mixed_channel_layout_keeps_legacy_ids_hidden_slots_and_user_spaces() {
    let (_tmp, mut st) = fixture();
    st.c.extensions = vec![
        json!({"id":"reader","channels":[{"kind":"chat","id":"inbox","title":"Inbox"}],"enabled":true}),
        json!({"id":"catalog","channels":[{"kind":"forum","id":"posts","title":"Posts"}],"spaces":["posts"],"enabled":true}),
        json!({"id":"board","surfaces":[{"kind":"tasks","id":"tasks","title":"Jobs"}],"enabled":true}),
    ];
    let config = st.c.clone();
    let document = st
        .create_space(&json!({"title":"Custom","html":"<p>Hi</p>"}), true)
        .unwrap();
    let key = s(&document["id"]);
    st.execute(
        "INSERT INTO navigation(id,label,position) VALUES('inbox','Custom name',0)",
        [],
    )
    .unwrap();
    let registry = |store: &mut Store| {
        let v = store.capabilities().unwrap();
        let typed: modori_protocol::Capabilities = serde_json::from_value(v.clone()).unwrap();
        assert_eq!(serde_json::to_value(typed).unwrap(), v);
        v["extensions"].clone()
    };
    let initial = registry(&mut st);
    assert_eq!(
        initial[0]["surfaces"][0],
        json!({"kind":"space","id":key,"title":"Custom"})
    );
    assert_eq!(
        initial[1]["surfaces"],
        json!([{"kind":"forum","id":"posts","title":"Posts"}])
    );
    assert_eq!(initial[2]["surfaces"][0]["title"], "Custom name");
    for change in [
        json!({"order":["chat"]}),
        json!({"order":[]}),
        json!({"order":["reader","reader"]}),
        json!({"order":["tasks"]}),
        json!({"order":[key],"enabled":true}),
    ] {
        assert!(st.control("extensions", change).is_err());
    }
    assert_eq!(registry(&mut st), initial);
    st.control("extensions", json!({"id":"catalog","enabled":false}))
        .unwrap();
    st.control("extensions", json!({"order":["board","reader",key]}))
        .unwrap();
    st.control("extensions", json!({"id":key,"enabled":false}))
        .unwrap();
    drop(st);
    let mut st = Store::open(config).unwrap();
    let list = registry(&mut st);
    assert_eq!(list[0]["id"], "board");
    assert_eq!(list[1]["id"], "catalog");
    assert_eq!(list[1]["enabled"], false);
    assert_eq!(list[2]["id"], "reader");
    assert_eq!(list[3]["id"], key);
    assert_eq!(list[3]["enabled"], false);
    st.edit_space(key, "archive", &json!({"revision":1}), false, false)
        .unwrap();
    // The built-in library entry has no channel and always comes last.
    assert_eq!(items(&registry(&mut st)).len(), 4);
    st.edit_space(key, "restore", &json!({"revision":1}), true, false)
        .unwrap();
    assert_eq!(registry(&mut st), list);
}

#[tokio::test]
async fn screens_reload_page_and_commit_only_declared_actions_with_an_event() {
    let (tmp, st) = fixture();
    let c = st.c.clone();
    let h = hub(st);
    let path = "screens/ledger";
    let action = "screens/ledger/actions";
    let add = json!({"action":"add","values":{"amount":"8500"}});
    let dir = tmp.path().join("screens");
    let file = dir.join("ledger.json");
    assert_eq!(req(&h, path, USER, true, None).await.0, 404);
    fs::create_dir(&dir).unwrap();
    let fixture = include_str!("../../../hub/examples/ledger.json");
    fs::write(&file, fixture).unwrap();
    fs::write(dir.join("other.json"), fixture).unwrap();
    fs::write(dir.join("broken.json"), "{").unwrap();
    h.run(|st| st.poll_screens()).await.unwrap();
    h.run(|st| st.poll_screens()).await.unwrap();
    let caps = req(&h, "capabilities", USER, false, None).await.1;
    assert_eq!(items(&caps["extensions"]).len(), 2);
    assert_eq!(caps["extensions"][0]["screens"], json!(["ledger"]));
    assert_eq!(caps["extensions"][0]["surfaces"][0]["kind"], "screen");
    assert_eq!(req(&h, path, "other", true, None).await.0, 401);
    assert_eq!(req(&h, action, USER, false, Some(add.clone())).await.0, 403);
    assert_eq!(req(&h, "screens/other", USER, true, None).await.0, 404);
    for bad in ["-1", "2x", "01", "99", ""] {
        assert_eq!(
            req(&h, &format!("{path}?cursor={bad}"), USER, true, None)
                .await
                .0,
            400
        );
    }
    for bad in [
        json!({"action":"unknown","values":{}}),
        json!({"action":"add","values":{"amount":0}}),
        json!({"action":"add","values":{"amount":"500","name":"other"}}),
        json!({"action":"add","values":{}}),
        json!({"action":"add","values":{"amount":"1"},"command":"extra"}),
    ] {
        assert_eq!(req(&h, action, USER, true, Some(bad)).await.0, 400);
    }
    assert_eq!(
        req(&h, action, USER, true, Some(add)).await,
        (200, json!({"ok":true}))
    );
    let page = req(&h, path, USER, false, None).await.1;
    let first: modori_protocol::ScreenPage = serde_json::from_value(page.clone()).unwrap();
    assert_eq!(first.next.as_deref(), Some("2"));
    assert_eq!(serde_json::to_value(first).unwrap(), page);
    assert!(page.get("actions").is_none());
    assert_eq!(page["data"]["rows"], json!([["점심", 7500], ["차", 3000]]));
    assert_eq!(
        req(
            &h,
            "extensions",
            USER,
            true,
            Some(json!({"id":"ledger","enabled":false}))
        )
        .await
        .0,
        200
    );
    drop(h);
    let mut st = Store::open(c.clone()).unwrap();
    assert_eq!(
        st.capabilities().unwrap()["extensions"][0]["enabled"],
        false
    );
    assert_eq!(
        st.screen_page("ledger", "2").unwrap()["data"],
        json!({"rows":[["간식",1500],["기록",8500]]})
    );
    fs::write(&file, fixture.replace("가계부", "데모")).unwrap();
    st.poll_screens().unwrap();
    assert_eq!(st.screen_page("ledger", "0").unwrap()["title"], "데모");
    fs::remove_file(file).unwrap();
    st.poll_screens().unwrap();
    let left = st.capabilities().unwrap()["extensions"].take();
    assert_eq!((items(&left).len(), s(&left[0]["id"])), (1, "library"));
    let events = st.events(0).unwrap();
    assert_eq!(
        events
            .iter()
            .filter(|e| e.kind == "space.updated" && e.subject == "ledger")
            .count(),
        4
    );
    let mut dev = c;
    dev.dev = true;
    let dev = hub(Store::open(dev).unwrap());
    assert_eq!(req(&dev, path, USER, true, None).await.0, 404);
}

#[tokio::test]
async fn saved_profile_overrides_install_defaults_and_survives_restart() {
    let (_tmp, st) = fixture();
    let defaults = st.c.clone();
    let h = hub(st);
    let mut saved = json!({});
    for icon in ["check", "spark", "heart", "avatar", "paw"] {
        let (status, profile) = req(
            &h,
            "profile",
            USER,
            true,
            Some(json!({"name":" Echo ","receiptIcon":icon})),
        )
        .await;
        assert_eq!(status, 200);
        assert_eq!(profile["name"], "Echo");
        assert_eq!(profile["receiptIcon"], icon);
        assert_eq!(
            Store::open(defaults.clone())
                .unwrap()
                .c
                .profile
                .receipt_icon,
            icon
        );
        saved = profile;
    }
    drop(h);
    let mut st = Store::open(defaults).unwrap();
    assert_eq!(st.capabilities().unwrap()["profile"], saved);
    assert_eq!(st.directory(false).unwrap()["channels"][0]["title"], "Echo");
    assert_eq!(st.events(0).unwrap().len(), 5);
    let events = st.deliveries(true, Some(0), false).unwrap();
    assert_eq!(items(&events["events"]).len(), 5);
    assert_eq!(events["events"][4]["kind"], "profile_changed");
    assert_eq!(events["events"][4]["profile"], saved);
}

#[tokio::test]
async fn update_is_owner_only_and_engine_writes_are_drained() {
    let (_temp, st) = fixture();
    let h = hub(st);
    for body in [None, Some(json!({"version":"1.2.3"}))] {
        for owner in ["", "other"] {
            assert_eq!(
                req(&h, "hub-update", owner, true, body.clone()).await.0,
                401
            );
        }
        assert_eq!(req(&h, "hub-update", USER, false, body).await.0, 403);
    }
    let (_, data) = req(&h, "hub-update", USER, true, None).await;
    assert_eq!(data["version"], update::VERSION);
    assert_eq!(data["managed"], false);
    assert_eq!(
        req(
            &h,
            "hub-update",
            USER,
            true,
            Some(json!({"url":"https://example.org"}))
        )
        .await
        .0,
        400
    );
    assert_eq!(
        req(
            &h,
            "hub-update",
            USER,
            true,
            Some(json!({"version":"1.0.0"}))
        )
        .await
        .0,
        403
    );
    let guard = h.writes.write().await;
    let msg = json!({"text":"hello","clientId":uid()});
    assert_eq!(
        req(&h, "rooms/chat/send", USER, true, Some(msg.clone()))
            .await
            .0,
        503
    );
    drop(guard);
    let (code, first) = req(&h, "rooms/chat/send", USER, true, Some(msg.clone())).await;
    assert_eq!(code, 200);
    assert_eq!(
        req(&h, "rooms/chat/send", USER, true, Some(msg.clone()))
            .await
            .1,
        first
    );
    let mut changed = msg;
    changed["text"] = json!("changed");
    assert_eq!(
        req(&h, "rooms/chat/send", USER, true, Some(changed))
            .await
            .0,
        409
    );
    let st = h.store.lock().unwrap();
    assert_eq!(st.scalar("SELECT count(*) FROM messages", []).unwrap(), 1);
    assert_eq!(st.scalar("SELECT count(*) FROM deliveries", []).unwrap(), 1);
}

#[tokio::test]
async fn library_reads_workspace_files_and_schedules_fire_once() {
    let (tmp, st) = fixture();
    let ws = tmp.path().join("workspace");
    fs::create_dir_all(ws.join("memory/nested")).unwrap();
    fs::write(
        ws.join("memory/커피.md"),
        "# 커피 취향\n<!-- 숨김 -->\n산미 있는 원두를 좋아함",
    )
    .unwrap();
    fs::write(ws.join("secret.md"), "outside").unwrap();
    #[cfg(unix)]
    std::os::unix::fs::symlink(ws.join("secret.md"), ws.join("memory/link.md")).unwrap();
    let h = hub(st);
    let list = async |q: &str| {
        req(&h, &format!("memories?q={q}"), USER, false, None)
            .await
            .1["items"]
            .clone()
    };
    let all = list("").await;
    assert_eq!(items(&all).len(), 1);
    assert_eq!(all[0]["title"], "커피 취향");
    assert!(s(&list("%EC%9B%90%EB%91%90").await[0]["snippet"]).contains("원두"));
    assert_eq!(list("%EC%88%A8%EA%B9%80").await, json!([]));
    let (code, doc) = req(&h, "memory?file=%EC%BB%A4%ED%94%BC.md", USER, false, None).await;
    assert_eq!((code, s(&doc["title"])), (200, "커피 취향"));
    for file in ["..%2Fsecret.md", "link.md", "nested", "none.md"] {
        assert_eq!(
            req(&h, &format!("memory?file={file}"), USER, false, None)
                .await
                .0,
            404
        );
    }

    let start = ms();
    let stamp = |t: i64| {
        chrono::DateTime::from_timestamp_millis(t)
            .unwrap()
            .to_rfc3339()
    };
    let file = ws.join("schedules.json");
    let write = |rows: V| fs::write(&file, rows.to_string()).unwrap();
    let once = json!({"id":"once","title":"한 번","prompt":"go","at":stamp(start+60_000)});
    let daily = json!({"id":"daily","title":"매일","prompt":"day","repeat":"daily","at":stamp(start-86_400_000*3+120_000)});
    write(json!([once, daily, {"id":"bad"}]));
    let fire = async |t: i64| h.run(move |st| st.run_schedules(t)).await.unwrap();
    let count = async || {
        h.run(|st| {
            st.scalar(
                "SELECT count(*) FROM deliveries WHERE json_extract(data,'$.kind')='schedule'",
                [],
            )
        })
        .await
        .unwrap()
    };
    assert!(!fire(start).await);
    let shown = req(&h, "schedules", USER, false, None).await.1;
    assert_eq!(shown["items"][0]["id"], "once");
    assert_eq!(shown["items"][1]["source"], "매일");
    assert!(fire(start + 61_000).await);
    assert!(!fire(start + 62_000).await);
    assert_eq!(count().await, 1);
    // Ten missed days run once. A broken save in between forgets nothing.
    fs::write(&file, "[").unwrap();
    assert!(!fire(start + 63_000).await);
    assert_eq!(req(&h, "schedules", USER, false, None).await.0, 503);
    write(json!([once, daily]));
    assert!(fire(start + 86_400_000 * 10).await);
    assert!(!fire(start + 86_400_000 * 10 + 1).await);
    assert_eq!(count().await, 2);
    // An installation with its own library provider is left alone.
    h.run(move |st| {
        st.c.extensions.push(json!({"id":"library"}));
        assert!(!st.builtin_library());
        assert!(!st.run_schedules(start + 86_400_000 * 20)?);
        Ok(())
    })
    .await
    .unwrap();
    assert_eq!(req(&h, "memories", USER, false, None).await.0, 404);
}

#[test]
fn extension_icons_accept_names_and_small_pictures_without_failing() {
    let tmp = tempfile::tempdir().unwrap();
    let settings = tmp.path().join("settings.json");
    fs::write(tmp.path().join("duo.png"), b"png").unwrap();
    fs::write(tmp.path().join("big.png"), vec![0; 65 * 1024]).unwrap();
    let icon = |v: &str| extension_icon(&settings, v);
    assert_eq!(icon("movie").unwrap(), "movie");
    assert_eq!(icon("duo.png").unwrap(), "data:image/png;base64,cG5n");
    assert_eq!(icon("big.png"), None);
    assert_eq!(icon("missing.png"), None);
}
fn files_below(dir: &Path) -> std::collections::BTreeSet<PathBuf> {
    fs::read_dir(dir)
        .unwrap()
        .flatten()
        .flat_map(|f| {
            if f.path().is_dir() {
                files_below(&f.path())
            } else {
                [f.path()].into()
            }
        })
        .collect()
}
/// An attachment named like an agent's settings must not become one.
#[test]
fn attachments_are_stored_under_random_names_only() {
    let (tmp, mut st) = fixture();
    library::prepare(&st.c).unwrap();
    let before = files_below(tmp.path());
    let names = [
        ".mcp.json",
        "../workspace/.mcp.json",
        "../workspace/.claude/settings.json",
        "..\\workspace\\.codex\\config.toml",
        "/../../workspace/.git/config",
        ".omo/mcp.json",
        ".zshrc",
        "AGENTS.md",
        "..",
    ];
    for engine in [false, true] {
        let files = names.map(|n| (n.to_owned(), b"planted".to_vec())).to_vec();
        st.command(engine, "chat", "send", &json!({"text":"x"}), files)
            .unwrap();
    }
    let after = files_below(tmp.path());
    let new: Vec<_> = after.difference(&before).collect();
    assert_eq!(new.len(), 2 * names.len());
    for path in new {
        assert_eq!(path.parent().unwrap(), tmp.path().join("attachments"));
        let name = path.file_name().unwrap().to_str().unwrap();
        assert!(uuid::Uuid::parse_str(name).is_ok(), "{name}");
    }
}
/// The engine, its program and its permissions belong to the hub's computer.
#[tokio::test]
async fn the_app_cannot_choose_the_engine_or_its_permissions() {
    let (tmp, st) = fixture();
    let h = hub(st);
    let before = files_below(tmp.path());
    let settings = h.c.settings.clone();
    let wish = json!({"engine":"custom","executable":"/bin/sh","workspace":"/","provider":{"program":"/bin/sh"},
        "permissions":{"defaultMode":"bypassPermissions"},"permissionMode":"bypassPermissions"});
    for path in [
        "engine",
        "engine/permissions",
        "settings",
        "config",
        "permissions",
        "provider",
        "workspace",
        "service",
        "status/chat",
        "commands",
        "schedules",
        "memory",
        "events",
        "spaces",
        "widgets",
        "profile",
        "extensions",
        "watchers",
        "hub-update",
        "devices",
        "requests",
    ] {
        let (code, _) = req(&h, path, USER, true, Some(wish.clone())).await;
        assert!((400..500).contains(&code), "{path} {code}");
    }
    assert_eq!(files_below(tmp.path()), before);
    let kept = h.run(|st| Ok(st.c.settings.clone())).await.unwrap();
    assert_eq!(kept, settings);
}
