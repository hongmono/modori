//! Moving an installation that has its own settings, channels and provider to
//! files one extension at a time, and back.
use super::*;

const POST: &str = "6d2e3a88-d2db-40f5-a56c-b7cd77feb1c6";

fn put(st: &Store, path: &str, text: impl AsRef<[u8]>) {
    let file = st.c.workspace().join(path);
    fs::create_dir_all(file.parent().unwrap()).unwrap();
    fs::write(file, text).unwrap();
}
fn take(st: &Store, path: &str) {
    fs::remove_file(st.c.workspace().join(path)).unwrap()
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
fn dump(st: &Store) -> V {
    let all = |sql: &str| json!(st.rows(sql, []).unwrap());
    json!([
        all("SELECT seq,id,room,data FROM messages ORDER BY seq"),
        all("SELECT id,title,forum,tags FROM rooms ORDER BY id"),
        all("SELECT id,data,state FROM post_details ORDER BY id"),
        all("SELECT id,meta FROM post_meta ORDER BY id"),
        all("SELECT id,json_remove(data,'$.revision') data,due,archived FROM spaces ORDER BY id"),
        all("SELECT id FROM hidden_rooms"),
    ])
}
/// Answers like a provider that keeps the list of extensions and their switches.
fn provider(dir: &Path) -> V {
    let script = format!(
        r#"d='{}'; while read -r line; do
  echo "$line" >> "$d/calls"
  case "$line" in
    *'"method":"init"'*) echo '{{"result":{{"controls":true}}}}';;
    *'"method":"extensions"'*) printf '{{"result":%s}}\n' "$(cat "$d/registry")";;
    *'"method":"watchers"'*) echo '{{"result":{{"items":[{{"id":"메일","name":"메일","enabled":true}},{{"id":"슬랙","name":"슬랙","enabled":true}}]}}}}';;
    *'"method":"usage"'*) echo '{{"result":{{"from":"provider"}}}}';;
    *) echo '{{"result":[]}}';;
  esac
done"#,
        dir.display()
    );
    json!({"id":"own","program":"sh","args":["-c",script]})
}
fn installed(with_provider: bool) -> (tempfile::TempDir, Store) {
    let (tmp, st) = fixture();
    let mut c = st.c.clone();
    drop(st);
    let list = json!([
        {"id":"recipe","name":"레시피","channels":[{"id":"recipe","title":"레시피","kind":"forum"}]},
        {"id":"study","name":"공부","enabled":false,"channels":[{"id":"study","title":"공부","kind":"chat"}]}]);
    c.settings = json!({"extensions":list});
    if with_provider {
        fs::write(tmp.path().join("calls"), "").unwrap();
        fs::write(
            tmp.path().join("registry"),
            json!([
                {"id":"study","name":"공부","enabled":false,"channels":["study"],"spaces":[],"surfaces":[{"kind":"chat","id":"study","title":"공부"}]},
                {"id":"recipe","name":"레시피","enabled":true,"channels":["recipe"],"spaces":[],"surfaces":[{"kind":"forum","id":"recipe","title":"레시피"}]}
            ])
            .to_string(),
        )
        .unwrap();
        c.settings["provider"] = provider(tmp.path());
    }
    for ext in items(&list) {
        register(
            ext.clone(),
            "Assistant",
            Path::new("/none"),
            &mut c.channels,
            &mut c.extensions,
        )
        .unwrap();
    }
    let st = Store::open(c).unwrap();
    st.insert_space(
        "recipe".into(),
        &json!({"title":"내 레시피","screen":{"schemaVersion":1,"widgets":[{"id":"book","type":"posts","label":"책","layout":"list"}]}}),
        false,
    )
    .unwrap();
    st.execute("UPDATE spaces SET data=json_set(data,'$.refresh',json('{\"kind\":\"script\",\"name\":\"x\"}')),due=77", [])
        .unwrap();
    // Boards of earlier versions have no room of their own.
    st.execute("DELETE FROM rooms WHERE id='recipe'", [])
        .unwrap();
    let photo = "0b1de7c1-6c25-4a3c-9d9f-0d8f7f3f9a11";
    fs::create_dir_all(st.c.dir.join("attachments")).unwrap();
    fs::write(st.c.dir.join("attachments").join(photo), "png").unwrap();
    st.execute(
        "INSERT INTO rooms(id,title,forum,tags) VALUES(?,'불백','recipe','[\"한식\"]')",
        [POST],
    )
    .unwrap();
    let m = json!({"id":"m1","channelId":POST,"author":"engine","timestamp":now(),"reactions":[],"text":"재료: 파",
        "attachments":[{"id":photo,"filename":"a.png","size":3,"contentType":"image/png"}]});
    st.execute_insert("m1", POST, &m).unwrap();
    st.execute(
        "INSERT INTO post_details VALUES(?,?,?)",
        params![
            POST,
            json!({"media":{"image":photo},"items":[{"id":"iold","text":"파","group":"양념"},{"id":"itwo","text":"물","group":""}]}),
            json!({"memo":"덜 짜게","checked":["iold"]})
        ],
    )
    .unwrap();
    st.execute(
        "INSERT INTO post_meta VALUES(?,'{\"duration\":\"10분\"}')",
        [POST],
    )
    .unwrap();
    (tmp, st)
}
fn board() -> V {
    json!({"name":"레시피","replaces":true,"channels":[{"id":"recipe","title":"레시피","kind":"forum","fields":["duration"]}]})
}
fn post(photo: &str) -> V {
    json!({"title":"불백","tags":["한식","고기"],"text":"맛있는 불백","image":format!("attachment:{photo}"),
        "fields":{"duration":"10분"},"items":[{"text":"파","group":"양념"},"물","고기"]})
}

