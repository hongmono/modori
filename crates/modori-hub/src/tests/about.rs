use super::*;
use crate::knowledge::Asked;

fn act(st: &Store, b: V) {
    st.change_about(&b).unwrap();
}
fn tool(st: &Store, told: bool, name: &str, b: V) -> V {
    let asked = Asked {
        told,
        messages: vec![],
    };
    st.knowledge(name, &b, &asked).unwrap()
}
fn find<'a>(list: &'a V, key: &str, value: &str) -> &'a V {
    items(list).iter().find(|r| r[key] == value).unwrap()
}

#[tokio::test]
async fn the_owner_sees_and_changes_what_is_known() {
    let (_tmp, mut st) = fixture();
    let message = send(&mut st, false, "나 요리사야. 전화는 02-000-0000");
    let asked = Asked {
        told: true,
        messages: vec![message],
    };
    let me = json!({"name":"me","facts":[{"field":"job","value":"요리사"},{"field":"phone","value":"02-000-0000"},
        {"field":"birthday","value":"--03-04"}]});
    st.knowledge("person_save", &me, &asked).unwrap();
    tool(
        &st,
        true,
        "person_save",
        json!({"name":"한별","relation":"동생"}),
    );
    tool(
        &st,
        false,
        "person_save",
        json!({"name":"me","facts":[{"field":"job","value":"화가"}]}),
    );
    tool(
        &st,
        false,
        "memory_save",
        json!({"text":"사용자는 등산을 좋아하는 것 같다."}),
    );
    tool(
        &st,
        true,
        "memory_save",
        json!({"text":"사용자는 바다를 좋아한다."}),
    );
    let v = st.about(&V::Null).unwrap();
    let facts = &v["me"]["facts"];
    assert_eq!(items(facts).len(), 3);
    assert_eq!(find(facts, "field", "phone")["private"], true);
    assert_eq!(find(facts, "field", "job")["at"]["room"], "chat");
    assert_eq!(v["people"][0]["relation"], "동생");
    assert_eq!(items(&v["waiting"]).len(), 2);
    assert_eq!(v["kinds"], json!({"note":1}));
    assert!(items(&v["memories"]).is_empty());
    assert_eq!(st.capabilities().unwrap()["knowledge"]["waiting"], 2);

    // Confirming a guess ends the value it contradicts.
    let guess = find(&v["waiting"], "field", "job")["id"].clone();
    act(&st, json!({"action":"confirm","id":guess}));
    let guess = find(&v["waiting"], "text", "사용자는 등산을 좋아하는 것 같다.")["id"].clone();
    act(
        &st,
        json!({"action":"correct","id":guess,"value":"사용자는 등산을 좋아한다."}),
    );
    let notes = || st.about(&json!({"kind":"note"})).unwrap();
    let v = st.about(&V::Null).unwrap();
    assert!(items(&v["waiting"]).is_empty());
    let facts = &v["me"]["facts"];
    assert!(find(facts, "value", "화가")["until"].is_null());
    assert!(find(facts, "value", "요리사")["until"].is_string());
    let found = st.about(&json!({"q":"등산"})).unwrap();
    assert_eq!(
        found["memories"][0]["text"], "사용자는 등산을 좋아한다.",
        "a correction is searchable"
    );

    // A corrected memory of the past stays in the past.
    let sea = find(&notes()["memories"], "text", "사용자는 바다를 좋아한다.")["id"].clone();
    act(&st, json!({"action":"end","id":sea}));
    act(
        &st,
        json!({"action":"correct","id":sea,"value":"사용자는 바다를 좋아했다."}),
    );
    let past = notes();
    assert!(find(&past["memories"], "text", "사용자는 바다를 좋아했다.")["until"].is_string());

    // The app hears of a new guess, and of nothing else once it offers the screen.
    let heard = |b: V, told: bool| {
        let last = st
            .scalar("SELECT coalesce(max(id),0) FROM events", [])
            .unwrap();
        st.counting(|| Ok(tool(&st, told, "memory_save", b)))
            .unwrap();
        st.events(last).unwrap().len()
    };
    assert_eq!(heard(json!({"text":"사용자는 차를 마신다."}), true), 0);
    assert_eq!(
        heard(json!({"text":"사용자는 산을 좋아하는 것 같다."}), false),
        1
    );
    let guess = st.about(&V::Null).unwrap()["waiting"][0]["id"].clone();
    act(&st, json!({"action":"delete","id":guess}));

    // Adding, correcting, ending and deleting.
    let han = v["people"][0]["id"].clone();
    act(
        &st,
        json!({"action":"add","person":han,"field":"allergy","value":"땅콩"}),
    );
    act(
        &st,
        json!({"action":"correct","id":han,"value":"한별이","relation":"막냇동생"}),
    );
    let v = st.about(&V::Null).unwrap();
    let person = &v["people"][0];
    assert_eq!(
        (&person["name"], &person["relation"]),
        (&json!("한별이"), &json!("막냇동생"))
    );
    let id = person["facts"][0]["id"].clone();
    act(&st, json!({"action":"delete","id":id}));
    act(&st, json!({"action":"delete","id":han}));
    let bad = json!({"action":"add","person":"owner","field":"note","value":"비밀번호는 abcd1234"});
    assert!(st.change_about(&bad).is_err());
    let bad = json!({"action":"add","person":"p_none","field":"note","value":"x"});
    assert!(st.change_about(&bad).is_err());
    let bad = json!({"action":"delete","id":"owner"});
    assert!(st.change_about(&bad).is_err());
    let v = st.about(&V::Null).unwrap();
    assert!(items(&v["people"]).is_empty());
    assert_eq!(
        st.scalar(
            "SELECT count(*) FROM knowledge_log WHERE before LIKE '%땅콩%'",
            []
        )
        .unwrap(),
        0
    );

    // Pages of memories, and only the app may read or change them.
    for i in 0..130 {
        tool(
            &st,
            true,
            "memory_save",
            json!({"text":format!("기록 {i}번")}),
        );
    }
    tool(
        &st,
        true,
        "memory_save",
        json!({"text":"산에 다녀왔다.","kind":"event","happened":"2020-05-05"}),
    );
    let first = notes();
    assert_eq!(items(&first["memories"]).len(), 100);
    assert_eq!(first["memories"][0]["text"], "기록 129번");
    let more = first["more"].to_string();
    let rest = st.about(&json!({"kind":"note","skip":more})).unwrap();
    assert_eq!(items(&rest["memories"]).len(), 33);
    assert!(rest["more"].is_null());
    assert_eq!(
        st.about(&V::Null).unwrap()["kinds"],
        json!({"note":133,"event":1})
    );
    let events = st.about(&json!({"kind":"event"})).unwrap();
    assert_eq!(events["memories"][0]["happened"], "2020-05-05");
    let h = hub(st);
    let before = h.turns.changes();
    let add = json!({"action":"add","person":"owner","field":"likes","value":"바다"});
    assert_eq!(
        req(&h, "knowledge", USER, false, Some(add.clone())).await.0,
        403
    );
    assert_eq!(req(&h, "knowledge", USER, true, Some(add)).await.0, 200);
    assert_eq!(h.turns.changes(), before + 1);
    assert_eq!(req(&h, "knowledge", USER, false, None).await.0, 200);
}

