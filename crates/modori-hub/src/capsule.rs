//! What the engine is doing, shown in the app as a capsule above the chat.
//! Each CLI reports a tool as it starts it. `doing` reads that from an output
//! line of any of them, and `Capsule` shows it and always takes it away again.
//!
//! The shapes were seen with the real CLIs: Antigravity's `step_update` (agy
//! 1.6.1, 2026-12-21), the tool calls of Claude Code's stream JSON, Codex's
//! `item.started` and `item/started`, and the `tool_execution_start` that omo
//! and Pi share.
use super::*;
use tokio::time::Instant;

/// Shown as soon as the engine has the request.
pub const THINKING: &str = "생각하는 중이에요";
const WRITING: &str = "답을 쓰는 중이에요";
/// Labels closer together than this wait for the next one or the next tick,
/// so a burst of tools does not flood the app.
pub const GAP: Duration = Duration::from_millis(700);
/// The app hides a capsule ten minutes after the last news, so one long tool
/// shows its label again now and then.
const BEAT: Duration = Duration::from_secs(60);
/// A summary the CLI wrote is cut to this many characters.
const LONGEST: usize = 40;

/// What a line of engine output says the engine is doing now, if anything.
pub fn doing(v: &V) -> Option<String> {
    // Antigravity
    if v["event"] == "step_update" {
        let step = &v["step_update"];
        if matches!(
            s(&step["state"]),
            "DONE" | "ERROR" | "CANCELED" | "CANCELLED"
        ) {
            return None;
        }
        return match s(&step["step_type"]) {
            "tool" => {
                let info = &step["tool_info"];
                let summary = [
                    &info["parameters"]["toolSummary"],
                    &info["toolSummary"],
                    &step["toolSummary"],
                ]
                .into_iter()
                .find_map(|v| v.as_str())
                .map(short)
                .filter(|v| !v.is_empty());
                let tool = s(&step["tool_name"]);
                let tool = if tool.is_empty() {
                    s(&info["name"])
                } else {
                    tool
                };
                Some(summary.unwrap_or_else(|| label(tool)))
            }
            "agent_response" if step.get("text_delta").is_some() => Some(WRITING.into()),
            _ => None,
        };
    }
    // Claude Code
    if v["type"] == "assistant" {
        return items(&v["message"]["content"])
            .iter()
            .rev()
            .find(|c| c["type"] == "tool_use")
            .map(|c| label(s(&c["name"])));
    }
    // Codex, run once and staying running
    let item = match (s(&v["type"]), s(&v["method"])) {
        ("item.started", _) => &v["item"],
        (_, "item/started") => &v["params"]["item"],
        _ => &V::Null,
    };
    if item.is_object() {
        let tool = match s(&item["type"]).replace('_', "").to_lowercase().as_str() {
            "commandexecution" => "run_command",
            "filechange" => "edit",
            "websearch" => "search_web",
            "mcptoolcall" | "dynamictoolcall" => "mcp",
            "collabagenttoolcall" => "task",
            "reasoning" => return Some(THINKING.into()),
            _ => return None,
        };
        return Some(label(tool));
    }
    // omo and Pi
    if v["type"] == "tool_execution_start" {
        return Some(label(s(&v["toolName"])));
    }
    None
}
/// A plain label for a tool of any of the CLIs.
pub fn label(tool: &str) -> String {
    let tool = tool.to_lowercase();
    match tool.as_str() {
        "search_web" | "web_search" | "websearch" | "google_search" => "웹 검색 중이에요",
        "read_url_content" | "webfetch" | "web_fetch" | "fetch" | "read_url" => {
            "웹 페이지 읽는 중이에요"
        }
        "read_file" | "read" | "view_file" | "view_file_outline" | "view_code_item"
        | "notebookread" => "파일 읽는 중이에요",
        "edit_file"
        | "write_file"
        | "edit"
        | "write"
        | "multiedit"
        | "notebookedit"
        | "replace_file_content"
        | "multi_replace_file_content"
        | "write_to_file"
        | "apply_patch"
        | "create_file" => "파일 수정 중이에요",
        "run_command" | "bash" | "shell" | "exec_command" | "local_shell" => "명령 실행 중이에요",
        "grep" | "glob" | "ls" | "find" | "list_dir" | "grep_search" | "find_by_name"
        | "codebase_search" => "파일 찾는 중이에요",
        "task" | "agent" | "spawn_agent" | "browser_subagent" => "다른 에이전트와 일하는 중이에요",
        "todowrite" | "update_plan" => "할 일 정리하는 중이에요",
        t if t.starts_with("browser_") => "브라우저 쓰는 중이에요",
        _ => "도구 쓰는 중이에요",
    }
    .into()
}
/// One line without characters that hide or move text, cut to `LONGEST`.
fn short(text: &str) -> String {
    let words: Vec<_> = text
        .split(|c: char| c.is_whitespace() || c.is_control())
        .filter(|w| !w.is_empty())
        .collect();
    let line: String = words
        .join(" ")
        .chars()
        .filter(|c| {
            !matches!(c, '\u{200b}'..='\u{200f}' | '\u{2028}'..='\u{202e}' | '\u{2060}'..='\u{2069}' | '\u{feff}')
        })
        .collect();
    if line.chars().count() <= LONGEST {
        return line;
    }
    let cut: String = line.chars().take(LONGEST - 1).collect();
    format!("{}…", cut.trim_end())
}

