//! The capsule that shows what the engine is doing, and the room that keeps
//! an engine running: it appears as soon as the engine has the request,
//! follows each tool, and is gone however the work ends. A turn that hangs is
//! cancelled, and its process ended when it does not even answer that.
use super::*;
use crate::capsule::{self, Capsule, GAP, THINKING};
use crate::engine::{self, Ledger};
use crate::room;
use tokio::process::Command;

/// An agent that speaks ACP like the real CLIs did. `STALL-NOW` hangs until
/// it is cancelled, `DEAF-NOW` hangs for good. It notes each method in `log`.
const AGENT: &str = r#"#!/usr/bin/env python3
import json, os, sys, threading, time
here = os.path.dirname(os.path.abspath(__file__))
lock = threading.Lock()
cancel = threading.Event()
def out(v):
    v["jsonrpc"] = "2.0"
    with lock:
        sys.stdout.write(json.dumps(v) + "\n")
        sys.stdout.flush()
def note(x):
    with open(os.path.join(here, "log"), "a") as f:
        f.write(x + "\n")
def update(sid, u):
    out({"method": "session/update", "params": {"sessionId": sid, "update": u}})
def turn(id, sid, text):
    if "STALL-NOW" in text or "DEAF-NOW" in text:
        update(sid, {"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": "잠깐만요"}})
        cancel.wait()
        if "DEAF-NOW" in text:
            time.sleep(3600)
        out({"id": id, "result": {"stopReason": "cancelled"}})
        return
    time.sleep(0.3)
    update(sid, {"sessionUpdate": "tool_call", "toolCallId": "t1", "kind": "read", "title": "Read note", "status": "pending"})
    time.sleep(1)
    update(sid, {"sessionUpdate": "tool_call_update", "toolCallId": "t1", "status": "completed"})
    update(sid, {"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": "끝났어요"}})
    out({"id": id, "result": {"stopReason": "end_turn"}})
for line in sys.stdin:
    v = json.loads(line)
    m = v.get("method")
    note(m or "answer")
    if m == "initialize":
        out({"id": v["id"], "result": {"protocolVersion": 1, "agentCapabilities": {"loadSession": True}}})
    elif m == "session/new":
        if os.path.exists(os.path.join(here, "signed-out")):
            os.remove(os.path.join(here, "signed-out"))
            out({"id": v["id"], "error": {"code": -32000, "message": "Authentication required"}})
        else:
            out({"id": v["id"], "result": {"sessionId": "s-%d" % os.getpid()}})
    elif m == "session/load":
        if v["params"]["sessionId"] == "gone":
            out({"id": v["id"], "error": {"code": -32002, "message": "not found"}})
        else:
            out({"id": v["id"], "result": {}})
    elif m == "session/prompt":
        cancel.clear()
        text = v["params"]["prompt"][0]["text"]
        threading.Thread(target=turn, args=(v["id"], v["params"]["sessionId"], text), daemon=True).start()
    elif m == "session/cancel":
        cancel.set()
