use super::*;
use crate::tests::{USER, fixture, hub, req};

const SECRET: &str = "example-livekit-secret";

fn configured() -> (tempfile::TempDir, Store) {
    let (tmp, mut st) = fixture();
    let file = tmp.path().join("livekit.key");
    fs::write(&file, format!("example-key {SECRET}\n")).unwrap();
    st.c.settings = json!({"call":{"url":"wss://call.example.invalid","keyFile":file}});
    (tmp, st)
}
fn put(st: &mut Store, engine: bool, room: &str, body: V) -> Result<V> {
    st.command(engine, room, "send", &body, vec![])
}
fn code(r: Result<V>) -> u16 {
    r.unwrap_err().downcast_ref::<Failure>().unwrap().0
}
fn count(st: &Store, audience: &str) -> i64 {
    st.scalar(
        "SELECT count(*) FROM deliveries WHERE audience=?",
        [audience],
    )
    .unwrap()
}

#[tokio::test]
async fn an_app_gets_a_token_for_one_new_room_and_never_the_secret() {
    let (_tmp, st) = configured();
    let h = hub(st);
    let (status, answer) = req(&h, "call", USER, true, Some(json!({}))).await;
    assert_eq!(status, 200);
    let keys: Vec<_> = answer.as_object().unwrap().keys().collect();
    assert_eq!(keys, ["url", "token", "room"]);
    assert_eq!(answer["url"], "wss://call.example.invalid");
    assert!(!answer.to_string().contains(SECRET));

    let token = s(&answer["token"]);
    let (body, sign) = token.rsplit_once('.').unwrap();
    let key = hmac::Key::new(hmac::HMAC_SHA256, SECRET.as_bytes());
    hmac::verify(
        &key,
        body.as_bytes(),
        &URL_SAFE_NO_PAD.decode(sign).unwrap(),
    )
    .unwrap();
    let parts: Vec<V> = body
        .split('.')
        .map(|p| serde_json::from_slice(&URL_SAFE_NO_PAD.decode(p).unwrap()).unwrap())
        .collect();
    assert_eq!(parts[0], json!({"alg":"HS256","typ":"JWT"}));
    assert_eq!(parts[1]["iss"], "example-key");
    assert_eq!(n(&parts[1]["exp"]) - n(&parts[1]["nbf"]), 600);
    assert!((n(&parts[1]["nbf"]) - chrono::Utc::now().timestamp()).abs() < 5);
    let room = s(&answer["room"]);
    assert_eq!(
        parts[1]["video"],
        json!({"room":room,"roomJoin":true,"canPublish":true,"canSubscribe":true})
    );
    uuid::Uuid::parse_str(room.strip_prefix("call-").unwrap()).unwrap();
    let again = req(&h, "call", USER, true, Some(json!({}))).await.1;
    assert_ne!(again["room"], answer["room"]);
}

#[tokio::test]
async fn a_call_is_offered_only_while_its_settings_work() {
    let (tmp, st) = configured();
    let file = tmp.path().join("livekit.key");
    let h = hub(st);
    let offered = async |h: &Hub| {
        let capabilities = req(h, "capabilities", USER, true, None).await.1;
        capabilities.get("call").cloned()
    };
    assert_eq!(offered(&h).await, Some(json!(true)));
    // The file is read each time, so a new key needs no restart.
    for text in ["", "only-a-key\n", "a key and-more\n"] {
        fs::write(&file, text).unwrap();
        assert_eq!(offered(&h).await, None);
        assert_eq!(req(&h, "call", USER, true, Some(json!({}))).await.0, 404);
    }
    fs::write(&file, "new-key new-secret").unwrap();
    assert_eq!(offered(&h).await, Some(json!(true)));
    for settings in [
        json!({}),
        json!({"call":{"url":"wss://call.example.invalid"}}),
        json!({"call":{"keyFile":file}}),
        json!({"call":{"url":"https://call.example.invalid","keyFile":file}}),
    ] {
        let (_tmp, mut st) = fixture();
        st.c.settings = settings;
        let h = hub(st);
        assert_eq!(offered(&h).await, None);
        assert_eq!(req(&h, "call", USER, true, Some(json!({}))).await.0, 404);
    }
}

