use super::*;
use crate::widgets::ACTION_MS;

const LIGHTS: &str = include_str!("../../../../hub/examples/widget-lights.json");
const SCHEDULE: &str = include_str!("../../../../hub/examples/widget-schedule.json");

fn lights(st: &mut Store) -> (String, String) {
    let home = json!({"home":{"secret":"private","devices":[
        {"key":"kitchen","state":"on","available":true},{"key":"lamp","state":"off","available":true}]},
        "commands":{"lamp":{"id":"old","action":"off","value":3}},"done":{"lamp":"old"},"errors":{}});
    let space = st
        .create_space(&json!({"title":"Home","html":"<p>x</p>","data":home}), true)
        .unwrap();
    let mut doc: V = serde_json::from_str(LIGHTS).unwrap();
    doc["source"] = space["id"].clone();
    let widget = st.widget_create(&doc).unwrap();
    (s(&space["id"]).into(), s(&widget["id"]).into())
}
fn save(st: &mut Store, space: &str, patch: V) {
    let d = st.show(space, &V::Null, true).unwrap();
    st.edit_space(
        space,
        "data",
        &json!({"revision":d["revision"],"contentVersion":d["contentVersion"],"patch":patch}),
        true,
        false,
    )
    .unwrap();
}
fn control(st: &mut Store, id: &str) -> V {
    let feed = st.widget_feed(false).unwrap();
    items(&feed["widgets"][0]["components"])
        .iter()
        .find(|c| c["id"] == id)
        .unwrap()
        .clone()
}
fn command(st: &mut Store, space: &str) -> V {
    st.show(space, &V::Null, true).unwrap()["data"]["commands"]["lamp"].clone()
}
/// Moves the request into the past instead of waiting.
fn age(st: &Store, id: &str, by: i64) {
    st.execute("UPDATE spaces SET data=json_set(data,'$.requests.lamp.at',json_extract(data,'$.requests.lamp.at')-?) WHERE id=?", params![by, id]).unwrap();
}
fn code(r: Result<V>) -> u16 {
    r.unwrap_err().downcast_ref::<Failure>().unwrap().0
}

#[test]
fn a_widget_is_not_a_channel_and_sends_only_bound_values() {
    let (_tmp, mut st) = fixture();
    let before = st.spaces(false).unwrap().len();
    let (space, id) = lights(&mut st);
    assert_eq!(st.spaces(false).unwrap().len(), before + 1);
    assert!(!st.capabilities().unwrap().to_string().contains(&id));
    assert!(!st.directory(true).unwrap().to_string().contains(&id));
    let feed = st.widget_feed(false).unwrap();
    for hidden in ["private", "commands", "entity", &space] {
        assert!(!feed.to_string().contains(hidden), "{hidden}");
    }
    assert_eq!(control(&mut st, "living")["value"], false);
    assert_eq!(control(&mut st, "kitchen")["value"], true);
    let shown = st.widget_show(&id).unwrap();
    st.widget_edit(&id, "archive", &json!({"revision":shown["revision"]}))
        .unwrap();
    assert!(!st.spaces(true).unwrap().iter().any(|v| v["id"] == id));
    assert_eq!(
        st.widget_feed(false).unwrap()["widgets"]
            .as_array()
            .unwrap()
            .len(),
        0
    );
    let old = st.widget_index(true).unwrap();
    st.widget_edit(
        &id,
        "restore",
        &json!({"revision":old["widgets"][0]["revision"]}),
    )
    .unwrap();
    // A deleted source keeps the widget and marks it old.
    let d = st.show(&space, &V::Null, true).unwrap();
    st.edit_space(
        &space,
        "archive",
        &json!({"revision":d["revision"]}),
        true,
        false,
    )
    .unwrap();
    assert_eq!(st.widget_feed(false).unwrap()["widgets"][0]["stale"], true);
}

