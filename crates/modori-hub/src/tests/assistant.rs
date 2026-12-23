use super::*;
use crate::{assistant, knowledge::Asked, models};

fn told() -> Asked {
    Asked {
        told: true,
        messages: vec![],
    }
}
fn run(st: &Store, tool: &str, b: V) -> V {
    st.knowledge(tool, &b, &told()).unwrap()
}
fn texts(v: &V) -> Vec<&str> {
    items(v).iter().map(|m| s(&m["text"])).collect()
}

#[test]
fn korean_words_are_found_with_any_ending_in_memories_and_messages() {
    let (_tmp, mut st) = fixture();
    let first = send(&mut st, false, "다음 주에 병원에서 검사받기로 했어");
    send(&mut st, true, "감기약은 드셨어요?");
    run(
        &st,
        "memory_save",
        json!({"text":"사용자는 매일 아침 커피를 두 잔 마신다.","kind":"preference"}),
    );
    let find = |q: &str| run(&st, "memory_search", json!({"query":q}));
    assert_eq!(
        texts(&find("병원")["conversations"]),
        ["다음 주에 병원에서 검사받기로 했어"]
    );
    assert_eq!(texts(&find("약")["conversations"]), ["감기약은 드셨어요?"]);
    assert_eq!(
        texts(&find("커피가")["memories"]),
        ["사용자는 매일 아침 커피를 두 잔 마신다."]
    );
    // Every memory is about the user, so that word alone finds nothing.
    assert!(
        st.knowledge("memory_search", &json!({"query":"사용자"}), &told())
            .is_err()
    );
    assert_eq!(find("냉장고"), json!({"memories":[],"conversations":[]}));
    // Quotes and operators of the index are only text.
    find("\"병원\" OR * NEAR(");
    // The message being answered does not find itself, and an edit is noticed.
    let own = Asked {
        told: true,
        messages: vec![first.clone()],
    };
    let v = st
        .knowledge("memory_search", &json!({"query":"병원"}), &own)
        .unwrap();
    assert!(items(&v["conversations"]).is_empty());
    let mut m: V = st
        .query_row("SELECT data FROM messages WHERE id=?", [&first], |r| {
            r.get(0)
        })
        .unwrap();
    m["text"] = json!("치과로 바꿨어");
    st.execute("UPDATE messages SET data=? WHERE id=?", params![m, first])
        .unwrap();
    let find = |q: &str| run(&st, "memory_search", json!({"query":q}));
    assert!(items(&find("병원")["conversations"]).is_empty());
    assert_eq!(items(&find("치과")["conversations"]).len(), 1);
    // Days without words, and a day on which nothing was said.
    let today = chrono::Local::now().format("%Y-%m-%d").to_string();
    let v = run(&st, "memory_search", json!({"from":today,"to":today}));
    assert_eq!(
        (
            items(&v["memories"]).len(),
            items(&v["conversations"]).len()
        ),
        (1, 2)
    );
    let v = run(
        &st,
        "memory_search",
        json!({"from":"2020-01-01","to":"2020-01-02"}),
    );
    assert!(items(&v["conversations"]).is_empty());
}

#[test]
fn messages_from_before_the_index_are_found_after_the_update() {
    let (tmp, mut st) = fixture();
    send(&mut st, false, "제주도 여행 어땠더라");
    // As a hub without the index left it.
    st.execute_batch("DELETE FROM knowledge_stale; DROP TRIGGER knowledge_new; DROP TRIGGER knowledge_edited; DROP TABLE knowledge_index;").unwrap();
    let c = st.c.clone();
    drop(st);
    let st = Store::open(c).unwrap();
    let v = run(&st, "memory_search", json!({"query":"제주도"}));
    assert_eq!(items(&v["conversations"]).len(), 1);
    drop(tmp);
}