/// The capsule of one request. Every way out takes it away: `clear` at the
/// end of the work, and dropping it when the work is cut short. Clearing only
/// reaches up to this request, so it never takes away a later one's.
pub struct Capsule {
    h: Hub,
    room: String,
    through: Option<i64>,
    /// Work the user did not ask for just now, such as a schedule, shows the
    /// capsule only once it takes a while.
    patient: bool,
    since: Instant,
    shown: Option<String>,
    waiting: Option<String>,
    at: Option<Instant>,
    /// Something was shown since the capsule was last taken away.
    open: bool,
}
impl Capsule {
    /// `event` is the request, none for work the CLI resumed by itself.
    pub fn new(h: &Hub, room: &str, event: Option<&V>) -> Self {
        Self {
            h: h.clone(),
            room: room.into(),
            through: event.map(|e| n(&e["seq"])).filter(|seq| *seq > 0),
            patient: !event.is_some_and(engine::acknowledged),
            since: Instant::now(),
            shown: None,
            waiting: None,
            at: None,
            open: false,
        }
    }
    /// A later message joined the work. Its receipt replaced the label.
    pub fn joined(&mut self, event: &V) {
        self.through = self.through.max(Some(n(&event["seq"])));
        self.patient &= !engine::acknowledged(event);
        if let Some(text) = self.shown.take() {
            self.waiting.get_or_insert(text);
        }
    }
    fn held(&self) -> bool {
        self.patient && self.since.elapsed() < BEAT
    }
    pub async fn show(&mut self, text: impl Into<String>) {
        let text = text.into();
        if self.shown.as_ref() == Some(&text) {
            self.waiting = None;
            return;
        }
        if self.held() || self.at.is_some_and(|at| at.elapsed() < GAP) {
            self.waiting = Some(text);
            return;
        }
        self.write(Some(text)).await;
    }
    /// Shows the label that had to wait, and the current one again now and then.
    pub async fn tick(&mut self) {
        if self.held() {
            return;
        }
        let due = |gap| self.at.is_none_or(|at| at.elapsed() >= gap);
        if self.waiting.is_some() {
            if due(GAP) {
                let text = self.waiting.take();
                self.write(text).await;
            }
        } else if self.open && due(BEAT) {
            let text = self.shown.clone();
            self.write(text).await;
        }
    }
    /// Posting a message took the capsule away. Work after it shows it again.
    pub fn replied(&mut self) {
        self.open = false;
        self.shown = None;
        self.waiting = None;
    }
    /// `always` also takes away the receipt when nothing else was shown.
    pub async fn clear(&mut self, always: bool) {
        self.waiting = None;
        self.shown = None;
        if std::mem::take(&mut self.open) || always {
            let (h, room, body) = self.clearing();
            clear(h, room, body).await;
        }
    }
    fn clearing(&self) -> (Hub, String, V) {
        let mut body = json!({"text":null});
        if let Some(seq) = self.through {
            body["delivery"] = json!(seq);
        }
        (self.h.clone(), self.room.clone(), body)
    }
    async fn write(&mut self, text: Option<String>) {
        let room = self.room.clone();
        let body = json!({"text":text});
        let _ = self
            .h
            .run(move |st| st.command(true, &room, "status", &body, vec![]))
            .await;
        self.h.notify();
        self.open = text.is_some();
        self.shown = text;
        self.at = Some(Instant::now());
    }
}
async fn clear(h: Hub, room: String, body: V) {
    let _ = h
        .run(move |st| st.command(true, &room, "status", &body, vec![]))
        .await;
    h.notify();
}
impl Drop for Capsule {
    fn drop(&mut self) {
        if !self.open {
            return;
        }
        if let Ok(rt) = tokio::runtime::Handle::try_current() {
            let (h, room, body) = self.clearing();
            rt.spawn(clear(h, room, body));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn antigravity_steps_become_labels_and_its_summary_comes_first() {
        let step = |v: V| json!({"event":"step_update","step_update":v});
        // As agy 1.6.1 wrote them.
        let read = step(
            json!({"step_index":2,"state":"ACTIVE","step_type":"tool","tool_name":"read_file","tool_info":{"name":"read_file","parameters":{"Path":"/w/note.txt"}}}),
        );
        assert_eq!(doing(&read).as_deref(), Some("파일 읽는 중이에요"));
        let search = step(
            json!({"state":"ACTIVE","step_type":"tool","tool_name":"search_web","tool_info":{"name":"search_web","parameters":{"query":"rust"}}}),
        );
        assert_eq!(doing(&search).as_deref(), Some("웹 검색 중이에요"));
        for (tool, text) in [
            ("write_file", "파일 수정 중이에요"),
            ("edit_file", "파일 수정 중이에요"),
            ("run_command", "명령 실행 중이에요"),
            ("browser_click_element", "브라우저 쓰는 중이에요"),
            ("something_new", "도구 쓰는 중이에요"),
        ] {
            let v = step(json!({"state":"ACTIVE","step_type":"tool","tool_name":tool}));
            assert_eq!(doing(&v).as_deref(), Some(text), "{tool}");
        }
        let summary = step(
            json!({"state":"ACTIVE","step_type":"tool","tool_name":"run_command","tool_info":{"parameters":{"CommandLine":"ls","toolSummary":"  폴더\n목록\u{202e} 보기  "}}}),
        );
        assert_eq!(doing(&summary).as_deref(), Some("폴더 목록 보기"));
        let long = step(
            json!({"state":"ACTIVE","step_type":"tool","tool_name":"x","tool_info":{"parameters":{"toolSummary":"가".repeat(80)}}}),
        );
        let long = doing(&long).unwrap();
        assert!(long.ends_with('…') && long.chars().count() == LONGEST);
        // A finished step, the request itself and thinking say nothing new.
        for v in [
            json!({"state":"DONE","step_type":"tool","tool_name":"read_file"}),
            json!({"state":"ERROR","step_type":"tool","tool_name":"read_file"}),
            json!({"state":"DONE","step_type":"user_input"}),
            json!({"state":"DONE","step_type":"agent_response","duration_seconds":5.4}),
        ] {
            assert_eq!(doing(&step(v)), None);
        }
        let writing = step(
            json!({"state":"ACTIVE","step_type":"agent_response","text_delta":"The secret w"}),
        );
        assert_eq!(doing(&writing).as_deref(), Some(WRITING));
        assert_eq!(
            doing(&json!({"event":"result","result":{"status":"SUCCESS"}})),
            None
        );
    }
    #[test]
    fn the_other_engines_tools_become_the_same_labels() {
        // Claude Code
        let claude = json!({"type":"assistant","message":{"content":[
            {"type":"text","text":"보겠습니다"},{"type":"tool_use","name":"WebSearch","input":{"query":"x"}}]}});
        assert_eq!(doing(&claude).as_deref(), Some("웹 검색 중이에요"));
        let bash = json!({"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"ls"}}]}});
        assert_eq!(doing(&bash).as_deref(), Some("명령 실행 중이에요"));
        let mcp = json!({"type":"assistant","message":{"content":[{"type":"tool_use","name":"mcp__mail__search"}]}});
        assert_eq!(doing(&mcp).as_deref(), Some("도구 쓰는 중이에요"));
        let text = json!({"type":"assistant","message":{"content":[{"type":"text","text":"끝"}]}});
        assert_eq!(doing(&text), None);
        assert_eq!(doing(&json!({"type":"result","result":"끝"})), None);
        // Codex, run once and staying running
        let exec = json!({"type":"item.started","item":{"id":"i","type":"command_execution","command":"ls"}});
        assert_eq!(doing(&exec).as_deref(), Some("명령 실행 중이에요"));
        let server = json!({"method":"item/started","params":{"threadId":"t","item":{"type":"fileChange","id":"i"}}});
        assert_eq!(doing(&server).as_deref(), Some("파일 수정 중이에요"));
        let search = json!({"method":"item/started","params":{"item":{"type":"webSearch"}}});
        assert_eq!(doing(&search).as_deref(), Some("웹 검색 중이에요"));
        let message = json!({"method":"item/started","params":{"item":{"type":"agentMessage"}}});
        assert_eq!(doing(&message), None);
        let done = json!({"type":"item.completed","item":{"type":"command_execution"}});
        assert_eq!(doing(&done), None);
        // omo and Pi
        for (tool, text) in [
            ("read", "파일 읽는 중이에요"),
            ("edit", "파일 수정 중이에요"),
            ("bash", "명령 실행 중이에요"),
            ("grep", "파일 찾는 중이에요"),
        ] {
            let v =
                json!({"type":"tool_execution_start","toolCallId":"c","toolName":tool,"args":{}});
            assert_eq!(doing(&v).as_deref(), Some(text));
        }
    }
}
