use super::*;
use crate::knowledge::Asked;
use chrono::NaiveDateTime;

fn at(text: &str) -> NaiveDateTime {
    NaiveDateTime::parse_from_str(text, "%Y-%m-%dT%H:%M").unwrap()
}
fn told() -> Asked {
    Asked {
        told: true,
        messages: vec![],
    }
}
/// A Wednesday.
const NOW: &str = "2026-12-23T10:00";
fn save(st: &Store, b: V) -> V {
    st.commitment_save(&b, None, &told(), at(NOW)).unwrap()
}
fn refused(st: &Store, b: V) -> String {
    st.commitment_save(&b, None, &told(), at(NOW))
        .unwrap_err()
        .to_string()
}
fn id(v: &V) -> String {
    s(&v["commitment"]["id"]).into()
}
fn open(st: &Store, now: &str) -> Vec<V> {
    items(&st.commitments(at(now)).unwrap()["open"]).to_vec()
}
/// The oldest first.
fn chat(st: &Store) -> Vec<V> {
    let mut list = items(&st.page("chat", i64::MAX >> 11).unwrap()["messages"]).to_vec();
    list.sort_by_key(|m| n(&m["seq"]));
    list
}
fn press(st: &Store, m: &V, index: usize, now: &str) -> String {
    st.reminder_answered(&m["reminder"], index, at(now))
        .unwrap()
}

#[test]
fn what_is_saved_says_its_weekday_and_when_it_rings() {
    let (_tmp, st) = fixture();
    let v = save(
        &st,
        json!({"title":"치과","kind":"appointment","due":"2026-12-25T15:00","place":"강남역"}),
    );
    assert_eq!(v["commitment"]["due"], "2026-12-25T15:00 (Fri)");
    assert_eq!(v["commitment"]["remind"], json!(["2026-12-25T14:00 (Fri)"]));
    // The same day is shown, the same thing is not kept twice.
    let v = save(&st, json!({"title":"케이크 찾기","due":"2026-12-25"}));
    assert_eq!(v["commitment"]["remind"], json!(["2026-12-25T09:00 (Fri)"]));
    assert_eq!(v["sameDay"][0]["title"], "치과");
    let v = save(&st, json!({"title":"케이크 찾기","due":"2026-12-25"}));
    assert_eq!(v["note"], "already there");
    // Soon: an hour before is over already.
    let ring =
        |due: &str| save(&st, json!({"title":due,"due":due}))["commitment"]["remind"].clone();
    assert_eq!(ring("2026-12-23T10:40"), json!(["2026-12-23T10:30 (Wed)"]));
    assert_eq!(ring("2026-12-23T10:05"), json!(["2026-12-23T10:05 (Wed)"]));
    let v = save(&st, json!({"title":"우유","due":"2026-12-23"}));
    assert!(s(&v["note"]).starts_with("nothing will ring"), "{v}");
    // Without a time there is nothing to ring, and no word about it.
    let v = save(&st, json!({"title":"책 반납"}));
    assert_eq!(
        (&v["commitment"]["remind"], v.get("note")),
        (&json!([]), None)
    );
    // Seconds and a zone are understood as well.
    let zoned = chrono::Local::now() + chrono::Duration::days(400);
    let v = save(&st, json!({"title":"먼 일","due":zoned.to_rfc3339()}));
    assert!(s(&v["commitment"]["due"]).starts_with(&zoned.format("%Y-%m-%dT%H:%M").to_string()));

    assert!(
        refused(&st, json!({"title":"어제 일","due":"2026-12-22T15:00"})).contains("in the past")
    );
    assert!(refused(&st, json!({"title":"x","due":"금요일"})).contains("YYYY-MM-DD"));
    assert!(
        refused(&st, json!({"title":"x","remind":["2026-12-25T09:00"]})).contains("needs `due`")
    );
    assert!(
        refused(
            &st,
            json!({"title":"x","due":"2026-12-25","remind":["2026-12-20T09:00"]})
        )
        .contains("coming")
    );
    assert!(
        refused(
            &st,
            json!({"title":"비밀번호는 hunter22","due":"2026-12-25"})
        )
        .contains("never stored")
    );
    let guess = Asked {
        told: false,
        messages: vec![],
    };
    assert!(
        st.commitment_save(&json!({"title":"x"}), None, &guess, at(NOW))
            .is_err()
    );
}

