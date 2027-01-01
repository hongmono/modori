//! Work that the assistant hands to another AI, with an agent that speaks ACP.
use super::*;
use crate::{assistant, engine, works};

/// `ASK-ME` wants a permission, `WHICH-ONE` asks the user, `SLOW-ONE` takes
/// until it is stopped. In the chat `WHOSE-DAY` makes something up and
/// `WORDLESS` first says nothing. It notes each prompt and where it runs.
const AGENT: &str = r#"#!/usr/bin/env python3
import json, os, sys, threading
here = os.path.dirname(os.path.abspath(__file__))
def out(v):
    v["jsonrpc"] = "2.0"
    sys.stdout.write(json.dumps(v) + "\n")
    sys.stdout.flush()
def note(x):
    with open(os.path.join(here, "log"), "a") as f:
        f.write(json.dumps(x, ensure_ascii=False) + "\n")
def end(id, sid, text):
    out({"method": "session/update", "params": {"sessionId": sid, "update": {"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": text}}}})
    out({"id": id, "result": {"stopReason": "end_turn"}})
if sys.argv[1:] == ["login"]:
    print(json.dumps({"type": "url", "url": "https://example.com/login"}), flush=True)
    ok = sys.stdin.readline().strip() == "good"
    if ok:
        os.remove(os.path.join(here, "signed-out"))
    print(json.dumps({"type": "end", "ok": ok, "error": "bad code"}), flush=True)
    sys.exit()
waiting = {}
for line in sys.stdin:
    v = json.loads(line)
    m = v.get("method")
    if m == "initialize":
        out({"id": v["id"], "result": {"protocolVersion": 1, "agentCapabilities": {"loadSession": True}}})
    elif m == "session/new":
        out({"id": v["id"], "result": {"sessionId": "s-%d" % os.getpid()}})
    elif m == "session/load":
        note({"loaded": v["params"]["sessionId"]})
        out({"id": v["id"], "result": {}})
    elif m == "session/prompt":
        text = v["params"]["prompt"][0]["text"]
        sid = v["params"]["sessionId"]
        note({"prompt": text, "cwd": os.getcwd()})
        task = text.rsplit("Task: ", 1)[-1]
        full = os.path.join(here, "full")
        if os.path.exists(full):
            out({"id": v["id"], "error": {"code": -32603, "message": "429: usage limit reached"}})
        elif "TOO-LONG" in text and not os.path.exists(os.path.join(here, "shortened")):
            open(os.path.join(here, "shortened"), "w").close()
            out({"id": v["id"], "error": {"code": -32603, "message": "pi prompt failed: Context remains above the compaction threshold because compaction did not complete."}})
        elif '"kind":"call"' in text:
            lines = json.loads(text.rsplit("Event: ", 1)[-1])["lines"]
            mine = [l["n"] for l in lines if l["by"] == "user"]
            fixed = [{"n": mine[0], "text": "내 생일이 언제야?"}, {"n": [l["n"] for l in lines if l["by"] == "you"][0], "text": "남의 말"}, {"n": 1, "text": "딴 방"}]
            end(v["id"], sid, json.dumps({"title": "생일 묻기", "lines": fixed}, ensure_ascii=False))
        elif "ASK-ME" in task:
            waiting["p1"] = (v["id"], sid)
            out({"id": "p1", "method": "session/request_permission", "params": {"sessionId": sid, "toolCall": {"toolCallId": "t1", "title": "rm old.txt", "kind": "execute"}, "options": [{"optionId": "yes", "kind": "allow_once", "name": "Yes"}, {"optionId": "no", "kind": "reject_once", "name": "No"}]}})
        elif "WHICH-ONE" in task:
            end(v["id"], sid, json.dumps({"action": "ask", "question": "어느 쪽으로 할까요?", "options": ["파랑", "빨강"]}, ensure_ascii=False))
        elif ("PICK-A-DAY" in task or "The user answered" in task) and "foreman" in os.getcwd():
            days = [{"date": "2027-01-08", "events": [{"start": "15:00", "title": "치과", "state": "new"}]}]
            card = [{"type": "calendar", "days": days}]
            if "The user answered" in task:
                days[0]["events"][0].pop("state")
                end(v["id"], sid, json.dumps({"action": "report", "text": "등록했어요", "card": card}, ensure_ascii=False))
            else:
                end(v["id"], sid, json.dumps({"action": "ask", "question": "등록할까요?", "options": ["등록", "무시"], "card": card}, ensure_ascii=False))
        elif "WHOSE-DAY" in task and "foreman" not in os.getcwd():
            end(v["id"], sid, "fact\n생일은 5월 3일이에요.")
        elif "WORDLESS" in task and "foreman" not in os.getcwd():
            again = "ended without a word" in text
            end(v["id"], sid, "talk\n기록부터 볼게요." if again and "WORDLESS-TWICE" not in task else '{"action":"none"}')
        elif "STEP-BY-STEP" in task:
            for n, line in enumerate(["숙소 찾는 중", "후보 비교하는 중"]):
                for u in [{"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": line}}, {"sessionUpdate": "tool_call", "toolCallId": "t%d" % n, "title": "ls", "kind": "execute", "status": "in_progress"}, {"sessionUpdate": "tool_call_update", "toolCallId": "t%d" % n, "status": "completed"}]:
                    out({"method": "session/update", "params": {"sessionId": sid, "update": u}})
            end(v["id"], sid, "세 곳을 찾았어요")
        elif '"earlier":' in task:
            end(v["id"], sid, "새로 했어요")
        elif "SLOW-ONE" in task:
            waiting[sid] = v["id"]
        elif "HOLD" in task:
            threading.Timer(1.5, end, (v["id"], sid, "시작했어요")).start()
        elif "QUIET" in task:
            end(v["id"], sid, '{"action":"none"}')
        else:
            end(v["id"], sid, "다 했어요: " + task.strip()[:40])
    elif m == "session/cancel" and v["params"]["sessionId"] in waiting:
        sid = v["params"]["sessionId"]
        note({"cancelled": sid})
        out({"method": "session/update", "params": {"sessionId": sid, "update": {"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": "하다 만 말"}}}})
        out({"id": waiting.pop(sid), "result": {"stopReason": "cancelled"}})
    elif v.get("id") in waiting:
        id, sid = waiting.pop(v["id"])
        end(id, sid, "권한 " + v["result"]["outcome"].get("optionId", "none"))