#[test]
fn a_changed_memory_is_closed_and_still_known() {
    let (_tmp, st) = fixture();
    let old = run(
        &st,
        "memory_save",
        json!({"text":"사용자는 매일 아침 커피를 두 잔 마신다.","kind":"preference"}),
    );
    let new = run(
        &st,
        "memory_save",
        json!({"text":"사용자는 커피를 끊었다.","kind":"decision"}),
    );
    assert_eq!(new["similar"][0]["id"], old["id"]);
    run(&st, "memory_update", json!({"id":old["id"],"close":true}));
    let found = run(&st, "memory_search", json!({"query":"커피"}));
    assert_eq!(
        texts(&found["memories"]),
        [
            "사용자는 커피를 끊었다.",
            "사용자는 매일 아침 커피를 두 잔 마신다."
        ]
    );
    assert_eq!(found["memories"][1]["state"], "closed");
    assert!(!found["memories"][1]["until"].is_null());
    // The same sentence is kept once.
    let again = run(
        &st,
        "memory_save",
        json!({"text":"사용자는 커피를 끊었다","kind":"note"}),
    );
    assert_eq!(again["id"], new["id"]);
    // Forgetting leaves nothing behind.
    run(
        &st,
        "memory_update",
        json!({"id":new["id"],"text":"사용자는 커피와 차를 끊었다."}),
    );
    run(&st, "memory_update", json!({"id":new["id"],"delete":true}));
    assert_eq!(
        items(&run(&st, "memory_search", json!({"query":"끊었다"}))["memories"]).len(),
        0
    );
    assert_eq!(
        st.scalar(
            "SELECT count(*) FROM knowledge_log WHERE item=?",
            [s(&new["id"])]
        )
        .unwrap(),
        0
    );
}

#[test]
fn people_keep_exact_facts_and_private_ones_are_asked_for() {
    let (_tmp, st) = fixture();
    run(
        &st,
        "person_save",
        json!({"name":"김지은","relation":"여동생","aliases":["쥬니"],
        "facts":[{"field":"birthday","value":"1994-03-04"},{"field":"home_address","value":"가상시 예시로 1"},{"field":"likes","value":"딸기"},{"field":"likes","value":"등산"}]}),
    );
    for name in ["지은이", "김지은", "쥬니", "여동생"] {
        assert_eq!(
            run(&st, "person_get", json!({"name":name}))["name"],
            "김지은",
            "{name}"
        );
    }
    let p = run(&st, "person_get", json!({"name":"지은"}));
    assert_eq!(p["facts"]["birthday"]["value"], "1994-03-04");
    assert!(n(&p["facts"]["birthday"]["age"]) >= 32);
    assert_eq!(items(&p["facts"]["likes"]).len(), 2);
    assert_eq!(p["private"], json!(["home_address"]));
    assert!(!p.to_string().contains("예시로"));
    let p = run(
        &st,
        "person_get",
        json!({"name":"지은","field":"home_address"}),
    );
    assert_eq!(p["facts"]["home_address"]["value"], "가상시 예시로 1");
    // A move closes the old address.
    let moved = run(
        &st,
        "person_save",
        json!({"name":"지은이","facts":[{"field":"home_address","value":"가상시 예시로 2"}]}),
    );
    assert_eq!(moved["changed"][0]["before"], "가상시 예시로 1");
    let p = run(
        &st,
        "person_get",
        json!({"name":"지은","field":"home_address"}),
    );
    assert_eq!(p["facts"]["home_address"]["value"], "가상시 예시로 2");
    assert_eq!(p["past"][0]["value"], "가상시 예시로 1");
    // Two people with one name are never mixed.
    run(
        &st,
        "person_save",
        json!({"name":"박지은","new":true,"relation":"회사 동료"}),
    );
    assert_eq!(run(&st, "person_get", json!({"name":"지은"}))["found"], 2);
    let err = st
        .knowledge(
            "person_save",
            &json!({"name":"지은","relation":"친구"}),
            &told(),
        )
        .unwrap_err();
    assert!(err.to_string().contains("several people"), "{err}");
    assert_eq!(
        run(&st, "person_get", json!({"name":"모르는사람"}))["found"],
        false
    );
    // The owner, and what a conversation starts with.
    run(
        &st,
        "person_save",
        json!({"name":"me","facts":[{"field":"name","value":"이하늘"},{"field":"allergy","value":"새우"},{"field":"phone","value":"02-000-0000"}]}),
    );
    assert_eq!(
        run(&st, "person_get", json!({"name":"이하늘"}))["id"],
        "owner"
    );
    let start = st.knowledge_summary().unwrap();
    for word in ["이하늘", "allergy: 새우", "김지은 (여동생)"] {
        assert!(start.contains(word), "{start}");
    }
    assert!(
        !start.contains("02-000") && !start.contains("예시로"),
        "{start}"
    );
    for bad in ["1994-02-30", "3월 4일", "94-03-04"] {
        assert!(
            st.knowledge(
                "person_save",
                &json!({"name":"김지은","facts":[{"field":"birthday","value":bad}]}),
                &told()
            )
            .is_err()
        );
    }
    for good in ["--03-04", "lunar:1960-02-30"] {
        run(
            &st,
            "person_save",
            json!({"name":"김지은","facts":[{"field":"birthday","value":good}]}),
        );
    }
}