#[test]
fn a_tap_stays_pending_until_the_real_state_changes() {
    let (_tmp, mut st) = fixture();
    let (space, id) = lights(&mut st);
    st.widget_action(&id, &json!({"action":"living-on"}))
        .unwrap();
    let sent = command(&mut st, &space);
    assert_eq!(sent["action"], "on");
    assert!(sent["value"].is_null(), "previous fields must not remain");
    assert_eq!(control(&mut st, "living")["state"], "pending");
    assert_eq!(control(&mut st, "living")["value"], false);
    assert_eq!(control(&mut st, "kitchen")["state"], "idle");
    assert_eq!(
        code(st.widget_action(&id, &json!({"action":"living-off"}))),
        409
    );
    save(&mut st, &space, json!({"done":{"lamp":sent["id"]}}));
    assert_eq!(control(&mut st, "living")["state"], "pending");
    save(
        &mut st,
        &space,
        json!({"home":{"devices":[{"key":"lamp","state":"on","available":true}]}}),
    );
    let done = control(&mut st, "living");
    assert_eq!(
        (&done["state"], &done["value"]),
        (&json!("idle"), &json!(true))
    );
}

#[test]
fn failures_return_to_the_old_state_and_late_commands_are_withdrawn() {
    let (_tmp, mut st) = fixture();
    let (space, id) = lights(&mut st);
    st.widget_action(&id, &json!({"action":"living-on"}))
        .unwrap();
    let sent = command(&mut st, &space);
    save(
        &mut st,
        &space,
        json!({"done":{"lamp":sent["id"]},"errors":{"lamp":"응답 없음"}}),
    );
    let failed = control(&mut st, "living");
    assert_eq!(
        (&failed["state"], &failed["value"]),
        (&json!("failed"), &json!(false))
    );
    save(&mut st, &space, json!({"errors":{"lamp":null}}));
    st.widget_action(&id, &json!({"action":"living-on"}))
        .unwrap();
    assert!(command(&mut st, &space)["id"].is_string());
    age(&st, &id, ACTION_MS);
    assert_eq!(control(&mut st, "living")["state"], "failed");
    assert!(command(&mut st, &space).is_null());
    age(&st, &id, ACTION_MS * 10);
    assert_eq!(control(&mut st, "living")["state"], "idle");
    save(
        &mut st,
        &space,
        json!({"home":{"devices":[{"key":"lamp","state":"unavailable","available":false}]}}),
    );
    assert_eq!(control(&mut st, "living")["enabled"], false);
    assert_eq!(
        code(st.widget_action(&id, &json!({"action":"living-on"}))),
        409
    );
}

#[test]
fn definitions_and_data_are_checked() {
    let (_tmp, mut st) = fixture();
    let good: V = serde_json::from_str(SCHEDULE).unwrap();
    let w = st.widget_create(&good).unwrap();
    let id = s(&w["id"]).to_owned();
    let mut patch = json!({"revision":1,"contentVersion":0,"patch":{"events":[{"title":"new","start":"2026-01-05T15:00:00+09:00","note":"x"}]}});
    let next = st.widget_edit(&id, "data", &patch).unwrap();
    assert_eq!(next["preview"][2]["items"][0]["title"], "new");
    assert!(next["preview"][2]["items"][0].get("note").is_none());
    assert_eq!(code(st.widget_edit(&id, "data", &patch)), 409);
    patch["contentVersion"] = json!(1);
    patch["patch"] = json!({"big":"x".repeat(70000)});
    assert_eq!(code(st.widget_edit(&id, "data", &patch)), 400);
    let mut edit = good.clone();
    remove(&mut edit, "data");
    edit["title"] = json!("Today");
    edit["revision"] = json!(1);
    let next = st.widget_edit(&id, "set", &edit).unwrap();
    assert_eq!(next["data"]["events"][0]["title"], "new");
    assert_eq!(code(st.widget_edit(&id, "set", &edit)), 409);

    let lights: V = serde_json::from_str(LIGHTS).unwrap();
    assert_eq!(code(st.widget_create(&lights)), 400, "unknown source");
    let mut own = lights.clone();
    remove(&mut own, "source");
    st.widget_create(&own).unwrap();
    for (path, value) in [
        ("/components/1/component", json!("WebView")),
        ("/components/1/text", json!({"path":"home"})),
        ("/components/3/on", json!({"event":{"name":"unlisted"}})),
        ("/components/2/children", json!(["living"])),
        ("/components/2/children", json!(["living", "root"])),
        ("/actions/living-on/type", json!("shell")),
        ("/actions/living-on/values", json!({"id":"mine"})),
        ("/actions/living-on/key", json!("__proto__")),
    ] {
        let mut bad = own.clone();
        *bad.pointer_mut(path).unwrap() = value;
        assert_eq!(code(st.widget_create(&bad)), 400, "{path}");
    }
}