"#;
fn setup() -> (tempfile::TempDir, Hub) {
    setup_with(|_, _| ())
}
pub(super) fn setup_with(before: impl FnOnce(&mut Store, &str)) -> (tempfile::TempDir, Hub) {
    let (tmp, mut st) = fixture();
    let path = tmp.path().join("agent/fake-acp");
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(&path, AGENT).unwrap();
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&path, fs::Permissions::from_mode(0o755)).unwrap();
    }
    *st.c.engine.lock().unwrap() = path.to_string_lossy().into();
    fs::write(tmp.path().join("engine.notice"), "1").unwrap();
    before(&mut st, &path.to_string_lossy());
    let h = hub(st);
    engine::start(h.clone()).unwrap();
    (tmp, h)
}
pub(super) fn log(tmp: &tempfile::TempDir) -> Vec<V> {
    fs::read_to_string(tmp.path().join("agent/log"))
        .unwrap_or_default()
        .lines()
        .map(|l| serde_json::from_str(l).unwrap())
        .collect()
}
pub(super) async fn until<T>(what: &str, mut ready: impl FnMut() -> Option<T>) -> T {
    for _ in 0..600 {
        if let Some(v) = ready() {
            return v;
        }
        tokio::time::sleep(Duration::from_millis(25)).await;
    }
    panic!("not seen: {what}");
}
fn row(h: &Hub, id: &str) -> V {
    let st = h.store.lock().unwrap();
    st.one("SELECT * FROM works WHERE id=?", [id]).unwrap()
}
async fn ends(h: &Hub, id: &str, state: &str) -> V {
    until(state, || Some(row(h, id)).filter(|r| r["state"] == state)).await
}
/// Reports that wake the assistant.
pub(super) fn reports(h: &Hub) -> Vec<V> {
    let st = h.store.lock().unwrap();
    st.rows("SELECT data FROM deliveries WHERE audience='engine' AND json_extract(data,'$.kind')='work' ORDER BY seq", [])
        .unwrap()
        .iter()
        .map(|r| serde_json::from_str(s(&r["data"])).unwrap())
        .collect()
}
fn start(h: &Hub, args: V) -> String {
    let st = h.store.lock().unwrap();
    let v = st
        .work_start(&args, "chat", Some(&"m1".to_owned()))
        .unwrap();
    drop(st);
    h.notify();
    s(&v["id"]).into()
}
fn send_on(h: &Hub, args: V) {
    h.store.lock().unwrap().work_send(&args).unwrap();
    h.notify();
}

#[tokio::test(flavor = "multi_thread")]
async fn work_is_done_elsewhere_and_its_end_wakes_the_assistant() {
    let (tmp, h) = setup();
    let project = tmp.path().join("project");
    let id = start(
        &h,
        json!({"title":"보고서","task":"표를 만든다","folder":project}),
    );
    let done = ends(&h, &id, "done").await;
    assert!(s(&done["result"]).contains("다 했어요: 표를 만든다"));
    // In the folder it was given, which is made when only it was missing.
    let first = log(&tmp).remove(0);
    let real = project.canonicalize().unwrap();
    assert_eq!(first["cwd"], json!(real));
    assert!(s(&first["prompt"]).contains("hands you one piece of work"));
    let report = until("report", || reports(&h).pop()).await;
    assert_eq!(report["channelId"], "chat");
    assert_eq!(report["workId"], json!(id));
    assert_eq!(report["askedIn"], "m1");
    // The app shows it in its list of work and never as a channel.
    {
        let st = h.store.lock().unwrap();
        assert!(st.rooms().unwrap().iter().all(|r| r["id"] != json!(id)));
        assert_eq!(st.own_works().unwrap()[0]["title"], "보고서");
        assert!(st.c.workspace().join("extensions/tasks.json").is_file());
    }
    // More of it goes on in the same conversation.
    send_on(&h, json!({"id":id,"text":"표를 하나 더"}));
    until("second report", || (reports(&h).len() == 2).then_some(())).await;
    let log = log(&tmp);
    assert!(log.iter().any(|l| l["loaded"].is_string()), "{log:?}");
    assert!(s(&row(&h, &id)["result"]).contains("표를 하나 더"));
}