#[test]
fn a_new_hub_offers_neither_screen_until_it_has_something_on_it() {
    let (_tmp, mut st) = fixture();
    st.c.settings = json!({"assistant":true});
    let caps = st.capabilities().unwrap();
    assert_eq!(
        (&caps["knowledge"], &caps["commitments"]),
        (&V::Null, &V::Null)
    );
    let last = st
        .scalar("SELECT coalesce(max(id),0) FROM events", [])
        .unwrap();
    st.counting(|| {
        Ok(tool(
            &st,
            true,
            "memory_save",
            json!({"text":"사용자는 차를 마신다."}),
        ))
    })
    .unwrap();
    assert_eq!(
        st.events(last).unwrap().len(),
        1,
        "the app hears of the first"
    );
    assert_eq!(st.capabilities().unwrap()["knowledge"]["waiting"], 0);
}

#[test]
fn menu_buttons_come_from_a_file_and_name_what_is_wrong() {
    let (_tmp, mut st) = fixture();
    let shown = |st: &mut Store| st.capabilities().unwrap()["buttons"].clone();
    assert_eq!(shown(&mut st), json!([]));
    let put = |st: &Store, name: &str, text: &str| {
        let file = st.c.workspace().join(name);
        fs::create_dir_all(file.parent().unwrap()).unwrap();
        fs::write(file, text).unwrap();
    };
    put(
        &st,
        "screens/ledger.json",
        include_str!("../../../../hub/examples/ledger.json"),
    );
    st.poll_screens().unwrap();
    let last = st
        .scalar("SELECT coalesce(max(id),0) FROM events", [])
        .unwrap();
    put(
        &st,
        "buttons.json",
        r#"["usage",{"id":"ledger","icon":"payments"},"usage","nothing",{"id":"hub","url":"x"}]"#,
    );
    st.poll_screens().unwrap();
    assert_eq!(st.events(last).unwrap().len(), 1);
    assert_eq!(
        shown(&mut st),
        json!([{"id":"usage"},{"id":"ledger","title":"가계부","icon":"payments"}])
    );
    let wrong = buttons::load(&st.c).1;
    assert_eq!(wrong.len(), 3, "{wrong:?}");
    put(&st, "buttons.json", "{");
    assert_eq!(shown(&mut st), json!([]));
    assert_eq!(buttons::load(&st.c).1.len(), 1);
}
