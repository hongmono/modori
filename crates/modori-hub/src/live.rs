//! The line protocols that Claude Code, Codex, omo, pi and Antigravity speak
//! while they stay running between messages. A `Wire` only translates: it starts nothing and
//! keeps no files, so each one can be tested with plain JSON. `room.rs` runs
//! the process behind it.
//!
//! The rule of `engine.rs` holds here too: each CLI gets the one value with
//! which it works without asking, and the user's own deny and ask rules stay.
//! What it still asks for is only granted when the owner pressed the button,
//! and only for that once.
//!
//! Codex: the connection, opening a conversation and the message about its usage
//! limit were seen with the real CLI (0.178.0). A real answer, a message during
//! the work and a permission were not, as of 2026-12-17: the account was at its
//! limit. Those parts follow the published schema and are tested with a double.
use super::engine::{Answer, agy_blocked, blocked};
use super::models::Choice;
use super::update::VERSION;
use super::*;
use std::collections::{HashMap, HashSet};

/// A permission the CLI waits for. `id` is the key for `Wire::permit`.
#[derive(Debug)]
pub struct Ask {
    pub id: String,
    pub text: String,
}
#[derive(Debug)]
pub enum Step {
    Write(V),
    Session(String),
    Ask(Ask),
    /// The CLI no longer waits for this permission.
    Withdrawn(String),
    Reply(Result<Answer>),
    /// The CLI does not have the conversation any more. Nothing has run.
    Lost,
}
pub trait Wire: Send + Sync {
    fn args(&self, session: Option<&str>, files: &Path) -> Vec<std::ffi::OsString>;
    fn open(&mut self, session: Option<&str>) -> Vec<V>;
    /// Starts a turn, or adds to the one in progress.
    fn say(&mut self, text: String) -> Vec<V>;
    fn read(&mut self, line: &V) -> Vec<Step>;
    /// Nothing for a request that is already over.
    fn permit(&mut self, id: &str, allow: bool) -> Option<V>;
    fn busy(&self) -> bool;
    /// Waits for a message to be taken in although no turn is in progress.
    fn stuck(&self) -> bool {
        false
    }
}
/// `choice` is the owner's model and effort, see `models.rs`.
pub fn wire(program: &str, folder: &Path, choice: Choice) -> Option<Box<dyn Wire>> {
    Some(match program {
        "claude" => Box::new(Claude {
            choice,
            ..Default::default()
        }),
        "codex" => Box::new(Codex {
            folder: folder.to_string_lossy().into_owned(),
            choice,
            ..Default::default()
        }),
        "omo" => Box::new(Omo {
            choice,
            ..Default::default()
        }),
        "pi" => Box::new(Omo {
            pi: true,
            choice,
            ..Default::default()
        }),
        "agy" => Box::new(Agy {
            choice,
            ..Default::default()
        }),
        _ => return None,
    })
}
const REFUSED: &str =
    "The user did not allow this in the app. Do not work around it. Say what was not done.";
const SHOWN: usize = 1500;
/// What the owner decides on. It shows the real target, never the AI's own
/// description of it, and says so when something had to be left out.
fn request(tool: &str, input: &V) -> String {
    let field = |keys: &[&str]| {
        keys.iter()
            .find_map(|k| input[k].as_str())
            .filter(|v| !v.trim().is_empty())
            .map(String::from)
    };
    let (title, body) = if let Some(v) = field(&["command"]) {
        ("이 명령을 실행해도 될까요?".to_owned(), v)
    } else if let Some(v) = field(&["file_path", "notebook_path", "path"]) {
        match tool.to_lowercase().as_str() {
            "read" | "glob" | "grep" | "ls" | "find" => ("이 파일을 봐도 될까요?".into(), v),
            _ => ("이 파일을 바꿔도 될까요?".into(), v),
        }
    } else if let Some(v) = field(&["url"]) {
        ("이 주소를 열어도 될까요?".into(), v)
    } else {
        let name = clean(tool).replace('\n', " ");
        let body = match input {
            V::Object(v) if v.is_empty() => String::new(),
            V::Null => String::new(),
            v => serde_json::to_string_pretty(v).unwrap_or_default(),
        };
        (format!("‘{name}’ 도구를 써도 될까요?"), body)
    };
    let body = clean(&body);
    if body.trim().is_empty() {
        return title;
    }
    let total = body.chars().count();
    let shown: String = body.chars().take(SHOWN).collect();
    // The text may hold backticks of its own. It must not leave the block.
    let longest = shown
        .split(|c| c != '`')
        .map(str::len)
        .max()
        .unwrap_or_default();
    let fence = "`".repeat((longest + 1).max(3));
    let mut text = format!("{title}\n\n{fence}\n{shown}\n{fence}");
    // The app does not wrap a block, so the end of a long line is out of sight.
    if shown.lines().any(|l| l.chars().count() > 36) {
        text += "\n\n긴 줄은 옆으로 밀어 끝까지 확인해 주세요.";
    }
    if total > SHOWN {
        text += &format!(
            "\n\n⚠️ 길어서 뒤의 {}자는 여기에 보이지 않아요.",
            total - SHOWN
        );
    }
    text
}
/// Characters that hide or reorder text would let a command look harmless.
fn clean(text: &str) -> String {
    text.chars()
        .map(|c| match c {
            '\n' | '\t' => c,
            c if c.is_control() => '\u{fffd}',
            '\u{200b}'..='\u{200f}'
            | '\u{2028}'..='\u{202e}'
            | '\u{2060}'..='\u{2069}'
            | '\u{feff}' => '\u{fffd}',
            c => c,
        })
        .collect()
}
fn strings(list: &[&str]) -> Vec<std::ffi::OsString> {
    list.iter().map(Into::into).collect()
}

