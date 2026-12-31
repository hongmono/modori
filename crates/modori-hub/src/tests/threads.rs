//! Work as a thread that the owner opens, writes in and answers in.
use super::foreman::{on, setup};
use super::works::{log, reports, until};
use super::*;

/// Work of the foreman, for the task of the chat.
fn hand(h: &Hub, title: &str, task: &str) -> String {
    let args = json!({"title":title,"task":task});
    s(&on(h, |st| st.hand_over(&args, None))["id"]).into()
}
fn thread(h: &Hub, id: &str) -> V {
    let list = on(h, |st| st.threads());
    list.into_iter().find(|t| t["id"] == id).unwrap()
}
/// The oldest first.
fn page(h: &Hub, room: &str) -> Vec<V> {
    let page = on(h, |st| st.page(room, 1_000_000));
    items(&page["messages"]).iter().rev().cloned().collect()
}
async fn state(h: &Hub, id: &str, state: &str) {
    until(state, || (thread(h, id)["state"] == state).then_some(())).await
}
async fn question(h: &Hub, room: &str) -> V {
    until("a question", || {
        page(h, room)
            .into_iter()
            .rev()
            .find(|m| !m["question"].is_null())
    })
    .await
}
/// How often the chat heard of an end, and how many messages open this work.
fn told(h: &Hub) -> usize {
    let ends = |r: &&V| r["channelId"] == "chat" && r["state"] == "done";
    reports(h).iter().filter(ends).count()
}
fn links(h: &Hub, id: &str) -> usize {
    let opens = |m: &&V| items(&m["works"]).iter().any(|w| w["id"] == id);
    page(h, "chat").iter().filter(opens).count()
}
fn rings(h: &Hub, m: &V) -> bool {
    let news = on(h, |st| st.deliveries(false, Some(0), true));
    items(&news["events"])
        .iter()
        .any(|e| e["messageId"] == m["id"])
}
fn says(h: &Hub, room: &str, cmd: &str, body: V) {
    on(h, |st| st.command(false, room, cmd, &body, vec![]));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_thread_shows_the_steps_and_takes_the_owners_words() {
    let (tmp, h) = setup();
    let id = hand(&h, "숙소 조사", "STEP-BY-STEP");
    state(&h, &id, "done").await;
    let all = page(&h, &id);
    assert_eq!(all.len(), 3, "{all:?}");
    assert_eq!(all[0]["order"], true);
    assert_eq!(all[1]["steps"], json!(["숙소 찾는 중", "후보 비교하는 중"]));
    assert_eq!(all[2]["text"], "세 곳을 찾았어요");
    let row = thread(&h, &id);
    assert_eq!(row["title"], "숙소 조사");
    assert_eq!(row["typing"], false);
    // The app reads the page again when this changes.
    assert!(row["version"].is_string());
    // One message of the chat opens it, and the chat hears once how it ended.
    until("the outcome", || (told(&h) == 1).then_some(())).await;
    until("a link", || (links(&h, &id) == 1).then_some(())).await;
    // What the owner writes there goes to that work and comes with its report.
    says(&h, &id, "send", json!({"text":"주차되는 곳만"}));
    assert_eq!(thread(&h, &id)["state"], "working");
    state(&h, &id, "done").await;
    let all = page(&h, &id);
    assert_eq!(all[3]["order"], false);
    assert_eq!(all[4]["text"], "다 했어요: 주차되는 곳만");
    let report = until("its report", || {
        reports(&h)
            .into_iter()
            .find(|r| !r["saidInThread"].is_null())
    })
    .await;
    assert_eq!(report["saidInThread"], json!(["주차되는 곳만"]));
    assert_eq!(report["channelId"], "foreman");
    assert_eq!(report["again"], true);
    // What the foreman adds to it stays there too.
    until("in the thread", || (page(&h, &id).len() == 6).then_some(())).await;
    assert_eq!((told(&h), links(&h, &id)), (1, 1));
    assert!(
        log(&tmp)
            .iter()
            .any(|l| s(&l["prompt"]).contains("open this conversation as a thread"))
    );
    // It is not a channel, and only its own words can be sent there.
    assert!(on(&h, |st| st.rooms()).iter().all(|r| r["id"] != json!(id)));
    for cmd in ["edit", "react"] {
        let body = json!({"messageId":all[3]["id"],"text":"x","emoji":"x"});
        let mut st = h.store.lock().unwrap();
        assert!(st.command(false, &id, cmd, &body, vec![]).is_err());
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn the_chat_hears_the_outcome_when_the_owner_already_writes_in_the_thread() {
    let (_tmp, h) = setup();
    let id = on(&h, |st| {
        st.execute(
            "INSERT INTO tasks(id,title,room,state,created,updated) VALUES('task-1','표','chat','working','','')",
            [],
        )?;
        let task = "task-1".to_owned();
        let args = json!({"title":"표 만들기","task":"표"});
        Ok(s(&st.hand_over(&args, Some(&task))?["id"]).to_owned())
    });
    until("the outcome", || (told(&h) == 1).then_some(())).await;
    let ended = on(&h, |st| {
        st.scalar("SELECT max(seq) FROM deliveries WHERE json_extract(data,'$.kind')='work' AND json_extract(data,'$.task')='task-1'", [])
    });
    says(&h, &id, "send", json!({"text":"한 줄 더"}));
    until("the end of it", || {
        (thread(&h, &id)["state"] == "done" && page(&h, &id).len() == 5).then_some(())
    })
    .await;
    // As it is while the foreman still looks at the first end.
    says(&h, &id, "send", json!({"text":"SLOW-ONE"}));
    on(&h, |st| {
        Ok(st.execute("UPDATE tasks SET told=0,state='working'", [])?)
    });
    let event = json!({"kind":"work","workId":id,"task":"task-1","from":"chat","seq":ended});
    let report = engine::Answer {
        text: "표를 다 만들었어요".into(),
        ..Default::default()
    };
    crate::foreman::answered(&h, &event, report, false).await;
    assert_eq!(told(&h), 2);
    assert_eq!(thread(&h, &id)["state"], "working");
    says(&h, &id, "stop", json!({}));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_question_of_the_work_stands_only_in_its_thread() {
    let (_tmp, h) = setup();
    for here in [true, false] {
        let id = hand(&h, "색", "WHICH-ONE");
        state(&h, &id, "needs_input").await;
        let asked = question(&h, &id).await;
        assert_eq!(asked["question"]["options"].as_array().unwrap().len(), 2);
        assert!(rings(&h, &asked), "the phone hears of it");
        tokio::time::sleep(Duration::from_millis(300)).await;
        assert!(page(&h, "chat").iter().all(|m| m["question"].is_null()));
        let list = on(&h, |st| st.work_list(&json!({}), "foreman"));
        assert!(s(&list["works"][0]["asksInItsThread"]).contains("빨강"));
        if here {
            says(
                &h,
                &id,
                "answer",
                json!({"messageId":asked["id"],"indices":[1]}),
            );
        } else {
            // They may tell the chat instead.
            on(&h, |st| st.work_send(&json!({"id":id,"text":"빨강"})));
        }
        let now = page(&h, &id).into_iter().find(|m| m["id"] == asked["id"]);
        assert_eq!(now.unwrap()["answer"], "빨강");
        state(&h, &id, "done").await;
        assert_eq!(page(&h, &id).last().unwrap()["text"], "다 했어요: 빨강");
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn what_the_foreman_asks_about_work_is_asked_and_answered_in_its_thread() {
    let (tmp, h) = setup();
    for words in [None, Some("조금만 고쳐서")] {
        let id = hand(&h, "초안", "표");
        state(&h, &id, "done").await;
        let before = told(&h);
        let event = json!({"kind":"work","workId":id});
        let ask = engine::Answer {
            text: json!({"action":"ask","question":"보낼까요?\n- 한 줄\n- 두 줄","options":["보내기","그만"]})
                .to_string(),
            ..Default::default()
        };
        crate::foreman::answered(&h, &event, ask, false).await;
        let asked = question(&h, &id).await;
        assert_eq!(asked["text"], "보낼까요?\n- 한 줄\n- 두 줄\n보내기 · 그만");
        assert_eq!(thread(&h, &id)["state"], "needs_input");
        assert!(rings(&h, &asked));
        assert!(page(&h, "chat").iter().all(|m| m["question"].is_null()));
        match words {
            Some(text) => says(&h, &id, "send", json!({"text":text})),
            None => says(
                &h,
                &id,
                "answer",
                json!({"messageId":asked["id"],"indices":[0]}),
            ),
        }
        // The foreman gets it and not the AI that did the work.
        let words = words.unwrap_or("보내기");
        until("the answer", || {
            log(&tmp)
                .iter()
                .any(|l| {
                    let p = s(&l["prompt"]);
                    p.contains(words) && p.contains("\"kind\":\"task\"")
                })
                .then_some(())
        })
        .await;
        assert_eq!(thread(&h, &id)["state"], "done");
        // That was all of it, so the chat hears the outcome.
        until("the outcome", || (told(&h) > before).then_some(())).await;
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn a_permission_of_the_work_is_given_in_its_thread() {
    let (_tmp, h) = setup();
    let id = hand(&h, "정리", "ASK-ME");
    let asked = question(&h, &id).await;
    assert_eq!(thread(&h, &id)["state"], "needs_input");
    assert!(page(&h, "chat").iter().all(|m| m["question"].is_null()));
    says(
        &h,
        &id,
        "answer",
        json!({"messageId":asked["id"],"indices":[0]}),
    );
    state(&h, &id, "done").await;
    assert!(page(&h, &id).iter().any(|m| m["text"] == "권한 yes"));
}

#[tokio::test(flavor = "multi_thread")]
async fn what_the_owner_read_of_a_thread_is_known_to_every_device() {
    let (_tmp, h) = setup();
    let id = hand(&h, "정리", "ASK-ME");
    let asked = question(&h, &id).await;
    let row = thread(&h, &id);
    assert_eq!(
        (&row["readSeq"], &row["unreadCount"]),
        (&json!(0), &json!(1))
    );
    assert_eq!(row["lastReply"], asked["seq"]);
    let read = || on(&h, |st| st.deliveries(false, None, false))["threadReads"].clone();
    assert_eq!(read(), json!([]));
    says(&h, &id, "read", json!({"seq":asked["seq"]}));
    assert_eq!(read(), json!([{"id":id,"readSeq":asked["seq"]}]));
    assert_eq!(thread(&h, &id)["unreadCount"], 0);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_question_can_be_put_away_and_a_new_one_brings_the_thread_back() {
    let (_tmp, h) = setup();
    let id = hand(&h, "정리", "WHICH-ONE");
    state(&h, &id, "needs_input").await;
    until("no turn", || {
        (on(&h, |st| st.work(&id))["state"] == "needs_input").then_some(())
    })
    .await;
    says(&h, &id, "archive", json!({"archived":true}));
    assert_eq!(thread(&h, &id)["archived"], true);
    let ask = json!({"question":"다른 질문","options":["네"]});
    on(&h, |st| st.work_asks(&id, &ask));
    assert_eq!(thread(&h, &id)["archived"], false);
}

/// The channel of the foreman is hidden, so nobody would see its buttons there.
#[tokio::test(flavor = "multi_thread")]
async fn the_foreman_asks_with_a_button_in_the_chat() {
    let (_tmp, h) = setup();
    let ask = |title: &str| {
        let what = json!({"kind":"hub","tool":"work_start","arguments":{"title":title,"task":"SLOW-ONE"},"message":null});
        on(&h, |st| {
            st.ask_action("foreman", "맡길 일", title, "맡기기", what)
        });
        page(&h, "chat").pop().unwrap()
    };
    let m = ask("허브 정리");
    assert_eq!(m["question"]["options"][0], "맡기기");
    assert!(rings(&h, &m));
    let hidden = page(&h, "foreman");
    assert!(hidden.iter().all(|m| m["question"].is_null()));
    let press = |m: &V, n: usize| {
        says(
            &h,
            "chat",
            "answer",
            json!({"messageId":m["id"],"indices":[n]}),
        );
        let all = page(&h, "chat");
        all.into_iter().find(|x| x["id"] == m["id"]).unwrap()
    };
    // The work it began is opened from there, and the foreman hears of the press.
    let done = press(&m, 0);
    assert_eq!(done["answer"], "맡겼어요");
    let work = s(&done["works"][0]["id"]).to_owned();
    assert_eq!(thread(&h, &work)["title"], "허브 정리");
    assert_eq!(on(&h, |st| st.work(&work))["room"], "foreman");
    assert!(on(&h, |st| st.action_notes("foreman")).contains("맡길 일: done"));
    let no = press(&ask("다른 일"), 1);
    assert!(no["works"].is_null());
}

#[tokio::test(flavor = "multi_thread")]
async fn a_thread_is_put_away_by_the_owner_or_after_a_week() {
    let (_tmp, h) = setup();
    let id = hand(&h, "정리", "표");
    let listed = || !on(&h, |st| st.own_works()).is_empty();
    let away = || thread(&h, &id)["archived"] == true;
    {
        let mut st = h.store.lock().unwrap();
        let body = json!({"archived":true});
        assert!(st.command(false, &id, "archive", &body, vec![]).is_err());
        assert!(st.command(false, "chat", "archive", &body, vec![]).is_err());
    }
    state(&h, &id, "done").await;
    assert!(listed() && !away());
    says(&h, &id, "archive", json!({"archived":true}));
    assert!(!listed() && away());
    says(&h, &id, "archive", json!({"archived":false}));
    assert!(listed() && !away());
    // One that the owner took out again stays.
    let old = |time: &str| {
        on(&h, |st| {
            st.execute("UPDATE works SET archived=NULL,updated=?", [time])
                .map_err(Into::into)
        })
    };
    let day = |n| (chrono::Utc::now() - chrono::Duration::days(n)).to_rfc3339();
    old(&day(6));
    assert!(listed());
    old(&day(8));
    assert!(!listed() && away());
    // It comes back when the owner goes on with it.
    says(&h, &id, "send", json!({"text":"더 해 줘"}));
    assert!(listed() && !away());
}

#[tokio::test(flavor = "multi_thread")]
async fn the_owner_stops_the_work_from_its_thread() {
    let (tmp, h) = setup();
    let id = hand(&h, "오래", "SLOW-ONE");
    until("start", || (!log(&tmp).is_empty()).then_some(())).await;
    // The capsule of the chat opens it.
    let rooms = on(&h, |st| st.rooms());
    let chat = rooms.iter().find(|r| r["id"] == "chat").unwrap();
    assert_eq!(chat["thread"], json!(id));
    says(&h, &id, "stop", json!({}));
    assert_eq!(thread(&h, &id)["state"], "stopped");
    let report = until("the foreman hears of it", || reports(&h).into_iter().next()).await;
    assert_eq!(report["state"], "stopped");
    assert!(report["stoppedBy"].is_string());
    // It can go on afterwards.
    says(&h, &id, "send", json!({"text":"다시 해 줘"}));
    state(&h, &id, "done").await;
    let mut st = h.store.lock().unwrap();
    assert!(
        st.command(false, "chat", "stop", &json!({}), vec![])
            .is_err()
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn what_the_assistant_wrote_before_threads_is_no_message_of_the_owner() {
    let (_tmp, h) = setup();
    let id = hand(&h, "옛날", "표");
    state(&h, &id, "done").await;
    on(&h, |st| {
        st.execute("UPDATE messages SET data=json_remove(data,'$.order')", [])?;
        st.load_works()
    });
    assert_eq!(page(&h, &id)[0]["order"], true);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_hub_of_before_keeps_one_link_for_each_work() {
    let (_tmp, h) = setup();
    let id = hand(&h, "옛날", "표");
    state(&h, &id, "done").await;
    until("the outcome", || (told(&h) == 1).then_some(())).await;
    until("a link", || (links(&h, &id) == 1).then_some(())).await;
    let c = h.store.lock().unwrap().c.clone();
    let file = c.db.clone();
    drop(h);
    let db = rusqlite::Connection::open(&file).unwrap();
    db.execute_batch(
        "ALTER TABLE works DROP COLUMN told; ALTER TABLE works DROP COLUMN archived; ALTER TABLE tasks DROP COLUMN told; DELETE FROM messages WHERE room='chat';",
    )
    .unwrap();
    for n in 0..3 {
        let m = json!({"id":format!("x{n}"),"text":"x","author":"engine","works":[{"id":id,"title":"옛날"}]});
        db.execute(
            "INSERT INTO messages(id,room,data) VALUES(?,'chat',?)",
            rusqlite::params![s(&m["id"]), m],
        )
        .unwrap();
    }
    drop(db);
    let h = hub(Store::open(c).unwrap());
    let named: Vec<_> = page(&h, "chat")
        .iter()
        // The hub of before may still have said something.
        .filter(|m| s(&m["id"]).starts_with('x'))
        .map(|m| m["works"].is_array())
        .collect();
    assert_eq!(named, [true, false, false]);
    assert_eq!(on(&h, |st| st.work(&id))["told"], 1);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_hub_from_before_the_foreman_opens() {
    let (_tmp, h) = setup();
    let c = h.store.lock().unwrap().c.clone();
    let file = c.db.clone();
    drop(h);
    rusqlite::Connection::open(&file)
        .unwrap()
        .execute_batch("ALTER TABLE works DROP COLUMN told; ALTER TABLE works DROP COLUMN archived; DROP TABLE tasks;")
        .unwrap();
    Store::open(c).unwrap();
}