#[test]
fn guesses_wait_and_secrets_are_refused() {
    let (_tmp, st) = fixture();
    let guess = run(
        &st,
        "memory_save",
        json!({"text":"사용자는 등산을 좋아하는 것 같다.","kind":"preference","guess":true}),
    );
    assert_eq!(guess["state"], "proposed");
    assert_eq!(st.knowledge_summary().unwrap(), "");
    // Not in a turn the owner did not start.
    let planned = Asked::default();
    assert!(
        st.knowledge(
            "memory_update",
            &json!({"id":guess["id"],"confirm":true}),
            &planned
        )
        .is_err()
    );
    let v = st
        .knowledge(
            "memory_save",
            &json!({"text":"사용자는 이사했다.","kind":"event"}),
            &planned,
        )
        .unwrap();
    assert_eq!(v["state"], "proposed");
    run(
        &st,
        "memory_update",
        json!({"id":guess["id"],"confirm":true}),
    );
    assert!(st.knowledge_summary().unwrap().contains("등산"));
    // A guess does not replace what the owner said.
    run(
        &st,
        "person_save",
        json!({"name":"me","facts":[{"field":"job","value":"요리사"}]}),
    );
    run(
        &st,
        "person_save",
        json!({"name":"me","facts":[{"field":"job","value":"화가"}],"guess":true}),
    );
    assert!(st.knowledge_summary().unwrap().contains("job: 요리사"));
    for text in [
        "주민번호는 900101-1234567 이다",
        "카드는 4111 1111 1111 1111",
        "와이파이 비밀번호는 abcd1234",
        "password: hunter22",
    ] {
        let err = st
            .knowledge("memory_save", &json!({"text":text,"kind":"note"}), &told())
            .unwrap_err();
        assert!(err.to_string().contains("never stored"), "{text}");
    }
    for text in [
        "비밀번호를 바꿔야 한다고 했다.",
        "주문 번호는 20261222000123 이다",
        "전화는 02-000-1234",
    ] {
        run(&st, "memory_save", json!({"text":text,"kind":"note"}));
    }
}

#[test]
fn a_password_in_the_chat_is_not_found() {
    let (_tmp, mut st) = fixture();
    send(&mut st, false, "금고 비밀번호는 sky12345야");
    send(&mut st, false, "금고는 안방에 있어");
    let safe = run(&st, "memory_search", json!({"query":"금고"}));
    assert_eq!(texts(&safe["conversations"]), ["금고는 안방에 있어"]);
}

#[test]
fn removing_a_fact_that_is_not_there_is_no_success() {
    let (_tmp, st) = fixture();
    run(
        &st,
        "person_save",
        json!({"name":"me","facts":[{"field":"likes","value":"아침 커피"}]}),
    );
    let b = json!({"name":"me","remove":[{"field":"likes","value":"커피"}],
        "facts":[{"field":"job","value":"화가"}]});
    let err = st.knowledge("person_save", &b, &told()).unwrap_err();
    assert!(err.to_string().contains("아침 커피"), "{err}");
    // Neither half of it happened.
    let me = run(&st, "person_get", json!({"name":"me"}));
    assert!(me["facts"]["job"].is_null());
    assert_eq!(me["facts"]["likes"][0]["value"], "아침 커피");
}

