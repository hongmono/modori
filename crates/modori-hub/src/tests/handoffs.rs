//! The list of work in progress: read by programs, noted by the assistant, or its own.
use super::*;

fn put(st: &Store, path: &str, v: V) {
    let file = st.c.workspace().join(path);
    fs::create_dir_all(file.parent().unwrap()).unwrap();
    fs::write(file, v.to_string()).unwrap();
}
fn ago(minutes: i64) -> String {
    (Utc::now() - chrono::Duration::minutes(minutes)).to_rfc3339()
}
fn ready() -> (tempfile::TempDir, Store) {
    let (tmp, mut st) = fixture();
    put(
        &st,
        "extensions/tasks.json",
        json!({"name":"작업","surfaces":[{"kind":"tasks","id":"tasks"}]}),
    );
    st.poll_files().unwrap();
    (tmp, st)
}
fn read(st: &Store, sessions: V) {
    put(
        st,
        "data/tasks.json",
        json!({"tasks":[],"sessions":sessions}),
    )
}
fn note(st: &Store, handoffs: V) {
    put(st, "data/handoffs.json", json!({"handoffs":handoffs}))
}
fn rows(st: &mut Store) -> Vec<V> {
    items(&st.rpc("sessions", V::Null).unwrap()["sessions"]).to_vec()
}
fn dot(st: &mut Store) -> i64 {
    n(&st.dashboard(&["dashboard"], &V::Null).unwrap()["counts"]["needsInput"])
}
fn told(st: &Store) -> Vec<String> {
    items(&st.page("chat", i64::MAX >> 11).unwrap()["messages"])
        .iter()
        .map(|m| s(&m["text"]).to_owned())
        .collect()
}

#[test]
fn five_states_are_read_and_earlier_apps_still_understand_them() {
    let (_tmp, mut st) = ready();
    let states = ["working", "needs_input", "waiting", "stopped", "done"];
    read(
        &st,
        json!(
            states
                .iter()
                .map(|v| json!({"id":v,"title":v,"state":v,"source":"tool","waitingOn":"리뷰","link":"https://example.com/a"}))
                .collect::<Vec<_>>()
        ),
    );
    assert_eq!(st.file_problems(), Vec::<String>::new());
    let got = rows(&mut st);
    let look = |key: &str| {
        got.iter()
            .map(|r| s(&r[key]).to_owned())
            .collect::<Vec<_>>()
    };
    assert_eq!(
        look("state"),
        ["working", "needs_input", "working", "needs_input", "done"]
    );
    assert_eq!(look("status"), ["", "", "waiting", "stopped", ""]);
    assert_eq!(got[2]["pending"], true);
    assert_eq!(got[2]["waitingOn"], "리뷰");
    assert_eq!(got[0]["source"], "tool");
    assert_eq!(got[0]["link"], "https://example.com/a");

    read(&st, json!([{"id":"a","title":"a","state":"paused"}]));
    assert!(st.file_problems()[0].contains("waiting, stopped"));
    put(&st, "data/handoffs.json", json!([]));
    assert!(st.file_problems()[1].starts_with("data/handoffs.json"));
}

#[test]
fn the_old_file_is_still_read_and_names_no_tool() {
    let (_tmp, mut st) = ready();
    put(
        &st,
        "data/tasks.json",
        json!({"tasks":[{"id":"a","title":"보고서","needsInput":true}],"disconnected":["macbook"],
            "sessions":[{"id":"s1","title":"문서 정리","state":"working","progress":"초안","steps":["자료"],"updatedAt":ago(30)}]}),
    );
    assert_eq!(st.file_problems(), Vec::<String>::new());
    let row = &rows(&mut st)[0];
    assert_eq!(row["progress"], "초안");
    // The program has just written the file. The work itself is older.
    assert!(row["stale"].is_null() && row["source"].is_null());
    assert_eq!(dot(&mut st), 1);
}