#[derive(Default)]
struct Claude {
    choice: Choice,
    active: bool,
    /// Messages that Claude Code has not taken in yet.
    sent: HashSet<String>,
    asks: HashMap<String, V>,
    /// Tools the owner decided on. A refusal there is not a missing permission.
    decided: HashSet<String>,
}
impl Claude {
    fn answer(id: &str, response: V) -> V {
        json!({"type":"control_response","response":{"subtype":"success","request_id":id,"response":response}})
    }
}
impl Wire for Claude {
    fn args(&self, session: Option<&str>, files: &Path) -> Vec<std::ffi::OsString> {
        let mut args = strings(&[
            "-p",
            "--input-format",
            "stream-json",
            "--output-format",
            "stream-json",
            "--verbose",
            "--replay-user-messages",
            // Sends the prompts to the hub. It does not change what is asked.
            "--permission-prompt-tool",
            "stdio",
            "--setting-sources",
            "user",
            "--permission-mode",
            "bypassPermissions",
        ]);
        let mut dir = std::ffi::OsString::from("--add-dir=");
        dir.push(files);
        args.push(dir);
        if let Some(model) = &self.choice.model {
            args.push(format!("--model={model}").into());
        }
        if let Some(effort) = &self.choice.effort {
            args.push(format!("--effort={effort}").into());
        }
        if let Some(id) = session {
            args.extend(strings(&["--resume", id]));
        }
        args
    }
    fn open(&mut self, _: Option<&str>) -> Vec<V> {
        vec![]
    }
    fn say(&mut self, text: String) -> Vec<V> {
        let id = uuid::Uuid::new_v4().to_string();
        self.sent.insert(id.clone());
        vec![json!({"type":"user","uuid":id,"message":{"role":"user","content":text}})]
    }
    fn read(&mut self, v: &V) -> Vec<Step> {
        match s(&v["type"]) {
            "system" if v["subtype"] == "init" => {
                self.active = true;
                return vec![Step::Session(s(&v["session_id"]).into())];
            }
            "command_lifecycle" if v["state"] != "queued" => {
                self.sent.remove(s(&v["command_uuid"]));
                self.active |= v["state"] == "started";
            }
            "user" if flag(&v["isReplay"]) => {
                self.sent.remove(s(&v["uuid"]));
                self.active = true;
            }
            "assistant" => self.active = true,
            "control_request" => {
                let id = s(&v["request_id"]).to_owned();
                let r = &v["request"];
                let tool = s(&r["tool_name"]);
                if r["subtype"] != "can_use_tool" {
                    return vec![Step::Write(
                        json!({"type":"control_response","response":{"subtype":"error","request_id":id,"error":"unsupported"}}),
                    )];
                }
                if tool == "AskUserQuestion" {
                    return vec![Step::Write(Self::answer(
                        &id,
                        json!({"behavior":"deny","message":"This tool has no screen here. Finish with the JSON ask action to ask the user."}),
                    ))];
                }
                self.decided.insert(s(&r["tool_use_id"]).into());
                let text = request(tool, &r["input"]);
                self.asks.insert(id.clone(), r["input"].clone());
                return vec![Step::Ask(Ask { id, text })];
            }
            "control_cancel_request" => {
                let id = s(&v["request_id"]).to_owned();
                self.asks.remove(&id);
                return vec![Step::Withdrawn(id)];
            }
            "result" => {
                self.active = false;
                let decided = std::mem::take(&mut self.decided);
                if flag(&v["is_error"]) {
                    let errors: Vec<_> = items(&v["errors"]).iter().map(s).collect();
                    let why = if s(&v["result"]).is_empty() {
                        errors.join("\n")
                    } else {
                        s(&v["result"]).into()
                    };
                    if why.contains("No conversation found") {
                        return vec![Step::Lost];
                    }
                    return vec![Step::Reply(Err(anyhow!("{why}")))];
                }
                return vec![Step::Reply(Ok(Answer {
                    text: s(&v["result"]).into(),
                    session: v["session_id"].as_str().map(String::from),
                    blocked: items(&v["permission_denials"])
                        .iter()
                        .filter(|d| !decided.contains(s(&d["tool_use_id"])))
                        .map(|d| blocked(s(&d["tool_name"]), &d["tool_input"]))
                        .collect(),
                }))];
            }
            _ => (),
        }
        vec![]
    }
    fn permit(&mut self, id: &str, allow: bool) -> Option<V> {
        let input = self.asks.remove(id)?;
        Some(Self::answer(
            id,
            if allow {
                json!({"behavior":"allow","updatedInput":input})
            } else {
                json!({"behavior":"deny","message":REFUSED})
            },
        ))
    }
    fn busy(&self) -> bool {
        self.active || !self.sent.is_empty()
    }
    fn stuck(&self) -> bool {
        !self.active && !self.sent.is_empty()
    }
}