#[test]
fn a_file_leaves_taken_names_alone_unless_it_replaces_them() {
    let (_tmp, mut st) = installed(false);
    let before = dump(&st);
    let mut plain = board();
    remove(&mut plain, "replaces");
    add(&st, "recipe", plain.clone());
    plain["channels"][0]["id"] = json!("study");
    add(&st, "other", plain.clone());
    plain["channels"][0]["id"] = json!(POST);
    add(&st, "third", plain);
    // Names of the app's own parts need the same word, and never a channel.
    add(&st, "library", json!({"name":"일정"}));
    st.poll_files().unwrap();
    let problems = st.file_problems();
    assert_eq!(problems.len(), 4, "{problems:?}");
    assert!(problems.iter().all(|p| p.contains("replaces")));
    assert_eq!(before, dump(&st));
    assert_eq!(extension(&mut st, "recipe")["name"], "레시피");

    // Of two files that replace the same channel, the first one gets it.
    for id in ["other", "third", "library"] {
        take(&st, &format!("extensions/{id}.json"))
    }
    add(&st, "recipe", board());
    let mut again = board();
    again["name"] = json!("둘째");
    add(&st, "zzz", again);
    st.poll_files().unwrap();
    assert_eq!(st.file_problems().len(), 1);
    assert!(st.file_problems()[0].starts_with("extensions/zzz.json"));
    assert!(st.has_file("recipe") && !st.has_file("zzz"));
}