#[test]
fn an_answer_that_is_needed_lights_the_dot_and_is_told_once() {
    let (_tmp, mut st) = ready();
    let work = |state: &str, at: i64| json!([{"id":"s1","title":"문서 정리","state":state,"progress":"제목을 골라 주세요","source":"tool","updatedAt":ago(at)}]);
    // What was there before the hub knew the list is not news.
    read(
        &st,
        json!([{"id":"s0","title":"옛 일","state":"needs_input"}]),
    );
    st.refresh().unwrap();
    assert!(told(&st).is_empty());
    read(&st, work("working", 0));
    assert!(!st.refresh().unwrap());
    assert_eq!(dot(&mut st), 0);

    // The assistant is in the middle of a turn. Its own line stays.
    st.command(false, "chat", "send", &json!({"text":"요약해 줘"}), vec![])
        .unwrap();
    st.received_chat(1).unwrap();
    read(&st, work("needs_input", 0));
    assert!(st.refresh().unwrap());
    assert_eq!(dot(&mut st), 1);
    assert_eq!(
        told(&st)[0],
        "답이 필요한 일이 있어요 · 문서 정리 (tool)\n제목을 골라 주세요"
    );
    let chat = st.rooms().unwrap().remove(0);
    assert_eq!(chat["status"], "읽었어요, 생각 중…");
    let phone = st.deliveries(false, Some(0), true).unwrap();
    let last = items(&phone["events"]).last().unwrap().clone();
    assert!(s(&last["preview"]).starts_with("답이 필요한 일이 있어요"));

    // Neither another round, a restart, a broken file nor a missed read tells it again.
    let count = told(&st).len();
    assert!(!st.refresh().unwrap());
    let c = st.c.clone();
    drop(st);
    let mut st = Store::open(c).unwrap();
    assert!(!st.refresh().unwrap());
    fs::write(st.c.workspace().join("data/tasks.json"), "{").unwrap();
    assert!(!st.refresh().unwrap());
    read(&st, json!([]));
    assert!(!st.refresh().unwrap());
    read(&st, work("needs_input", 0));
    assert!(!st.refresh().unwrap());
    assert_eq!(told(&st).len(), count);

    // Done is told by the assistant. Stopped is told here, and leaves the dot after a day.
    read(&st, work("done", 0));
    assert!(!st.refresh().unwrap());
    assert_eq!(dot(&mut st), 0);
    read(&st, work("stopped", 0));
    assert!(st.refresh().unwrap());
    assert!(told(&st)[0].starts_with("맡긴 일이 멈췄어요 · 문서 정리"));
    assert_eq!(dot(&mut st), 1);
    read(&st, work("stopped", 1500));
    assert_eq!(dot(&mut st), 0);
}

#[test]
fn nothing_is_told_while_the_list_is_off() {
    let (_tmp, mut st) = ready();
    st.refresh().unwrap();
    put(
        &st,
        "extensions/tasks.json",
        json!({"name":"작업","enabled":false,"surfaces":[{"kind":"tasks","id":"tasks"}]}),
    );
    st.poll_files().unwrap();
    read(
        &st,
        json!([{"id":"s1","title":"문서","state":"needs_input"}]),
    );
    assert!(!st.refresh().unwrap());
    assert!(told(&st).is_empty());
}

