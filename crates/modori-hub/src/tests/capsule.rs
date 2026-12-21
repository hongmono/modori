//! The capsule that shows what the engine is doing: it appears as soon as the
//! engine has the request, follows each tool, and is gone however the work ends.
use super::*;
use crate::capsule::{self, Capsule, GAP, THINKING};
use crate::engine::{self, Adapter, Answer, Ledger};
use tokio::process::Command;

/// A CLI that prints what a script says and reads it like a real one.
struct Fake {
    script: String,
    like: Box<dyn Adapter>,
}
impl Adapter for Fake {
    fn program(&self) -> &str {
        "fake"
    }
    fn name(&self) -> &str {
        "Fake"
    }
    fn alive(&self) -> bool {
        true
    }
    fn session(&self, _: &Config, _: &str) -> Result<Option<String>> {
        Ok(None)
    }
    fn command(&self, _: Option<&str>, _: Option<&Path>) -> Command {
        let mut p = Command::new("sh");
        p.args(["-c", &self.script]);
        p
    }
    fn reply(&self, out: &str) -> Result<Answer> {
        self.like.reply(out)
    }
}
fn fake(c: &Config, like: &str, lines: &[(f64, V)], end: &str) -> Fake {
    let mut script = "cat >/dev/null\n".to_owned();
    for (wait, line) in lines {
        if *wait > 0. {
            script += &format!("sleep {wait}\n");
        }
        script += &format!(
            "printf '%s\\n' '{}'\n",
            line.to_string().replace('\'', "'\\''")
        );
    }
    script += end;
    Fake {
        script,
        like: engine::named(c, like).unwrap().unwrap(),
    }
}
fn agy(v: V) -> V {
    json!({"event":"step_update","step_update":v})
}
fn tool(name: &str, state: &str, parameters: V) -> V {
    agy(
        json!({"state":state,"step_type":"tool","tool_name":name,"tool_info":{"name":name,"parameters":parameters}}),
    )
}
fn result(text: &str) -> V {
    json!({"event":"result","result":{"conversation_id":"c-1","status":"SUCCESS","response":text}})
}
/// A message from the owner that the engine is to answer.
fn asked(h: &Hub) -> V {
    let st = &mut h.store.lock().unwrap();
    st.command(false, "chat", "send", &json!({"text":"해 줘"}), vec![])
        .unwrap();
    let row = st
        .rows(
            "SELECT seq,data FROM deliveries WHERE audience='engine' ORDER BY seq DESC LIMIT 1",
            [],
        )
        .unwrap()
        .remove(0);
    let mut event: V = serde_json::from_str(s(&row["data"])).unwrap();
    event["seq"] = row["seq"].clone();
    event
}
fn status(h: &Hub) -> Option<String> {
    let rooms = h.store.lock().unwrap().rooms().unwrap();
    let chat = rooms.iter().find(|r| r["id"] == "chat").unwrap();
    chat["status"].as_str().map(String::from)
}
/// Every capsule the app could have seen, in order, until `work` is done.
async fn watched<T>(h: &Hub, work: impl Future<Output = T>) -> (T, Vec<Option<String>>) {
    let seen = Arc::new(Mutex::new(vec![]));
    let (h2, log) = (h.clone(), seen.clone());
    let watch = tokio::spawn(async move {
        loop {
            let now = status(&h2);
            {
                let mut log = log.lock().unwrap();
                if log.last() != Some(&now) {
                    log.push(now);
                }
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
    });
    let out = work.await;
    tokio::time::sleep(Duration::from_millis(100)).await;
    watch.abort();
    let seen = seen.lock().unwrap().clone();
    (out, seen)
}
fn shows(seen: &[Option<String>], wanted: &[&str]) -> bool {
    let mut seen = seen.iter().flatten();
    wanted.iter().all(|w| seen.any(|s| s == w))
}
fn setup() -> (tempfile::TempDir, Hub, Ledger) {
    let (tmp, st) = fixture();
    fs::create_dir_all(st.c.workspace()).unwrap();
    let ledger = Ledger::open(tmp.path(), 0).unwrap();
    (tmp, hub(st), ledger)
}
fn last_text(h: &Hub) -> String {
    let page = h.store.lock().unwrap().page("chat", 1_000_000).unwrap();
    s(&page["messages"][0]["text"]).to_owned()
}
fn status_events(h: &Hub) -> usize {
    let events = h.store.lock().unwrap().events(0).unwrap();
    events.iter().filter(|e| e.kind == "chat.updated").count()
}

#[tokio::test(flavor = "multi_thread")]
async fn antigravity_shows_each_tool_at_once_and_the_reply_takes_the_capsule_away() {
    let (_tmp, h, ledger) = setup();
    let event = asked(&h);
    let summary = json!({"CommandLine":"ls -la","toolSummary":"폴더 목록 보기"});
    let engine = fake(
        &h.c,
        "agy",
        &[
            (
                0.,
                json!({"event":"init","conversation_id":"c-1","init":{}}),
            ),
            (0., agy(json!({"state":"DONE","step_type":"user_input"}))),
            (
                1.,
                tool("read_file", "ACTIVE", json!({"Path":"/w/note.txt"})),
            ),
            (0., tool("read_file", "DONE", json!({"Path":"/w/note.txt"}))),
            (1., tool("search_web", "ACTIVE", json!({"query":"rust"}))),
            (0., tool("search_web", "DONE", json!({"query":"rust"}))),
            // Too soon after the search: it waits for the next tick.
            (0., tool("run_command", "ACTIVE", summary.clone())),
            (1.5, tool("run_command", "DONE", summary)),
            (0., result("끝났어요")),
        ],
        "",
    );
    let started = std::time::Instant::now();
    let first = tokio::spawn({
        let h = h.clone();
        async move {
            // The capsule is there long before the first tool.
            loop {
                if status(&h).as_deref() == Some(THINKING) {
                    return started.elapsed();
                }
                tokio::time::sleep(Duration::from_millis(10)).await;
            }
        }
    });
    let (done, seen) = watched(&h, engine::turn(&h, &ledger, &engine, &event)).await;
    done.unwrap();
    assert!(
        first.await.unwrap() < Duration::from_millis(900),
        "{seen:?}"
    );
    assert!(
        shows(
            &seen,
            &[
                THINKING,
                "파일 읽는 중이에요",
                "웹 검색 중이에요",
                "폴더 목록 보기"
            ]
        ),
        "{seen:?}"
    );
    assert_eq!(seen.last(), Some(&None), "{seen:?}");
    assert_eq!(status(&h), None);
    assert_eq!(last_text(&h), "끝났어요");
    let rooms = h.store.lock().unwrap().rooms().unwrap();
    assert_eq!(rooms[0]["typing"], false);
}

#[tokio::test(flavor = "multi_thread")]
async fn omo_and_pi_tools_show_too_and_a_failure_clears_the_capsule() {
    let (_tmp, h, ledger) = setup();
    let event = asked(&h);
    let start = |name: &str| json!({"type":"tool_execution_start","toolCallId":"t","toolName":name,"args":{}});
    let engine = fake(
        &h.c,
        "omo",
        &[
            (0.8, start("bash")),
            (0.8, start("edit")),
            (
                0.8,
                json!({"type":"message_end","message":{"role":"assistant","content":[],"stopReason":"error","errorMessage":"usage limit"}}),
            ),
        ],
        "exit 1\n",
    );
    let (done, seen) = watched(&h, engine::turn(&h, &ledger, &engine, &event)).await;
    done.unwrap();
    assert!(
        shows(
            &seen,
            &[THINKING, "명령 실행 중이에요", "파일 수정 중이에요"]
        ),
        "{seen:?}"
    );
    assert_eq!(status(&h), None);
    assert!(last_text(&h).contains("usage limit"));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_crash_without_any_reply_and_work_cut_short_leave_no_capsule() {
    let (_tmp, h, ledger) = setup();
    // The CLI dies after its first tool and prints nothing more.
    let event = asked(&h);
    let engine = fake(
        &h.c,
        "agy",
        &[(0.2, tool("read_file", "ACTIVE", json!({})))],
        "kill -9 $$\n",
    );
    let (done, seen) = watched(&h, engine::turn(&h, &ledger, &engine, &event)).await;
    done.unwrap();
    assert!(shows(&seen, &[THINKING]), "{seen:?}");
    assert_eq!(status(&h), None);
    // The hub stops in the middle of the work: the future is dropped.
    let event = asked(&h);
    let slow = fake(
        &h.c,
        "agy",
        &[
            (0.2, tool("search_web", "ACTIVE", json!({}))),
            (30., result("x")),
        ],
        "",
    );
    let cut = tokio::time::timeout(
        Duration::from_millis(1500),
        engine::turn(&h, &ledger, &slow, &event),
    )
    .await;
    assert!(cut.is_err());
    assert_eq!(status(&h).as_deref(), Some("웹 검색 중이에요"));
    tokio::time::sleep(Duration::from_millis(300)).await;
    assert_eq!(status(&h), None);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_run_over_its_time_stops_and_its_capsule_goes() {
    let (_tmp, h, _ledger) = setup();
    let event = asked(&h);
    let slow = fake(
        &h.c,
        "agy",
        &[
            (0.1, tool("run_command", "ACTIVE", json!({}))),
            (30., result("x")),
        ],
        "",
    );
    let mut capsule = Capsule::new(&h, "chat", Some(&event));
    let child = engine::spawn(&h, "chat", slow.command(None, None)).unwrap();
    let started = std::time::Instant::now();
    let out = engine::watch(
        &h,
        child,
        "prompt",
        &event,
        &mut capsule,
        Duration::from_secs(1),
    )
    .await;
    assert!(out.unwrap_err().to_string().contains("멈췄어요"));
    assert!(started.elapsed() < Duration::from_secs(10));
    assert_eq!(status(&h).as_deref(), Some("명령 실행 중이에요"));
    // `turn` then tells the user, and the capsule goes with that.
    capsule.clear(false).await;
    assert_eq!(status(&h), None);
}

#[tokio::test(flavor = "multi_thread")]
async fn labels_are_throttled_but_the_latest_one_is_shown() {
    let (_tmp, h, _ledger) = setup();
    let event = asked(&h);
    let mut capsule = Capsule::new(&h, "chat", Some(&event));
    let before = status_events(&h);
    capsule.show(THINKING).await;
    assert_eq!(status(&h).as_deref(), Some(THINKING));
    // A burst: none of these is written yet.
    for tool in ["read_file", "search_web", "run_command", "edit_file"] {
        capsule.show(capsule::label(tool)).await;
    }
    capsule.tick().await;
    assert_eq!(status(&h).as_deref(), Some(THINKING));
    assert_eq!(status_events(&h) - before, 1);
    tokio::time::sleep(GAP).await;
    capsule.tick().await;
    assert_eq!(status(&h).as_deref(), Some("파일 수정 중이에요"));
    assert_eq!(status_events(&h) - before, 2);
    // The same label again is not news.
    tokio::time::sleep(GAP).await;
    capsule.show("파일 수정 중이에요").await;
    capsule.tick().await;
    assert_eq!(status_events(&h) - before, 2);
    // A change after the gap shows at once.
    capsule.show(capsule::label("search_web")).await;
    assert_eq!(status(&h).as_deref(), Some("웹 검색 중이에요"));
    capsule.clear(false).await;
    assert_eq!(status(&h), None);
    assert_eq!(h.store.lock().unwrap().rooms().unwrap()[0]["typing"], false);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_schedule_shows_the_capsule_only_when_it_takes_a_while_and_clearing_spares_later_requests()
 {
    let (_tmp, h, _ledger) = setup();
    let schedule = json!({"seq":1,"kind":"schedule","channelId":"chat"});
    let mut capsule = Capsule::new(&h, "chat", Some(&schedule));
    capsule.show(THINKING).await;
    capsule.show(capsule::label("read_file")).await;
    capsule.tick().await;
    assert_eq!(status(&h), None);
    drop(capsule);
    // A message that the engine is to answer next keeps its receipt when the
    // capsule of earlier work is taken away.
    let earlier = asked(&h);
    let event = asked(&h);
    let mut early = Capsule::new(&h, "chat", Some(&earlier));
    let id = s(event.get("id").unwrap_or(&event["messageId"])).to_owned();
    h.store
        .lock()
        .unwrap()
        .received(n(&event["seq"]), &id, "received")
        .unwrap();
    early.clear(true).await;
    assert_eq!(status(&h).as_deref(), Some("읽었어요, 생각 중…"));
    let mut current = Capsule::new(&h, "chat", Some(&event));
    current.show(THINKING).await;
    assert_eq!(status(&h).as_deref(), Some(THINKING));
    drop(current);
    tokio::time::sleep(Duration::from_millis(300)).await;
    assert_eq!(status(&h), None);
}
