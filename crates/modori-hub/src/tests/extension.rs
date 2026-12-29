//! Extensions, posts, screens and programs that are only files in the folder.
use super::*;

fn put(st: &Store, path: &str, text: impl AsRef<[u8]>) {
    let file = st.c.workspace().join(path);
    fs::create_dir_all(file.parent().unwrap()).unwrap();
    fs::write(file, text).unwrap();
}
fn add(st: &Store, id: &str, v: V) {
    put(st, &format!("extensions/{id}.json"), v.to_string())
}
fn extension(st: &mut Store, id: &str) -> V {
    items(&st.capabilities().unwrap()["extensions"])
        .iter()
        .find(|e| e["id"] == id)
        .cloned()
        .unwrap_or_default()
}
fn room(st: &Store, id: &str) -> bool {
    st.rooms().unwrap().iter().any(|r| r["id"] == id)
}

#[test]
fn a_file_adds_changes_turns_off_and_removes_an_extension_without_a_restart() {
    let (_tmp, mut st) = fixture();
    st.poll_files().unwrap();
    add(
        &st,
        "english",
        json!({"name":"영어","channels":[{"id":"english","title":"영어","instructions":"쉬운 영어로 답한다."}],
            "commands":["hi",{"name":"정리","description":"요약","prompt":"세 줄로 정리한다."}]}),
    );
    assert!(st.poll_files().unwrap());
    assert!(!st.poll_files().unwrap());
    assert!(room(&st, "english"));
    assert_eq!(extension(&mut st, "english")["enabled"], true);
    let event = json!({"channelId":"english","command":"정리"});
    assert_eq!(
        st.room_context(&event).unwrap(),
        json!({"instructions":"쉬운 영어로 답한다.","commandPrompt":"세 줄로 정리한다."})
    );
    st.command(false, "english", "send", &json!({"text":"hello"}), vec![])
        .unwrap();

    // A broken file leaves the last good version in use and says why.
    put(&st, "extensions/english.json", "{");
    st.poll_files().unwrap();
    assert!(room(&st, "english"));
    assert!(st.file_problems()[0].starts_with("extensions/english.json"));

    add(
        &st,
        "english",
        json!({"name":"English","enabled":false,"channels":[{"id":"english","title":"English"}]}),
    );
    st.poll_files().unwrap();
    assert_eq!(st.file_problems(), Vec::<String>::new());
    assert_eq!(extension(&mut st, "english")["name"], "English");
    assert_eq!(extension(&mut st, "english")["enabled"], false);

    fs::remove_file(st.c.workspace().join("extensions/english.json")).unwrap();
    st.poll_files().unwrap();
    assert!(extension(&mut st, "english").is_null() && !room(&st, "english"));
    // The conversation comes back with the same id, also after a restart.
    let c = st.c.clone();
    drop(st);
    let mut st = Store::open(c).unwrap();
    add(
        &st,
        "english",
        json!({"name":"영어","channels":[{"id":"english","title":"영어"}]}),
    );
    st.poll_files().unwrap();
    assert!(room(&st, "english"));
    assert_eq!(
        st.scalar("SELECT count(*) FROM messages WHERE room='english'", [])
            .unwrap(),
        1
    );
}

#[test]
fn bad_extension_files_are_refused_and_taken_names_are_kept() {
    let (_tmp, mut st) = fixture();
    for (id, v) in [
        ("chat", json!({"name":"x"})),
        ("unknown", json!({"name":"x","shell":"rm"})),
        ("one", json!({"name":"x","program":{"run":[]}})),
        ("two", json!({"name":"x","program":{"run":["a"],"every":0}})),
        (
            "three",
            json!({"name":"x","channels":[{"id":"chat","title":"x"}]}),
        ),
    ] {
        add(&st, id, v)
    }
    st.poll_files().unwrap();
    assert_eq!(st.file_problems().len(), 5, "{:?}", st.file_problems());
    assert!(st.files.entries.is_empty());
}