#[test]
fn work_nobody_has_checked_is_marked_row_by_row() {
    let (_tmp, mut st) = ready();
    read(
        &st,
        json!([{"id":"old","title":"a","state":"working","progressAt":ago(12)},
            {"id":"new","title":"b","state":"working","progressAt":ago(1),"updatedAt":ago(60)},
            {"id":"over","title":"c","state":"done","progressAt":ago(12)}]),
    );
    note(
        &st,
        json!([{"id":"mine","title":"d","state":"working","updatedAt":ago(30)},
            {"id":"lost","title":"e","state":"working","updatedAt":ago(90)},
            {"id":"review","title":"f","state":"waiting","waitingOn":"리뷰","updatedAt":ago(300)}]),
    );
    let stale = |st: &mut Store| {
        rows(st)
            .iter()
            .filter(|r| flag(&r["stale"]))
            .map(|r| s(&r["id"]).to_owned())
            .collect::<Vec<_>>()
    };
    assert_eq!(stale(&mut st), ["old", "lost"]);

    // Without a time of its own a row is as old as the file: the program has stopped.
    read(&st, json!([{"id":"s1","title":"a","state":"working"}]));
    st.refresh().unwrap();
    assert_eq!(stale(&mut st), ["lost"]);
    let file = fs::File::options()
        .write(true)
        .open(st.c.workspace().join("data/tasks.json"))
        .unwrap();
    file.set_modified(std::time::SystemTime::now() - Duration::from_secs(720))
        .unwrap();
    assert_eq!(stale(&mut st), ["s1", "lost"]);
    let last = st
        .scalar("SELECT coalesce(max(id),0) FROM events", [])
        .unwrap();
    st.refresh().unwrap();
    assert!(
        st.events(last)
            .unwrap()
            .iter()
            .any(|e| e.kind == "session.changed")
    );

    // A program that reads less often says so.
    put(
        &st,
        "data/tasks.json",
        json!({"tasks":[],"staleMinutes":30,"sessions":[{"id":"s1","title":"a","progressAt":ago(12)}]}),
    );
    assert_eq!(stale(&mut st), ["lost"]);
    assert_eq!(st.file_problems(), Vec::<String>::new());
}

#[test]
fn both_files_meet_by_id_and_stay_after_a_restart() {
    let (_tmp, mut st) = ready();
    let asked = st
        .command(
            false,
            "chat",
            "send",
            &json!({"text":"문서를 정리해 줘"}),
            vec![],
        )
        .unwrap();
    put(
        &st,
        "data/tasks.json",
        json!({"tasks":[{"id":"gone","title":"x","needsInput":true}],"archivedIds":["gone"],
            "sessions":[{"id":"s1","title":"읽은 제목","state":"working","progress":"초안"},
                {"id":"s2","title":"비서가 잊은 일","state":"needs_input"}]}),
    );
    note(
        &st,
        json!([{"id":"s1","title":"적은 제목","state":"done","source":"tool","waitingOn":"리뷰","origin":asked["id"]},
            {"id":"build","title":"빌드","state":"waiting","waitingOn":"CI","source":"사람"},
            {"id":"gone","title":"보관한 일","state":"needs_input"}]),
    );
    let check = |st: &mut Store| {
        let got = rows(st);
        let ids: Vec<_> = got.iter().map(|r| s(&r["id"])).collect();
        assert_eq!(ids, ["s1", "s2", "build"]);
        // What the program saw decides. The assistant only adds to it.
        assert_eq!(
            (s(&got[0]["title"]), s(&got[0]["state"])),
            ("읽은 제목", "working")
        );
        assert_eq!(
            (s(&got[0]["source"]), s(&got[0]["waitingOn"])),
            ("tool", "리뷰")
        );
        assert_eq!(
            got[0]["origin"],
            json!({"room":"chat","seq":1,"text":"문서를 정리해 줘"})
        );
        assert!(got[0]["noted"].is_null() && got[2]["origin"].is_null());
        assert_eq!(dot(st), 1);
    };
    check(&mut st);
    let c = st.c.clone();
    drop(st);
    let mut st = Store::open(c).unwrap();
    check(&mut st);
    // The assistant hears about its open notes at the start of a turn.
    let context = st.room_context(&json!({"channelId":"chat"})).unwrap();
    let open: Vec<_> = items(&context["handoffs"])
        .iter()
        .map(|r| s(&r["id"]))
        .collect();
    assert_eq!(open, ["s1", "build"]);
    // A file with a mistake does not take the other one with it.
    fs::write(st.c.workspace().join("data/handoffs.json"), "{").unwrap();
    assert_eq!(rows(&mut st).len(), 2);
}

