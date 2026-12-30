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
    // The message of the chat about it opens it.
    let link = json!([{"id":id,"title":"숙소 조사"}]);
    until("a link", || {
        page(&h, "chat")
            .iter()
            .any(|m| m["works"] == link)
            .then_some(())
    })
    .await;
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
async fn a_question_stands_in_both_places_and_one_answer_closes_both() {
    let (_tmp, h) = setup();
    for here in [true, false] {
        let id = hand(&h, "색", "WHICH-ONE");
        state(&h, &id, "needs_input").await;
        let asked = question(&h, &id).await;
        assert_eq!(asked["question"]["options"].as_array().unwrap().len(), 2);
        // The chat asks it in its own words, here without the foreman's help.
        let body = json!({"key":uid(),"question":"어느 색이 좋으세요?","options":["파랑","빨강"],"multi":false,"other":true});
        let main = on(&h, |st| {
            let v = st.command(true, "chat", "ask", &body, vec![])?;
            st.link_works(s(&v["id"]), std::slice::from_ref(&id), true)?;
            Ok(v)
        });
        let find =
            |room: &str, id: &V| page(&h, room).into_iter().find(|m| m["id"] == *id).unwrap();
        assert!(find("chat", &main["id"])["closed"].is_null());
        if here {
            says(
                &h,
                &id,
                "answer",
                json!({"messageId":asked["id"],"indices":[1]}),
            );
            assert_eq!(find("chat", &main["id"])["answer"], "빨강");
        } else {
            on(&h, |st| st.work_send(&json!({"id":id,"text":"빨강"})));
        }
        assert_eq!(find(&id, &asked["id"])["answer"], "빨강");
        state(&h, &id, "done").await;
        assert_eq!(page(&h, &id).last().unwrap()["text"], "다 했어요: 빨강");
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn a_question_that_was_answered_in_the_thread_is_not_asked_again() {
    let (_tmp, h) = setup();
    let id = hand(&h, "색", "WHICH-ONE");
    let asked = question(&h, &id).await;
    says(
        &h,
        &id,
        "answer",
        json!({"messageId":asked["id"],"indices":[0]}),
    );
    state(&h, &id, "done").await;
    // The chat was still putting it into words.
    let body = json!({"key":uid(),"question":"어느 색?","options":["파랑","빨강"],"multi":false,"other":true});
    let late = on(&h, |st| {
        let v = st.command(true, "chat", "ask", &body, vec![])?;
        st.link_works(s(&v["id"]), std::slice::from_ref(&id), true)?;
        Ok(v)
    });
    let late = page(&h, "chat").into_iter().find(|m| m["id"] == late["id"]);
    assert_eq!(late.unwrap()["closed"], true);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_permission_of_the_foremans_work_is_seen_and_given_in_either_place() {
    let (_tmp, h) = setup();
    for place in 0..2 {
        let id = hand(&h, "정리", "ASK-ME");
        let there = question(&h, &id).await;
        let here = until("in the chat", || {
            page(&h, "chat")
                .into_iter()
                .find(|m| s(&m["question"]["key"]).contains(&id))
        })
        .await;
        assert_eq!(here["works"][0]["id"], json!(id));
        assert!(s(&here["text"]).contains("정리"));
        assert_eq!(thread(&h, &id)["state"], "needs_input");
        let (room, m) = [("chat", &here), (id.as_str(), &there)][place];
        says(
            &h,
            room,
            "answer",
            json!({"messageId":m["id"],"indices":[0]}),
        );
        state(&h, &id, "done").await;
        assert_eq!(page(&h, &id).last().unwrap()["text"], "권한 yes");
        let open = |room: &str| {
            page(&h, room)
                .iter()
                .any(|m| s(&m["question"]["key"]).contains(&id) && !flag(&m["closed"]))
        };
        assert!(!open("chat") && !open(&id));
    }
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