#[tokio::test]
async fn the_app_can_only_read_and_name_an_action() {
    let (_tmp, mut st) = fixture();
    let (space, id) = lights(&mut st);
    let h = hub(st);
    assert_eq!(req(&h, "widgets", "foreign", true, None).await.0, 401);
    let tap = format!("widgets/{id}/actions");
    let on = json!({"action":"living-on"});
    assert_eq!(req(&h, &tap, USER, false, Some(on.clone())).await.0, 403);
    for body in [
        json!({"action":"x"}),
        json!({"action":"living-on","values":{"action":"off"}}),
    ] {
        assert_eq!(req(&h, &tap, USER, true, Some(body)).await.0, 400);
    }
    for path in [
        "widgets".to_owned(),
        format!("widgets/{id}/set"),
        format!("widgets/{id}/data"),
        format!("widgets/{id}/archive"),
        format!("spaces/{id}/archive"),
    ] {
        let status = req(&h, &path, USER, true, Some(json!({"revision":1})))
            .await
            .0;
        assert_eq!(status, 404, "{path}");
    }
    assert_eq!(req(&h, &tap, USER, true, Some(on)).await.0, 200);
    let feed = req(&h, "widgets?refresh=1", USER, false, None).await.1;
    assert_eq!(feed["refreshing"], true);
    assert_eq!(
        req(&h, "widgets?refresh=1", USER, false, None).await.1["refreshing"],
        false
    );
    let data = h
        .run(move |st| st.show(&space, &V::Null, true))
        .await
        .unwrap();
    assert!(data["data"]["requested"].is_string());
}

const ART: &str = r##"{"title":"Lamp","data":{"lamp":"on","name":"<b>&"},"style":{"background":0,"text":"light","backing":true},
    "art":[{"svg":"<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 10 10'><rect width='10' height='10' fill='{{lamp}}' stroke='{{accent}}'/><desc>{{name}}</desc></svg>",
        "alt":{"path":"/name"},"when":{"minWidth":100},"values":{"lamp":{"path":"/lamp","map":{"on":"#ff0000","*":"#333333"}},"name":{"path":"/name"}}}],
    "components":[{"id":"root","component":"Canvas","children":["a"]},{"id":"a","component":"Text","text":"hi","box":[0,50,100,50]}]}"##;