#[test]
fn a_turn_of_the_assistant_is_a_row_of_its_own() {
    let (_tmp, mut st) = ready();
    assert!(rows(&mut st).is_empty());
    st.command(
        false,
        "chat",
        "send",
        &json!({"text":"이번 주 일정을\n정리해 줘"}),
        vec![],
    )
    .unwrap();
    assert!(rows(&mut st).is_empty());
    st.received_chat(1).unwrap();
    st.command(
        true,
        "chat",
        "status",
        &json!({"text":"달력 보는 중"}),
        vec![],
    )
    .unwrap();
    let row = rows(&mut st).remove(0);
    assert_eq!(
        (s(&row["id"]), s(&row["title"])),
        ("own:chat", "이번 주 일정을 정리해 줘")
    );
    assert_eq!(
        (s(&row["progress"]), flag(&row["own"])),
        ("달력 보는 중", true)
    );
    assert_eq!(row["source"], st.c.profile.name.as_str());
    assert_eq!(row["origin"]["seq"], 1);
    assert_eq!(dot(&mut st), 0);
    st.refresh().unwrap();
    st.command(true, "chat", "send", &json!({"text":"정리했어요"}), vec![])
        .unwrap();
    assert!(rows(&mut st).is_empty());
    assert!(!st.refresh().unwrap());
}

/// The program is gone: the list is still served, and the character knows nothing.
#[tokio::test]
async fn a_list_without_its_program_is_served_as_unchecked() {
    let (_tmp, mut st) = ready();
    put(
        &st,
        "data/tasks.json",
        json!({"tasks":[],"sessions":[{"id":"s1","title":"a","progressAt":ago(12)}]}),
    );
    st.refresh().unwrap();
    let h = hub(st);
    let (code, body) = req(&h, "sessions", USER, false, None).await;
    assert_eq!(code, 200);
    assert_eq!(body["sessions"][0]["stale"], true);
}