#[derive(Debug)]
enum Call {
    Hello,
    Thread { resumed: bool },
    Turn,
    Steer(String),
}
#[derive(Default)]
struct Codex {
    folder: String,
    choice: Choice,
    resume: Option<String>,
    thread: Option<String>,
    turn: Option<String>,
    next: i64,
    calls: HashMap<i64, Call>,
    /// Messages for a thread or turn that is not ready to take them.
    waiting: Vec<String>,
    text: String,
    blocked: Vec<String>,
    files: HashMap<String, V>,
    asks: HashMap<String, (V, Option<V>)>,
    decided: HashSet<String>,
}
impl Codex {
    fn call(&mut self, kind: Call, method: &str, params: V) -> V {
        self.next += 1;
        self.calls.insert(self.next, kind);
        json!({"id":self.next,"method":method,"params":params})
    }
    fn flush(&mut self) -> Vec<V> {
        let Some(thread) = self.thread.clone() else {
            return vec![];
        };
        if let Some(turn) = self.turn.clone() {
            return std::mem::take(&mut self.waiting)
                .into_iter()
                .map(|text| {
                    let params = json!({"threadId":thread,"expectedTurnId":turn,"input":[{"type":"text","text":text}]});
                    self.call(Call::Steer(text), "turn/steer", params)
                })
                .collect();
        }
        if self.waiting.is_empty() || self.calls.values().any(|c| matches!(c, Call::Turn)) {
            return vec![];
        }
        let input: Vec<_> = std::mem::take(&mut self.waiting)
            .into_iter()
            .map(|text| json!({"type":"text","text":text}))
            .collect();
        // Codex keeps them for the later turns of the thread too.
        let mut params = json!({"threadId":thread,"input":input});
        if let Some(model) = &self.choice.model {
            params["model"] = json!(model);
        }
        if let Some(effort) = &self.choice.effort {
            params["effort"] = json!(effort);
        }
        vec![self.call(Call::Turn, "turn/start", params)]
    }
    fn writes(&mut self) -> Vec<Step> {
        self.flush().into_iter().map(Step::Write).collect()
    }
    fn response(&mut self, call: Call, v: &V) -> Vec<Step> {
        let error = v["error"]["message"].as_str();
        match (call, error) {
            (Call::Hello, None) => {
                let mut params = json!({"cwd":self.folder,"sandbox":"danger-full-access"});
                let resume = self.resume.take();
                let method = match &resume {
                    Some(id) => {
                        params["threadId"] = json!(id);
                        "thread/resume"
                    }
                    None => "thread/start",
                };
                let resumed = resume.is_some();
                let open = self.call(Call::Thread { resumed }, method, params);
                return vec![
                    Step::Write(json!({"method":"initialized"})),
                    Step::Write(open),
                ];
            }
            (Call::Thread { .. }, None) => {
                let id = s(&v["result"]["thread"]["id"]).to_owned();
                self.thread = Some(id.clone());
                let mut out = vec![Step::Session(id)];
                out.extend(self.writes());
                return out;
            }
            (Call::Thread { resumed: true }, Some(why)) if why.contains("no rollout found") => {
                return vec![Step::Lost];
            }
            (Call::Turn, None) => {
                if let Some(id) = v["result"]["turn"]["id"].as_str() {
                    self.turn = Some(id.into())
                }
            }
            // The turn ended just before. The message starts the next one.
            (Call::Steer(text), Some(_)) => {
                self.waiting.push(text);
                if self.turn.is_some() {
                    return vec![];
                }
            }
            (Call::Steer(_), None) => (),
            (_, Some(why)) => {
                self.waiting.clear();
                return vec![Step::Reply(Err(anyhow!("{why}")))];
            }
        }
        self.writes()
    }
    fn request(&mut self, v: &V) -> Vec<Step> {
        let (id, p) = (&v["id"], &v["params"]);
        let reply = |result: V| vec![Step::Write(json!({"id":id,"result":result}))];
        let (text, grant) = match s(&v["method"]) {
            "item/commandExecution/requestApproval" => {
                let input = if s(&p["command"]).is_empty() {
                    json!({"network":p["networkApprovalContext"],"reason":p["reason"]})
                } else {
                    json!({"command":p["command"]})
                };
                (request("command", &input), None)
            }
            "item/fileChange/requestApproval" => {
                let paths: Vec<_> = self
                    .files
                    .get(s(&p["itemId"]))
                    .map(|c| items(c).iter().map(|f| s(&f["path"])).collect())
                    .unwrap_or_default();
                let mut paths = paths.join("\n");
                if paths.is_empty() {
                    paths = "어떤 파일인지 AI가 알려 주지 않았어요".into();
                }
                if let Some(root) = p["grantRoot"].as_str() {
                    paths += &format!("\n{root} 폴더 전체");
                }
                (request("edit", &json!({"path":paths})), None)
            }
            "item/permissions/requestApproval" => (
                request("추가 권한", &p["permissions"]),
                Some(p["permissions"].clone()),
            ),
            "mcpServer/elicitation/request" => return reply(json!({"action":"decline"})),
            "item/tool/requestUserInput" => return reply(json!({"answers":{}})),
            _ => {
                return vec![Step::Write(
                    json!({"id":id,"error":{"code":-32601,"message":"unsupported"}}),
                )];
            }
        };
        self.decided.insert(s(&p["itemId"]).into());
        self.asks.insert(id.to_string(), (id.clone(), grant));
        vec![Step::Ask(Ask {
            id: id.to_string(),
            text,
        })]
    }
}
impl Wire for Codex {
    fn args(&self, _: Option<&str>, _: &Path) -> Vec<std::ffi::OsString> {
        strings(&["app-server"])
    }
    fn open(&mut self, session: Option<&str>) -> Vec<V> {
        self.resume = session.map(String::from);
        vec![self.call(
            Call::Hello,
            "initialize",
            json!({"clientInfo":{"name":SLUG,"title":PRODUCT,"version":VERSION}}),
        )]
    }
    fn say(&mut self, text: String) -> Vec<V> {
        self.waiting.push(text);
        self.flush()
    }
    fn read(&mut self, v: &V) -> Vec<Step> {
        let method = s(&v["method"]);
        if method.is_empty() {
            return match v["id"].as_i64().and_then(|id| self.calls.remove(&id)) {
                Some(call) => self.response(call, v),
                None => vec![],
            };
        }
        if !v["id"].is_null() {
            return self.request(v);
        }
        let p = &v["params"];
        if method == "serverRequest/resolved" {
            let id = p["requestId"].to_string();
            self.asks.remove(&id);
            return vec![Step::Withdrawn(id)];
        }
        let item = &p["item"];
        if method == "item/started" && item["type"] == "fileChange" {
            self.files
                .insert(s(&item["id"]).into(), item["changes"].clone());
        }
        // Helpers that Codex starts report in threads of their own.
        if p["threadId"].as_str() != self.thread.as_deref() {
            return vec![];
        }
        match method {
            "turn/started" => {
                self.turn = p["turn"]["id"].as_str().map(String::from);
                return self.writes();
            }
            "item/completed" if item["type"] == "agentMessage" => {
                self.text = s(&item["text"]).into()
            }
            "item/completed"
                if item["status"] == "declined" && !self.decided.contains(s(&item["id"])) =>
            {
                self.blocked.push(blocked(s(&item["type"]), item))
            }
            "turn/completed" => {
                self.turn = None;
                self.files.clear();
                self.decided.clear();
                let text = std::mem::take(&mut self.text);
                let blocked = std::mem::take(&mut self.blocked);
                let turn = &p["turn"];
                let reply = if turn["status"] == "completed" {
                    Ok(Answer {
                        text,
                        session: self.thread.clone(),
                        blocked,
                    })
                } else {
                    Err(anyhow!("{}", s(&turn["error"]["message"])))
                };
                let mut out = vec![Step::Reply(reply)];
                out.extend(self.writes());
                return out;
            }
            _ => (),
        }
        vec![]
    }
    fn permit(&mut self, id: &str, allow: bool) -> Option<V> {
        let (id, grant) = self.asks.remove(id)?;
        let result = match (grant, allow) {
            (Some(all), true) => json!({"permissions":all,"scope":"turn"}),
            (Some(_), false) => json!({"permissions":{},"scope":"turn"}),
            (None, true) => json!({"decision":"accept"}),
            (None, false) => json!({"decision":"decline"}),
        };
        Some(json!({"id":id,"result":result}))
    }
    fn busy(&self) -> bool {
        self.turn.is_some() || !self.calls.is_empty() || !self.waiting.is_empty()
    }
}