#[test]
fn a_picture_follows_the_data_and_only_the_current_one_is_served() {
    let (_tmp, mut st) = fixture();
    let doc: V = serde_json::from_str(ART).unwrap();
    let made = st.widget_create(&doc).unwrap();
    let id = s(&made["id"]);
    // The source stays out of the feed and out of the row, and returns for editing.
    assert_eq!(made["art"][0]["svg"], doc["art"][0]["svg"]);
    let feed = st.widget_feed(false).unwrap();
    assert!(!feed.to_string().contains("<svg"));
    assert!(
        !st.one("SELECT data FROM spaces WHERE id=?", [id]).unwrap()["data"]
            .to_string()
            .contains("<rect")
    );
    let art = &feed["widgets"][0]["art"][0];
    assert_eq!(art["alt"], "<b>&");
    assert_eq!(art["when"]["minWidth"], 100);
    let key = s(&art["key"]).to_owned();
    let svg = st.widget_art(id, &key).unwrap();
    let svg = s(&svg["svg"]);
    assert!(svg.contains("#ff0000") && svg.contains("{{accent}}"));
    assert!(svg.contains("&lt;b&gt;&amp;"));
    let png = st.widget_art_preview(id, &json!({})).unwrap();
    assert!(s(&png["png"]).starts_with("iVBOR"));
    st.widget_edit(
        id,
        "data",
        &json!({"revision":made["revision"],"contentVersion":made["contentVersion"],"patch":{"lamp":"off"}}),
    )
    .unwrap();
    assert_eq!(code(st.widget_art(id, &key)), 404);
    let feed = st.widget_feed(false).unwrap();
    let next = s(&feed["widgets"][0]["art"][0]["key"]).to_owned();
    assert!(
        st.widget_art(id, &next)
            .unwrap()
            .to_string()
            .contains("#333333")
    );
}

#[test]
fn pictures_and_styles_are_checked() {
    let (_tmp, st) = fixture();
    let refused = |path: &str, value: V| {
        let mut doc: V = serde_json::from_str(ART).unwrap();
        *doc.pointer_mut(path).unwrap() = value;
        assert_eq!(code(st.widget_create(&doc)), 400, "{path}");
    };
    let svg = |body: &str| {
        json!(format!(
            "<svg xmlns='http://www.w3.org/2000/svg'>{body}</svg>"
        ))
    };
    refused("/art/0/svg", svg("<script>1</script>"));
    refused(
        "/art/0/svg",
        svg("<image href='https://example.com/a.png'/>"),
    );
    refused("/art/0/svg", svg("<rect fill='{{other}}'/>"));
    refused("/art/0/svg", svg("<rect fill='{{ lamp }}'/>"));
    refused("/art/0/svg", json!("<svg"));
    refused("/art/0/when", json!({"width":3}));
    refused("/style/background", json!(101));
    refused("/style/text", json!("red"));
    refused("/components/1/box", json!([0, 60, 100, 50]));
    refused("/components/0/component", json!("Column"));
}

#[test]
fn the_owner_changes_only_the_background() {
    let (_tmp, st) = fixture();
    let id = s(&st
        .widget_create(&serde_json::from_str(SCHEDULE).unwrap())
        .unwrap()["id"])
    .to_owned();
    assert!(st.widget_style(&id, &json!({"background":"pink"})).is_err());
    assert!(
        st.widget_style(&id, &json!({"background":"paper","title":"x"}))
            .is_err()
    );
    for (choice, opacity, text) in [
        ("clear", 0, "light"),
        ("half", 80, "auto"),
        ("paper", 100, "auto"),
    ] {
        st.widget_style(&id, &json!({"background":choice})).unwrap();
        assert_eq!(
            st.widget_show(&id).unwrap()["style"],
            json!({"background":opacity,"text":text})
        );
    }
}

#[test]
fn a_chat_message_can_show_a_widget_by_its_id() {
    let (_tmp, mut st) = fixture();
    let (_, id) = lights(&mut st);
    let title = st.widget_show(&id).unwrap()["title"].clone();
    let send = |st: &mut Store, blocks: V| {
        st.command(
            true,
            "chat",
            "send",
            &json!({"text":"","blocks":blocks}),
            vec![],
        )
    };
    let sent = send(
        &mut st,
        json!([{"type":"heading","text":"새 위젯"},{"type":"widget","id":format!(" {id} ")}]),
    )
    .unwrap();
    let page = st.page("chat", 9_007_199_254_740_991).unwrap();
    let m = items(&page["messages"])
        .iter()
        .find(|m| m["id"] == sent["id"])
        .unwrap()
        .clone();
    assert_eq!(
        m["blocks"][1],
        json!({"type":"widget","id":id,"title":title})
    );
    // Apps that do not know the block and notifications read the title.
    assert_eq!(m["text"], json!(format!("새 위젯\n{}", s(&title))));
    for bad in [
        json!([{"type":"widget"}]),
        json!([{"type":"widget","id":"widget-missing"}]),
        json!([{"type":"widget","id":id,"title":"other"}]),
    ] {
        assert_eq!(code(send(&mut st, bad.clone())), 400, "{bad}");
    }
    let shown = st.widget_show(&id).unwrap();
    st.widget_edit(&id, "archive", &json!({"revision":shown["revision"]}))
        .unwrap();
    assert_eq!(code(send(&mut st, json!([{"type":"widget","id":id}]))), 400);
}