#[test]
fn a_replaced_board_keeps_posts_talk_memo_and_marks_and_gives_all_of_it_back() {
    let (_tmp, mut st) = installed(false);
    let before = dump(&st);
    let photo = s(&before[0][0]["data"]).to_owned();
    let photo = s(&serde_json::from_str::<V>(&photo).unwrap()["attachments"][0]["id"]).to_owned();
    put(
        &st,
        &format!("posts/recipe/{POST}.json"),
        post(&photo).to_string(),
    );
    add(&st, "recipe", board());
    st.poll_files().unwrap();
    assert_eq!(st.file_problems(), Vec::<String>::new());
    let show = st.show("recipe", &json!({"paged":"1"}), false).unwrap();
    assert_eq!(show["title"], "내 레시피", "the owner's name stays");
    let p = &show["posts"][0];
    assert_eq!(p["id"], POST);
    // The app draws both without checking.
    assert_eq!(
        (&p["fields"]["date"], &p["fields"]["status"]),
        (&json!(""), &json!(""))
    );
    let d = &p["detail"];
    assert_eq!(
        (s(&d["memo"]), s(&d["media"]["image"])),
        ("덜 짜게", &photo[..])
    );
    assert_eq!(d["checked"], json!([d["items"][0]["id"]]));
    let during = dump(&st);
    assert_eq!(before[0], during[0], "messages");
    assert_eq!(
        st.rooms().unwrap().len(),
        items(&before[1]).len(),
        "channels"
    );
    assert!(st.rows("SELECT due FROM spaces", []).unwrap()[0]["due"].is_null());

    // Words that only the conversation has are found as before.
    for (word, found) in [("재료: 파", 1), ("고기", 1), ("없는 말", 0)] {
        let q = json!({"paged":"1","q":word});
        let show = st.show("recipe", &q, false).unwrap();
        assert_eq!(items(&show["posts"]).len(), found, "{word}");
    }
    // What is said and marked while the file is in use stays after it is gone.
    st.command(false, POST, "send", &json!({"text":"또 해 먹자"}), vec![])
        .unwrap();
    let version = show["contentVersion"].clone();
    st.edit_post(
        "recipe",
        &version,
        &json!({"contentVersion":version,"postId":POST,"widgetId":"items","itemId":d["items"][1]["id"],"value":true}),
    )
    .unwrap();
    take(&st, "extensions/recipe.json");
    st.poll_files().unwrap();
    let after = dump(&st);
    assert_eq!(items(&after[0]).len(), items(&before[0]).len() + 1);
    assert_eq!(before[2][0]["data"], after[2][0]["data"]);
    assert_eq!(
        serde_json::from_str::<V>(s(&after[2][0]["state"])).unwrap(),
        json!({"memo":"덜 짜게","checked":["iold","itwo"]})
    );
    assert_eq!((&before[3], &before[4]), (&after[3], &after[4]));
    assert_eq!(after[5], json!([]));
    assert_eq!(
        st.rows("SELECT archived FROM spaces", []).unwrap()[0]["archived"],
        0
    );

    // Moving once more works the same way.
    add(&st, "recipe", board());
    st.poll_files().unwrap();
    let show = st.show("recipe", &V::Null, false).unwrap();
    assert_eq!(
        items(&show["posts"][0]["detail"]["checked"]).len(),
        2,
        "{show}"
    );
}

