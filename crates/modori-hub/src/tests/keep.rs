//! The assistant of the main chat, which runs without waiting for a message.
use super::*;
use crate::engine;

/// It notes how it was started and each prompt. A session named `gone` is lost.
const AGENT: &str = r#"#!/usr/bin/env python3
import json, os, sys
here = os.path.dirname(os.path.abspath(__file__))
def out(v):
    v["jsonrpc"] = "2.0"
    sys.stdout.write(json.dumps(v) + "\n")
    sys.stdout.flush()
def note(x):
    x["pid"] = os.getpid()
    with open(os.path.join(here, "log"), "a") as f:
        f.write(json.dumps(x, ensure_ascii=False) + "\n")
for line in sys.stdin:
    v = json.loads(line)
    m = v.get("method")
    if m == "initialize":
        out({"id": v["id"], "result": {"protocolVersion": 1, "agentCapabilities": {"loadSession": True}}})
    elif m == "session/new":
        note({"new": True})
        out({"id": v["id"], "result": {"sessionId": "s-%d" % os.getpid()}})
    elif m == "session/load":
        id = v["params"]["sessionId"]
        note({"loaded": id})
        if id == "gone":
            out({"id": v["id"], "error": {"code": -32002, "message": "Resource not found: gone"}})
        else:
            out({"id": v["id"], "result": {}})
    elif m == "session/prompt":
        note({"prompt": v["params"]["prompt"][0]["text"]})
        out({"method": "session/update", "params": {"sessionId": v["params"]["sessionId"], "update": {"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": "네"}}}})
        out({"id": v["id"], "result": {"stopReason": "end_turn"}})
note({"end": True})
"#;
struct Kept {
    tmp: tempfile::TempDir,
    h: Hub,
    program: String,
}
fn setup(settings: V, before: impl FnOnce(&mut Store, &str)) -> Kept {
    let (tmp, mut st) = fixture();
    let path = tmp.path().join("agent/fake-acp");
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(&path, AGENT).unwrap();
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&path, fs::Permissions::from_mode(0o755)).unwrap();
    }
    let program = path.to_string_lossy().into_owned();
    *st.c.engine.lock().unwrap() = program.clone();
    st.c.settings = settings;
    fs::write(tmp.path().join("engine.notice"), "1").unwrap();
    before(&mut st, &program);
    let h = hub(st);
    engine::start(h.clone()).unwrap();
    Kept { tmp, h, program }
}
impl Kept {
    fn log(&self) -> Vec<V> {
        fs::read_to_string(self.tmp.path().join("agent/log"))
            .unwrap_or_default()
            .lines()
            .filter_map(|l| serde_json::from_str(l).ok())
            .collect()
    }
    /// Waits for the nth line with this key.
    async fn seen(&self, key: &str, nth: usize) -> V {
        for _ in 0..600 {
            let mut found = self.log().into_iter().filter(|v| !v[key].is_null());
            if let Some(v) = found.nth(nth) {
                return v;
            }
            tokio::time::sleep(Duration::from_millis(25)).await;
        }
        panic!("not seen: {key} {nth} in {:?}", self.log());
    }
    fn say(&self, text: &str) {
        send(&mut self.h.store.lock().unwrap(), false, text);
        self.h.notify();
    }
    async fn quiet(&self) {
        tokio::time::sleep(Duration::from_millis(600)).await;
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn the_assistant_runs_before_the_first_message_and_stays() {
    let k = setup(json!({"keep":true}), |st, _| {
        send(st, false, "지난번에 하던 이야기");
    });
    let first = k.seen("new", 0).await;
    k.quiet().await;
    assert_eq!(k.log().len(), 1, "{:?}", k.log());
    // The first message goes to that process, which gets the talk before it.
    k.say("안녕");
    let prompt = k.seen("prompt", 0).await;
    assert_eq!(prompt["pid"], first["pid"]);
    assert!(s(&prompt["prompt"]).contains("지난번에 하던 이야기"));
    k.quiet().await;
    k.say("또 안녕");
    let prompt = k.seen("prompt", 1).await;
    assert_eq!(prompt["pid"], first["pid"]);
    assert!(!s(&prompt["prompt"]).contains("지난번에 하던 이야기"));
}

#[cfg(unix)]
#[tokio::test(flavor = "multi_thread")]
async fn it_starts_again_in_the_same_conversation_when_it_died() {
    let k = setup(json!({"keep":true}), |_, _| ());
    k.say("안녕");
    let pid = k.seen("prompt", 0).await["pid"].as_i64().unwrap();
    k.quiet().await;
    unsafe { libc::kill(pid as i32, libc::SIGKILL) };
    let again = k.seen("loaded", 0).await;
    assert_eq!(again["loaded"], format!("s-{pid}"));
    assert_ne!(again["pid"], pid);
    k.say("아직 있어?");
    assert_eq!(k.seen("prompt", 1).await["pid"], again["pid"]);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_conversation_that_is_gone_is_replaced_by_a_new_one() {
    let k = setup(json!({"keep":true}), |st, program| {
        let file = engine::session_file(&st.c, program, "chat");
        fs::create_dir_all(file.parent().unwrap()).unwrap();
        fs::write(file, "gone").unwrap();
    });
    k.seen("loaded", 0).await;
    let new = k.seen("new", 0).await;
    k.quiet().await;
    k.say("안녕");
    assert_eq!(k.seen("prompt", 0).await["pid"], new["pid"]);
    assert_eq!(k.log().iter().filter(|v| !v["loaded"].is_null()).count(), 1);
}

#[tokio::test(flavor = "multi_thread")]
async fn it_ends_for_the_assistant_outside_and_comes_back() {
    let k = setup(json!({"keep":true}), |_, _| ());
    let first = k.seen("new", 0).await;
    *k.h.c.engine.lock().unwrap() = "external".into();
    assert_eq!(k.seen("end", 0).await["pid"], first["pid"]);
    k.quiet().await;
    assert_eq!(k.log().len(), 2);
    *k.h.c.engine.lock().unwrap() = k.program.clone();
    assert_ne!(k.seen("new", 1).await["pid"], first["pid"]);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_set_idle_time_starts_it_only_for_a_message() {
    let k = setup(json!({"keep":true,"idleMinutes":0}), |_, _| ());
    k.quiet().await;
    assert!(k.log().is_empty());
    k.say("안녕");
    k.seen("prompt", 0).await;
    k.seen("end", 0).await;
    k.quiet().await;
    assert_eq!(k.log().iter().filter(|v| !v["new"].is_null()).count(), 1);
}