#[test]
fn a_diagram_is_checked_and_also_kept_in_words() {
    let (_tmp, mut st) = fixture();
    let mut send = |diagram: V| {
        let sent = st.command(
            true,
            "chat",
            "send",
            &json!({"text":"","blocks":[diagram]}),
            vec![],
        )?;
        let page = st.page("chat", 9_007_199_254_740_991).unwrap();
        Ok(items(&page["messages"])
            .iter()
            .find(|m| m["id"] == sent["id"])
            .unwrap()
            .clone())
    };
    let nodes = json!([{"id":"a","label":"메일"},{"id":"b","label":"규칙","note":"고름"},{"id":"c","label":"혼자"}]);
    let m = send(json!({"type":"diagram","title":"길","nodes":nodes,"edges":[
        {"from":"a","to":"b"},{"from":"b","to":"a","label":"다시"}]}))
    .unwrap();
    let words = "길\n혼자\n메일 → 규칙 (고름)\n규칙 (고름) → 메일: 다시";
    assert_eq!(m["text"], words);
    // Apps that do not know the block show this instead.
    assert_eq!(m["blocks"][0]["fallback"], words);
    assert_eq!(m["blocks"][0]["nodes"], nodes);
    assert!(send(json!({"type":"diagram","nodes":nodes})).is_ok());
    let many: Vec<_> = (0..31)
        .map(|i| json!({"id":i.to_string(),"label":"x"}))
        .collect();
    for bad in [
        json!({"type":"diagram","nodes":[]}),
        json!({"type":"diagram","nodes":many}),
        json!({"type":"diagram","nodes":[{"id":"a","label":"x"},{"id":"a","label":"y"}]}),
        json!({"type":"diagram","nodes":[{"id":"a"}]}),
        json!({"type":"diagram","nodes":nodes,"edges":{}}),
        json!({"type":"diagram","nodes":nodes,"edges":[{"from":"a","to":"a"}]}),
        json!({"type":"diagram","nodes":nodes,"edges":[{"from":"a","to":"z"}]}),
        json!({"type":"diagram","nodes":nodes,"edges":[{"from":"a","to":"b"},{"from":"a","to":"b"}]}),
        json!({"type":"diagram","nodes":nodes,"color":"red"}),
    ] {
        assert_eq!(code(send(bad.clone())), 400, "{bad}");
    }
}

#[test]
fn a_reply_to_a_widget_names_it_for_the_engine() {
    let (_tmp, mut st) = fixture();
    let (_, id) = lights(&mut st);
    let shown = st
        .command(
            true,
            "chat",
            "send",
            &json!({"text":"","blocks":[{"type":"widget","id":id}]}),
            vec![],
        )
        .unwrap();
    st.command(
        false,
        "chat",
        "send",
        &json!({"text":"버튼을 더 크게","replyTo":shown["id"]}),
        vec![],
    )
    .unwrap();
    let d = st.deliveries(true, Some(0), false).unwrap();
    let event = items(&d["events"])
        .iter()
        .find(|e| e["text"] == "버튼을 더 크게")
        .unwrap()
        .clone();
    assert_eq!(event["replyingTo"]["widgets"], json!([id]));
}