#[test]
fn a_moved_one_rings_as_long_before_as_it_did() {
    let (_tmp, st) = fixture();
    let v = save(
        &st,
        json!({"title":"회의","kind":"appointment","due":"2026-12-24T15:00",
        "remind":["2026-12-24T12:00","2026-12-24T14:50"]}),
    );
    let id = id(&v);
    let v = save(&st, json!({"id":id,"due":"2026-12-28T11:00"}));
    assert_eq!(
        v["commitment"]["remind"],
        json!(["2026-12-28T08:00 (Mon)", "2026-12-28T10:50 (Mon)"])
    );
    assert_eq!(v["commitment"]["title"], "회의");
    let v = save(&st, json!({"id":id,"person":"지은","remind":[]}));
    assert_eq!(v["commitment"]["remind"], json!([]));
    let v = save(&st, json!({"id":id,"due":"2026-12-29"}));
    assert_eq!(v["commitment"]["remind"], json!(["2026-12-29T09:00 (Tue)"]));
    save(&st, json!({"id":id,"cancel":true}));
    assert!(open(&st, NOW).is_empty());
    let all = st.commitment_list(&json!({"past":true}), at(NOW)).unwrap();
    assert_eq!(all["commitments"][0]["state"], "cancelled");
    let v = save(&st, json!({"id":id,"title":"팀 회의"}));
    assert_eq!(v["commitment"]["state"], "cancelled");
    let v = save(&st, json!({"id":id,"due":"2026-12-30"}));
    assert_eq!(v["commitment"]["state"], "open");
    save(&st, json!({"id":id,"delete":true}));
    assert!(
        st.commitment_save(&json!({"id":id,"done":true}), None, &told(), at(NOW))
            .is_err()
    );
}

#[test]
fn a_reminder_rings_once_and_without_ending_the_work_in_progress() {
    let (_tmp, mut st) = fixture();
    send(&mut st, false, "지금 하는 일");
    st.command(true, "chat", "typing-start", &json!({"maxSec":600}), vec![])
        .unwrap();
    save(
        &st,
        json!({"title":"치과","kind":"appointment","due":"2026-12-23T15:00","place":"강남역","person":"지은"}),
    );
    assert!(!st.ring(at("2026-12-23T13:59")).unwrap());
    assert!(st.ring(at("2026-12-23T14:00")).unwrap());
    assert!(!st.ring(at("2026-12-23T14:00")).unwrap());
    let m = chat(&st).pop().unwrap();
    assert_eq!(
        m["text"],
        "⏰ 치과\n오늘 오후 3:00 · 강남역 · 지은 · 1시간 뒤"
    );
    assert_eq!(
        m["question"]["options"],
        json!(["완료", "1시간 뒤", "내일"])
    );
    let typing: i64 = st
        .scalar("SELECT typingUntil FROM rooms WHERE id='chat'", [])
        .unwrap();
    assert!(typing > ms());
    assert_eq!(st.scalar("SELECT count(*) FROM replied", []).unwrap(), 0);
    assert_eq!(
        st.scalar("SELECT count(*) FROM deliveries WHERE audience='phone'", [])
            .unwrap(),
        1
    );
    // Later, and it rings again at that time.
    assert_eq!(
        press(&st, &m, 1, "2026-12-23T14:05"),
        "오늘 오후 3:05에 다시 알려 드려요"
    );
    assert!(!st.ring(at("2026-12-23T15:04")).unwrap());
    assert!(st.ring(at("2026-12-23T15:05")).unwrap());
    let m = chat(&st).pop().unwrap();
    assert_eq!(
        press(&st, &m, 2, "2026-12-23T15:06"),
        "내일 오후 3:05에 다시 알려 드려요"
    );
    // It waits for that one, then it is over by itself.
    st.ring(at("2026-12-23T23:00")).unwrap();
    assert_eq!(open(&st, "2026-12-23T23:00").len(), 1);
    assert!(st.ring(at("2026-12-24T15:05")).unwrap());
    st.ring(at("2026-12-24T15:06")).unwrap();
    assert!(open(&st, "2026-12-24T15:06").is_empty());
}

#[test]
fn a_task_stays_until_it_is_done_and_the_buttons_go_with_it() {
    let (_tmp, mut st) = fixture();
    let v = save(&st, json!({"title":"보고서","due":"2026-12-23T12:00"}));
    st.ring(at("2026-12-23T11:00")).unwrap();
    st.ring(at("2026-12-25T11:00")).unwrap();
    let list = st
        .commitment_list(&json!({}), at("2026-12-25T11:00"))
        .unwrap();
    assert_eq!(list["commitments"][0]["overdue"], true);
    // Done in words, not with the button.
    save(&st, json!({"id":id(&v),"done":true}));
    let m = chat(&st).pop().unwrap();
    assert_eq!((&m["closed"], &m["answer"]), (&json!(true), &json!("완료")));
    assert_eq!(
        press(
            &st,
            &json!({"reminder":{"id":"c_gone","due":"","at":""}}),
            0,
            NOW
        ),
        "지워진 약속이에요"
    );
}