#[tokio::test]
async fn a_phone_is_operated_only_when_asked_for_and_only_with_calls() {
    for (settings, offered) in [
        (json!({}), None),
        (json!({"phone":true}), Some(json!(true))),
        (json!({"phone":false}), None),
        (json!({"phone":"true"}), None),
        (json!({"phone":true,"call":null}), None),
    ] {
        let (_tmp, mut st) = configured();
        for (key, value) in settings.as_object().unwrap() {
            st.c.settings[key] = value.clone();
        }
        let capabilities = req(&hub(st), "capabilities", USER, true, None).await.1;
        assert_eq!(capabilities.get("phone").cloned(), offered, "{settings}");
    }
}

#[tokio::test]
async fn only_the_owners_app_starts_a_call() {
    let (_tmp, st) = configured();
    let h = hub(st);
    for (user, app, body, code) in [
        ("foreign", true, Some(json!({})), 401),
        (USER, false, Some(json!({})), 403),
        (USER, true, None, 405),
    ] {
        assert_eq!(req(&h, "call", user, app, body).await.0, code);
    }
}

#[test]
fn a_call_is_written_down_without_waking_the_engine() {
    let (_tmp, mut st) = configured();
    // The engine is still working on what the owner wrote before the call.
    put(
        &mut st,
        false,
        "chat",
        json!({"text":"오늘 할 일 정리해 줘"}),
    )
    .unwrap();
    st.command(true, "chat", "typing-start", &json!({"maxSec":60}), vec![])
        .unwrap();
    let before = count(&st, "engine");
    let written = [
        ("engine", "통화 시작", json!({"id":"c1","kind":"start"})),
        ("owner", "내일 비 와?", json!({"id":"c1","kind":"turn"})),
        (
            "engine",
            "내일은 오후부터…",
            json!({"id":"c1","kind":"turn","interrupted":true}),
        ),
        (
            "engine",
            "통화 종료",
            json!({"id":"c1","kind":"end","seconds":252}),
        ),
    ];
    for (author, text, call) in &written {
        put(
            &mut st,
            true,
            "chat",
            json!({"text":text,"author":author,"call":call}),
        )
        .unwrap();
    }
    assert_eq!(count(&st, "engine"), before);
    let kept: Vec<_> = page(&st, "call-c1")
        .iter()
        .map(|m| {
            (
                s(&m["author"]).to_owned(),
                s(&m["text"]).to_owned(),
                m["call"].clone(),
            )
        })
        .collect();
    let written = written.map(|(author, text, call)| (author.to_owned(), text.to_owned(), call));
    assert_eq!(kept, written);
    // The chat has one message, which opens the call.
    let chat = page(&st, "chat");
    assert_eq!(chat.len(), 2, "{chat:?}");
    assert_eq!(chat[1]["text"], "전화로 이야기했어요.");
    assert_eq!(
        chat[1]["works"],
        json!([{"id":"call-c1","title":"통화 · 4분 12초"}])
    );
    let threads = st.directory(false).unwrap()["threads"].clone();
    assert_eq!(threads[0]["title"], "통화 · 4분 12초");
    assert_eq!(
        (&threads[0]["state"], &threads[0]["input"]),
        (&json!("done"), &json!(false))
    );
    assert!(st.rooms().unwrap().iter().all(|r| r["id"] != "call-c1"));

    // The owner hears it in the call, so no notification tells it again.
    let phone = |st: &mut Store| st.deliveries(false, Some(0), true).unwrap()["events"].clone();
    assert_eq!(items(&phone(&mut st)).len(), 0);
    put(
        &mut st,
        true,
        "chat",
        json!({"text":"맡기신 일이 끝났어요.","call":{"id":"c1","kind":"turn"}}),
    )
    .unwrap();
    let late = items(&phone(&mut st)).last().unwrap().clone();
    assert_eq!(
        (s(&late["preview"]), &late["channelId"]),
        ("맡기신 일이 끝났어요.", &json!("call-c1"))
    );
    // The chat still shows that its own answer is coming.
    assert_eq!(st.rooms().unwrap()[0]["typing"], true);
}

