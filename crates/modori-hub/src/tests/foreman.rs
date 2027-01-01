//! The chat hands a task to the foreman and hears how it ends.
use super::works::{log, reports, setup_with, until};
use super::*;
use crate::{assistant, foreman};

pub(super) fn setup() -> (tempfile::TempDir, Hub) {
    setup_and(|_| ())
}
/// `more` gets the folder of the fake AI.
fn setup_and(more: impl FnOnce(&Path)) -> (tempfile::TempDir, Hub) {
    setup_with(|st, program| {
        more(Path::new(program).parent().unwrap());
        st.c.settings = json!({"foreman":program,"keep":true});
        st.seat_foreman().unwrap();
        for (id, text) in [("m1", "금요일 거 찾아줘, 단 3만원 아래로")] {
            st.execute_insert(id, "chat", &json!({"id":id,"author":"owner","text":text}))
                .unwrap();
        }
    })
}
pub(super) fn on<T>(h: &Hub, f: impl FnOnce(&mut Store) -> anyhow::Result<T>) -> T {
    let v = f(&mut h.store.lock().unwrap()).unwrap();
    h.notify();
    v
}
fn start(h: &Hub, task: &str) -> String {
    let v = on(h, |st| {
        st.task_start(&json!({"title":"찾기","task":task}), "chat", &["m1".into()])
    });
    s(&v["id"]).into()
}
fn state(h: &Hub, id: &str) -> String {
    s(&on(h, |st| st.told_task(id))["state"]).into()
}
fn prompts(tmp: &tempfile::TempDir) -> Vec<String> {
    log(tmp)
        .iter()
        .filter_map(|l| l["prompt"].as_str().map(str::to_owned))
        .collect()
}
async fn heard(h: &Hub, count: usize) -> Vec<V> {
    until("reports", || Some(reports(h)).filter(|r| r.len() >= count)).await
}