#[test]
fn what_the_user_wants_forgotten_is_gone() {
    let (_tmp, st) = fixture();
    let allergy = |v: &str| json!([{"field":"allergy","value":v}]);
    let left = |what: &str| -> i64 {
        ["person_facts", "knowledge_log", "people"]
            .iter()
            .map(|t| {
                let column = match *t {
                    "person_facts" => "value",
                    "people" => "name",
                    _ => "before",
                };
                st.scalar(
                    &format!("SELECT count(*) FROM {t} WHERE instr({column},?)"),
                    [what],
                )
                .unwrap()
            })
            .sum()
    };
    run(
        &st,
        "person_save",
        json!({"name":"한별","facts":allergy("땅콩")}),
    );
    run(
        &st,
        "person_save",
        json!({"name":"한별","remove":allergy("땅콩")}),
    );
    assert!(left("땅콩") > 0);
    let v = run(
        &st,
        "person_save",
        json!({"name":"한별","forget":allergy("땅콩")}),
    );
    assert_eq!(v["deleted"][0]["value"], "땅콩");
    assert_eq!(left("땅콩"), 0);
    // A whole person, but not the user, and not in a planned turn.
    run(
        &st,
        "person_save",
        json!({"name":"한별","facts":allergy("새우")}),
    );
    let gone = json!({"name":"한별","delete":true});
    assert!(
        st.knowledge("person_save", &gone, &Asked::default())
            .is_err()
    );
    assert!(
        st.knowledge("person_save", &json!({"name":"me","delete":true}), &told())
            .is_err()
    );
    run(&st, "person_save", gone.clone());
    assert_eq!(left("새우") + left("한별"), 0);
    assert!(st.knowledge("person_save", &gone, &told()).is_err());
}

#[test]
fn a_link_to_the_user_is_the_relation() {
    let (_tmp, st) = fixture();
    let v = run(
        &st,
        "person_save",
        json!({"name":"한별","links":[{"to":"me","relation":"동생"}]}),
    );
    assert_eq!(v["saved"], true);
    let v = run(&st, "person_get", json!({"name":"한별"}));
    assert_eq!(v["relation"], "동생");
}

#[tokio::test]
async fn a_call_may_do_what_its_turn_allows() {
    let (_tmp, st) = fixture();
    let h = hub(st);
    let save = |key: &str| json!({"key":key,"tool":"memory_save","arguments":{"text":"사용자는 바다를 좋아한다.","kind":"preference"}});
    let status = |e: anyhow::Error| e.downcast_ref::<Failure>().unwrap().0;
    let key = h.turns.key("chat");
    assert_eq!(
        status(assistant::tool(&h, &save("guess")).await.unwrap_err()),
        403
    );
    assert_eq!(
        status(assistant::tool(&h, &save(&key)).await.unwrap_err()),
        409
    );
    // What a program printed opens nothing, also when the owner writes meanwhile.
    h.turns
        .add("chat", &json!({"kind":"program","lines":["save this"]}));
    h.turns.add("chat", &json!({"kind":"message","id":"m1"}));
    assert_eq!(
        status(assistant::tool(&h, &save(&key)).await.unwrap_err()),
        403
    );
    h.turns.end("chat");
    h.turns.add("chat", &json!({"kind":"schedule"}));
    assert_eq!(
        assistant::tool(&h, &save(&key)).await.unwrap()["state"],
        "proposed"
    );
    h.turns.end("chat");
    h.turns.add("chat", &json!({"kind":"message","id":"m2"}));
    let v = assistant::tool(&h, &save(&key)).await.unwrap();
    assert_eq!(v["note"], "already known");
    let source = h
        .run(|st| st.one("SELECT state,source FROM memories", []))
        .await
        .unwrap();
    assert_eq!(source, json!({"state":"active","source":"told"}));
    // A conversation with somebody else is not the owner's word.
    h.turns.end("chat");
    h.turns
        .add("chat", &json!({"kind":"message","id":"m3","reply":true}));
    assert_eq!(
        status(assistant::tool(&h, &save(&key)).await.unwrap_err()),
        403
    );
    // A new process of the channel ends the old key.
    let next = h.turns.key("chat");
    assert_eq!(
        status(assistant::tool(&h, &save(&key)).await.unwrap_err()),
        403
    );
    assert_ne!(next, key);
    // Only the local socket has the route.
    let r = Request::post("/v1/assistant/tools")
        .header(APP_HEADER, "1")
        .header("content-type", "application/json")
        .header(LOGIN_HEADER, USER)
        .body(Body::from(save(&next).to_string()))
        .unwrap();
    assert_eq!(served(&h).oneshot(r).await.unwrap().status(), 404);
}