#[test]
fn a_missed_reminder_comes_once_and_says_that_it_is_late() {
    let (_tmp, mut st) = fixture();
    save(
        &st,
        json!({"title":"치과","kind":"appointment","due":"2026-12-23T15:00",
        "remind":["2026-12-23T12:00","2026-12-23T14:00"]}),
    );
    save(
        &st,
        json!({"title":"약","due":"2026-12-23T22:00","repeat":"daily","remind":["2026-12-23T22:00"]}),
    );
    // The computer was off for three days.
    assert!(st.ring(at("2026-12-26T09:00")).unwrap());
    let texts: Vec<_> = chat(&st).iter().map(|m| s(&m["text"]).to_owned()).collect();
    assert_eq!(
        texts,
        [
            "⏰ 늦은 알림: 치과\n12월 23일(수) 오후 3:00\n허브가 쉬고 있어서 제때 알리지 못했어요.",
            "⏰ 늦은 알림: 약\n12월 23일(수) 오후 10:00\n허브가 쉬고 있어서 제때 알리지 못했어요."
        ]
    );
    assert!(!st.ring(at("2026-12-26T09:01")).unwrap());
    let rows = open(&st, "2026-12-26T09:01");
    assert_eq!(
        (rows.len(), &rows[0]["due"]),
        (1, &json!("2026-12-26T22:00"))
    );
    assert_eq!(rows[0]["remind"], json!(["2026-12-26T22:00"]));
}

#[test]
fn what_repeats_goes_on_to_its_next_time() {
    let (_tmp, mut st) = fixture();
    let next = |st: &Store, title: &str, due: &str, repeat: &str| {
        let v = save(st, json!({"title":title,"due":due,"repeat":repeat}));
        s(&v["commitment"]["due"]).to_owned()
    };
    // The first one follows the rule too.
    assert_eq!(
        next(&st, "출근", "2026-12-26T09:00", "weekdays"),
        "2026-12-28T09:00 (Mon)"
    );
    assert_eq!(
        next(&st, "분리수거", "2026-12-21", "weekly"),
        "2026-12-28 (Mon)"
    );
    assert_eq!(
        next(&st, "월세", "2026-10-31", "monthly"),
        "2026-12-31 (Thu)"
    );
    assert_eq!(
        next(&st, "기념일", "2024-02-29", "yearly"),
        "2027-02-28 (Sun)"
    );
    let v = save(
        &st,
        json!({"title":"약","due":"2026-12-23T22:00","repeat":"daily","remind":["2026-12-23T21:50"]}),
    );
    let due = |st: &Store, title: &str, now: &str| {
        open(st, now)
            .iter()
            .find(|c| c["title"] == title)
            .map(|c| s(&c["due"]).to_owned())
    };
    // Pressed before its time: today is over, tomorrow is not.
    st.ring(at("2026-12-23T21:50")).unwrap();
    let m = chat(&st).pop().unwrap();
    assert_eq!(press(&st, &m, 0, "2026-12-23T21:51"), "완료");
    assert_eq!(due(&st, "약", NOW).unwrap(), "2026-12-24T22:00");
    // Pressed the next day, when it has gone on already.
    st.ring(at("2026-12-24T21:50")).unwrap();
    let m = chat(&st).pop().unwrap();
    st.ring(at("2026-12-24T22:00")).unwrap();
    assert_eq!(due(&st, "약", NOW).unwrap(), "2026-12-25T22:00");
    // A later reminder is about the evening before and survives the next one.
    assert_eq!(
        press(&st, &m, 1, "2026-12-24T23:30"),
        "내일 오전 12:30에 다시 알려 드려요"
    );
    st.ring(at("2026-12-25T00:30")).unwrap();
    let again = chat(&st).pop().unwrap();
    assert_eq!(again["text"], "⏰ 약\n어제 오후 10:00");
    press(&st, &again, 0, "2026-12-25T00:31");
    assert_eq!(due(&st, "약", NOW).unwrap(), "2026-12-25T22:00");
    // The last day of each month.
    st.ring(at("2027-01-01T00:00")).unwrap();
    assert_eq!(due(&st, "월세", NOW).unwrap(), "2027-01-31");
    st.ring(at("2027-02-01T00:00")).unwrap();
    assert_eq!(due(&st, "월세", NOW).unwrap(), "2027-02-28");
    st.ring(at("2027-03-01T00:00")).unwrap();
    assert_eq!(due(&st, "월세", NOW).unwrap(), "2027-03-31");
    save(&st, json!({"id":id(&v),"cancel":true}));
    assert_eq!(due(&st, "약", NOW), None);
    // The first time was said as today's, which is over. So was its reminder.
    let v = save(
        &st,
        json!({"title":"스트레칭","due":"2026-12-23T09:00","repeat":"daily","remind":["2026-12-23T08:55"]}),
    );
    assert_eq!(v["commitment"]["remind"], json!(["2026-12-24T08:55 (Thu)"]));
}

