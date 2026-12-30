//! What the engine is doing, shown in the app as a capsule above the chat.
//! Each CLI reports a tool as it starts it, as a `session/update` of ACP
//! (see `acp.rs`). `doing` reads that, and `Capsule` shows it and always takes
//! it away again.
//!
//! The kinds and titles were seen with the real CLIs through ACP on
//! 2026-12-21: agy 1.6.1, claude-agent-acp 0.118.1 and pi-acp 0.0.36.
use super::*;
use tokio::time::Instant;

/// Shown as soon as the engine has the request.
pub const THINKING: &str = "생각하는 중이에요";
pub const WRITING: &str = "답을 쓰는 중이에요";
/// Labels closer together than this wait for the next one or the next tick,
/// so a burst of tools does not flood the app.
pub const GAP: Duration = Duration::from_millis(700);
/// The app hides a capsule ten minutes after the last news, so one long tool
/// shows its label again now and then.
const BEAT: Duration = Duration::from_secs(60);
/// A summary the CLI wrote is cut to this many characters.
const LONGEST: usize = 40;

/// What an ACP `session/update` says the engine is doing now, if anything.
pub fn doing(u: &V) -> Option<String> {
    let kind = s(&u["sessionUpdate"]);
    match kind {
        "agent_message_chunk" => return Some(WRITING.into()),
        "agent_thought_chunk" => return Some(THINKING.into()),
        "plan" => return Some(label("update_plan")),
        "tool_call" | "tool_call_update" => (),
        _ => return None,
    }
    match s(&u["status"]) {
        "completed" | "failed" => return None,
        // An update that only adds output says nothing new.
        "" if kind == "tool_call_update" => return None,
        _ => (),
    }
    let title = s(&u["title"]);
    let tool = match s(&u["kind"]) {
        "read" => "read",
        "edit" | "delete" | "move" => "edit",
        "execute" => "bash",
        "search" => "grep",
        "fetch" if u["rawInput"]["query"].is_string() => "web_search",
        "fetch" => "fetch",
        "think" => return Some(THINKING.into()),
        "switch_mode" => return None,
        _ => {
            // Claude Code's adapter names the tool beside its title.
            let named = s(&u["_meta"]["claudeCode"]["toolName"]);
            if let Some(told) = told(u) {
                return Some(told);
            }
            let text = label(if named.is_empty() { title } else { named });
            // The bare name of a tool tells the user nothing.
            let told = title.contains(|c: char| c.is_whitespace() || !c.is_ascii());
            return Some(if text == label("") && told {
                short(title)
            } else {
                text
            });
        }
    };
    Some(label(tool))
}
/// The sentence omo writes about what it does with a tool, once it is whole.
pub fn told(u: &V) -> Option<String> {
    let key = match s(&u["title"]) {
        "eval" => "summary",
        "task" => "task_summary",
        _ => return None,
    };
    (u["status"] == "in_progress")
        .then(|| short(s(&u["rawInput"][key])))
        .filter(|t| !t.is_empty())
}
/// The same as a line of its own, which an AI writes before it goes on with a
/// tool. An action for the hub is none.
pub fn line(text: &str) -> Option<String> {
    let first = text.trim().lines().next().unwrap_or_default();
    Some(short(first)).filter(|t| !t.is_empty() && !t.starts_with(['{', '`']))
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
        "run_command" | "bash" | "eval" | "shell" | "exec_command" | "local_shell" => {
            "명령 실행 중이에요"
        }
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
pub fn short(text: &str) -> String {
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

/// The name of what was asked for. A program's news has only the name of the program.
fn about(event: &V) -> Option<String> {
    matches!(s(&event["kind"]), "task" | "work" | "schedule")
        .then(|| short(s(&event["title"])))
        .filter(|t| !t.is_empty())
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
    /// What the foreman does is shown in the channel it does it for, in words
    /// about the work and never about a tool.
    foreman: bool,
    /// Work that was handed over: its lines are the steps of its thread, and
    /// stand instead of the names of tools.
    work: bool,
    said: bool,
    /// What the foreman was asked for, until it says more.
    about: Option<String>,
    silent: bool,
}
impl Capsule {
    /// `event` is the request, none for work the CLI resumed by itself.
    pub fn new(h: &Hub, room: &str, event: Option<&V>) -> Self {
        Self {
            h: h.clone(),
            room: room.into(),
            through: event.map(|e| n(&e["seq"])).filter(|seq| *seq > 0),
            patient: !event.is_some_and(|e| {
                engine::acknowledged(e) || matches!(s(&e["kind"]), "order" | "task")
            }),
            since: Instant::now(),
            shown: None,
            waiting: None,
            at: None,
            open: false,
            foreman: false,
            work: works::is(room),
            said: false,
            about: None,
            silent: false,
        }
    }
    /// The foreman at work on `event`. Nothing is shown for keeping its own memory.
    pub fn foreman(h: &Hub, event: &V) -> Self {
        let mut capsule = Self::new(h, event["from"].as_str().unwrap_or(room::MAIN), Some(event));
        capsule.foreman = true;
        capsule.about = about(event);
        capsule.silent = matches!(s(&event["kind"]), "note" | "brief");
        capsule.through = None;
        capsule
    }
    /// A later message joined the work. Its receipt replaced the label.
    pub fn joined(&mut self, event: &V) {
        self.through = self.through.max(Some(n(&event["seq"])));
        self.patient &= !engine::acknowledged(event);
        self.about = about(event);
        if let Some(text) = self.shown.take() {
            self.waiting.get_or_insert(text);
        }
    }
    fn held(&self) -> bool {
        self.patient && self.since.elapsed() < BEAT
    }
    /// What a tool or a thought looks like from outside.
    pub async fn does(&mut self, label: String) {
        if !self.foreman && !self.said {
            self.show(label).await;
        }
    }
    /// What the foreman or handed-over work says it does now. It stands until it says something else.
    pub async fn says(&mut self, text: String) {
        if self.work {
            self.said = true;
            let (room, step) = (self.room.clone(), text.clone());
            let _ = self.h.run(move |st| st.work_step(&room, &step)).await;
        }
        if self.foreman || self.work {
            self.show(text).await;
        }
    }
    pub async fn show(&mut self, text: impl Into<String>) {
        let mut text = text.into();
        if self.silent {
            return;
        }
        if text == THINKING
            && let Some(about) = &self.about
        {
            text = about.clone();
        }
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
    /// The foreman posts nothing itself.
    pub async fn replied(&mut self) {
        if self.foreman {
            self.clear(false).await;
        }
        self.open = false;
        self.said = false;
        self.shown = None;
        self.waiting = None;
    }
    /// `always` also takes away the receipt when nothing else was shown.
    pub async fn clear(&mut self, always: bool) {
        self.waiting = None;
        self.shown = None;
        if std::mem::take(&mut self.open) || always {
            self.put(None).await;
        }
    }
    async fn write(&mut self, text: Option<String>) {
        self.put(text.clone()).await;
        self.open = text.is_some();
        self.shown = text;
        self.at = Some(Instant::now());
    }
    fn put(&self, text: Option<String>) -> impl Future<Output = ()> + Send + use<> {
        let (h, room, foreman) = (self.h.clone(), self.room.clone(), self.foreman);
        let mut body = json!({"text":text});
        if let Some(seq) = self.through.filter(|_| text.is_none()) {
            body["delivery"] = json!(seq);
        }
        async move {
            let _ = h
                .run(move |st| match foreman {
                    true => st.foreman_shows(&room, body["text"].as_str()),
                    false => st.command(true, &room, "status", &body, vec![]).map(drop),
                })
                .await;
            h.notify();
        }
    }
}
impl Drop for Capsule {
    fn drop(&mut self) {
        if !self.open {
            return;
        }
        if let Ok(rt) = tokio::runtime::Handle::try_current() {
            rt.spawn(self.put(None));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn tools_become_labels_and_finished_ones_say_nothing() {
        let call = |v: V| {
            let mut v = v;
            v["sessionUpdate"] = json!("tool_call");
            v
        };
        // As agy 1.6.1, claude-agent-acp and pi-acp wrote them.
        for (v, text) in [
            (
                json!({"kind":"read","title":"Read note.txt","status":"pending"}),
                "파일 읽는 중이에요",
            ),
            (
                json!({"kind":"execute","title":"`ls`","status":"in_progress"}),
                "명령 실행 중이에요",
            ),
            (
                json!({"kind":"edit","title":"Edit a.txt"}),
                "파일 수정 중이에요",
            ),
            (
                json!({"kind":"search","title":"grep x"}),
                "파일 찾는 중이에요",
            ),
            (
                json!({"kind":"fetch","title":"\"rust\"","rawInput":{"query":"rust"}}),
                "웹 검색 중이에요",
            ),
            (
                json!({"kind":"fetch","title":"https://x","rawInput":{"url":"https://x"}}),
                "웹 페이지 읽는 중이에요",
            ),
            (
                json!({"kind":"other","title":"Task","_meta":{"claudeCode":{"toolName":"Task"}}}),
                "다른 에이전트와 일하는 중이에요",
            ),
            (
                json!({"kind":"other","title":"browser_click_element"}),
                "브라우저 쓰는 중이에요",
            ),
            (
                json!({"kind":"other","title":"  폴더\n목록\u{202e} 보기  "}),
                "폴더 목록 보기",
            ),
            (json!({"kind":"other","title":""}), "도구 쓰는 중이에요"),
            (
                json!({"kind":"other","title":"other"}),
                "도구 쓰는 중이에요",
            ),
            (
                json!({"kind":"other","title":"eval","status":"in_progress","rawInput":{"summary":" 달력을\n봅니다 ","code":"1"}}),
                "달력을 봅니다",
            ),
            (
                json!({"kind":"other","title":"eval","status":"in_progress","rawInput":{"code":"1"}}),
                "명령 실행 중이에요",
            ),
            (
                json!({"kind":"other","title":"task","status":"in_progress","rawInput":{"task_summary":"자료를 모읍니다"}}),
                "자료를 모읍니다",
            ),
            // The words of any other tool are not about the work.
            (
                json!({"kind":"other","title":"mcp_n8n_search_workflows","status":"in_progress","rawInput":{"summary":"x"}}),
                "도구 쓰는 중이에요",
            ),
        ] {
            assert_eq!(doing(&call(v.clone())).as_deref(), Some(text), "{v}");
        }
        let long = doing(&call(json!({"kind":"other","title":"가".repeat(80)}))).unwrap();
        assert!(long.ends_with('…') && long.chars().count() == LONGEST);
        let update = |v: V| {
            let mut v = v;
            v["sessionUpdate"] = json!("tool_call_update");
            v
        };
        assert_eq!(
            doing(&update(json!({"kind":"read","status":"in_progress"}))).as_deref(),
            Some("파일 읽는 중이에요")
        );
        for v in [
            update(json!({"toolCallId":"t","status":"completed"})),
            update(json!({"toolCallId":"t","status":"failed"})),
            update(json!({"toolCallId":"t","content":[]})),
            call(json!({"kind":"switch_mode","title":"plan"})),
            json!({"sessionUpdate":"usage_update"}),
            json!({"sessionUpdate":"available_commands_update"}),
        ] {
            assert_eq!(doing(&v), None, "{v}");
        }
        let chunk =
            json!({"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"끝"}});
        assert_eq!(doing(&chunk).as_deref(), Some(WRITING));
        let thought =
            json!({"sessionUpdate":"agent_thought_chunk","content":{"type":"text","text":"음"}});
        assert_eq!(doing(&thought).as_deref(), Some(THINKING));
    }
}