#[tokio::test(flavor = "multi_thread")]
async fn questions_and_permissions_of_work_stand_in_its_thread() {
    let (_tmp, h) = setup();
    let id = start(&h, json!({"title":"정리","task":"ASK-ME"}));
    let question = until("permission", || {
        let page = h.store.lock().unwrap().page(&id, 1_000_000).unwrap();
        items(&page["messages"])
            .iter()
            .find(|m| s(&m["question"]["key"]).contains(&id))
            .cloned()
    })
    .await;
    let shown = h.store.lock().unwrap().own_works().unwrap();
    assert_eq!(shown[0]["state"], "needs_input");
    h.store
        .lock()
        .unwrap()
        .command(
            false,
            &id,
            "answer",
            &json!({"messageId":question["id"],"indices":[0]}),
            vec![],
        )
        .unwrap();
    h.notify();
    assert_eq!(ends(&h, &id, "done").await["result"], "권한 yes");

    let id = start(&h, json!({"title":"색","task":"WHICH-ONE"}));
    let row = ends(&h, &id, "needs_input").await;
    assert_eq!(row["result"], "어느 쪽으로 할까요?\n- 파랑\n- 빨강");
    send_on(&h, json!({"id":id,"text":"파랑"}));
    assert!(s(&ends(&h, &id, "done").await["result"]).contains("파랑"));
}

#[tokio::test(flavor = "multi_thread")]
async fn work_can_be_stopped_and_says_nothing_afterwards() {
    let (tmp, h) = setup();
    let id = start(&h, json!({"title":"오래","task":"SLOW-ONE"}));
    until("start", || (!log(&tmp).is_empty()).then_some(())).await;
    send_on(&h, json!({"id":id,"stop":true}));
    until("idle", || {
        (h.running.load(std::sync::atomic::Ordering::Relaxed) == 0).then_some(())
    })
    .await;
    assert_eq!(row(&h, &id)["state"], "stopped");
    assert!(reports(&h).is_empty());
    let list = h
        .store
        .lock()
        .unwrap()
        .work_list(&json!({}), "chat")
        .unwrap();
    assert_eq!(list["works"][0]["state"], "stopped");
}

#[test]
fn work_needs_an_ai_and_a_folder_that_exist() {
    let (_tmp, st) = fixture();
    for args in [
        json!({"title":"t","task":"x","ai":"nobody"}),
        json!({"title":"t","task":"x","folder":"relative/path"}),
        json!({"title":"t"}),
        json!({"title":"t","task":"x","extra":1}),
    ] {
        assert!(st.work_start(&args, "chat", None).is_err(), "{args}");
    }
    assert!(works::is("work-1") && !works::is("chat"));
    assert!(assistant::builtin("work_start"));
}

#[test]
fn a_channel_of_a_file_can_have_an_ai_of_its_own() {
    let (_tmp, mut st) = fixture();
    st.c.settings = json!({"assistant":true});
    let file = st.c.workspace().join("extensions/code.json");
    fs::create_dir_all(file.parent().unwrap()).unwrap();
    let write = |ai: V| {
        fs::write(
            &file,
            json!({"name":"코드","channels":[{"id":"code","title":"코드","ai":ai}]}).to_string(),
        )
        .unwrap()
    };
    write(json!({"program":"codex","model":"gpt-x","folder":"~/"}));
    st.poll_files().unwrap();
    let bot = st.c.bot("code").unwrap();
    assert_eq!(
        (bot.program.as_str(), bot.choice.model.as_deref()),
        ("codex", Some("gpt-x"))
    );
    assert!(assistant::plays(&st.c, "claude", "chat"));
    assert!(!assistant::plays(&st.c, "codex", "code"));
    assert_eq!(
        crate::models::chosen_in(&st.c, "codex", "code")
            .model
            .as_deref(),
        Some("gpt-x")
    );
    write(json!("nobody"));
    st.poll_files().unwrap();
    assert!(st.file_problems()[0].contains("ai는"));
    fs::remove_file(&file).unwrap();
    st.poll_files().unwrap();
    assert!(st.c.bot("code").is_none());
}