#[test]
fn the_examples_work_as_they_are() {
    let (_tmp, mut st) = fixture();
    library::prepare(&st.c).unwrap();
    for (from, to) in [
        ("ledger.json", "screens/ledger.json"),
        ("todo.json", "screens/todo.json"),
        ("board.json", "extensions/recipes.json"),
        ("post.json", "posts/recipes/kimchi.json"),
        ("summary.json", "posts/recipes/_summary.json"),
        ("watcher.json", "extensions/watcher.json"),
        ("watcher.py", "programs/watcher/main.py"),
    ] {
        let file = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../hub/examples");
        put(&st, to, fs::read(file.join(from)).unwrap());
    }
    st.poll_files().unwrap();
    st.poll_screens().unwrap();
    assert_eq!(st.file_problems(), Vec::<String>::new());
    let board = st
        .show("recipes", &json!({"paged":"1","q":"간장"}), false)
        .unwrap();
    assert_eq!(board["page"]["total"], 1);
    assert_eq!(board["page"]["tags"], json!(["한식", "밥"]));
    assert!(!board["summary"].is_null() && !board["posts"][0]["panel"].is_null());
}

#[test]
fn posts_follow_their_files_and_keep_check_marks() {
    let (_tmp, mut st) = fixture();
    add(
        &st,
        "recipe",
        json!({"name":"레시피","channels":[{"id":"recipes","title":"레시피","kind":"forum"}]}),
    );
    let post =
        |title: &str| json!({"title":title,"tags":["한식"],"items":["밥","김치"]}).to_string();
    put(&st, "posts/recipes/a.json", post("볶음밥"));
    put(
        &st,
        "posts/recipes/b.json",
        json!({"title":"파스타","tags":["양식"]}).to_string(),
    );
    st.poll_files().unwrap();
    let show = |st: &mut Store, q: V| {
        let mut all = json!({"paged":"1"});
        for (k, v) in q.as_object().unwrap() {
            all[k] = v.clone()
        }
        st.show("recipes", &all, false).unwrap()
    };
    let all = show(&mut st, json!({}));
    assert_eq!(all["page"]["total"], 2);
    assert_eq!(
        show(&mut st, json!({"tag":"양식"}))["posts"][0]["title"],
        "파스타"
    );
    assert_eq!(
        show(&mut st, json!({"q":"김치"}))["posts"][0]["title"],
        "볶음밥"
    );
    assert_eq!(show(&mut st, json!({"q":"없음"}))["page"]["total"], 0);

    let found = show(&mut st, json!({"q":"김치"}));
    let p = &found["posts"][0];
    let item = p["detail"]["items"][0]["id"].clone();
    let version = found["contentVersion"].clone();
    st.edit_post(
        "recipes",
        &version,
        &json!({"contentVersion":version,"postId":p["id"],"widgetId":"items","itemId":item,"value":true}),
    )
    .unwrap();
    put(&st, "posts/recipes/a.json", post("김치볶음밥"));
    st.poll_files().unwrap();
    let again = show(&mut st, json!({"q":"김치볶음밥"}));
    assert_eq!(again["posts"][0]["id"], p["id"]);
    assert_eq!(again["posts"][0]["detail"]["checked"], json!([item]));

    put(&st, "posts/recipes/a.json", r#"{"title":"","x":1}"#);
    st.poll_files().unwrap();
    assert_eq!(show(&mut st, json!({}))["page"]["total"], 2);
    assert!(st.file_problems()[0].contains("posts/recipes/a.json"));
    fs::remove_file(st.c.workspace().join("posts/recipes/a.json")).unwrap();
    st.poll_files().unwrap();
    assert_eq!(show(&mut st, json!({}))["page"]["total"], 1);
}

#[test]
fn a_screen_adds_changes_and_deletes_rows_and_asks_the_assistant() {
    let (_tmp, mut st) = fixture();
    let mut doc: V =
        serde_json::from_str(include_str!("../../../../hub/examples/todo.json")).unwrap();
    doc["actions"]["coach"] = json!({"type":"ask","prompt":"다음 할 일을 골라 준다."});
    put(&st, "screens/todo.json", doc.to_string());
    st.poll_screens().unwrap();
    let act = |st: &Store, action: &str, values: V| {
        st.screen_action("todo", &json!({"action":action,"values":values}))
    };
    let rows = |st: &Store| items(&st.screen_page("todo", "0").unwrap()["data"]["rows"]).to_vec();
    act(&st, "add", json!({"text":"빨래"})).unwrap();
    let id = rows(&st)[1]["id"].clone();
    act(&st, "check", json!({"id":id,"done":true})).unwrap();
    assert_eq!(rows(&st)[1], json!({"id":id,"text":"빨래","done":true}));
    assert!(act(&st, "check", json!({"id":id,"done":"yes"})).is_err());
    assert!(act(&st, "remove", json!({"id":"none"})).is_err());
    act(&st, "remove", json!({"id":"1"})).unwrap();
    assert_eq!(rows(&st).len(), 1);
    let saved = read_json(st.c.workspace().join("data/todo.json")).unwrap();
    assert_eq!(saved["rows"][0]["text"], "빨래");
    act(&st, "coach", json!({})).unwrap();
    let last = st
        .scalar(
            "SELECT count(*) FROM deliveries WHERE audience='engine' AND json_extract(data,'$.kind')='screen'",
            [],
        )
        .unwrap();
    assert_eq!(last, 1);
}

#[test]
fn a_screen_counts_and_a_button_that_sends_other_values_is_reported() {
    let (_tmp, mut st) = fixture();
    let doc: V =
        serde_json::from_str(include_str!("../../../../hub/examples/counter.json")).unwrap();
    put(&st, "screens/counter.json", doc.to_string());
    st.poll_screens().unwrap();
    for (id, example) in [
        (
            "ledger",
            include_str!("../../../../hub/examples/ledger.json"),
        ),
        ("todo", include_str!("../../../../hub/examples/todo.json")),
    ] {
        put(&st, &format!("screens/{id}.json"), example);
    }
    assert_eq!(screens::problems(&st.c), Vec::<String>::new());
    let press = |action: &str| {
        st.screen_action("counter", &json!({"action":action,"values":{"id":"today"}}))
            .unwrap();
        st.screen_page("counter", "0").unwrap()["data"]["rows"][0].clone()
    };
    assert_eq!(press("less")["count"], 0);
    press("more");
    assert_eq!(
        press("more"),
        json!({"id":"today","count":2,"percent":25,"line":"오늘 2잔 / 8잔"})
    );
    assert_eq!(press("less")["line"], "오늘 1잔 / 8잔");

    // The hub refuses a press with more or fewer values, so the file check names them.
    let mut wrong = doc.clone();
    wrong["components"][5]["action"]["event"]["context"] = json!({"count":{"path":"count"}});
    put(&st, "screens/counter.json", wrong.to_string());
    let found = screens::problems(&st.c);
    assert!(found[0].contains("`id`이 없음") && found[1].contains("`count`을 동작이 쓰지 않음"));
    // A new row has nothing to count on.
    wrong["actions"]["more"] = json!({"type":"append","row":{"count":{"add":1}}});
    put(&st, "screens/counter.json", wrong.to_string());
    assert!(screens::problems(&st.c)[0].contains("actions 규칙"));
}

#[test]
fn tasks_and_usage_come_from_files() {
    let (_tmp, mut st) = fixture();
    put(
        &st,
        "data/tasks.json",
        json!({"tasks":[{"id":"a","title":"보고서","state":"active","checks":[{"what":"초안","done":true}]}],"sessions":[{"id":"s","title":"문서 정리","progress":"초안"}]}).to_string(),
    );
    put(
        &st,
        "data/usage.json",
        json!({"providers":[{"id":"claude","week":{"remaining":62},"credits":[{"amount":3.5,"unit":"USD"}]}]}).to_string(),
    );
    st.poll_files().unwrap();
    assert_eq!(st.file_tasks()[0]["check"]["passed"], 1);
    let sessions = st.rpc("sessions", V::Null).unwrap();
    assert_eq!(sessions["sessions"][0]["state"], "working");
    assert!(sessions["sessions"][0]["updatedAt"].is_string());
    assert_eq!(
        st.file_usage().unwrap()["providers"][0]["credits"][0]["kind"],
        "balance"
    );
    assert_eq!(
        st.file_usage().unwrap()["providers"][0]["week"]["remaining"],
        62
    );
    put(
        &st,
        "data/usage.json",
        r#"{"providers":[{"id":"claude","week":{"remaining":140}}]}"#,
    );
    assert!(st.file_problems()[0].contains("remaining"));
}

#[test]
fn the_day_and_missed_notices_come_from_a_file() {
    let (_tmp, mut st) = fixture();
    let empty = json!({"events":[],"notices":[]});
    assert_eq!(st.dashboard(&["today"], &V::Null).unwrap(), empty);
    let at = |hours: i64| (Utc::now() + chrono::Duration::hours(hours)).to_rfc3339();
    put(
        &st,
        "data/today.json",
        json!({
            "events":[
                {"title":"저녁 약속","at":at(5),"place":"집 앞","link":"javascript:alert(1)"},
                {"title":"끝난 회의","at":at(-2)},
                {"title":"긴 회의","at":at(-2),"end":at(1),"link":"https://example.com/meet"},
                {"title":"오늘 하루","at":at(-3),"allDay":true},
            ],
            "notices":[
                {"title":"예전 메일","source":"메일","at":at(-50)},
                {"title":"먼저 온 톡","source":"카카오톡","at":at(-3)},
                {"title":"새 메일","text":"답장이\n필요해요","source":"메일","at":at(-1)},
            ],
        })
        .to_string(),
    );
    assert!(st.file_problems().is_empty(), "{:?}", st.file_problems());
    let today = st.dashboard(&["today"], &V::Null).unwrap();
    let titles = |key: &str| {
        items(&today[key])
            .iter()
            .map(|v| s(&v["title"]).to_string())
            .collect::<Vec<_>>()
    };
    assert_eq!(titles("events"), ["오늘 하루", "긴 회의", "저녁 약속"]);
    assert_eq!(titles("notices"), ["새 메일", "먼저 온 톡"]);
    assert_eq!(today["notices"][0]["text"], "답장이 필요해요");
    assert_eq!(today["events"][1]["link"], "https://example.com/meet");
    // Only a web address can be opened from the app.
    assert!(today["events"][2]["link"].is_null());
    // A broken file is told to the assistant and never fails the app.
    put(&st, "data/today.json", r#"{"events":[{"title":"언제?"}]}"#);
    assert!(st.file_problems()[0].contains("events[0]"));
    assert_eq!(st.dashboard(&["today"], &V::Null).unwrap(), empty);
}

pub(super) mod programs {
    use super::*;
    use std::os::unix::fs::PermissionsExt;

    /// The guard itself is the hub's binary and is covered by `test-kit.py`.
    pub(in crate::tests) fn guard(st: &Store) {
        static ONCE: std::sync::Once = std::sync::Once::new();
        let _ = st;
        ONCE.call_once(|| {
            let dir = Box::leak(Box::new(tempfile::tempdir().unwrap()));
            let file = dir.path().join("guard");
            fs::write(&file, "#!/bin/sh\nshift\nexec \"$@\"\n").unwrap();
            fs::set_permissions(&file, fs::Permissions::from_mode(0o700)).unwrap();
            unsafe { env::set_var("MODORI_PROGRAM_GUARD", file) }
        });
    }
    async fn until(h: &Hub, what: &str, f: fn(&mut Store) -> bool) {
        for _ in 0..200 {
            if h.run(move |st| {
                st.poll_files()?;
                Ok(f(st))
            })
            .await
            .unwrap()
            {
                return;
            }
            h.notify();
            tokio::time::sleep(Duration::from_millis(100)).await;
        }
        panic!("{what}")
    }
    fn texts(st: &Store) -> String {
        st.rows("SELECT data FROM messages ORDER BY seq", [])
            .unwrap()
            .iter()
            .map(|r| s(&r["data"]).to_owned())
            .collect()
    }

    #[tokio::test]
    async fn a_program_posts_stops_when_turned_off_and_is_not_repeated_forever() {
        let (_tmp, st) = fixture();
        guard(&st);
        put(
            &st,
            "programs/feed/main.sh",
            "echo 새글\necho x >> \"$MODORI_DATA/starts\"\nexec sleep 60\n",
        );
        add(
            &st,
            "feed",
            json!({"name":"소식","program":{"run":["sh","main.sh"],"deliver":"post"}}),
        );
        put(
            &st,
            "programs/bad/main.sh",
            "echo x >> \"$MODORI_DATA/bad\"\necho 주소가 없음 >&2\nexit 3\n",
        );
        add(
            &st,
            "bad",
            json!({"name":"고장","program":{"run":["sh","main.sh"],"deliver":"none"}}),
        );
        put(&st, "programs/hourly/main.sh", "exit 0\n");
        add(
            &st,
            "hourly",
            json!({"name":"매시간","program":{"run":["sh","main.sh"],"deliver":"none","every":60}}),
        );
        let data = st.c.workspace().join("data");
        let h = hub(st);
        super::super::super::programs::start(h.clone());
        until(&h, "post", |st| texts(st).contains("새글")).await;
        until(&h, "give up", |st| {
            texts(st).contains("계속 실패해서 멈췄어요")
        })
        .await;
        tokio::time::sleep(Duration::from_millis(1500)).await;
        assert_eq!(
            fs::read_to_string(data.join("bad")).unwrap(),
            "x\n".repeat(4)
        );
        let list = h.run(|st| st.program_list()).await.unwrap();
        let row = |id: &str| {
            items(&list["items"])
                .iter()
                .find(|r| r["extensionId"] == id)
                .cloned()
                .unwrap()
        };
        assert_eq!(row("feed")["running"], true);
        // Waiting for the next run is not shown as stopped.
        assert_eq!(row("hourly")["running"], true);
        assert!(row("hourly")["lastEventAt"].is_string());
        assert!(s(&row("bad")["error"]).contains("주소가 없음"));

        h.run(|st| {
            st.switch_program(&json!({"id":"소식","enabled":false}))?;
            st.switch_program(&json!({"id":"매시간","enabled":false}))
        })
        .await
        .unwrap();
        until(&h, "off", |st| {
            items(&st.program_list().unwrap()["items"])
                .iter()
                .all(|r| r["running"] == false)
        })
        .await;
        assert_eq!(fs::read_to_string(data.join("starts")).unwrap(), "x\n");
        // New code gives a program that gave up another chance.
        h.run(|st| {
            put(
                st,
                "programs/bad/main.sh",
                "echo fixed > \"$MODORI_DATA/bad\"\nexec sleep 60\n",
            );
            Ok(())
        })
        .await
        .unwrap();
        until(&h, "fixed", |st| {
            fs::read_to_string(st.c.workspace().join("data/bad")).unwrap() == "fixed\n"
        })
        .await;
        h.run(|st| {
            let _ = fs::remove_file(st.c.workspace().join("extensions/bad.json"));
            Ok(())
        })
        .await
        .unwrap();
        until(&h, "removed", |st| {
            items(&st.program_list().unwrap()["items"]).len() == 2
        })
        .await;
    }

    #[tokio::test]
    async fn a_program_that_is_off_runs_once_when_asked() {
        let (_tmp, st) = fixture();
        guard(&st);
        put(
            &st,
            "programs/look/main.sh",
            "echo x >> \"$MODORI_DATA/looks\"\necho '{\"error\":\"연결 안 됨\"}'\necho 한번$MODORI_RUN_ONCE\nexit 0\n",
        );
        add(
            &st,
            "look",
            json!({"name":"보기","program":{"run":["sh","main.sh"],"deliver":"post","enabled":false}}),
        );
        let data = st.c.workspace().join("data");
        let h = hub(st);
        super::super::super::programs::start(h.clone());
        until(&h, "list", |st| st.watchers().is_ok()).await;
        tokio::time::sleep(Duration::from_millis(2500)).await;
        assert!(!data.join("looks").exists());
        h.run(|st| st.control("watchers", json!({"id":"보기","run":true})))
            .await
            .unwrap();
        until(&h, "one run", |st| texts(st).contains("한번1")).await;
        until(&h, "end", |st| {
            let row = &st.watchers().unwrap()["items"][0];
            row["running"] == false && row["pending"] == false && row["enabled"] == false
        })
        .await;
        tokio::time::sleep(Duration::from_millis(1500)).await;
        assert_eq!(fs::read_to_string(data.join("looks")).unwrap(), "x\n");
    }

    #[tokio::test]
    async fn a_secret_goes_from_the_form_to_the_program_and_nowhere_else() {
        let (_tmp, st) = fixture();
        guard(&st);
        put(
            &st,
            "programs/mail/main.sh",
            "cat \"$MODORI_SECRETS\"; echo; echo 확인함\nexec sleep 60\n",
        );
        add(
            &st,
            "mail",
            json!({"name":"메일","program":{"run":["sh","main.sh"],"deliver":"post","secrets":[{"name":"token","label":"토큰"}]}}),
        );
        let h = hub(st);
        super::super::super::programs::start(h.clone());
        until(&h, "form", |st| texts(st).contains("program.mail")).await;
        let form = h
            .run(|st| st.rows("SELECT id FROM messages ORDER BY seq DESC LIMIT 1", []))
            .await
            .unwrap()[0]["id"]
            .clone();
        // The engine can neither ask for it nor answer for the user.
        for cmd in ["form", "login", "ask"] {
            assert!(super::super::super::programs::reserved(
                &json!({"key":"program.mail","cmd":cmd})
            ));
        }
        h.run(move |st| {
            st.command(
                false,
                "chat",
                "answer",
                &json!({"messageId":form,"values":{"token":"hunter2-token"}}),
                vec![],
            )
        })
        .await
        .unwrap();
        until(&h, "run", |st| texts(st).contains("확인함")).await;
        h.run(|st| {
            let file = st.secrets_dir().join("program.mail.json");
            assert_eq!(fs::metadata(&file)?.permissions().mode() & 0o777, 0o600);
            assert!(fs::read_to_string(&file)?.contains("hunter2-token"));
            let events = st.rows("SELECT data FROM deliveries", [])?;
            let log = fs::read_to_string(st.c.workspace().join("logs/mail.log"))?;
            for text in [texts(st), format!("{events:?}"), log] {
                assert!(!text.contains("hunter2"), "{text}")
            }
            // Removing the extension removes what it was given.
            fs::remove_file(st.c.workspace().join("extensions/mail.json"))?;
            st.poll_files()?;
            assert!(!file.exists());
            Ok(())
        })
        .await
        .unwrap();
    }

    /// The app gives up on a request after 8 seconds.
    async fn work_list(program: &str) -> (Duration, String) {
        let (_tmp, st) = fixture();
        guard(&st);
        put(&st, "programs/tasks/main.sh", program);
        add(
            &st,
            "tasks",
            json!({"name":"작업","program":{"run":["sh","main.sh"],"deliver":"none","live":"tasks"}}),
        );
        put(
            &st,
            "data/tasks.json",
            r#"{"tasks":[],"sessions":[{"id":"a-1","title":"있던 일","updatedAt":null}]}"#,
        );
        fs::File::options()
            .write(true)
            .open(data::file(&st.c, "tasks"))
            .unwrap()
            .set_modified(std::time::SystemTime::now() - Duration::from_secs(300))
            .unwrap();
        let h = hub(st);
        super::super::super::programs::start(h.clone());
        until(&h, "running", |st| {
            items(&st.program_list().unwrap()["items"])
                .iter()
                .any(|r| r["running"] == true)
        })
        .await;
        let start = std::time::Instant::now();
        let (code, rows) = req(&h, "sessions", USER, true, None).await;
        assert_eq!(code, 200);
        (start.elapsed(), rows.to_string())
    }
    #[tokio::test]
    async fn the_work_list_does_not_wait_long_for_a_program_that_writes_nothing() {
        let (took, rows) = work_list("exec sleep 60\n").await;
        assert!(rows.contains("있던 일"), "{rows}");
        assert!(took < Duration::from_secs(5), "{took:?}");
    }
    #[tokio::test]
    async fn the_work_list_takes_what_a_program_writes_when_it_is_looked_at() {
        let (took, rows) = work_list(
            r#"while read -r line; do
  echo '{"tasks":[],"sessions":[{"id":"a-1","title":"새로 쓴 일","updatedAt":null}]}' > "$MODORI_DATA/new"
  mv "$MODORI_DATA/new" "$MODORI_DATA/tasks.json"
done
"#,
        )
        .await;
        assert!(rows.contains("새로 쓴 일"), "{rows}");
        assert!(took < Duration::from_secs(5), "{took:?}");
    }
}

#[test]
fn a_channel_and_the_list_of_tasks_can_do_without_a_place_to_write() {
    let (_tmp, mut st) = fixture();
    let channel = |id: &str, input: V| {
        let mut c = json!({"id":id,"title":id,"kind":if id == "board" {"forum"} else {"chat"}});
        if !input.is_null() {
            c["input"] = input
        }
        json!({"name":id,"channels":[c]})
    };
    add(&st, "news", channel("news", json!(false)));
    add(&st, "talk", channel("talk", V::Null));
    add(&st, "board", channel("board", json!(false)));
    put(&st, "posts/board/one.json", r#"{"title":"하나"}"#);
    add(
        &st,
        "tasks",
        json!({"name":"작업","surfaces":[{"kind":"tasks","id":"tasks","input":false}]}),
    );
    st.poll_files().unwrap();
    assert_eq!(st.file_problems(), Vec::<String>::new());
    let input = |st: &Store, id: &str| {
        let rooms = st.rooms().unwrap();
        let r = rooms.iter().find(|r| r["id"] == id || r["forum"] == id);
        r.unwrap()["input"].clone()
    };
    assert_eq!(input(&st, "news"), json!(false));
    assert_eq!(input(&st, "talk"), V::Null);
    assert_eq!(input(&st, "board"), json!(false));
    assert_eq!(
        extension(&mut st, "tasks")["surfaces"][0]["input"],
        json!(false)
    );
    // Its buttons work all the same.
    let ask =
        json!({"key":"k","question":"넣을까요?","options":["네"],"multi":false,"other":false});
    let asked = st.command(true, "news", "ask", &ask, vec![]).unwrap();
    let answer = json!({"messageId":asked["id"],"indices":[0]});
    st.command(false, "news", "answer", &answer, vec![])
        .unwrap();
}
