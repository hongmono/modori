//! The settings of the app, told by each device and changed by words.
use super::*;
use crate::assistant;

const PHONE: &str = "00000000-0000-4000-8000-000000000001";
const MAC: &str = "00000000-0000-4000-8000-000000000002";
const NEW: &str = "00000000-0000-4000-8000-000000000003";

fn switch(id: &str, name: &str, value: bool) -> V {
    json!({"id":id,"name":name,"group":"진동","value":value,
        "options":[{"value":true,"label":"켬"},{"value":false,"label":"끔"}]})
}
fn font(value: i64) -> V {
    json!({"id":"fontPercent","name":"글자 크기","group":"모양","each":true,"value":value,"options":[
        {"value":90,"label":"90%"},{"value":100,"label":"100%"},{"value":120,"label":"120%"}]})
}
fn own(mut v: V) -> V {
    v["own"] = json!(true);
    v
}
fn tell(st: &Store, id: &str, name: &str, list: V, set: V) -> V {
    let node = format!("node-{name}");
    st.settings_device(
        &json!({"device":id,"name":name,"list":list,"set":set}),
        Some(node),
    )
    .unwrap()["values"]
        .clone()
}
fn both(st: &Store) {
    tell(
        st,
        PHONE,
        "iPhone",
        json!([switch("hapticTap", "버튼 진동", true), font(100)]),
        json!({}),
    );
    tell(st, MAC, "Mac", json!([font(100)]), json!({}));
}
fn store() -> (tempfile::TempDir, Hub) {
    let (tmp, mut st) = fixture();
    st.c.settings = json!({"assistant":true});
    both(&st);
    st.setting_spoke(Some("node-iPhone")).unwrap();
    (tmp, hub(st))
}
fn turn(h: &Hub, event: V) -> String {
    h.turns.end("chat");
    let key = h.turns.key("chat");
    h.turns.add("chat", &event);
    key
}
async fn call(h: &Hub, key: &str, tool: &str, arguments: V) -> Result<V, u16> {
    assistant::tool(h, &json!({"key":key,"tool":tool,"arguments":arguments}))
        .await
        .map_err(|e| e.downcast_ref::<Failure>().map_or(500, |f| f.0))
}
fn owner() -> V {
    json!({"kind":"message","id":"m1"})
}
fn last(h: &Hub) -> V {
    let page = h.store.lock().unwrap().page("chat", 1_000_000).unwrap();
    page["messages"][0].clone()
}
fn undo(h: &Hub) {
    let id = s(&last(h)["id"]).to_owned();
    let mut st = h.store.lock().unwrap();
    let b = json!({"messageId":id,"indices":[0]});
    st.command(false, "chat", "answer", &b, vec![]).unwrap();
    st.apply_later().unwrap();
}
fn values(h: &Hub, id: &str, name: &str, list: V) -> V {
    tell(&h.store.lock().unwrap(), id, name, list, json!({}))
}

#[tokio::test]
async fn a_word_changes_a_setting_everywhere_and_a_button_takes_it_back() {
    let (_tmp, h) = store();
    let key = turn(&h, owner());
    let list = call(&h, &key, "setting_list", json!({})).await.unwrap();
    assert_eq!(list["thisDevice"], "iPhone");
    assert_eq!(list["settings"][0]["value"], true);
    assert_eq!(list["settings"][0]["onlyOn"], json!(["iPhone"]));

    let before = h.store.lock().unwrap().setting_revision().unwrap();
    // Models write a switch in more than one way.
    let off = json!({"changes":[{"id":"hapticTap","value":"false"}]});
    call(&h, &key, "setting_change", off.clone()).await.unwrap();
    assert_eq!(last(&h)["text"], "버튼 진동: 켬 → 끔 (iPhone)");
    let mine = json!([switch("hapticTap", "버튼 진동", true), font(100)]);
    assert_eq!(
        values(&h, PHONE, "iPhone", mine.clone()),
        json!({"hapticTap":false})
    );
    assert!(h.store.lock().unwrap().setting_revision().unwrap() > before);
    let seen = last(&h)["id"].clone();
    // The same again changes nothing and says nothing.
    let again = call(&h, &key, "setting_change", off).await.unwrap();
    assert_eq!(again["changed"], json!([]));
    assert_eq!(last(&h)["id"], seen);

    undo(&h);
    assert_eq!(last(&h)["answer"], "되돌렸어요");
    assert_eq!(values(&h, PHONE, "iPhone", mine), json!({"hapticTap":true}));
}

#[tokio::test]
async fn some_settings_belong_to_the_device_that_was_spoken_from() {
    let (_tmp, h) = store();
    let key = turn(&h, owner());
    let big = json!({"changes":[{"id":"fontPercent","value":120}]});
    call(&h, &key, "setting_change", big).await.unwrap();
    assert_eq!(last(&h)["text"], "글자 크기: 100% → 120% (iPhone)");
    let list = json!([font(100)]);
    assert_eq!(values(&h, MAC, "Mac", list.clone()), json!({}));

    let mac = json!({"changes":[{"id":"fontPercent","value":90}],"on":"mac"});
    call(&h, &key, "setting_change", mac).await.unwrap();
    assert_eq!(values(&h, MAC, "Mac", list.clone())["fontPercent"], 90);
    let all = json!({"changes":[{"id":"fontPercent","value":100}],"on":"all"});
    call(&h, &key, "setting_change", all).await.unwrap();
    assert_eq!(last(&h)["text"], "글자 크기: 100% (모든 기기)");
    assert_eq!(values(&h, MAC, "Mac", list.clone())["fontPercent"], 100);
    // Each device gets its own back.
    undo(&h);
    assert_eq!(values(&h, MAC, "Mac", list.clone())["fontPercent"], 90);
    assert_eq!(values(&h, PHONE, "iPhone", list)["fontPercent"], 120);
}