#[test]
fn files_work_beside_a_provider_and_move_one_extension_at_a_time() {
    let (tmp, mut st) = installed(true);
    let calls = || fs::read_to_string(tmp.path().join("calls")).unwrap();
    put(
        &st,
        "data/usage.json",
        json!({"providers":[{"id":"claude","five":{"remaining":40}}]}).to_string(),
    );
    assert_eq!(
        st.dashboard(&["usage"], &V::Null).unwrap()["from"],
        "provider"
    );
    add(
        &st,
        "study",
        json!({"name":"공부방","replaces":true,"channels":[{"id":"study","title":"공부방"}]}),
    );
    add(
        &st,
        "usage",
        json!({"name":"AI 사용량","programs":[{"id":"mail","name":"메일","run":["sh","x.sh"]},
            {"id":"quiet","name":"조용","run":["sh","x.sh"],"listed":false,"gather":0,"limit":600}]}),
    );
    add(&st, "late", json!({"name":"나중","enabled":false}));
    // The provider hears of a new file that starts turned off.
    st.poll_files().unwrap();
    assert_eq!(st.file_problems(), Vec::<String>::new());
    assert!(
        calls().contains(r#""id":"late""#) && calls().contains(r#""enabled":false"#),
        "{}",
        calls()
    );
    // Its place and switch come from the provider, the rest from the file.
    let all = st.capabilities().unwrap();
    let names: Vec<_> = items(&all["extensions"])
        .iter()
        .map(|e| s(&e["id"]))
        .collect();
    assert_eq!(names[..2], ["study", "recipe"]);
    let study = extension(&mut st, "study");
    assert_eq!(
        (s(&study["name"]), &study["enabled"]),
        ("공부방", &json!(false))
    );
    // One switch, kept by the provider.
    st.control("extensions", json!({"id":"study","enabled":true}))
        .unwrap();
    assert!(
        calls()
            .lines()
            .rfind(|l| l.contains("setExtension"))
            .unwrap()
            .contains(r#""id":"study""#)
    );
    assert!(!tmp.path().join("extension-preferences.json").exists());

    // What one of its extensions showed comes from files now.
    let usage = st.dashboard(&["usage"], &V::Null).unwrap();
    assert_eq!(usage["providers"][0]["five"]["remaining"], 40);
    let watchers = st.watchers().unwrap();
    let names: Vec<_> = items(&watchers["items"])
        .iter()
        .map(|w| (s(&w["id"]), s(&w["extensionId"])))
        .collect();
    assert_eq!(names, [("슬랙", ""), ("메일", "usage")]);
    let count = || calls().matches("updateWatcher").count();
    st.control("watchers", json!({"id":"메일","enabled":false}))
        .unwrap();
    assert_eq!(count(), 0);
    st.control("watchers", json!({"id":"슬랙","enabled":false}))
        .unwrap();
    assert_eq!(count(), 1);

    take(&st, "extensions/usage.json");
    take(&st, "extensions/study.json");
    st.poll_files().unwrap();
    assert_eq!(
        st.dashboard(&["usage"], &V::Null).unwrap()["from"],
        "provider"
    );
    assert_eq!(extension(&mut st, "study")["name"], "공부");
    assert_eq!(
        st.scalar("SELECT count(*) FROM hidden_rooms", []).unwrap(),
        0
    );
}

#[test]
fn a_page_shows_an_html_file_and_takes_over_a_page() {
    let (_tmp, mut st) = fixture();
    let old = json!({"title":"문서","html":"<a href=\"https://a.example\">old</a>"});
    st.insert_space("docs".into(), &old, true).unwrap();
    st.insert_space("other".into(), &old, true).unwrap();
    add(
        &st,
        "docs",
        json!({"name":"문서함","replaces":true,"channels":[{"id":"docs","title":"문서함","kind":"page","page":"pages/docs.html"}]}),
    );
    st.poll_files().unwrap();
    assert_eq!(st.file_problems().len(), 1, "the file is missing");
    put(
        &st,
        "pages/docs.html",
        "<a href=\"https://a.example\">new</a>",
    );
    assert!(st.poll_files().unwrap());
    assert!(!st.poll_files().unwrap());
    let show = st.show("docs", &V::Null, false).unwrap();
    assert_eq!((s(&show["kind"]), s(&show["title"])), ("html", "문서"));
    assert!(st.html("docs", None).unwrap().contains("new"));
    let row = extension(&mut st, "docs");
    assert_eq!(
        row["surfaces"],
        json!([{"kind":"space","id":"docs","title":"문서"}])
    );
}

#[test]
fn files_add_schedules_commands_computers_and_notes() {
    let (tmp, st) = fixture();
    let notes = tmp.path().join("notes");
    fs::create_dir_all(&notes).unwrap();
    fs::write(notes.join("a.md"), "# 기억\n매운맛").unwrap();
    let mut c = st.c.clone();
    drop(st);
    c.settings = json!({"memories":[notes]});
    let mut st = Store::open(c).unwrap();
    put(
        &st,
        "data/schedules.json",
        json!({"items":[{"title":"발행","at":"2999-01-01T19:00:00+09:00","kind":"post","source":"매일"},
            {"title":"지난 일","at":"2001-01-01T00:00:00Z"},
            {"title":"되풀이","at":"2001-01-01T00:00:00Z","intervalSeconds":60}]})
        .to_string(),
    );
    put(
        &st,
        "data/commands.json",
        json!({"commands":[{"group":"세션","command":"/compact","label":"정리","action":"terminal"}]}).to_string(),
    );
    put(
        &st,
        "data/tasks.json",
        json!({"tasks":[{"id":"mcp:a-1","title":"일","updatedAt":null}],"disconnected":["macbook"],"work":{"running":2,"waiting":1,"completed":"2026-01-01T00:00:00Z"}})
            .to_string(),
    );
    assert_eq!(st.file_problems(), Vec::<String>::new());
    let q = V::Null;
    let rows = st.dashboard(&["schedules"], &q).unwrap();
    assert_eq!(items(&rows["items"]).len(), 2);
    assert_eq!(rows["items"][0]["title"], "되풀이");
    assert!(s(&rows["items"][0]["at"]) > "2026");
    assert_eq!(rows["items"][1]["at"], "2999-01-01T10:00:00.000Z");
    assert_eq!(
        st.dashboard(&["commands"], &q).unwrap()["commands"][0]["label"],
        "정리"
    );
    let sessions = st.dashboard(&["sessions"], &q).unwrap();
    assert_eq!(sessions["disconnected"], json!(["macbook"]));
    assert_eq!(st.file_work()["running"], 2);
    let tasks = st.dashboard(&["tasks"], &q).unwrap();
    assert!(tasks.to_string().contains(r#""id":"mcp:a-1""#), "{tasks}");
    assert!(tasks.to_string().contains(r#""lastActivityAt":null"#));
    let found = st.dashboard(&["memories"], &json!({"q":"매운"})).unwrap();
    assert_eq!(found["items"][0]["file"], "notes/a.md");
    let doc = st
        .dashboard(&["memory"], &json!({"file":"notes/a.md"}))
        .unwrap();
    assert_eq!(doc["title"], "기억");
    assert!(
        st.dashboard(&["memory"], &json!({"file":"../notes/a.md"}))
            .is_err()
    );
}

#[test]
fn rows_below_a_board_and_a_question_for_the_owner_are_shown() {
    let (_tmp, mut st) = fixture();
    add(
        &st,
        "clips",
        json!({"name":"영상","channels":[{"id":"clips","title":"영상","kind":"forum","layout":{
            "widgets":[{"id":"list","type":"posts","label":"일정","layout":"timeline"}],
            "detail":{"layout":"stack","blocks":[{"type":"review","field":"review","caption":"reviewState"}]}}}]}),
    );
    put(
        &st,
        "posts/clips/a.json",
        json!({"title":"첫 영상"}).to_string(),
    );
    put(
        &st,
        "posts/clips/_sections.json",
        json!([{"type":"section","id":"past","label":"지난 일정","collapsed":true,
            "children":[{"type":"text","id":"d1","label":"어제"}]}])
        .to_string(),
    );
    st.poll_files().unwrap();
    assert_eq!(st.file_problems(), Vec::<String>::new());
    let show = st.show("clips", &V::Null, false).unwrap();
    assert_eq!(show["screen"]["widgets"][1]["children"][0]["label"], "어제");
    let id = s(&show["posts"][0]["id"]).to_owned();
    assert!(show["posts"][0]["detail"]["review"].is_null());
    let ask = json!({"key":"ok","question":"올릴까요?","options":["승인","다시"],"multi":false,"other":false});
    st.command(true, &id, "ask", &ask, vec![]).unwrap();
    let detail = st.show("clips", &V::Null, false).unwrap()["posts"][0]["detail"].clone();
    assert_eq!(detail["review"]["options"], json!(["승인", "다시"]));
    assert_eq!(detail["reviewState"], "응답 대기");
    // Nothing that could be pressed is accepted there.
    put(
        &st,
        "posts/clips/_sections.json",
        json!([{"type":"button","id":"b","label":"x"}]).to_string(),
    );
    st.poll_files().unwrap();
    assert_eq!(st.file_problems().len(), 1);
}
