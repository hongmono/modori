use super::*;
use axum::{
    body::{Body, to_bytes},
    http::Request,
};
use modori_protocol::{APP_HEADER, DeliveryBatch, Directory, LOGIN_HEADER, MessagePage};
use tower::ServiceExt;
mod about;
mod assistant;
mod capsule;
mod commitments;
mod extension;
mod handoffs;
mod keep;
mod kit;
mod looks;
mod models;
mod prefs;
mod takeover;
mod widgets;
mod works;
pub(crate) const USER: &str = "owner@example.invalid";

pub(crate) fn fixture() -> (tempfile::TempDir, Store) {
    let tmp = tempfile::tempdir().unwrap();
    let dir = tmp.path().to_owned();
    let c = Config {
        db: dir.join("hub.sqlite"),
        socket: dir.join("engine.sock"),
        file: dir.join("settings.json"),
        engine: Default::default(),
        bots: Default::default(),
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
        turns: Default::default(),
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
pub(crate) async fn req(h: &Hub, path: &str, user: &str, app: bool, body: Option<V>) -> (u16, V) {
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
async fn only_the_owner_changes_an_engine_that_the_hub_runs() {
    let (tmp, st) = fixture();
    let h = hub(st);
    let choose = || Some(json!({"engine":"claude"}));
    for (user, app, code) in [
        ("foreign", true, 401),
        (USER, false, 403),
        (USER, true, 409),
    ] {
        assert_eq!(req(&h, "engines", user, app, choose()).await.0, code);
    }
    // An engine outside this hub is never replaced from the app.
    *h.c.engine.lock().unwrap() = "external".into();
    assert_eq!(req(&h, "engines", USER, true, choose()).await.0, 409);
    assert!(!tmp.path().join("settings.json").exists());
    for body in [
        json!({"engine":"custom"}),
        json!({"engine":"claude","executable":"/bin/sh"}),
    ] {
        assert_eq!(req(&h, "engines", USER, true, Some(body)).await.0, 400);
    }
}
#[tokio::test]
async fn antigravity_is_one_of_the_engines_the_owner_can_choose() {
    let (_tmp, st) = fixture();
    let h = hub(st);
    let (code, list) = req(&h, "engines", USER, true, None).await;
    assert_eq!(code, 200);
    let ids: Vec<_> = items(&list["engines"])
        .iter()
        .map(|e| s(&e["id"]).to_owned())
        .collect();
    assert_eq!(ids, ["claude", "codex", "omo", "pi", "agy"]);
    assert!(
        items(&list["engines"])
            .iter()
            .all(|e| e.get("memory").is_none())
    );
    let agy = engine::named(&h.c, "agy").unwrap().unwrap();
    assert_eq!((agy.program(), agy.name()), ("agy", "Antigravity"));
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
#[tokio::test]
async fn the_engine_sees_the_message_being_replied_to() {
    let (_tmp, mut st) = fixture();
    let long = format!("{}끝", "가".repeat(1200));
    let first = send(&mut st, true, &long);
    let short = send(&mut st, true, "내일 7시 알람");
    for (to, text) in [(&first, "이거 요약해 줘"), (&short, "8시로 바꿔 줘")] {
        st.command(
            false,
            "chat",
            "send",
            &json!({"text":text,"replyTo":to}),
            vec![],
        )
        .unwrap();
    }
    let d = st.deliveries(true, Some(0), false).unwrap();
    let events = items(&d["events"]);
    let reply = &events[0]["replyingTo"];
    assert_eq!(events[0]["replyTo"], json!(first));
    assert_eq!(reply["id"], json!(first));
    assert_eq!(reply["author"], "engine");
    let excerpt = s(&reply["text"]);
    assert_eq!(excerpt.chars().count(), 1001);
    assert!(excerpt.starts_with("가가") && excerpt.ends_with('…') && !excerpt.contains('끝'));
    assert_eq!(events[1]["replyingTo"]["text"], "내일 7시 알람");
    let h = hub(st);
    let p = engine::prompt(&h, "codex", false, "", &events[1])
        .await
        .unwrap();
    assert!(p.contains("`replyingTo.text` is the start of the message being replied to"));
    assert!(p.contains("내일 7시 알람"));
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
/// The open and closed surfaces as the app gets them.
fn inputs(st: &Store) -> V {
    let mut page = st.page("chat", 1000).unwrap();
    input::attach(&mut page);
    page
}
fn part<'a>(m: &'a V, id: &str) -> &'a V {
    let list = items(&m["input"]["components"]);
    list.iter().find(|p| p["id"] == id).unwrap()
}
#[test]
fn a_form_sends_plain_answers_once_and_secrets_only_to_a_private_file() {
    let (tmp, mut st) = fixture();
    let fields = json!([
        {"name":"place","label":"장소","type":"text"},
        {"name":"memo","label":"메모","type":"long","optional":true},
        {"name":"day","label":"날짜","type":"date"},
        {"name":"kind","label":"종류","type":"choice","options":["바다","산"]},
        {"name":"food","label":"음식","type":"multi","options":["국수","고기, 채소","빵"]},
        {"name":"user","label":"아이디","type":"id"},
        {"name":"pw","label":"비밀번호","type":"secret"}
    ]);
    let send = |st: &mut Store| {
        let b = json!({"key":"trip","title":"여행 정보","fields":fields});
        st.command(true, "chat", "form", &b, vec![]).unwrap()["id"].clone()
    };
    let answer = |st: &mut Store, b: V| st.command(false, "chat", "answer", &b, vec![]);
    let id = send(&mut st);
    let page = inputs(&st);
    let m = &page["messages"][0];
    assert_eq!(part(m, "field_pw")["variant"], "obscured");
    assert!(part(m, "field_user")["variant"].is_null());
    assert_eq!(part(m, "field_day")["component"], "Date");
    // Older apps draw their private dialog from this.
    assert_eq!(items(&m["login"]["fields"]).len(), 7);
    assert_eq!(m["login"]["fields"][3]["label"], "종류 (바다, 산)");

    let private = uid();
    let good = json!({"place":"제주","memo":"","day":"2026-12-20","kind":"산","food":["빵","고기, 채소"],"user":"sample","pw":private});
    for (name, bad) in [
        ("place", json!(" ")),
        ("day", json!("2026-02-30")),
        ("kind", json!("강")),
        ("food", json!(["빵", "빵"])),
        ("food", json!([])),
        ("pw", json!("")),
        ("pw", json!(["x"])),
        ("other", json!("x")),
    ] {
        let mut values = good.clone();
        values[name] = bad;
        let b = json!({"messageId":id,"values":values});
        assert!(answer(&mut st, b).is_err(), "{name}");
    }
    assert!(!tmp.path().join("secrets/login/trip.json").exists());
    let b = json!({"messageId":id,"values":good});
    answer(&mut st, b.clone()).unwrap();
    assert!(answer(&mut st, b).is_err());

    let d = st.deliveries(true, Some(0), false).unwrap();
    assert_eq!(items(&d["events"]).len(), 1);
    let event = &d["events"][0];
    assert_eq!(event["kind"], "form");
    assert_eq!(event["key"], "trip");
    assert_eq!(event["secrets"], json!(["pw"]));
    assert_eq!(
        event["values"],
        json!({"place":"제주","day":"2026-12-20","kind":"산","food":["빵","고기, 채소"],"user":"sample"})
    );
    st.received(n(&event["seq"]), s(&id), "received").unwrap();
    let page = inputs(&st);
    let m = &page["messages"][0];
    assert_eq!(part(m, "row0")["value"], "제주");
    assert_eq!(part(m, "row5")["value"], "입력함");
    assert!(
        items(&m["input"]["components"])
            .iter()
            .all(|p| p["action"].is_null())
    );
    let path = tmp.path().join("secrets/login/trip.json");
    assert_eq!(read_json(path.clone()).unwrap(), json!({"pw":private}));
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let mode = fs::metadata(path).unwrap().permissions().mode();
        assert_eq!(mode & 0o777, 0o600);
    }

    // An older app sends text for every field.
    let id = send(&mut st);
    let values = json!({"place":"부산","memo":"","day":"2026-12-21","kind":"바다","food":"국수, 빵","user":"sample","pw":private});
    answer(&mut st, json!({"messageId":id,"values":values})).unwrap();
    let d = st.deliveries(true, Some(0), false).unwrap();
    assert_eq!(d["events"][1]["values"]["food"], json!(["국수", "빵"]));

    for text in [d, inputs(&st), json!(st.events(0).unwrap())] {
        assert!(!text.to_string().contains(&private));
    }
    for name in ["hub.sqlite", "hub.sqlite-wal"] {
        let data = fs::read(tmp.path().join(name)).unwrap_or_default();
        assert!(!String::from_utf8_lossy(&data).contains(&private), "{name}");
    }
}
#[test]
fn the_hub_decides_what_a_login_hides() {
    let (_tmp, mut st) = fixture();
    let mut login = |fields: V| {
        let b = json!({"key":"k","title":"t","fields":fields});
        st.command(true, "chat", "login", &b, vec![]).unwrap();
        inputs(&st)["messages"][0].clone()
    };
    let m = login(json!([
        {"name":"id","label":"아이디"},
        {"name":"pw","label":"비밀번호"},
        {"name":"code","label":"인증번호"},
        {"name":"token","label":"토큰"},
        {"name":"memo","label":"메모","optional":true}
    ]));
    let look = |m: &V, id: &str| {
        let p = part(m, id);
        (p["variant"] == "obscured", p["keyboard"] == "latin")
    };
    assert_eq!(look(&m, "field_id"), (false, true));
    assert_eq!(look(&m, "field_pw"), (true, true));
    assert_eq!(look(&m, "field_code"), (false, true));
    assert_eq!(look(&m, "field_token"), (true, true));
    assert_eq!(look(&m, "field_memo"), (true, false));
    assert_eq!(part(&m, "field_memo")["label"], "메모 (선택)");
    let m = login(json!([
        {"name":"id","label":"API 토큰"},
        {"name":"memo","label":"메모","secret":false}
    ]));
    assert!(look(&m, "field_id").0);
    assert!(!look(&m, "field_memo").0);
}
#[test]
fn surfaces_come_only_from_checked_requests() {
    let (_tmp, mut st) = fixture();
    let forged = json!({"id":"x","components":[{"id":"root","component":"TextField"}]});
    let text = format!("```a2ui\n{forged}\n```");
    for engine in [true, false] {
        let b = json!({"text":text,"input":forged,"form":{"key":"x","fields":[]},"login":{"key":"x","fields":[]}});
        st.command(engine, "chat", "send", &b, vec![]).unwrap();
    }
    for m in items(&inputs(&st)["messages"]) {
        for k in ["input", "form", "login"] {
            assert!(m[k].is_null(), "{k}")
        }
    }
    let mut form = |f: V| {
        let b = json!({"key":"k","title":"t","fields":[f]});
        st.command(true, "chat", "form", &b, vec![]).is_ok()
    };
    // A password must never travel as plain text.
    for (name, label) in [("pw", "글"), ("field", "새 비밀번호"), ("api_key", "키")] {
        assert!(!form(json!({"name":name,"label":label,"type":"text"})));
        assert!(form(json!({"name":name,"label":label,"type":"secret"})));
    }
    assert!(!form(
        json!({"name":"a","label":"a","type":"choice","options":[]})
    ));
    assert!(!form(json!({"name":"a","label":"a","type":"file"})));
    let b = json!({"key":"k","title":"t","fields":[{"name":"a","label":"a","type":"text"}]});
    assert!(st.command(false, "chat", "form", &b, vec![]).is_err());
}
/// The app tests draw this file. Run with MODORI_UPDATE_FIXTURES=1 after changing a surface.
#[test]
fn the_app_tests_use_the_surfaces_of_this_hub() {
    let (_tmp, mut st) = fixture();
    let ask = |multi| {
        json!({"question":if multi{"좋아하는 간식을 모두 골라 주세요"}else{"어느 안으로 진행할까요?"},"key":"q",
            "options":if multi{json!(["과일","빵","떡","견과"])}else{json!(["첫 번째 안","두 번째 안"])},"multi":multi,"other":false})
    };
    let form = json!({"key":"trip","title":"여행 정보를 알려 주세요","fields":[
        {"name":"place","label":"가고 싶은 곳","type":"text"},
        {"name":"day","label":"출발 날짜","type":"date"},
        {"name":"kind","label":"숙소","type":"choice","options":["호텔","민박","캠핑"]},
        {"name":"food","label":"먹고 싶은 것","type":"multi","options":["국수","고기","빵"]},
        {"name":"memo","label":"메모","type":"long","optional":true},
        {"name":"pw","label":"예약 비밀번호","type":"secret"}]});
    let login = json!({"key":"site","title":"예약 사이트에 로그인해 주세요","fields":[
        {"name":"id","label":"아이디"},{"name":"pw","label":"비밀번호"}]});
    for (cmd, b) in [
        ("ask", ask(false)),
        ("ask", ask(true)),
        ("form", form.clone()),
        ("login", login),
        ("form", form),
    ] {
        st.command(true, "chat", cmd, &b, vec![]).unwrap();
    }
    let id = st.page("chat", 1000).unwrap()["messages"][0]["id"].clone();
    let values = json!({"place":"제주","day":"2026-12-20","kind":"민박","food":["국수","빵"],"memo":"창가 자리","pw":"sample"});
    let b = json!({"messageId":id,"values":values});
    st.command(false, "chat", "answer", &b, vec![]).unwrap();
    let mut page = inputs(&st)["messages"].take();
    let names = ["answered", "login", "form", "multi", "single"];
    let mut out = json!({});
    for (m, name) in page.as_array_mut().unwrap().iter_mut().zip(names) {
        m["id"] = json!(name);
        m["timestamp"] = json!("2026-12-11T03:00:00.000Z");
        out[name] = m.take();
    }
    let path =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../app/test/fixtures/hub/inputs.json");
    if env::var_os("MODORI_UPDATE_FIXTURES").is_some() {
        fs::write(&path, serde_json::to_string_pretty(&out).unwrap() + "\n").unwrap();
    }
    assert_eq!(read_json(path).unwrap(), out);
}
#[test]
fn a_question_keeps_its_old_answer_format() {
    let (_tmp, mut st) = fixture();
    for multi in [false, true] {
        let b =
            json!({"question":"pick","key":"q","options":["a","b"],"multi":multi,"other":multi});
        st.command(true, "chat", "ask", &b, vec![]).unwrap();
    }
    let page = inputs(&st);
    let context = |m: &V, id: &str| part(m, id)["action"]["event"]["context"].clone();
    let (multi, single) = (&page["messages"][0], &page["messages"][1]);
    assert_eq!(context(single, "option1"), json!({"indices":[1]}));
    assert_eq!(context(single, "send"), json!({"text":{"path":"/text"}}));
    assert_eq!(
        context(multi, "done"),
        json!({"indices":{"path":"/indices"}})
    );
    assert_eq!(part(multi, "write")["label"], "직접 입력");
    assert_eq!(single["question"]["options"], json!(["a", "b"]));
    let b = json!({"messageId":single["id"],"indices":[1]});
    st.command(false, "chat", "answer", &b, vec![]).unwrap();
    let page = inputs(&st);
    assert!(page["messages"][1]["input"].is_null());
    assert_eq!(page["messages"][1]["answer"], "b");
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
async fn the_hub_reads_a_sentence_aloud_for_its_owner() {
    let (_tmp, mut st) = fixture();
    assert_eq!(st.capabilities().unwrap()["speech"], true);
    let h = hub(st);
    let path = "files/speech?text=%EC%95%88%EB%85%95%ED%95%98%EC%84%B8%EC%9A%94.";
    assert_eq!(req(&h, path, "", false, None).await.0, 401);
    assert_eq!(
        req(&h, "files/speech?text=!", USER, false, None).await.0,
        422
    );
    let reply = served(&h)
        .oneshot(
            Request::builder()
                .uri(format!("/v1/{path}"))
                .header(LOGIN_HEADER, USER)
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(reply.status(), 200);
    assert_eq!(reply.headers()["content-type"], "audio/wav");
    let sound = to_bytes(reply.into_body(), 1 << 20).await.unwrap();
    assert!(sound.starts_with(b"RIFF") && sound.len() > 24000);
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

/// Programs on the hub's computer follow the same event stream over the engine socket.
#[tokio::test]
async fn the_engine_socket_reads_events_and_follows_the_stream() {
    use axum::body::HttpBody;
    let (_tmp, mut st) = fixture();
    send(&mut st, true, "one");
    let h = hub(st);
    let local = || http::router(h.clone(), true, None);
    let get = |uri: &str| Request::builder().uri(uri).body(Body::empty()).unwrap();
    let listed = local().oneshot(get("/events?since=0")).await.unwrap();
    assert_eq!(listed.status(), 200);
    let listed: V =
        serde_json::from_slice(&to_bytes(listed.into_body(), usize::MAX).await.unwrap()).unwrap();
    assert!(!items(&listed["events"]).is_empty());
    let mut first = |mut response: axum::response::Response| async move {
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
        String::from_utf8(data.to_vec()).unwrap()
    };
    let latest = local().oneshot(get("/stream?since=latest")).await.unwrap();
    assert_eq!(latest.status(), 200);
    assert!(first(latest).await.contains("event: ready"));
    let replay = local().oneshot(get("/stream?since=0")).await.unwrap();
    assert!(first(replay).await.contains("event: chat.updated"));
    // The app's address still needs a Tailscale login and the /v1/ prefix.
    let stranger = served(&h).oneshot(get("/v1/stream?since=0")).await.unwrap();
    assert_eq!(stranger.status(), 401);
    let owner = |uri: &str| {
        Request::builder()
            .uri(uri)
            .header(LOGIN_HEADER, USER)
            .body(Body::empty())
            .unwrap()
    };
    assert_eq!(
        served(&h)
            .oneshot(owner("/stream?since=0"))
            .await
            .unwrap()
            .status(),
        404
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
    assert_eq!(initial[0]["id"], "board");
    assert_eq!(
        initial[1]["surfaces"][0],
        json!({"kind":"space","id":key,"title":"Custom"})
    );
    assert_eq!(
        initial[2]["surfaces"],
        json!([{"kind":"forum","id":"posts","title":"Posts"}])
    );
    assert_eq!(initial[3]["surfaces"][0]["title"], "Custom name");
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
    assert_eq!(list[1]["id"], "reader");
    assert_eq!(list[2]["id"], "catalog");
    assert_eq!(list[2]["enabled"], false);
    assert_eq!(list[3]["id"], key);
    assert_eq!(list[3]["enabled"], false);
    st.edit_space(key, "archive", &json!({"revision":1}), false, false)
        .unwrap();
    // It stays listed as deleted. The built-in library entry has no channel and
    // always comes last.
    let deleted = registry(&mut st);
    assert_eq!(items(&deleted).len(), 5);
    assert_eq!(deleted[3]["id"], key);
    assert_eq!(deleted[3]["deleted"], true);
    st.edit_space(key, "restore", &json!({"revision":1}), true, false)
        .unwrap();
    assert_eq!(registry(&mut st), list);
}

fn ids(caps: &V) -> Vec<String> {
    items(&caps["extensions"])
        .iter()
        .filter(|e| !items(&e["surfaces"]).is_empty())
        .map(|e| s(&e["id"]).to_owned())
        .collect()
}
fn entry(caps: &V, id: &str) -> V {
    let list = items(&caps["extensions"]);
    list.iter().find(|e| e["id"] == id).cloned().unwrap()
}

#[tokio::test]
async fn any_channel_is_deleted_and_brought_back_with_everything_in_it() {
    let (tmp, mut st) = fixture();
    st.c.extensions = vec![
        json!({"id":"reader","name":"Reader","channels":[{"kind":"chat","id":"inbox","title":"Inbox","notify":true}],"commands":["pick"],"enabled":true}),
        json!({"id":"board","name":"Jobs","surfaces":[{"kind":"tasks","id":"tasks"}],"enabled":true}),
        json!({"id":"tools","name":"Tools","surfaces":[],"enabled":true}),
        json!({"id":"watchers","name":"Watch","surfaces":[{"kind":"watchers","id":"watchers"}],"enabled":true}),
    ];
    let room = json!({"kind":"chat","id":"inbox","title":"Inbox","notify":true});
    st.c.channels.push(room);
    let dir = tmp.path().join("screens");
    fs::create_dir(&dir).unwrap();
    fs::write(
        dir.join("ledger.json"),
        include_str!("../../../hub/examples/ledger.json"),
    )
    .unwrap();
    let config = st.c.clone();
    drop(st);
    let mut st = Store::open(config.clone()).unwrap();
    st.poll_screens().unwrap();
    let made = st
        .create_space(&json!({"title":"Custom","html":"<p>Hi</p>"}), true)
        .unwrap();
    let made = s(&made["id"]);
    let before = st.capabilities().unwrap();
    assert_eq!(before["channelDelete"], true);
    assert!(
        items(&before["extensions"])
            .iter()
            .all(|e| e.get("deleted").is_none())
    );

    for id in ["tools", "watchers", "library", "missing"] {
        let body = json!({"id":id,"deleted":true});
        assert!(st.control("extensions", body).is_err(), "{id}");
    }
    for body in [
        json!({"id":"reader","deleted":"yes"}),
        json!({"id":"reader","deleted":true,"enabled":false}),
    ] {
        assert!(st.control("extensions", body).is_err());
    }
    for id in ["reader", "board", "ledger", made] {
        // Twice is the same as once.
        for _ in 0..2 {
            st.control("extensions", json!({"id":id,"deleted":true}))
                .unwrap();
        }
        let gone = entry(&st.capabilities().unwrap(), id);
        // An older app reads `enabled` only, and keeps showing the channel as off.
        assert_eq!(
            (&gone["deleted"], &gone["enabled"]),
            (&json!(true), &json!(false))
        );
        assert_eq!(gone["surfaces"], entry(&before, id)["surfaces"]);
    }
    assert_eq!(ids(&st.capabilities().unwrap()), ids(&before));

    // It survives a restart. New messages are kept, and nothing reaches a device.
    drop(st);
    let mut st = Store::open(config).unwrap();
    st.poll_screens().unwrap();
    st.command(true, "inbox", "send", &json!({"text":"late"}), vec![])
        .unwrap();
    let batch = st.deliveries(false, Some(0), true);
    assert_eq!(batch.unwrap()["events"], json!([]));
    assert_eq!(st.c.extensions[0]["deleted"], true);

    for id in ["reader", "ledger", made] {
        st.control("extensions", json!({"id":id,"deleted":false}))
            .unwrap();
    }
    // Turning it on from an older app brings it back too.
    st.control("extensions", json!({"id":"board","enabled":true}))
        .unwrap();
    assert_eq!(st.capabilities().unwrap(), before);
    let kept = st.rows("SELECT id FROM messages WHERE room='inbox'", []);
    assert_eq!(kept.unwrap().len(), 1);

    // One that was off comes back off.
    for body in [
        json!({"id":"reader","enabled":false}),
        json!({"id":"reader","deleted":true}),
        json!({"id":"reader","deleted":false}),
    ] {
        st.control("extensions", body).unwrap();
    }
    let reader = entry(&st.capabilities().unwrap(), "reader");
    assert_eq!(reader["enabled"], false);
    assert!(reader.get("deleted").is_none());
}

/// Archiving the only document of a channel from the settings file used to leave
/// a row without a name or a place to go.
#[test]
fn an_archived_document_of_a_registered_channel_is_a_deleted_channel() {
    let (_tmp, mut st) = fixture();
    let mut made = vec![];
    for title in ["One", "Two", "Three"] {
        let space = st
            .create_space(&json!({"title":title,"html":"<p>Hi</p>"}), true)
            .unwrap();
        made.push(s(&space["id"]).to_owned());
    }
    st.c.extensions = vec![
        json!({"id":"solo","name":"Solo","spaces":[made[0]],"enabled":true}),
        json!({"id":"pair","name":"Pair","spaces":[made[1],made[2]],"enabled":true}),
    ];
    for id in [&made[0], &made[1]] {
        st.edit_space(id, "archive", &json!({"revision":1}), false, false)
            .unwrap();
    }
    let caps = st.capabilities().unwrap();
    let solo = entry(&caps, "solo");
    assert_eq!(solo["deleted"], true);
    assert_eq!(solo["surfaces"][0]["title"], "One");
    // The other document of a pair stays, and the archived one is listed alone.
    let pair = entry(&caps, "pair");
    assert_eq!(pair["enabled"], true);
    assert_eq!(items(&pair["surfaces"]).len(), 1);
    assert_eq!(entry(&caps, &made[1])["deleted"], true);

    st.control("extensions", json!({"id":"solo","deleted":false}))
        .unwrap();
    st.control("extensions", json!({"id":made[1],"deleted":false}))
        .unwrap();
    let caps = st.capabilities().unwrap();
    assert!(entry(&caps, "solo").get("deleted").is_none());
    assert_eq!(items(&entry(&caps, "pair")["surfaces"]).len(), 2);
}

#[test]
fn the_first_order_starts_from_the_places_before_the_update() {
    let (_tmp, mut st) = fixture();
    let pinned = st
        .create_space(&json!({"title":"Pinned","html":"<p>Hi</p>"}), true)
        .unwrap();
    let pinned = s(&pinned["id"]);
    st.edit_space(
        pinned,
        "place",
        &json!({"revision":1,"placement":"pinned","schedule":null}),
        false,
        false,
    )
    .unwrap();
    st.c.extensions = vec![
        json!({"id":"a","channels":[{"kind":"chat","id":"room-a","title":"A"}],"enabled":true}),
        json!({"id":"b","channels":[{"kind":"chat","id":"room-b","title":"B"}],"enabled":true}),
        alerts_extension(false),
        json!({"id":"board","surfaces":[{"kind":"tasks","id":"tasks"}],"enabled":true}),
    ];
    // An order saved by an older app. It drew tasks, alerts and pinned channels first.
    let old = json!({"@order":["b","alerts","a","board",pinned]});
    let file = st.c.dir.join("extension-preferences.json");
    fs::write(&file, old.to_string()).unwrap();
    let start = ["board", "alerts", pinned, "b", "a"];
    for _ in 0..2 {
        assert_eq!(ids(&st.capabilities().unwrap()), start);
    }
    assert_eq!(read_json(file.clone()).unwrap(), old);

    // An older app orders only what it lists. The rest keeps its place, however
    // often the same order is saved.
    for _ in 0..2 {
        st.control("extensions", json!({"order":["a","b"]}))
            .unwrap();
        assert_eq!(
            ids(&st.capabilities().unwrap()),
            ["board", "alerts", pinned, "a", "b"]
        );
    }
    st.control(
        "extensions",
        json!({"order":["a","b","alerts","board",pinned]}),
    )
    .unwrap();
    assert_eq!(
        ids(&st.capabilities().unwrap()),
        ["a", "b", "alerts", "board", pinned]
    );
}

#[test]
fn a_channel_that_is_off_never_reaches_a_device_whatever_its_kind() {
    let (_tmp, mut st) = fixture();
    let room = json!({"kind":"chat","id":"inbox","title":"Inbox","notify":true});
    let posts = json!({"kind":"forum","id":"posts","title":"Posts","notify":true});
    st.c.channels.extend([room.clone(), posts.clone()]);
    st.c.extensions = vec![
        json!({"id":"reader","channels":[room],"enabled":true}),
        json!({"id":"catalog","channels":[posts],"enabled":true}),
    ];
    let config = st.c.clone();
    drop(st);
    let mut st = Store::open(config).unwrap();
    let post = st
        .command(
            true,
            "posts",
            "forum-post",
            &json!({"title":"First","text":"Hi","tags":[]}),
            vec![],
        )
        .unwrap();
    let post = s(&post["threadId"]);
    let ask = json!({"question":"pick","key":"q","options":["a","b"],"multi":false,"other":false});
    for body in [
        json!({"id":"reader","enabled":false}),
        json!({"id":"catalog","deleted":true}),
    ] {
        st.control("extensions", body).unwrap();
    }
    for room in ["inbox", post] {
        st.command(true, room, "send", &json!({"text":"hi"}), vec![])
            .unwrap();
        st.command(true, room, "ask", &ask, vec![]).unwrap();
    }
    let batch = st.deliveries(false, Some(0), true).unwrap();
    assert_eq!(batch["events"], json!([]));
    for row in items(&batch["reads"]) {
        assert_eq!(row["badgeCount"], 0, "{row}");
    }
    for body in [
        json!({"id":"reader","enabled":true}),
        json!({"id":"catalog","deleted":false}),
    ] {
        st.control("extensions", body).unwrap();
    }
    st.command(true, "inbox", "send", &json!({"text":"hi"}), vec![])
        .unwrap();
    let batch = st.deliveries(false, Some(0), true).unwrap();
    assert_eq!(items(&batch["events"]).len(), 1);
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