/// A session can take many turns. The time on a row is that of its last one.
#[test]
fn a_row_carries_the_start_of_its_own_turn() {
    let (_tmp, mut st) = ready(); // The assistant's own turn starts with the message that asked for it.
    st.command(false, "chat", "send", &json!({"text":"정리해 줘"}), vec![])
        .unwrap();
    st.received_chat(1).unwrap();
    st.command(true, "chat", "status", &json!({"text":"보는 중"}), vec![])
        .unwrap();
    let own = rows(&mut st)
        .into_iter()
        .find(|r| r["id"] == "own:chat")
        .unwrap();
    assert_eq!(own["turnStartedAt"], own["startedAt"]);
    st.command(true, "chat", "send", &json!({"text":"정리했어요"}), vec![])
        .unwrap();

    let work = |state: &str, started: i64| json!([{"id":"s1","title":"빌드","state":state,"progress":"빌드 진행 중","startedAt":ago(started),"updatedAt":ago(0)}]);
    // Busy before the hub first read the list: nobody knows when this turn began.
    read(&st, work("working", 4200));
    st.refresh().unwrap();
    assert!(rows(&mut st)[0]["turnStartedAt"].is_null());
    // It rests, then a new instruction starts the next turn.
    read(&st, work("needs_input", 4200));
    st.refresh().unwrap();
    assert!(rows(&mut st)[0]["turnStartedAt"].is_null());
    read(&st, work("working", 4200));
    st.refresh().unwrap();
    let turn = rows(&mut st)[0]["turnStartedAt"].clone();
    let age = Utc::now().timestamp_millis() - at(&turn);
    assert!((0..60_000).contains(&age), "{turn}");
    // The same turn goes on and ends with it.
    read(&st, work("waiting", 4200));
    st.refresh().unwrap();
    assert_eq!(rows(&mut st)[0]["turnStartedAt"], turn);
    read(&st, work("done", 4200));
    st.refresh().unwrap();
    assert_eq!(rows(&mut st)[0]["turnStartedAt"], turn);

    // New work starts with its session. Old work that only now shows up has no known turn.
    let both = json!([
        {"id":"new","title":"새 일","state":"working","startedAt":ago(3),"updatedAt":ago(0)},
        {"id":"old","title":"옛 일","state":"working","startedAt":ago(600),"updatedAt":ago(0)},
    ]);
    read(&st, both);
    st.refresh().unwrap();
    let got = rows(&mut st);
    let row = |id: &str| got.iter().find(|r| r["id"] == id).unwrap().clone();
    assert_eq!(
        at(&row("new")["turnStartedAt"]) / 1000,
        at(&row("new")["startedAt"]) / 1000
    );
    assert!(row("old")["turnStartedAt"].is_null());

    // What the writer says wins, from either file.
    let said = ago(5);
    read(
        &st,
        json!([{"id":"s2","title":"리뷰","state":"working","startedAt":ago(3000),"turnStartedAt":said,"updatedAt":ago(0)}]),
    );
    note(
        &st,
        json!([{"id":"n1","title":"메모","state":"waiting","turnStartedAt":ago(7),"updatedAt":ago(0)}]),
    );
    st.refresh().unwrap();
    let got = rows(&mut st);
    let s2 = got.iter().find(|r| r["id"] == "s2").unwrap();
    assert_eq!(at(&s2["turnStartedAt"]) / 1000, at(&json!(said)) / 1000);
    assert!(!got.iter().find(|r| r["id"] == "n1").unwrap()["turnStartedAt"].is_null());
}
fn at(v: &V) -> i64 {
    chrono::DateTime::parse_from_rfc3339(s(v)).map_or(0, |t| t.timestamp_millis())
}

/// Work handed to another assistant is a row like a session of a tool. Who has it
/// is passed on as written. The field is provisional.
#[test]
fn who_has_the_work_is_passed_on() {
    let (_tmp, mut st) = ready();
    read(
        &st,
        json!([
            {"id":"t1","title":"빌드","state":"working","assignee":"t3","startedAt":ago(60),"updatedAt":ago(0)},
            {"id":"d1","title":"설계 검토","state":"working","updatedAt":ago(0)},
            {"id":"x1","title":"그냥 일","state":"working","assignee":"  ","updatedAt":ago(0)},
        ]),
    );
    note(
        &st,
        json!([
            {"id":"d1","title":"설계 검토","state":"waiting","assignee":"helper","assigneeName":"도우미","updatedAt":ago(0)},
            {"id":"m1","title":"이름 짓기","state":"waiting","assignee":"assistant","turnStartedAt":ago(3),"updatedAt":ago(0)},
            {"id":"n1","title":"사람에게","state":"waiting","assignee":"가".repeat(60),"updatedAt":ago(0)},
        ]),
    );
    assert_eq!(st.file_problems(), Vec::<String>::new());
    let got = rows(&mut st);
    let who = |id: &str| got.iter().find(|r| r["id"] == id).unwrap()["assignee"].clone();
    assert_eq!(who("t1"), "t3");
    // The program says nothing: the note of the assistant tells who has it.
    assert_eq!(who("d1"), "helper");
    let name = |id: &str| got.iter().find(|r| r["id"] == id).unwrap()["assigneeName"].clone();
    assert_eq!(name("d1"), "도우미");
    assert!(name("t1").is_null());
    assert_eq!(who("m1"), "assistant");
    assert!(who("x1").is_null());
    assert_eq!(s(&who("n1")).chars().count(), 40);
    let open = st.open_handoffs().unwrap();
    assert!(
        open.iter()
            .any(|r| r["id"] == "m1" && r["assignee"] == "assistant")
    );
}