#[tokio::test(flavor = "multi_thread")]
async fn a_task_carries_the_owners_words_and_its_end_comes_to_the_chat() {
    let (tmp, h) = setup();
    let id = start(&h, "표를 찾는다");
    let report = heard(&h, 1).await.remove(0);
    assert_eq!(
        (&report["workId"], &report["state"]),
        (&json!(id), &json!("done"))
    );
    assert_eq!(
        (&report["channelId"], &report["askedIn"]),
        (&json!("chat"), &json!("m1"))
    );
    assert!(prompts(&tmp)[0].contains("단 3만원 아래로"));
    // It is one process in a folder that never changes, and no channel of the app.
    let desk = tmp.path().join("foreman/desk").canonicalize().unwrap();
    assert_eq!(
        log(&tmp).iter().find(|l| l["cwd"].is_string()).unwrap()["cwd"],
        json!(desk)
    );
    assert!(
        on(&h, |st| st.rooms())
            .iter()
            .all(|r| r["id"] != foreman::ROOM)
    );
    assert_eq!(
        on(&h, |st| st.work_list(&json!({}), "chat"))["works"][0]["id"],
        json!(id)
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn the_capsule_shows_what_the_foreman_does_and_else_what_it_handed_over() {
    let (_tmp, h) = setup();
    let shown = || {
        let rooms = on(&h, |st| st.rooms());
        let chat = rooms.into_iter().find(|r| r["id"] == "chat").unwrap();
        assert_eq!(chat["typing"], json!(!chat["status"].is_null()));
        chat["status"].as_str().map(str::to_owned)
    };
    let id = start(&h, "SLOW-ONE");
    // The name of the task, until the foreman says more.
    assert_eq!(until("capsule", shown).await, "찾기");
    // The chat says something meanwhile, and the foreman goes on.
    on(&h, |st| {
        st.command(true, "chat", "send", &json!({"text":"찾고 있어요"}), vec![])
    });
    assert!(shown().is_some());
    on(&h, |st| st.task_send(&json!({"id":id,"stop":true}), &[]));
    until("no capsule", || shown().is_none().then_some(())).await;
    // Keeping something in mind is nothing to look at.
    on(&h, |st| st.keep_in_mind(&json!({"text":"SLOW-ONE"}), false));
    tokio::time::sleep(Duration::from_millis(400)).await;
    assert_eq!(shown(), None);
    // Nor is it a row of the list of work.
    assert!(on(&h, |st| st.own_work()).is_empty());
    let hand = |title: &str| {
        let args = json!({"title":title,"task":"SLOW-ONE"});
        s(&on(&h, |st| st.hand_over(&args, None))["id"]).to_owned()
    };
    let (one, two) = (hand("자료 조사"), hand("표 만들기"));
    assert_eq!(shown().unwrap(), "자료 조사 외 1개 진행 중");
    let last = |st: &mut Store| st.scalar("SELECT max(id) FROM events", []);
    let seen = on(&h, last);
    on(&h, |st| st.work_send(&json!({"id":one,"stop":true})));
    assert_eq!(shown().unwrap(), "표 만들기 진행 중");
    // The app hears of it by the chat.
    let news = on(&h, |st| st.events(seen));
    assert!(news.iter().any(|e| e.kind == "chat.updated"));
    on(&h, |st| st.work_send(&json!({"id":two,"stop":true})));
    assert_eq!(shown(), None);
}

#[tokio::test(flavor = "multi_thread")]
async fn the_capsule_of_the_foreman_is_about_the_work_and_never_about_a_tool() {
    use crate::capsule::{Capsule, GAP, THINKING, label};
    let (_tmp, h) = setup();
    let shown = || on(&h, |st| Ok(st.foreman_does("chat")?.0));
    let task = json!({"kind":"task","from":"chat","title":"일정 확인"});
    let mut capsule = Capsule::foreman(&h, &task);
    capsule.show(THINKING).await;
    capsule.does(label("web_search")).await;
    assert_eq!(shown(), "일정 확인");
    tokio::time::sleep(GAP).await;
    capsule.says("놓친 글 찾는 중".into()).await;
    tokio::time::sleep(GAP).await;
    capsule.does(label("eval")).await;
    capsule.tick().await;
    assert_eq!(shown(), "놓친 글 찾는 중");
    capsule.clear(false).await;
    // News of a program has no name of its own.
    let mut capsule = Capsule::foreman(&h, &json!({"kind":"program","title":"mail"}));
    capsule.show(THINKING).await;
    capsule.tick().await;
    assert_eq!(shown(), V::Null);
}

#[tokio::test(flavor = "multi_thread")]
async fn what_the_chat_cannot_know_is_not_said_but_looked_up() {
    let (tmp, h) = setup();
    let mut writing = h.writing.reader();
    let seen = Arc::new(Mutex::new(vec![]));
    let news = seen.clone();
    tokio::spawn(async move {
        loop {
            writing.changed().await;
            news.lock().unwrap().extend(writing.news());
        }
    });
    on(&h, |st| {
        st.command(
            false,
            "chat",
            "send",
            &json!({"text":"WHOSE-DAY 언제야"}),
            vec![],
        )
    });
    let said = until("reply", || {
        let page = on(&h, |st| st.page("chat", 1_000_000));
        let first = items(&page["messages"])[0].clone();
        (first["author"] == "engine").then_some(first)
    })
    .await;
    assert_eq!(said["text"], "찾아볼게요.");
    until("task", || {
        prompts(&tmp)
            .iter()
            .any(|p| p.contains("\"kind\":\"task\"") && p.contains("WHOSE-DAY"))
            .then_some(())
    })
    .await;
    // The app was shown that somebody writes, never the guess, and which message it became.
    let end = until("end", || {
        let all = seen.lock().unwrap();
        all.iter().find(|d| d["message"] == said["id"]).cloned()
    })
    .await;
    assert_eq!(end["text"], V::Null);
    let all = seen.lock().unwrap();
    assert_eq!(all[0], json!({"room":"chat","text":"","message":null}));
    assert!(
        all.iter().all(|d| !s(&d["text"]).contains("5월")),
        "{all:?}"
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn who_wrote_and_got_no_words_is_answered_by_the_ai_and_never_by_the_hub() {
    let (tmp, h) = setup();
    let write = |text: &str| {
        on(&h, |st| {
            st.command(false, "chat", "send", &json!({"text":text}), vec![])
        });
    };
    let said = || {
        let page = on(&h, |st| st.page("chat", 1_000_000));
        let all = items(&page["messages"]).iter();
        all.filter(|m| m["author"] == "engine")
            .map(|m| s(&m["text"]).to_owned())
            .collect::<Vec<_>>()
    };
    let asked = |text: &str| {
        let all = prompts(&tmp);
        all.iter()
            .filter(|p| p.contains("ended without a word") && p.contains(text))
            .count()
    };
    write("WORDLESS 왜 멈췄어?");
    until("answer", || (!said().is_empty()).then_some(())).await;
    assert_eq!(said(), ["기록부터 볼게요."]);
    // Saying nothing twice is its own decision. The next message is answered as ever.
    write("WORDLESS-TWICE ㅋㅋ");
    until("second", || (asked("WORDLESS-TWICE") == 1).then_some(())).await;
    write("다음 WORDLESS");
    until("next", || (said().len() == 2).then_some(())).await;
    assert_eq!(said(), ["기록부터 볼게요.", "기록부터 볼게요."]);
    assert_eq!(asked("WORDLESS-TWICE"), 1);
}

#[tokio::test(flavor = "multi_thread")]
async fn the_foreman_knows_what_the_chat_answered_before_and_after() {
    let (tmp, h) = setup();
    let key = h.turns.key("chat");
    h.turns.add("chat", &json!({"kind":"message","id":"m1"}));
    let args = json!({"title":"찾기","task":"선물","answered":"look\n금요일 거 찾아볼게요."});
    let call = json!({"key":key,"tool":"work_start","arguments":args});
    let id = s(&assistant::tool(&h, &call).await.unwrap()["result"]["id"]).to_owned();
    heard(&h, 1).await;
    let first = prompts(&tmp).remove(0);
    assert!(first.contains("단 3만원 아래로"), "{first}");
    assert!(
        first.contains("\"answered\":\"금요일 거 찾아볼게요.\""),
        "{first}"
    );
    // The chat passes the report on, and the next event says so.
    until("report", || {
        Some(newest(&h)).filter(|m| m["tells"] == json!(id))
    })
    .await;
    start(&h, "다음 일");
    let next = until("next", || {
        prompts(&tmp).into_iter().find(|p| p.contains("다음 일"))
    })
    .await;
    assert!(next.contains("\"tells\":\"찾기\""), "{next}");
}

#[tokio::test(flavor = "multi_thread")]
async fn a_task_is_tried_again_when_the_conversation_could_not_be_shortened() {
    let (tmp, h) = setup();
    let id = start(&h, "TOO-LONG 표");
    let report = heard(&h, 1).await.remove(0);
    assert_eq!(
        (&report["workId"], &report["state"]),
        (&json!(id), &json!("done")),
        "{report}"
    );
    assert_eq!(
        prompts(&tmp)
            .iter()
            .filter(|p| p.contains("\"kind\":\"task\""))
            .count(),
        2
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn a_question_goes_to_the_chat_and_its_answer_back() {
    let (tmp, h) = setup();
    let id = start(&h, "WHICH-ONE");
    let report = heard(&h, 1).await.remove(0);
    assert_eq!(report["state"], "needs_input");
    assert_eq!(report["text"], "어느 쪽으로 할까요?\n- 파랑\n- 빨강");
    on(&h, |st| st.task_send(&json!({"id":id,"text":"파랑"}), &[]));
    heard(&h, 2).await;
    assert!(prompts(&tmp)[1].contains("파랑"));
    assert_eq!(state(&h, &id), "done");
}

#[tokio::test(flavor = "multi_thread")]
async fn a_task_stays_open_until_the_work_behind_it_has_ended() {
    let (_tmp, h) = setup();
    let id = start(&h, "HOLD");
    until("busy", || (state(&h, &id) == "working").then_some(())).await;
    let args = json!({"title":"조사","task":"SLOW-ONE"});
    let work = on(&h, |st| st.hand_over(&args, Some(&id)));
    let started = heard(&h, 1).await.remove(0);
    assert_eq!(started["state"], "started");
    assert_eq!(started["handed"][0]["title"], "조사");
    let said = until("the hand-over", || {
        Some(newest(&h)).filter(|m| !items(&m["works"]).is_empty())
    })
    .await;
    assert_eq!(said["works"][0]["title"], "조사", "{said}");
    // It is said once.
    foreman::report(&h, &json!({"task":id}), "done", "하나 더".into()).await;
    assert!(heard(&h, 2).await[1]["handed"].is_null());
    // The end of the work wakes the foreman, not the chat.
    on(&h, |st| {
        st.work_send(&json!({"id":work["id"],"text":"이제 끝내"}))?;
        Ok(())
    });
    let list = on(&h, |st| st.work_list(&json!({}), "chat"));
    assert_eq!(list["works"].as_array().unwrap().len(), 1, "{list}");
    assert_eq!(list["works"][0]["doing"][0]["title"], "조사");
}

#[tokio::test(flavor = "multi_thread")]
async fn a_stopped_task_says_nothing_and_the_next_one_goes_on() {
    let (tmp, h) = setup();
    let id = start(&h, "SLOW-ONE");
    until("start", || (!prompts(&tmp).is_empty()).then_some(())).await;
    let next = start(&h, "다음 일");
    on(&h, |st| st.task_send(&json!({"id":id,"stop":true}), &[]));
    let report = heard(&h, 1).await;
    assert_eq!((report.len(), &report[0]["workId"]), (1, &json!(next)));
    assert_eq!(state(&h, &id), "stopped");
}

#[tokio::test(flavor = "multi_thread")]
async fn what_programs_report_goes_to_the_foreman_and_only_news_to_the_chat() {
    let (tmp, h) = setup();
    for line in ["QUIET", "새 메일"] {
        let event =
            json!({"kind":"program","channelId":"chat","name":"메일","lines":line,"wake":true});
        on(&h, |st| st.emit("engine", event));
    }
    let report = heard(&h, 1).await;
    assert_eq!(report.len(), 1);
    assert_eq!(
        (&report[0]["title"], &report[0]["workId"]),
        (&json!("메일"), &V::Null)
    );
    // Only the report woke the assistant of the chat.
    until("chat", || {
        let all = prompts(&tmp);
        (all.len() >= 3 && !all[2].contains("\"kind\":\"program\"")).then_some(())
    })
    .await;
}

#[test]
fn without_the_setting_nothing_changes() {
    let (_tmp, st) = fixture();
    st.seat_foreman().unwrap();
    assert!(!foreman::on(&st.c) && st.c.bot(foreman::ROOM).is_none());
    assert!(!foreman::takes(
        &st.c,
        &json!({"kind":"schedule","channelId":"chat"})
    ));
    assert!(assistant::builtin("work_start"));
}

/// The newest message of the chat.
fn newest(h: &Hub) -> V {
    items(&on(h, |st| st.page("chat", 1_000_000))["messages"])
        .first()
        .cloned()
        .unwrap_or_default()
}
async fn says(h: &Hub, words: &str) -> V {
    until(words, || {
        Some(newest(h)).filter(|m| m["author"] == "engine" && s(&m["text"]).contains(words))
    })
    .await
}
fn write(h: &Hub, text: &str) {
    on(h, |st| {
        st.command(false, "chat", "send", &json!({"text":text}), vec![])
    });
}
fn answer(h: &Hub, m: &V, mut with: V) {
    with["messageId"] = m["id"].clone();
    on(h, |st| st.command(false, "chat", "answer", &with, vec![]));
}

#[tokio::test(flavor = "multi_thread")]
async fn the_owner_signs_in_from_the_chat_and_what_waited_is_answered() {
    let (tmp, h) = setup_and(|dir| fs::write(dir.join("signed-out"), "").unwrap());
    let first = says(&h, "로그인하면").await;
    write(&h, "안녕");
    // The card comes again below what was written, and only one is open.
    let card = until("card below", || {
        Some(newest(&h)).filter(|m| m["id"] != first["id"] && m["question"].is_object())
    })
    .await;
    assert!(prompts(&tmp).is_empty());
    answer(&h, &card, json!({"indices":[0]}));
    let page = says(&h, "https://example.com/login").await;
    answer(&h, &page, json!({"values":{"code":"wrong"}}));
    let card = says(&h, "로그인이 되지 않았어요").await;
    answer(&h, &card, json!({"indices":[0]}));
    let page = says(&h, "https://example.com/login").await;
    answer(&h, &page, json!({"values":{"code":"good"}}));
    until("the reply", || {
        prompts(&tmp)
            .iter()
            .any(|p| p.contains("안녕"))
            .then_some(())
    })
    .await;
    // The code is nowhere any more, and no card is left open.
    let kept = on(&h, |st| Ok(st.secrets_dir()));
    assert_eq!(fs::read_dir(kept).unwrap().count(), 0);
    let page = on(&h, |st| st.page("chat", 1_000_000));
    assert!(
        items(&page["messages"])
            .iter()
            .all(|m| { m["question"].is_null() && m["login"].is_null() || m["closed"] == true })
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn what_a_used_up_subscription_left_is_done_later() {
    let (tmp, h) = setup_and(|dir| fs::write(dir.join("full"), "").unwrap());
    write(&h, "안녕");
    let card = says(&h, "사용 한도").await;
    let id = start(&h, "표를 찾는다");
    tokio::time::sleep(Duration::from_millis(300)).await;
    // It is not over for the task either, and it is not said again.
    assert_eq!(state(&h, &id), "working");
    assert_eq!(newest(&h)["id"], card["id"]);
    fs::remove_file(tmp.path().join("agent/full")).unwrap();
    answer(&h, &card, json!({"indices":[0]}));
    heard(&h, 1).await;
    until("the second try", || {
        let asked = prompts(&tmp);
        // The foreman reads the greeting too, as something that was said.
        let hello = |p: &&String| p.contains("\"text\":\"안녕\"") && !p.contains("\"heard\"");
        let hello = asked.iter().filter(hello);
        (hello.count() == 2).then_some(())
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn what_the_foreman_found_is_a_card_whose_button_answers_it() {
    let (_tmp, h) = setup();
    let id = start(&h, "PICK-A-DAY");
    let card = until("card", || {
        Some(newest(&h)).filter(|m| m["question"].is_object())
    })
    .await;
    let kinds: Vec<_> = items(&card["blocks"])
        .iter()
        .map(|b| s(&b["type"]).to_owned())
        .collect();
    assert_eq!(kinds, ["text", "calendar", "buttons"]);
    assert_eq!(card["question"]["options"], json!(["등록", "무시"]));
    assert_eq!(state(&h, &id), "needs_input");
    answer(&h, &card, json!({"indices":[0]}));
    // The end is said, and the same card shows how it is now.
    let last = until("the end", || {
        Some(newest(&h)).filter(|m| m["id"] != card["id"])
    })
    .await;
    assert!(last["blocks"].is_null());
    let page = on(&h, |st| st.page("chat", 1_000_000));
    let now = items(&page["messages"])
        .iter()
        .find(|m| m["id"] == card["id"])
        .unwrap();
    assert_eq!(now["answer"], "등록");
    let events = &now["blocks"][1]["days"][0]["events"];
    assert_eq!(events, &json!([{"start":"15:00","title":"치과"}]));
    assert_eq!(state(&h, &id), "done");
}

#[tokio::test(flavor = "multi_thread")]
async fn an_answer_in_words_closes_the_card() {
    let (_tmp, h) = setup();
    let id = start(&h, "PICK-A-DAY");
    let card = until("card", || {
        Some(newest(&h)).filter(|m| m["question"].is_object())
    })
    .await;
    on(&h, |st| {
        st.task_send(&json!({"id":id,"text":"응 등록해"}), &[])
    });
    let page = on(&h, |st| st.page("chat", 1_000_000));
    let now = items(&page["messages"])
        .iter()
        .find(|m| m["id"] == card["id"])
        .unwrap()
        .clone();
    assert_eq!(
        (&now["answer"], &now["closed"]),
        (&json!("응 등록해"), &json!(true))
    );
}

async fn chat_heard(h: &Hub, count: usize) -> Vec<V> {
    until("reports to the chat", || {
        let mut all = reports(h);
        all.retain(|r| r["channelId"] == "chat");
        (all.len() >= count).then_some(all)
    })
    .await
}
fn work_ended(h: &Hub, task: &str, text: &str) {
    let event =
        json!({"kind":"work","channelId":foreman::ROOM,"task":task,"text":text,"wake":true});
    on(h, |st| st.emit("engine", event));
}
async fn told(tmp: &tempfile::TempDir, words: &str) {
    until(words, || {
        prompts(tmp).iter().any(|p| p.contains(words)).then_some(())
    })
    .await
}

#[tokio::test(flavor = "multi_thread")]
async fn what_the_owner_adds_to_a_task_is_done_at_once_and_told_once() {
    let (tmp, h) = setup();
    let id = start(&h, "SLOW-ONE");
    told(&tmp, "SLOW-ONE").await;
    let other = start(&h, "다른 일");
    let send = |id: &str, text: &str| {
        on(&h, |st| st.task_send(&json!({"id":id,"text":text}), &[]));
    };
    // Said before its turn has come, it is part of it.
    send(&other, "빨간 걸로");
    tokio::time::sleep(Duration::from_millis(300)).await;
    assert_eq!(prompts(&tmp).len(), 1);
    send(&id, "내일 말고 모레로");
    let all = heard(&h, 2).await;
    assert_eq!(
        (&all[0]["workId"], &all[0]["text"], &all[0]["state"]),
        (&json!(id), &json!("새로 했어요"), &json!("done"))
    );
    assert_eq!(
        (&all[1]["workId"], &all[1]["state"]),
        (&json!(other), &json!("done"))
    );
    let mut seen = prompts(&tmp);
    seen.retain(|p| p.contains("\"kind\":\"task\""));
    assert_eq!(seen.len(), 3, "{seen:?}");
    let event = |p: &str| serde_json::from_str::<V>(p.rsplit("Event: ").next().unwrap()).unwrap();
    for (at, new, old) in [
        (1, "내일 말고 모레로", "SLOW-ONE"),
        (2, "빨간 걸로", "다른 일"),
    ] {
        let event = event(&seen[at]);
        assert_eq!(event["text"], new);
        assert_eq!(event["earlier"][0]["text"], old);
    }
    tokio::time::sleep(Duration::from_millis(300)).await;
    assert_eq!(reports(&h).len(), 2);
    // Nothing of it comes again after a restart.
    let left = on(&h, |st| st.scalar("SELECT max(seq) FROM deliveries", []));
    until("cursor", || {
        let cursor = fs::read_to_string(tmp.path().join("engine.cursor")).ok()?;
        (cursor.parse::<i64>().ok()? >= left - 2).then_some(())
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn a_task_can_be_stopped_right_after_it_was_changed() {
    let (tmp, h) = setup();
    let id = start(&h, "SLOW-ONE");
    told(&tmp, "SLOW-ONE").await;
    on(&h, |st| {
        st.task_send(&json!({"id":id,"text":"모레로"}), &[])?;
        st.task_send(&json!({"id":id,"stop":true}), &[])
    });
    let next = start(&h, "다음 일");
    let report = heard(&h, 1).await;
    assert_eq!((report.len(), &report[0]["workId"]), (1, &json!(next)));
    assert_eq!(state(&h, &id), "stopped");
}

#[tokio::test(flavor = "multi_thread")]
async fn what_comes_while_the_foreman_is_busy_with_a_task_is_not_lost() {
    let (tmp, h) = setup();
    let id = start(&h, "HOLD");
    told(&tmp, "HOLD").await;
    on(&h, |st| {
        st.task_send(&json!({"id":id,"text":"주차되는 곳으로"}), &[])
    });
    work_ended(&h, &id, "첫째 결과");
    work_ended(&h, &id, "둘째 결과");
    let all = chat_heard(&h, 3).await;
    assert_eq!(all[0]["text"], "새로 했어요");
    assert_eq!(all[2]["state"], "done");
    for words in ["주차되는 곳으로", "첫째 결과", "둘째 결과"] {
        told(&tmp, words).await;
    }
    assert_eq!(state(&h, &id), "done");
}

#[tokio::test(flavor = "multi_thread")]
async fn results_arrive_while_a_question_is_open_and_after_a_failure() {
    let (tmp, h) = setup();
    let id = start(&h, "WHICH-ONE");
    chat_heard(&h, 1).await;
    work_ended(&h, &id, "첫째 결과");
    told(&tmp, "첫째 결과").await;
    chat_heard(&h, 2).await;
    assert_eq!(state(&h, &id), "needs_input");
    foreman::report(
        &h,
        &json!({"task":id,"seq":1000}),
        "stopped",
        "못 했어요".into(),
    )
    .await;
    assert_eq!(state(&h, &id), "failed");
    work_ended(&h, &id, "둘째 결과");
    told(&tmp, "둘째 결과").await;
    chat_heard(&h, 4).await;
    // What the user stopped stays silent.
    on(&h, |st| st.task_send(&json!({"id":id,"text":"HOLD"}), &[]));
    on(&h, |st| st.task_send(&json!({"id":id,"stop":true}), &[]));
    work_ended(&h, &id, "셋째 결과");
    let next = start(&h, "다른 일");
    until("next", || (state(&h, &next) == "done").then_some(())).await;
    assert!(!prompts(&tmp).iter().any(|p| p.contains("셋째 결과")));
}

#[tokio::test(flavor = "multi_thread")]
async fn the_other_side_of_a_conversation_never_sees_what_the_ai_was_told() {
    let (_tmp, h) = setup();
    let event = json!({"kind":"program","extensionId":"bot","channelId":"chat","reply":true,
        "text":"SECRET-INSTRUCTION","lines":"WHOSE-DAY","wake":true});
    on(&h, |st| st.emit("engine", event));
    let sent = until("reply", || {
        let sent = on(&h, |st| {
            Ok(st.programs.get("bot").map(|p| p.outbox.clone()))
        });
        sent.filter(|o| !o.is_empty())
    })
    .await;
    assert_eq!(sent, [json!({"text":"그건 지금 확인할 수 없어요."})]);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_limit_that_lasts_is_told_once() {
    let (tmp, h) = setup_and(|dir| fs::write(dir.join("full"), "").unwrap());
    write(&h, "안녕");
    let card = says(&h, "사용 한도").await;
    let program = tmp.path().join("agent/fake-acp");
    for left in ["2 hours", "1 hour"] {
        h.care.failed(
            &program.to_string_lossy(),
            crate::care::Trouble::Full(left.into()),
            false,
        );
    }
    tokio::time::sleep(Duration::from_millis(300)).await;
    assert_eq!(newest(&h)["id"], card["id"]);
    // Pressing it tries again, which ends in one new card.
    answer(&h, &card, json!({"indices":[0]}));
    until("card", || {
        Some(newest(&h)).filter(|m| m["id"] != card["id"] && m["question"].is_object())
    })
    .await;
    let page = on(&h, |st| st.page("chat", 1_000_000));
    let cards = items(&page["messages"])
        .iter()
        .filter(|m| m["question"].is_object());
    assert_eq!(cards.count(), 2);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_brief_that_is_not_due_any_more_takes_no_turn() {
    let (tmp, h) = setup();
    for _ in 0..3 {
        on(&h, |st| st.ask_brief());
    }
    start(&h, "표를 찾는다");
    heard(&h, 1).await;
    assert!(!prompts(&tmp).iter().any(|p| p.contains("\"brief\"")));
}

#[test]
fn only_the_hub_can_use_its_own_buttons() {
    let forged = crate::programs::forged;
    for key in ["program.mail", "modori-hub-retry-3", "modori-permission-1"] {
        assert!(forged(&json!({"key":key})));
        assert!(forged(
            &json!({"text":"","blocks":[{"type":"text"},{"type":"buttons","key":key}]})
        ));
    }
    assert!(!forged(&json!({"key":"pick","blocks":[{"key":"pick"}]})));
}

#[tokio::test(flavor = "multi_thread")]
async fn work_started_for_one_message_does_not_stand_for_the_next() {
    let (_tmp, h) = setup();
    let key = h.turns.key("chat");
    h.turns.add(
        "chat",
        &json!({"kind":"message","id":"m1","channelId":"chat"}),
    );
    let call = json!({"key":key,"tool":"work_start","arguments":{"title":"찾기","task":"표"}});
    assistant::tool(&h, &call).await.unwrap();
    assert!(h.turns.handed("chat"));
    assert!(!h.turns.handed("chat"));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_call_talks_with_the_same_chat_as_long_as_it_is_on() {
    let (tmp, h) = setup();
    let say = |text: &str| {
        let call = json!({"id":"c1","kind":"turn","heard":"오후부터"});
        let b = json!({"text":text,"author":"owner","call":call});
        on(&h, |st| st.command(true, "chat", "send", &b, vec![]))
    };
    // Nobody listens yet, so it is only written down.
    assert!(say("먼저 한 말")["asked"].is_null());
    let mut heard = h.calls.open("c1");
    let asked = say("내 생일 WHOSE-DAY");
    assert_eq!(asked["asked"], true);
    let mut told = vec![];
    while told.last().is_none_or(|v: &V| v["type"] != "over") {
        let next = tokio::time::timeout(Duration::from_secs(10), heard.recv());
        told.push(next.await.unwrap().unwrap());
    }
    assert!(told.iter().all(|v| v["for"] == asked["id"]));
    let said = told.iter().find(|v| v["type"] == "said").unwrap();
    // It stands in the thread of the call and not in the chat.
    let lines = || {
        let page = on(&h, |st| st.page("call-c1", 1_000_000));
        items(&page["messages"])
            .iter()
            .rev()
            .cloned()
            .collect::<Vec<_>>()
    };
    let reply = lines().pop().unwrap();
    assert_eq!(reply["text"], said["text"]);
    assert_eq!(reply["call"], json!({"id":"c1","kind":"turn"}));
    assert_eq!(newest(&h)["works"][0]["id"], "call-c1");
    let asked = prompts(&tmp);
    let asked: Vec<_> = asked.iter().filter(|p| p.contains("read aloud")).collect();
    assert_eq!(asked.len(), 1);
    assert!(asked[0].contains("오후부터"));
    // What the foreman finds meanwhile is said too. A typed message is not.
    start(&h, "표를 찾는다");
    let next = async {
        loop {
            let v = heard.recv().await.unwrap();
            if v["type"] == "said" && v["for"].is_null() {
                break v;
            }
        }
    };
    let news = tokio::time::timeout(Duration::from_secs(10), next)
        .await
        .unwrap();
    assert!(!s(&news["text"]).is_empty());
    // A second call ends the first, and a call that is over is only written down.
    drop(h.calls.open("c2"));
    let next = async { while heard.recv().await.unwrap()["type"] != "replaced" {} };
    tokio::time::timeout(Duration::from_secs(10), next)
        .await
        .unwrap();
    assert!(say("끊긴 뒤")["asked"].is_null());
    // Afterwards the owner's words are written down as they were understood.
    let end = json!({"text":"통화 종료","call":{"id":"c1","kind":"end","seconds":65}});
    on(&h, |st| st.command(true, "chat", "send", &end, vec![]));
    until("the right words", || {
        (lines()[0]["text"] == "내 생일이 언제야?").then_some(())
    })
    .await;
    let after = lines();
    assert_eq!(after[0]["raw"], "먼저 한 말");
    assert_eq!(after[1]["text"], "내 생일 WHOSE-DAY");
    assert!(after.iter().all(|m| m["text"] != "남의 말"));
    let list = on(&h, |st| st.directory(false))["threads"].clone();
    let call = items(&list).iter().find(|t| t["id"] == "call-c1").unwrap();
    assert_eq!(call["title"], "생일 묻기 · 1분 5초");
    // The chat holds what was found, and nothing of what was said in the call.
    let page = on(&h, |st| st.page("chat", 1_000_000));
    for m in items(&page["messages"]) {
        assert!(m["call"].is_null() && !s(&m["text"]).contains("생일 묻기"));
        assert!(after.iter().all(|line| line["text"] != m["text"]), "{m}");
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn a_hand_over_stands_under_the_answer_and_is_not_said_again() {
    let (tmp, h) = setup();
    let post = |id: &str, author: &str, text: &str| {
        let mut m = json!({"id":id,"author":author,"text":text});
        if id == "a1" {
            m["answers"] = json!("m1");
        }
        on(&h, |st| st.execute_insert(id, "chat", &m).map(drop));
    };
    let hand = |title: &str, ai: Option<&str>, asked: &str| {
        let id = on(&h, |st| {
            let args = json!({"title":title,"task":"SLOW-ONE"});
            Ok(s(&st.hand_over(&args, None)?["id"]).to_owned())
        });
        let mut work = json!({"id":id,"title":title});
        if let Some(ai) = ai {
            work["ai"] = json!(ai);
        }
        let event = json!({"kind":"work","channelId":"chat","text":"","askedIn":asked,"state":"started","handed":[work],"timestamp":now(),"wake":true});
        on(&h, |st| st.emit("engine", event));
        id
    };
    let opens = |id: String| {
        let h = &h;
        async move {
            until("the line", || {
                let page = on(h, |st| st.page("chat", 1_000_000));
                let opens = |m: &&V| items(&m["works"]).iter().any(|w| w["id"] == json!(id));
                items(&page["messages"]).iter().find(opens).cloned()
            })
            .await
        }
    };
    let before = prompts(&tmp).len();
    // What the hub says about itself is no answer.
    post("n1", "engine", "준비하고 있어요");
    post("a1", "engine", "찾아볼게요");
    for title in ["하나", "둘"] {
        let m = opens(hand(title, Some("Claude Code"), "m1")).await;
        assert_eq!((&m["id"], &m["text"]), (&json!("a1"), &json!("찾아볼게요")));
    }
    assert_eq!(items(&newest(&h)["works"]).len(), 2);
    // Out of sight, or without an answer to stand under, it is said.
    for n in 0..3 {
        post(&format!("x{n}"), "owner", "딴 얘기");
    }
    let m = opens(hand("셋", Some("Claude Code"), "m1")).await;
    assert_eq!(
        m["text"],
        "'셋' 작업은 Claude Code에 맡겼어요. 끝나면 알려 드릴게요."
    );
    let m = opens(hand("넷", None, "x2")).await;
    assert_eq!(m["id"], json!(newest(&h)["id"]));
    // A real answer notes what it answers.
    write(&h, "안녕");
    let asked = newest(&h)["id"].clone();
    until("the answer", || {
        let page = on(&h, |st| st.page("chat", 1_000_000));
        let answers = |m: &V| m["answers"] == asked;
        items(&page["messages"]).iter().any(answers).then_some(())
    })
    .await;
    // No AI of the chat was asked for any of it.
    let chat = |p: &&String| p.contains("\"handed\"");
    assert_eq!(prompts(&tmp)[before..].iter().filter(chat).count(), 0);
}

#[tokio::test(flavor = "multi_thread")]
async fn the_foreman_reads_once_what_the_chat_has_said() {
    let (tmp, h) = setup();
    let m = json!({"id":"a1","author":"engine","text":"17:42에 다시 볼게요"});
    on(&h, |st| st.execute_insert("a1", "chat", &m).map(drop));
    let asked = |word: &'static str| {
        let tmp = &tmp;
        async move {
            until(word, || {
                prompts(tmp)
                    .into_iter()
                    .find(|p| p.contains("\"kind\":\"task\"") && p.contains(word))
            })
            .await
        }
    };
    start(&h, "첫 번째 표");
    let first = asked("첫 번째 표").await;
    assert!(first.contains("17:42에 다시") && first.contains("\"heard\""));
    start(&h, "두 번째 표");
    assert!(!asked("두 번째 표").await.contains("17:42에 다시"));
    // After its conversation was shortened it reads it again.
    on(&h, |st| st.hear_again());
    start(&h, "세 번째 표");
    assert!(asked("세 번째 표").await.contains("17:42에 다시"));
}