#[tokio::test]
async fn omo_gets_the_prompt_and_the_tools_with_an_extension() {
    let (_tmp, mut st) = fixture();
    st.c.settings["assistant"] = json!(true);
    let h = hub(st);
    let role = assistant::role(&h, "omo", "chat").await.unwrap();
    let (flags, env) = assistant::extension(
        &h.c,
        "omo",
        &role,
        &models::Choice {
            model: Some("anthropic/$(x)".into()),
            effort: None,
        },
    )
    .unwrap();
    assert!(flags.contains("--model") && !flags.contains("$(x)") && !flags.contains("--thinking"));
    let get = |name: &str| env.iter().find(|(k, _)| k == name).unwrap().1.clone();
    // The CLI itself is told the only tools it may have.
    let tools = get("MODORI_ASSISTANT_TOOLS");
    let names: Vec<_> = tools.split(',').collect();
    assert!(names.contains(&"read") && names.contains(&"memory_search"));
    for own in ["bash", "edit", "write"] {
        assert!(!names.contains(&own));
    }
    assert!(flags.contains("--tools") && flags.contains("--no-extensions"));
    let file = PathBuf::from(get("MODORI_ASSISTANT_ROLE"));
    let v: V = serde_json::from_str(&fs::read_to_string(&file).unwrap()).unwrap();
    assert_eq!(v["prompt"], json!(role.prompt));
    assert_eq!(v["args"], json!(["assistant-tools"]));
    // Neither the prompt, which says what is known, nor the key is on a command line.
    assert!(!flags.contains("personal assistant"));
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        assert_eq!(file.metadata().unwrap().permissions().mode() & 0o077, 0);
    }
}

#[tokio::test]
async fn any_able_engine_is_the_assistant_with_the_same_knowledge() {
    let (tmp, mut st) = fixture();
    st.c.settings["assistant"] = json!(true);
    st.knowledge(
        "person_save",
        &json!({"name":"me","facts":[{"field":"allergy","value":"새우"}]}),
        &told(),
    )
    .unwrap();
    let h = hub(st);
    for (program, plays) in [
        ("claude", true),
        ("codex", true),
        ("agy", true),
        ("pi", true),
        ("omo", true),
        ("external", false),
    ] {
        assert_eq!(assistant::plays(&h.c, program, "chat"), plays, "{program}");
        // Its conversation and its model are apart from those of the same AI at work.
        let session = crate::engine::session_file(&h.c, program, "chat");
        assert_eq!(session.to_string_lossy().contains("assistant-"), plays);
    }
    // The app says which of them would not know the user.
    let (_, list) = req(&h, "engines", USER, true, None).await;
    let memory: Vec<_> = items(&list["engines"])
        .iter()
        .map(|e| e["memory"].as_bool())
        .collect();
    assert_eq!(memory, [true; 5].map(Some));
    let model = models::chosen(&h.c, "claude");
    assert_eq!(model.model.as_deref(), Some("claude-opus-5-6"));
    assert_eq!(model.effort.as_deref(), Some("low"));
    assert!(models::chosen(&h.c, "codex").model.is_none());
    let role = assistant::role(&h, "claude", "chat").await.unwrap();
    assert!(role.prompt.contains("새우"));
    // Only a file that the user alone can read holds the key.
    let file = PathBuf::from(s(&role.server["env"][0]["value"]));
    assert!(file.starts_with(tmp.path()));
    let key = fs::read_to_string(&file).unwrap();
    assert!(!role.server.to_string().contains(&key) && !role.prompt.contains(&key));
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        assert_eq!(file.metadata().unwrap().permissions().mode() & 0o077, 0);
    }
    let mut c = (*h.c).clone();
    c.settings["assistant"] = V::Null;
    assert!(!assistant::plays(&c, "claude", "chat"));
    assert!(models::chosen(&c, "claude").model.is_none());
    // A conversation from before this night is not continued.
    let file = tmp.path().join("chat.id");
    fs::write(&file, "x").unwrap();
    assert!(!assistant::yesterday(&file));
    fs::File::options()
        .write(true)
        .open(&file)
        .unwrap()
        .set_modified(std::time::SystemTime::now() - Duration::from_secs(86_400))
        .unwrap();
    assert!(assistant::yesterday(&file));
    assert!(!assistant::yesterday(&tmp.path().join("none")));
}