"#;
/// Makes the fake agent the engine of the hub. Its folder holds its log.
fn agent(h: &Hub, dir: &Path) -> PathBuf {
    let path = dir.join("agent").join("fake-acp");
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(&path, AGENT).unwrap();
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&path, fs::Permissions::from_mode(0o755)).unwrap();
    }
    *h.c.engine.lock().unwrap() = path.to_string_lossy().into();
    path
}
fn log(agent: &Path) -> Vec<String> {
    fs::read_to_string(agent.with_file_name("log"))
        .unwrap_or_default()
        .lines()
        .map(String::from)
        .collect()
}
fn texts(h: &Hub) -> Vec<String> {
    let page = h.store.lock().unwrap().page("chat", 1_000_000).unwrap();
    items(&page["messages"])
        .iter()
        .map(|m| s(&m["text"]).to_owned())
        .collect()
}
async fn until(what: &str, mut ready: impl FnMut() -> bool) {
    for _ in 0..400 {
        if ready() {
            return;
        }
        tokio::time::sleep(Duration::from_millis(25)).await;
    }
    panic!("not seen: {what}");
}
fn running(h: &Hub) -> bool {
    h.running.load(std::sync::atomic::Ordering::Relaxed) > 0
}
fn open_room(h: &Hub, ledger: &Ledger) -> tokio::sync::mpsc::UnboundedSender<V> {
    let slots = Arc::new(tokio::sync::Semaphore::new(room::AT_ONCE));
    room::start(h.clone(), "chat".into(), ledger.clone(), slots)
}
/// Sends a message and waits for the reply that follows it.
async fn ask(h: &Hub, room: &tokio::sync::mpsc::UnboundedSender<V>, text: &str, reply: &str) {
    let before = texts(h).len();
    let mut event = asked(h);
    event["text"] = json!(text);
    room.send(event).unwrap();
    until(reply, || {
        texts(h).len() > before + 1 && texts(h).iter().any(|t| t.contains(reply))
    })
    .await;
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
    setup_with(json!({}))
}
fn setup_with(settings: V) -> (tempfile::TempDir, Hub, Ledger) {
    let (tmp, mut st) = fixture();
    st.c.settings = settings;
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
async fn a_message_shows_its_tools_until_the_reply_and_the_conversation_goes_on() {
    let (tmp, h, ledger) = setup();
    let agent = agent(&h, tmp.path());
    let room = open_room(&h, &ledger);
    let (_, seen) = watched(&h, ask(&h, &room, "해 줘", "끝났어요")).await;
    assert!(shows(&seen, &[THINKING, "파일 읽는 중이에요"]), "{seen:?}");
    until("the end of the work", || {
        !running(&h) && status(&h).is_none()
    })
    .await;
    let session = engine::session_file(&h.c, &agent.to_string_lossy(), "chat");
    let first = fs::read_to_string(&session).unwrap();
    assert!(first.starts_with("s-"));
    // The next message goes to the same process.
    ask(&h, &room, "또 해 줘", "끝났어요").await;
    let calls = log(&agent);
    assert_eq!(
        calls.iter().filter(|m| *m == "initialize").count(),
        1,
        "{calls:?}"
    );
    assert_eq!(calls.iter().filter(|m| *m == "session/prompt").count(), 2);
    // A new process continues the conversation.
    drop(room);
    tokio::time::sleep(Duration::from_millis(300)).await;
    let room = open_room(&h, &ledger);
    ask(&h, &room, "이어서", "끝났어요").await;
    assert!(log(&agent).contains(&"session/load".to_owned()));
    assert_eq!(fs::read_to_string(&session).unwrap(), first);
    // One that the CLI lost starts over without repeating anything.
    drop(room);
    tokio::time::sleep(Duration::from_millis(300)).await;
    fs::write(&session, "gone").unwrap();
    fs::remove_file(agent.with_file_name("log")).unwrap();
    let room = open_room(&h, &ledger);
    ask(&h, &room, "다시", "끝났어요").await;
    let calls = log(&agent);
    assert_eq!(
        calls.iter().filter(|m| *m == "session/prompt").count(),
        1,
        "{calls:?}"
    );
    assert!(
        calls.contains(&"session/load".to_owned()) && calls.contains(&"session/new".to_owned())
    );
    assert_ne!(fs::read_to_string(&session).unwrap(), "gone");
}

#[tokio::test(flavor = "multi_thread")]
async fn a_stalled_turn_is_cancelled_and_one_that_does_not_answer_is_ended() {
    // 1.2 seconds without news.
    let (tmp, h, ledger) = setup_with(json!({"stallMinutes":0.02}));
    let agent = agent(&h, tmp.path());
    let room = open_room(&h, &ledger);
    ask(&h, &room, "STALL-NOW", "아무 진행이 없어 멈췄어요").await;
    until("the end of the work", || {
        !running(&h) && status(&h).is_none()
    })
    .await;
    assert!(log(&agent).contains(&"session/cancel".to_owned()));
    // What it wrote before still comes, after the one line about it.
    until("the partial reply", || {
        texts(&h).iter().any(|t| t == "잠깐만요")
    })
    .await;
    // The same process takes the next message.
    ask(&h, &room, "해 줘", "끝났어요").await;
    assert_eq!(log(&agent).iter().filter(|m| *m == "initialize").count(), 1);
    // Deaf to the cancel: the process is ended. A message sent meanwhile is
    // answered by the next one.
    let notices = || {
        texts(&h)
            .iter()
            .filter(|t| t.contains("아무 진행이 없어"))
            .count()
    };
    let before = texts(&h).iter().filter(|t| *t == "끝났어요").count();
    let mut deaf = asked(&h);
    deaf["text"] = json!("DEAF-NOW");
    room.send(deaf).unwrap();
    tokio::time::sleep(Duration::from_millis(300)).await;
    room.send(asked(&h)).unwrap();
    until("the next process answers what waited", || {
        texts(&h).iter().filter(|t| *t == "끝났어요").count() > before
    })
    .await;
    until("the end of the work", || {
        !running(&h) && status(&h).is_none()
    })
    .await;
    assert_eq!(notices(), 2);
    let calls = log(&agent);
    assert_eq!(
        calls.iter().filter(|m| *m == "initialize").count(),
        2,
        "{calls:?}"
    );
    assert!(calls.contains(&"session/load".to_owned()));
    // A second stall in the same process is told again, not ended in silence.
    ask(&h, &room, "STALL-NOW", "아무 진행이 없어 멈췄어요").await;
    assert_eq!(notices(), 3);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_cli_that_cannot_open_a_conversation_is_not_kept_for_the_next_message() {
    let (tmp, h, ledger) = setup();
    let agent = agent(&h, tmp.path());
    fs::write(agent.with_file_name("signed-out"), "").unwrap();
    let room = open_room(&h, &ledger);
    ask(&h, &room, "해 줘", "Authentication required").await;
    until("the end of the work", || {
        !running(&h) && status(&h).is_none()
    })
    .await;
    // Signed in again: the next message starts a new process at once.
    let started = std::time::Instant::now();
    ask(&h, &room, "또 해 줘", "끝났어요").await;
    assert!(started.elapsed() < Duration::from_secs(10));
    let calls = log(&agent);
    assert_eq!(
        calls.iter().filter(|m| *m == "initialize").count(),
        2,
        "{calls:?}"
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn a_custom_program_runs_once_and_a_crash_leaves_no_capsule() {
    let (tmp, mut st) = fixture();
    let program = tmp.path().join("custom");
    fs::write(&program, "#!/bin/sh\ncat >/dev/null\necho '  답이에요 '\n").unwrap();
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&program, fs::Permissions::from_mode(0o755)).unwrap();
    }
    st.c.settings = json!({"executable":program});
    fs::create_dir_all(st.c.workspace()).unwrap();
    let ledger = Ledger::open(tmp.path(), 0).unwrap();
    let h = hub(st);
    let custom = engine::named(&h.c, "custom").unwrap().unwrap();
    assert!(custom.acp().is_none());
    let event = asked(&h);
    let (done, seen) = watched(&h, engine::turn(&h, &ledger, custom.as_ref(), &event)).await;
    done.unwrap();
    assert!(shows(&seen, &[THINKING]), "{seen:?}");
    assert_eq!(status(&h), None);
    assert_eq!(last_text(&h), "답이에요");
    fs::write(&program, "#!/bin/sh\nkill -9 $$\n").unwrap();
    let event = asked(&h);
    engine::turn(&h, &ledger, custom.as_ref(), &event)
        .await
        .unwrap();
    assert_eq!(status(&h), None);
    assert!(last_text(&h).contains("끝까지 되지 않았어요"));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_run_over_its_time_stops_and_its_capsule_goes() {
    let (_tmp, h, _ledger) = setup();
    let event = asked(&h);
    let mut slow = Command::new("sh");
    slow.args(["-c", "cat >/dev/null; sleep 30"]);
    let mut capsule = Capsule::new(&h, "chat", Some(&event));
    let child = engine::spawn(&h, "chat", slow).unwrap();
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
    assert_eq!(status(&h).as_deref(), Some(THINKING));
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