#[test]
fn only_a_result_after_the_call_rings_the_phone() {
    let (_tmp, mut st) = configured();
    let turn = json!({"id":"c1","kind":"turn"});
    let end = json!({"id":"c1","kind":"end","seconds":3});
    assert!(!st.call_rings(&turn).unwrap());
    put(
        &mut st,
        true,
        "chat",
        json!({"text":"통화 종료","call":end}),
    )
    .unwrap();
    assert!(st.call_rings(&turn).unwrap());
    assert!(!st.call_rings(&end).unwrap());
    assert!(!st.call_rings(&json!({"id":"c2","kind":"turn"})).unwrap());
}

#[test]
fn a_call_opens_no_other_way_to_write_as_the_owner() {
    let (_tmp, mut st) = configured();
    let turn = json!({"id":"c1","kind":"turn"});
    let mut refused = |engine, room, body| code(put(&mut st, engine, room, body));
    let owner = json!({"text":"x","author":"owner"});
    assert_eq!(refused(true, "chat", owner), 403);
    let whole = |call: &V| json!({"text":"x","author":"owner","call":call});
    assert_eq!(refused(true, "other", whole(&turn)), 403);
    assert_eq!(refused(false, "chat", whole(&turn)), 403);
    assert_eq!(
        refused(
            true,
            "chat",
            json!({"text":"x","author":"someone","call":turn})
        ),
        403
    );
    for call in [
        json!(null),
        json!({}),
        json!({"id":"c1"}),
        json!({"id":"","kind":"turn"}),
        json!({"id":"c1","kind":"other"}),
        json!({"id":"c1","kind":"turn","more":1}),
        json!({"id":"c1","kind":"turn","seconds":1}),
        json!({"id":"c1","kind":"end","seconds":-1}),
        json!({"id":"c1","kind":"end","interrupted":true}),
        json!({"id":"c1","kind":"turn","interrupted":"yes"}),
    ] {
        assert_eq!(refused(true, "chat", whole(&call)), 400, "{call}");
    }
}

/// The oldest first.
fn page(st: &Store, room: &str) -> Vec<V> {
    let page = st.page(room, i64::MAX >> 11).unwrap();
    items(&page["messages"]).iter().rev().cloned().collect()
}

#[test]
fn nobody_writes_in_a_call_and_the_owner_ends_it_from_there() {
    let (_tmp, mut st) = configured();
    let start = json!({"text":"통화 시작","call":{"id":"call-1","kind":"start"}});
    put(&mut st, true, "chat", start).unwrap();
    for engine in [true, false] {
        let body = json!({"text":"x"});
        assert_eq!(code(put(&mut st, engine, "call-1", body)), 403);
    }
    let state = |st: &Store| st.directory(false).unwrap()["threads"][0]["state"].clone();
    assert_eq!(state(&st), "working");
    let mut agent = st.calls.open("call-1");
    st.command(false, "call-1", "stop", &json!({}), vec![])
        .unwrap();
    assert_eq!(agent.try_recv().unwrap()["type"], "replaced");
    assert_eq!(state(&st), "working");
    // Its agent is gone.
    drop(agent);
    st.command(false, "call-1", "stop", &json!({}), vec![])
        .unwrap();
    assert_eq!(state(&st), "done");
}

#[test]
fn a_call_of_before_moves_out_of_the_chat() {
    let (_tmp, st) = configured();
    let before = page(&st, "chat").len();
    for (n, (author, kind)) in [("engine", "start"), ("owner", "turn"), ("engine", "end")]
        .into_iter()
        .enumerate()
    {
        let id = format!("old{n}");
        let mut m = json!({"id":id,"channelId":"chat","author":author,"timestamp":now(),"text":kind,"call":{"id":"call-9","kind":kind}});
        if kind == "end" {
            m["call"]["seconds"] = json!(45);
        }
        st.execute_insert(&id, "chat", &m).unwrap();
    }
    for _ in 0..2 {
        st.calls_apart().unwrap();
        let chat = page(&st, "chat");
        assert_eq!(chat.len(), before + 1);
        let last = chat.last().unwrap();
        assert!(last["call"].is_null());
        assert_eq!(
            last["works"],
            json!([{"id":"call-9","title":"통화 · 45초"}])
        );
        assert_eq!(page(&st, "call-9").len(), 2);
    }
}