#[tokio::test]
async fn only_the_owner_changes_settings() {
    let (_tmp, h) = store();
    let off = json!({"changes":[{"id":"hapticTap","value":false}]});
    let outside = turn(&h, json!({"kind":"program","id":"p"}));
    let refused = call(&h, &outside, "setting_change", off.clone()).await;
    assert_eq!(refused.unwrap_err(), 403);
    let planned = turn(&h, json!({"kind":"schedule","id":"s"}));
    call(&h, &planned, "setting_change", off).await.unwrap();

    let key = turn(&h, owner());
    for wrong in [
        json!({"changes":[{"id":"hapticTap","value":"loud"}]}),
        json!({"changes":[{"id":"serverUrl","value":"x"}]}),
        json!({"changes":[{"id":"hapticTap","value":true}],"on":"Mac"}),
        json!({"changes":[]}),
    ] {
        let r = call(&h, &key, "setting_change", wrong).await;
        assert_eq!(r.unwrap_err(), 400);
    }
}

#[tokio::test]
async fn the_assistant_itself_is_set_the_same_way() {
    let (_tmp, h) = store();
    let key = turn(&h, owner());
    let v = json!({"changes":[{"id":"assistant.receiptIcon","value":"하트"},{"id":"assistant.tone","value":"짧게"}]});
    call(&h, &key, "setting_change", v).await.unwrap();
    let profile = || h.store.lock().unwrap().c.profile.clone();
    assert_eq!(profile().receipt_icon, "heart");
    assert_eq!(profile().tone, "짧게");
    assert!(s(&last(&h)["text"]).contains("전달 표시: 발바닥 → 하트"));
    undo(&h);
    assert_eq!(profile().receipt_icon, "paw");
    assert_eq!(profile().tone, "");
}

#[test]
fn what_a_device_had_before_stays() {
    let (_tmp, st) = fixture();
    let tap = |on| own(switch("hapticTap", "버튼 진동", on));
    // The first one speaks for all, another one that differs keeps its own.
    assert_eq!(
        tell(&st, PHONE, "iPhone", json!([tap(false)]), json!({}))["hapticTap"],
        false
    );
    assert_eq!(
        tell(&st, MAC, "Mac", json!([tap(true)]), json!({}))["hapticTap"],
        true
    );
    assert_eq!(
        tell(
            &st,
            NEW,
            "iPad",
            json!([switch("hapticTap", "버튼 진동", true)]),
            json!({})
        )["hapticTap"],
        false
    );
    // What is changed by hand goes where that device has its value from.
    tell(
        &st,
        NEW,
        "iPad",
        json!([tap(true)]),
        json!({"hapticTap":true}),
    );
    assert_eq!(
        tell(&st, PHONE, "iPhone", json!([tap(false)]), json!({}))["hapticTap"],
        true
    );
    // It is not read again as something the owner had before.
    assert_eq!(
        tell(&st, PHONE, "iPhone", json!([tap(false)]), json!({}))["hapticTap"],
        true
    );
}

#[test]
fn an_app_that_was_installed_again_finds_its_settings() {
    let (_tmp, st) = fixture();
    tell(
        &st,
        PHONE,
        "iPhone",
        json!([font(100)]),
        json!({"fontPercent":120}),
    );
    let v = tell(&st, NEW, "iPhone", json!([font(100)]), json!({}));
    assert_eq!(v["fontPercent"], 120);
    let n = st
        .scalar("SELECT count(*) FROM setting_devices", [])
        .unwrap();
    assert_eq!(n, 1);
}

#[test]
fn a_broken_list_is_refused() {
    let (_tmp, st) = fixture();
    for list in [
        json!([{"id":"a b","name":"x","group":"g","value":1,"options":[{"value":1,"label":"1"},{"value":2,"label":"2"}]}]),
        json!([{"id":"a","name":"x","group":"g","value":3,"options":[{"value":1,"label":"1"},{"value":2,"label":"2"}]}]),
        json!([font(100), font(100)]),
        json!({}),
    ] {
        let b = json!({"device":PHONE,"name":"iPhone","list":list});
        assert!(st.settings_device(&b, None).is_err());
    }
}

#[tokio::test]
async fn an_answer_with_nothing_to_say_is_never_shown_as_it_is() {
    let (_tmp, h) = store();
    let write = |id: &str| {
        let b = json!({"clientRequestId":id,"text":"버튼 진동 꺼 줘"});
        let mut st = h.store.lock().unwrap();
        st.command(false, "chat", "send", &b, vec![]).unwrap();
        let page = st.page("chat", 1_000_000).unwrap();
        page["messages"][0]["id"].clone()
    };
    let end = async |id: V| {
        let answer = engine::Answer {
            text: "{\"action\":\"none\"}".into(),
            ..Default::default()
        };
        let event = json!({"kind":"message","id":id,"channelId":"chat"});
        engine::deliver(&h, "Claude Code", &event, answer, &mut vec![]).await;
        s(&last(&h)["text"]).to_owned()
    };
    let first = write("00000000-0000-4000-8000-0000000000a1");
    let key = turn(&h, owner());
    let off = json!({"changes":[{"id":"hapticTap","value":false}]});
    call(&h, &key, "setting_change", off).await.unwrap();
    assert_eq!(end(first).await, "버튼 진동: 켬 → 끔 (iPhone)");
    let second = write("00000000-0000-4000-8000-0000000000a2");
    assert_eq!(end(second).await, "버튼 진동 꺼 줘");
}