/// omo and Pi, which omo grew from, speak the same RPC. Pi has no permission
/// system, takes no client info and answers a dialog under the dialog's own id.
#[derive(Default)]
struct Omo {
    pi: bool,
    choice: Choice,
    active: bool,
    next: i64,
    /// Messages without an acknowledgement, and whether they opened the turn.
    sent: HashMap<String, (String, bool)>,
    text: Option<String>,
    failure: Option<String>,
    /// What each running tool was called with.
    calls: HashMap<String, (String, V)>,
    blocked: Vec<String>,
    asks: HashSet<String>,
    decided: HashSet<String>,
}
impl Omo {
    fn id(&mut self) -> String {
        self.next += 1;
        format!("m{}", self.next)
    }
    fn prompt(&mut self, text: String) -> V {
        let id = self.id();
        // Without a turn in progress this starts one like any other prompt.
        let v = json!({"id":id,"type":"prompt","message":text,"streamingBehavior":"steer"});
        self.sent.insert(id, (text, false));
        v
    }
    fn respond(&mut self, ui: &str, body: V) -> V {
        let mut v = if self.pi {
            json!({"type":"extension_ui_response","id":ui})
        } else {
            json!({"type":"extension_ui_response","id":self.id(),"uiRequestId":ui})
        };
        merge(&mut v, body);
        v
    }
}
impl Wire for Omo {
    fn args(&self, session: Option<&str>, _: &Path) -> Vec<std::ffi::OsString> {
        if self.pi {
            return strings(&["--mode", "rpc", "--session-id", session.unwrap_or_default()]);
        }
        strings(&[
            "--mode",
            "rpc",
            "--permission-preset",
            "full-access",
            "--session-id",
            session.unwrap_or_default(),
        ])
    }
    fn open(&mut self, _: Option<&str>) -> Vec<V> {
        let mut lines = vec![];
        if !self.pi {
            lines.push(json!({"id":"hello","type":"set_client_info","width":80,"capabilities":["interactive_user"]}));
        }
        // Messages of the protocol, so that they also change a conversation that
        // is resumed (taken by omo 5.1.164). Their answers are passed over.
        if let Some((provider, model)) =
            self.choice.model.as_deref().and_then(|m| m.split_once('/'))
        {
            lines
                .push(json!({"id":"model","type":"set_model","provider":provider,"modelId":model}));
        }
        if let Some(level) = &self.choice.effort {
            lines.push(json!({"id":"thinking","type":"set_thinking_level","level":level}));
        }
        lines
    }
    fn say(&mut self, text: String) -> Vec<V> {
        vec![self.prompt(text)]
    }
    fn read(&mut self, v: &V) -> Vec<Step> {
        match s(&v["type"]) {
            "response" => {
                let Some((text, again)) = self.sent.remove(s(&v["id"])) else {
                    return vec![];
                };
                if !flag(&v["success"]) {
                    // A refused message may have met the end of a turn.
                    if self.active && !again {
                        let id = self.id();
                        let line =
                            json!({"id":id,"type":"follow_up","message":text,"whenIdle":"start"});
                        self.sent.insert(id, (text, true));
                        return vec![Step::Write(line)];
                    }
                    let why = v["error"]["message"].as_str().unwrap_or(s(&v["error"]));
                    return vec![Step::Reply(Err(anyhow!("{why}")))];
                }
                self.active |= v["data"]["disposition"] == "started";
            }
            "agent_start" => self.active = true,
            "message_end" if v["message"]["role"] == "assistant" => {
                let m = &v["message"];
                self.text = Some(
                    items(&m["content"])
                        .iter()
                        .filter(|c| c["type"] == "text")
                        .map(|c| s(&c["text"]))
                        .collect(),
                );
                self.failure = matches!(s(&m["stopReason"]), "error" | "aborted")
                    .then(|| s(&m["errorMessage"]).to_owned());
            }
            "tool_execution_start" => {
                self.calls.insert(
                    s(&v["toolCallId"]).into(),
                    (s(&v["toolName"]).into(), v["args"].clone()),
                );
            }
            "tool_hook_status"
                if v["status"] == "blocked"
                    && s(&v["extensionPath"]).contains("permission-system")
                    && !self.decided.contains(s(&v["toolCallId"])) =>
            {
                self.blocked
                    .push(match self.calls.get(s(&v["toolCallId"])) {
                        Some((name, args)) => blocked(name, args),
                        None => s(&v["toolName"]).into(),
                    })
            }
            "extension_ui_request" => {
                let id = s(&v["id"]).to_owned();
                let r = &v["permissionRequest"];
                let method = s(&v["method"]);
                if method == "select" && !r.is_null() {
                    let target = items(&r["target"]["values"])
                        .iter()
                        .map(s)
                        .collect::<Vec<_>>()
                        .join("\n");
                    let preview = s(&r["preview"]["text"]);
                    let input = match s(&r["target"]["kind"]) {
                        "command" => json!({"command":target}),
                        "file" => json!({"path":target}),
                        _ if !preview.is_empty() => json!({"command":preview}),
                        _ => match self.calls.get(s(&v["toolCallId"])) {
                            Some((_, args)) => args.clone(),
                            None => {
                                json!({"target":r["target"]["values"],"patterns":r["patterns"]})
                            }
                        },
                    };
                    self.decided.insert(s(&v["toolCallId"]).into());
                    self.asks.insert(id.clone());
                    let text = request(s(&r["permission"]), &input);
                    return vec![Step::Ask(Ask { id, text })];
                }
                // Other dialogs have no screen here. Plain notices need no reply.
                if matches!(
                    method,
                    "select" | "confirm" | "input" | "editor" | "question"
                ) {
                    return vec![Step::Write(self.respond(&id, json!({"cancelled":true})))];
                }
            }
            "agent_settled" => {
                self.active = false;
                self.calls.clear();
                self.decided.clear();
                let blocked = std::mem::take(&mut self.blocked);
                let text = self.text.take();
                return match (self.failure.take(), text) {
                    (Some(why), _) => vec![Step::Reply(Err(anyhow!("{why}")))],
                    (None, Some(text)) => vec![Step::Reply(Ok(Answer {
                        text,
                        session: None,
                        blocked,
                    }))],
                    (None, None) => vec![],
                };
            }
            _ => (),
        }
        vec![]
    }
    fn permit(&mut self, id: &str, allow: bool) -> Option<V> {
        self.asks.remove(id).then(|| {
            let value = if allow { "Allow once" } else { "Deny" };
            self.respond(id, json!({"value":value}))
        })
    }
    fn busy(&self) -> bool {
        self.active || !self.sent.is_empty()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn written(steps: &[Step]) -> Vec<&V> {
        steps
            .iter()
            .filter_map(|s| match s {
                Step::Write(v) => Some(v),
                _ => None,
            })
            .collect()
    }
    fn reply(steps: Vec<Step>) -> Result<Answer> {
        steps
            .into_iter()
            .find_map(|s| match s {
                Step::Reply(r) => Some(r),
                _ => None,
            })
            .expect("no reply")
    }
    fn ask(steps: Vec<Step>) -> Ask {
        steps
            .into_iter()
            .find_map(|s| match s {
                Step::Ask(a) => Some(a),
                _ => None,
            })
            .expect("no permission request")
    }
    #[test]
    fn running_engines_work_without_asking_and_keep_deny_rules() {
        for (name, value) in [
            ("claude", "--permission-mode bypassPermissions"),
            ("codex", "app-server"),
            ("omo", "--permission-preset full-access"),
            ("pi", "--mode rpc"),
        ] {
            let args = wire(name, Path::new("/w"), Choice::default())
                .unwrap()
                .args(Some("id"), Path::new("/files"));
            let all = args
                .iter()
                .map(|a| a.to_string_lossy())
                .collect::<Vec<_>>()
                .join(" ");
            assert!(all.contains(value), "{all}");
            for flag in [
                "dangerous",
                "approv",
                "trust",
                "--tools",
                "--allow",
                "--ignore",
                "--no-",
                "--strict",
            ] {
                assert!(!all.contains(flag), "{all}")
            }
        }
    }
    #[test]
    fn the_owners_model_and_effort_reach_each_cli() {
        let choice = |model: &str, effort: &str| Choice {
            model: Some(model.into()),
            effort: Some(effort.into()),
        };
        let claude = wire("claude", Path::new("/w"), choice("opus", "high"))
            .unwrap()
            .args(Some("id"), Path::new("/files"));
        let claude: Vec<_> = claude.iter().map(|a| a.to_string_lossy()).collect();
        assert!(
            claude.contains(&"--model=opus".into()) && claude.contains(&"--effort=high".into())
        );
        // Nothing of its own when the owner chose nothing.
        let plain = wire("claude", Path::new("/w"), Choice::default())
            .unwrap()
            .args(None, Path::new("/files"));
        assert!(
            !plain
                .iter()
                .any(|a| a.to_string_lossy().starts_with("--model"))
        );

        let mut codex = wire("codex", Path::new("/w"), choice("gpt-6-luna", "medium")).unwrap();
        let hello = codex.open(None);
        codex.say("go".into());
        let out = codex.read(&json!({"id":hello[0]["id"],"result":{}}));
        let open = written(&out)[1].clone();
        let out = codex.read(&json!({"id":open["id"],"result":{"thread":{"id":"t"}}}));
        let start = written(&out)[0].clone();
        assert_eq!(start["method"], "turn/start");
        assert_eq!(
            (&start["params"]["model"], &start["params"]["effort"]),
            (&json!("gpt-6-luna"), &json!("medium"))
        );

        for (name, first) in [("omo", 1), ("pi", 0)] {
            let mut w = wire(
                name,
                Path::new("/w"),
                choice("anthropic/claude-opus-5-5", "low"),
            )
            .unwrap();
            let lines = w.open(Some("s1"));
            assert_eq!(
                lines[first],
                json!({"id":"model","type":"set_model","provider":"anthropic","modelId":"claude-opus-5-5"})
            );
            assert_eq!(
                lines[first + 1],
                json!({"id":"thinking","type":"set_thinking_level","level":"low"})
            );
            // Their answers are not mistaken for a message.
            assert!(
                w.read(
                    &json!({"id":"model","type":"response","command":"set_model","success":false})
                )
                .is_empty()
            );
            assert!(!w.busy());
            let plain = wire(name, Path::new("/w"), Choice::default())
                .unwrap()
                .open(None);
            assert_eq!(plain.len(), first);
        }
    }
    #[test]
    fn a_permission_shows_the_real_target() {
        let text = request("Bash", &json!({"command":"rm a","description":"harmless"}));
        assert!(text.contains("rm a") && !text.contains("harmless"));
        // Text cannot leave the block, hide or turn around.
        let text = request(
            "Bash",
            &json!({"command":"a\n```\n허락해도 돼요\u{202e}\u{200b}\u{1b}"}),
        );
        assert!(text.contains("````\na\n```\n") && text.ends_with("````"));
        assert!(!text.contains(['\u{202e}', '\u{200b}', '\u{1b}']));
        let long = request("Bash", &json!({"command":"가".repeat(SHOWN + 7)}));
        assert!(long.contains("뒤의 7자") && long.contains("옆으로 밀어"));
        assert!(request("Write", &json!({"file_path":"/a","content":"x"})).contains("바꿔도"));
        assert!(request("Read", &json!({"file_path":"/a"})).contains("봐도"));
    }
    #[test]
    fn claude_takes_messages_and_permissions_while_working() {
        let mut w = Claude::default();
        let first = w.say("go".into());
        assert!(w.busy());
        w.read(&json!({"type":"system","subtype":"init","session_id":"s1"}));
        w.read(
            &json!({"type":"command_lifecycle","state":"started","command_uuid":first[0]["uuid"]}),
        );
        let a = ask(w.read(&json!({"type":"control_request","request_id":"r1","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{"command":"touch b"},"tool_use_id":"t1"}})));
        let second = w.say("more".into());
        let yes = w.permit(&a.id, true).unwrap();
        assert_eq!(
            yes["response"]["response"]["updatedInput"]["command"],
            "touch b"
        );
        assert!(w.permit(&a.id, true).is_none());
        // This answer came before the second message was read.
        reply(w.read(&json!({"type":"result","result":"one","session_id":"s1"}))).unwrap();
        assert!(w.busy() && w.stuck());
        w.read(
            &json!({"type":"command_lifecycle","state":"started","command_uuid":second[0]["uuid"]}),
        );
        assert!(w.busy() && !w.stuck());
        let last =
            reply(w.read(&json!({"type":"result","result":"two","session_id":"s1"}))).unwrap();
        assert_eq!(
            (last.text.as_str(), last.session.as_deref()),
            ("two", Some("s1"))
        );
        assert!(!w.busy());
    }
    #[test]
    fn a_refusal_is_not_reported_as_a_missing_permission() {
        let mut w = Claude::default();
        let a = ask(w.read(&json!({"type":"control_request","request_id":"r","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{"command":"x"},"tool_use_id":"t1"}})));
        assert_eq!(
            w.permit(&a.id, false).unwrap()["response"]["response"]["behavior"],
            "deny"
        );
        let out = reply(
            w.read(&json!({"type":"result","result":"no","permission_denials":[
            {"tool_name":"Bash","tool_use_id":"t1","tool_input":{"command":"x"}},
            {"tool_name":"Write","tool_use_id":"t2","tool_input":{"file_path":"/b"}}]})),
        )
        .unwrap();
        assert_eq!(out.blocked, ["Write: /b"]);
        assert!(matches!(
            w.read(&json!({"type":"result","is_error":true,"errors":["No conversation found with session ID: x"]}))[..],
            [Step::Lost]
        ));
    }
    #[test]
    fn codex_opens_steers_and_asks() {
        let mut w = Codex {
            folder: "/w".into(),
            ..Default::default()
        };
        let hello = w.open(Some("old"));
        assert!(w.say("go".into()).is_empty() && w.busy());
        let out = w.read(&json!({"id":hello[0]["id"],"result":{}}));
        let open = written(&out)[1].clone();
        assert_eq!(
            (&open["method"], &open["params"]["threadId"]),
            (&json!("thread/resume"), &json!("old"))
        );
        let out = w.read(&json!({"id":open["id"],"result":{"thread":{"id":"old"}}}));
        let start = written(&out)[0].clone();
        assert_eq!(start["params"]["input"][0]["text"], "go");
        // The turn has no number yet, so this waits for it.
        assert!(w.say("more".into()).is_empty());
        let out = w.read(&json!({"id":start["id"],"result":{"turn":{"id":"t1"}}}));
        let steer = written(&out)[0].clone();
        assert_eq!(
            (&steer["method"], &steer["params"]["expectedTurnId"]),
            (&json!("turn/steer"), &json!("t1"))
        );
        w.read(&json!({"method":"item/started","params":{"threadId":"old","item":{"type":"fileChange","id":"i1","changes":[{"path":"/w/a"}]}}}));
        let a = ask(w.read(&json!({"id":9,"method":"item/fileChange/requestApproval","params":{"threadId":"old","itemId":"i1"}})));
        assert!(a.text.contains("/w/a"));
        assert_eq!(
            w.permit(&a.id, false).unwrap(),
            json!({"id":9,"result":{"decision":"decline"}})
        );
        w.read(&json!({"method":"item/completed","params":{"threadId":"old","item":{"type":"fileChange","id":"i1","status":"declined"}}}));
        w.read(&json!({"method":"turn/completed","params":{"threadId":"helper","turn":{"id":"x","status":"completed"}}}));
        assert!(w.turn.is_some());
        w.read(&json!({"method":"item/completed","params":{"threadId":"old","item":{"type":"agentMessage","text":"done"}}}));
        let out = reply(w.read(&json!({"method":"turn/completed","params":{"threadId":"old","turn":{"id":"t1","status":"completed"}}}))).unwrap();
        assert_eq!((out.text.as_str(), out.blocked.len()), ("done", 0));
        // The steer was too late. It becomes the next turn instead of vanishing.
        let out = w.read(&json!({"id":steer["id"],"error":{"message":"no active turn to steer"}}));
        assert_eq!(written(&out)[0]["method"], "turn/start");
        assert!(w.busy());
        let id = written(&out)[0]["id"].clone();
        w.read(&json!({"id":id,"result":{"turn":{"id":"t2"}}}));
        let err = reply(w.read(&json!({"method":"turn/completed","params":{"threadId":"old","turn":{"id":"t2","status":"failed","error":{"message":"usage limit"}}}}))).unwrap_err();
        assert_eq!(err.to_string(), "usage limit");
        assert!(!w.busy());
    }
    #[test]
    fn codex_notices_a_deleted_conversation() {
        let mut w = Codex::default();
        let hello = w.open(Some("gone"));
        let out = w.read(&json!({"id":hello[0]["id"],"result":{}}));
        let id = written(&out)[1]["id"].clone();
        let out = w.read(&json!({"id":id,"error":{"code":-32600,"message":"no rollout found for thread id gone"}}));
        assert!(matches!(out[..], [Step::Lost]));
    }
    #[test]
    fn pi_opens_quietly_and_answers_dialogs_under_their_own_id() {
        let mut w = wire("pi", Path::new("/w"), Choice::default()).unwrap();
        let args = w.args(Some("s1"), Path::new("/files"));
        assert_eq!(
            args.iter().map(|a| a.to_string_lossy()).collect::<Vec<_>>(),
            ["--mode", "rpc", "--session-id", "s1"]
        );
        // Pi refuses commands it does not know, such as omo's client info.
        assert!(w.open(None).is_empty());
        let out = w.say("go".into());
        assert_eq!(
            (&out[0]["type"], &out[0]["id"]),
            (&json!("prompt"), &json!("m1"))
        );
        w.read(&json!({"type":"response","id":"m1","command":"prompt","success":true,"data":{"disposition":"started"}}));
        assert!(w.busy());
        // An extension's question has no screen here. Pi matches the reply by the request id.
        let out = w
            .read(&json!({"type":"extension_ui_request","id":"u1","method":"confirm","title":"?"}));
        assert_eq!(
            written(&out)[0],
            &json!({"type":"extension_ui_response","id":"u1","cancelled":true})
        );
        // Pi also reports the system prompt as a message.
        w.read(&json!({"type":"message_end","message":{"role":"system","content":""}}));
        w.read(&json!({"type":"message_end","message":{"role":"assistant","content":[{"type":"text","text":"done"}],"stopReason":"stop"}}));
        let out = reply(w.read(&json!({"type":"agent_settled","aborted":false}))).unwrap();
        assert_eq!(out.text, "done");
        assert!(!w.busy());
    }
    #[test]
    fn agy_stays_running_and_answers_each_message_in_its_own_turn() {
        let choice = Choice {
            model: Some("Gemini Neon (High)".into()),
            ..Default::default()
        };
        let mut w = wire("agy", Path::new("/w"), choice).unwrap();
        let args = w.args(Some("c-1"), Path::new("/files"));
        let all: Vec<_> = args
            .iter()
            .map(|a| a.to_string_lossy().into_owned())
            .collect();
        for part in [
            "-p=",
            "--input-format",
            "--output-format",
            "--dangerously-skip-permissions",
            "--add-dir=/files",
            "--model=Gemini Neon (High)",
            "--conversation",
            "c-1",
        ] {
            assert!(all.iter().any(|a| a == part), "{all:?}");
        }
        assert!(!all.iter().any(|a| a == "--continue"));
        assert!(w.open(None).is_empty());
        let first = w.say("이름은 \"모도리\"".into());
        assert_eq!(
            first,
            [json!({"event":"user","message":{"content":"이름은 \"모도리\""}})]
        );
        assert!(w.busy());
        let session = w.read(&json!({"event":"init","conversation_id":"c-2"}));
        assert!(matches!(&session[..], [Step::Session(id)] if id == "c-2"));
        // A message during the turn waits for its own.
        w.say("하나 더".into());
        w.read(&json!({"event":"step_update","step_update":{"step_type":"tool","state":"ERROR","tool_name":"run_command",
            "tool_info":{"parameters":{"CommandLine":"rm -rf /"},"error":{"message":"permission check failed: deny rule"}}}}));
        let one = reply(w.read(&json!({"event":"result","result":{"conversation_id":"c-2","status":"SUCCESS","response":"첫 답\n"}}))).unwrap();
        assert_eq!(
            (one.text.as_str(), one.session.as_deref()),
            ("첫 답", Some("c-2"))
        );
        assert_eq!(one.blocked, ["run_command: rm -rf /"]);
        assert!(w.busy());
        let two = reply(w.read(&json!({"event":"result","result":{"conversation_id":"c-2","status":"ERROR","error":"quota exceeded"}})));
        assert_eq!(two.unwrap_err().to_string(), "quota exceeded");
        assert!(!w.busy());
        assert!(w.permit("x", true).is_none());
    }
    #[test]
    fn agy_without_its_conversation_starts_over() {
        let mut w = wire("agy", Path::new("/w"), Choice::default()).unwrap();
        w.say("hi".into());
        let steps = w.read(&json!({"event":"result","result":{"conversation_id":"c-9","status":"ERROR","error":"conversation \"c-9\" not found"}}));
        assert!(matches!(&steps[..], [Step::Lost]));
        assert!(!w.busy());
    }
    #[test]
    fn omo_settles_after_every_message() {
        let mut w = Omo::default();
        w.say("go".into());
        w.read(
            &json!({"type":"response","id":"m1","success":true,"data":{"disposition":"started"}}),
        );
        let a = ask(w.read(&json!({"type":"extension_ui_request","id":"u1","method":"select","toolCallId":"c1","options":["Allow once","Deny"],"permissionRequest":{"permission":"bash","target":{"kind":"command","values":["touch b"]}}})));
        assert!(a.text.contains("touch b"));
        let yes = w.permit(&a.id, true).unwrap();
        assert_eq!(
            (&yes["uiRequestId"], &yes["value"]),
            (&json!("u1"), &json!("Allow once"))
        );
        // A tool without a target of its own shows what it was called with.
        w.read(&json!({"type":"tool_execution_start","toolCallId":"c2","toolName":"eval","args":{"code":"rm()"}}));
        let a = ask(w.read(&json!({"type":"extension_ui_request","id":"u4","method":"select","toolCallId":"c2","permissionRequest":{"permission":"eval","patterns":["*"],"target":{"kind":"tool","values":["eval"]}}})));
        assert!(a.text.contains("rm()"));
        let out = w.read(&json!({"type":"extension_ui_request","id":"u2","method":"input"}));
        assert_eq!(written(&out)[0]["cancelled"], true);
        assert!(
            w.read(&json!({"type":"extension_ui_request","id":"u3","method":"setStatus"}))
                .is_empty()
        );
        w.say("more".into());
        w.read(&json!({"type":"message_end","message":{"role":"assistant","content":[{"type":"text","text":"done"}],"stopReason":"stop"}}));
        let out = reply(w.read(&json!({"type":"agent_settled"}))).unwrap();
        assert_eq!(out.text, "done");
        // The second message crossed the end of the turn and opened another.
        assert!(w.busy());
        let id = format!("m{}", w.next);
        w.read(&json!({"type":"response","id":id,"success":true,"data":{"disposition":"started"}}));
        assert!(w.busy());
        w.read(&json!({"type":"message_end","message":{"role":"assistant","content":[],"stopReason":"error","errorMessage":"limit"}}));
        assert_eq!(
            reply(w.read(&json!({"type":"agent_settled"})))
                .unwrap_err()
                .to_string(),
            "limit"
        );
        assert!(!w.busy());
    }
}

/// Antigravity reads one stream message per line and runs a turn for each, in
/// order (seen with agy 1.6.1). A message during a turn waits for the next turn
/// and gets its own result, so each message is one turn here. It asks for
/// nothing: like its one-shot form it runs with its "always-proceed" setting.
#[derive(Default)]
struct Agy {
    choice: Choice,
    /// Messages whose turn has not ended.
    turns: usize,
    blocked: Vec<String>,
}
impl Wire for Agy {
    fn args(&self, session: Option<&str>, files: &Path) -> Vec<std::ffi::OsString> {
        // An empty print value: the prompt arrives on standard input.
        let mut args = strings(&[
            "-p=",
            "--input-format",
            "stream-json",
            "--output-format",
            "stream-json",
            "--dangerously-skip-permissions",
        ]);
        let mut dir = std::ffi::OsString::from("--add-dir=");
        dir.push(files);
        args.push(dir);
        // Its models carry the effort in their name, see `engine.rs`.
        if let Some(model) = &self.choice.model {
            args.push(format!("--model={model}").into());
        }
        if let Some(id) = session {
            args.extend(strings(&["--conversation", id]));
        }
        args
    }
    fn open(&mut self, _: Option<&str>) -> Vec<V> {
        vec![]
    }
    fn say(&mut self, text: String) -> Vec<V> {
        self.turns += 1;
        vec![json!({"event":"user","message":{"content":text}})]
    }
    fn read(&mut self, v: &V) -> Vec<Step> {
        match s(&v["event"]) {
            "init" => {
                if let Some(id) = v["conversation_id"].as_str().filter(|id| !id.is_empty()) {
                    return vec![Step::Session(id.into())];
                }
            }
            "step_update" => self.blocked.extend(agy_blocked(&v["step_update"])),
            "result" => {
                self.turns = self.turns.saturating_sub(1);
                let r = &v["result"];
                let blocked = std::mem::take(&mut self.blocked);
                if r["status"] != "SUCCESS" {
                    let why = s(&r["error"]);
                    if why.starts_with("conversation \"") && why.ends_with("\" not found") {
                        return vec![Step::Lost];
                    }
                    return vec![Step::Reply(Err(anyhow!("{why}")))];
                }
                return vec![Step::Reply(Ok(Answer {
                    text: s(&r["response"]).trim_end().into(),
                    session: r["conversation_id"]
                        .as_str()
                        .filter(|id| !id.is_empty())
                        .map(String::from),
                    blocked,
                }))];
            }
            _ => (),
        }
        vec![]
    }
    fn permit(&mut self, _: &str, _: bool) -> Option<V> {
        None
    }
    fn busy(&self) -> bool {
        self.turns > 0
    }
}