#[tokio::test]
async fn the_owner_sees_and_changes_them_and_the_button_asks_no_ai() {
    let (_tmp, st) = fixture();
    let h = hub(st);
    let caps = req(&h, "capabilities", USER, true, None).await.1;
    assert!(caps["commitments"].is_null());
    let tomorrow = (chrono::Local::now() + chrono::Duration::days(1))
        .format("%Y-%m-%dT%H:%M")
        .to_string();
    let body = json!({"action":"save","title":"치과","kind":"appointment","due":tomorrow});
    assert_eq!(
        req(&h, "commitments", "foreign", true, Some(body.clone()))
            .await
            .0,
        401
    );
    assert_eq!(
        req(&h, "commitments", USER, false, Some(body.clone()))
            .await
            .0,
        403
    );
    assert_eq!(req(&h, "commitments", USER, true, Some(body)).await.0, 200);
    let list = req(&h, "commitments", USER, true, None).await.1;
    let id = s(&list["open"][0]["id"]).to_owned();
    assert_eq!(list["open"][0]["due"], json!(tomorrow));
    let caps = req(&h, "capabilities", USER, true, None).await.1;
    assert_eq!(caps["commitments"]["today"], 0);
    let edit = json!({"action":"save","id":id,"title":"치과 검진","before":[-1440,-30],"repeat":"monthly","person":""});
    assert_eq!(req(&h, "commitments", USER, true, Some(edit)).await.0, 200);
    let list = req(&h, "commitments", USER, true, None).await.1;
    let row = &list["open"][0];
    assert_eq!(
        (&row["title"], &row["before"], &row["due"]),
        (&json!("치과 검진"), &json!([-1440, -30]), &json!(tomorrow))
    );
    let edit = json!({"action":"save","id":id,"title":"치과","before":[-60],"repeat":""});
    assert_eq!(req(&h, "commitments", USER, true, Some(edit)).await.0, 200);
    for bad in [
        json!({"action":"save","id":id,"before":["1"]}),
        json!({"action":"save","title":"x","remind":[]}),
        json!({"action":"save","title":" "}),
    ] {
        assert_eq!(req(&h, "commitments", USER, true, Some(bad)).await.0, 400);
    }
    let act = |action: &str| Some(json!({"action":action,"id":id}));
    assert_eq!(
        req(&h, "commitments", USER, true, act("explode")).await.0,
        400
    );
    assert_eq!(
        req(
            &h,
            "commitments",
            USER,
            true,
            Some(json!({"action":"done","id":"c_none"}))
        )
        .await
        .0,
        404
    );
    for (action, open) in [("done", 0), ("reopen", 1), ("cancel", 0), ("reopen", 1)] {
        assert_eq!(req(&h, "commitments", USER, true, act(action)).await.0, 200);
        let list = req(&h, "commitments", USER, true, None).await.1;
        assert_eq!(items(&list["open"]).len(), open, "{action}");
    }
    let late = chrono::Local::now().naive_local() + chrono::Duration::hours(23);
    h.run(move |st| st.ring(late)).await.unwrap();
    let page = req(&h, "rooms/chat/messages", USER, true, None).await.1;
    let m = &page["messages"][0];
    let answer = json!({"messageId":m["id"],"indices":[0]});
    let typed = json!({"messageId":m["id"],"text":"나중에"});
    assert_eq!(
        req(&h, "rooms/chat/answer", USER, true, Some(typed))
            .await
            .0,
        400
    );
    assert_eq!(
        req(&h, "rooms/chat/answer", USER, true, Some(answer.clone()))
            .await
            .0,
        200
    );
    assert_eq!(
        req(&h, "rooms/chat/answer", USER, true, Some(answer))
            .await
            .0,
        409
    );
    let page = req(&h, "rooms/chat/messages", USER, true, None).await.1;
    assert_eq!(page["messages"][0]["answer"], "완료");
    let asked = h
        .run(|st| {
            st.scalar(
                "SELECT count(*) FROM deliveries WHERE audience='engine'",
                [],
            )
        })
        .await
        .unwrap();
    assert_eq!(asked, 0);
    assert_eq!(
        req(&h, "commitments", USER, true, act("delete")).await.0,
        200
    );
    let list = req(&h, "commitments", USER, true, None).await.1;
    assert_eq!(list, json!({"open":[],"past":[]}));
}
