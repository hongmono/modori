//! The hub speaks one protocol with every AI CLI: the Agent Client Protocol
//! (ACP, JSON-RPC over standard input and output, https://agentclientprotocol.com).
//! `Client` is the hub's side of it. It starts nothing and keeps no files, so
//! it can be tested with plain JSON. `room.rs` runs the process behind it.
//!
//! What differs between the CLIs is in `AGENTS`, one adapter each: how the CLI
//! is started so that it speaks ACP, and the one mode in which it works without
//! asking. Antigravity speaks ACP itself. Claude Code, Codex, Pi and omo are
//! started through the published ACP adapter for each of them: its command when
//! it is installed, otherwise its pinned package through `npx`.
//!
//! The rule of `engine.rs` holds here too: each CLI gets the one value with
//! which it works without asking, and the user's own deny and ask rules stay.
//! What it still asks for is only granted when the owner pressed the button,
//! and only for that once.
//!
//! Seen with the real CLIs on 2026-12-21: agy 1.6.1 (`agy acp`),
//! claude-agent-acp 0.118.1, codex-acp 2.16.1 and pi-acp 0.0.36 with pi and
//! omo. Each answered, continued a conversation in a new process with
//! `session/load`, and took a model and effort as config options. Antigravity
//! ended a turn stuck on a command at once with `session/cancel`.
use super::assistant::Role;
use super::capsule;
use super::engine::{self, Answer};
use super::models::Choice;
use super::update::VERSION;
use super::*;
use std::collections::{HashMap, HashSet, VecDeque};
use std::process::Stdio;
use tokio::{
    io::{AsyncBufReadExt, AsyncWriteExt, BufReader},
    process::Command,
    time::timeout,
};

/// One AI CLI and how it speaks ACP.
pub struct Agent {
    /// The CLI the owner installed and signed in to.
    pub program: &'static str,
    launcher: Launcher,
    /// The mode in which it works without asking. Deny rules stay in force.
    mode: Option<&'static str>,
}
enum Launcher {
    /// The CLI speaks ACP itself with these arguments.
    Own(&'static [&'static str]),
    /// A separate adapter: its command, the package that has it, and the
    /// variable that tells it where the CLI is.
    Adapter {
        bin: &'static str,
        package: &'static str,
        cli: &'static str,
    },
}
/// The names and their order are in `engine::ENGINES`.
pub const AGENTS: [Agent; 5] = [
    Agent {
        program: "claude",
        launcher: Launcher::Adapter {
            bin: "claude-agent-acp",
            package: "@agentclientprotocol/claude-agent-acp@0.118.1",
            cli: "CLAUDE_CODE_EXECUTABLE",
        },
        // Deny and ask rules still apply, and a policy can refuse this mode.
        mode: Some("bypassPermissions"),
    },
    Agent {
        program: "codex",
        launcher: Launcher::Adapter {
            bin: "codex-acp",
            package: "@agentclientprotocol/codex-acp@2.16.1",
            cli: "CODEX_PATH",
        },
        // Its danger-full-access sandbox. Rules and managed requirements stay.
        mode: Some("agent-full-access"),
    },
    Agent {
        program: "omo",
        // Started through a small script that adds its full-access preset,
        // see `Agent::command`.
        launcher: Launcher::Adapter {
            bin: "pi-acp",
            package: "pi-acp@0.0.36",
            cli: "PI_ACP_PI_COMMAND",
        },
        mode: None,
    },
    // Pi has no permission system of its own: it runs every tool it is given.
    Agent {
        program: "pi",
        launcher: Launcher::Adapter {
            bin: "pi-acp",
            package: "pi-acp@0.0.36",
            cli: "PI_ACP_PI_COMMAND",
        },
        mode: None,
    },
    // Its "always-proceed" permission setting. Deny rules still apply
    // (checked with agy 1.6.1). Without it a request outside the working
    // folder would wait for an answer nobody can give.
    Agent {
        program: "agy",
        launcher: Launcher::Own(&["acp", "--dangerously-skip-permissions"]),
        mode: None,
    },
];
pub fn agent(program: &str) -> Option<&'static Agent> {
    AGENTS.iter().find(|a| a.program == program)
}
/// A program at an absolute path that speaks ACP itself, for tests.
#[cfg(test)]
pub fn fake(program: &str) -> &'static Agent {
    Box::leak(Box::new(Agent {
        program: String::leak(program.into()),
        launcher: Launcher::Own(&[]),
        mode: None,
    }))
}
/// How omo gives Claude Code an earlier conversation. Its own way, `frames`, puts
/// it into a new settings folder. On a Mac the login is in the keychain under the
/// name of the old folder, so there it is "not logged in": no summary of a long
/// conversation was ever written, and omo forgot what came before. `flat` needs no
/// folder. Seen with senpi 2026.12.19-12, compared on 2026-12-31.
const REPLAY: &str = "SENPI_CLAUDE_SDK_OAUTH_REPLAY";
impl Agent {
    /// Whether its adapter writes what happens to the conversation into the answer.
    fn notes(&self) -> bool {
        matches!(self.program, "pi" | "omo")
    }
    /// The adapter's own command, or `npx` to fetch it. Nothing when neither
    /// is there.
    fn launcher(&self, path: &std::ffi::OsStr) -> Option<(PathBuf, Vec<&'static str>)> {
        let find = |name| engine::executable_on(name, path);
        match self.launcher {
            Launcher::Own(args) => Some((find(self.program)?, args.to_vec())),
            Launcher::Adapter { bin, package, .. } => match find(bin) {
                Some(path) => Some((path, vec![])),
                None => Some((find("npx")?, vec!["-y", package])),
            },
        }
    }
    pub fn alive(&self) -> bool {
        let path = engine::search_path();
        engine::executable_on(self.program, &path).is_some() && self.launcher(&path).is_some()
    }
    /// `files` is the attachment folder, which it may read as well.
    pub fn command(&self, c: &Config, files: &Path) -> Result<Command> {
        self.command_on(c, files, &engine::search_path())
    }
    /// The command for the assistant, which may change nothing here.
    pub fn assistant(
        &self,
        c: &Config,
        files: &Path,
        role: &Role,
        choice: &Choice,
    ) -> Result<Command> {
        let mut p = self.command(c, files)?;
        if let (true, Launcher::Adapter { cli: var, .. }) =
            (assistant::extended(self.program), &self.launcher)
        {
            let cli =
                engine::executable(self.program).ok_or_else(|| anyhow!("engine unavailable"))?;
            let (flags, more) = assistant::extension(c, self.program, role, choice)?;
            p.env(
                var,
                script(c, &format!("{}-assistant", self.program), &cli, &flags)?,
            );
            p.envs(more);
        }
        if self.program == "agy" {
            // Without its switch for "always proceed".
            p = Command::new(p.as_std().get_program());
            p.arg("acp");
        }
        // The hub keeps what is known, not Claude Code.
        p.env("CLAUDE_CODE_DISABLE_AUTO_MEMORY", "1");
        p.env("ENABLE_TOOL_SEARCH", "false");
        Ok(p)
    }
    /// Has omo or pi load an extension beside all that the user set up for it.
    pub fn beside(
        &self,
        c: &Config,
        command: &mut Command,
        name: &str,
        (flags, more): &(String, Vec<(String, String)>),
    ) -> Result<()> {
        if let Launcher::Adapter { cli: var, .. } = &self.launcher {
            let cli =
                engine::executable(self.program).ok_or_else(|| anyhow!("engine unavailable"))?;
            command.env(var, script(c, name, &cli, flags)?);
            command.envs(more.iter().map(|(k, v)| (k, v)));
        }
        Ok(())
    }
    /// The mode in which the assistant can change nothing. Claude Code needs
    /// none: it is started without tools.
    fn safe_mode(&self) -> Option<&'static str> {
        match self.program {
            "codex" => Some("read-only"),
            "agy" => Some("default"),
            _ => None,
        }
    }
    fn command_on(&self, c: &Config, files: &Path, path: &std::ffi::OsStr) -> Result<Command> {
        let cli = engine::executable_on(self.program, path)
            .ok_or_else(|| anyhow!("engine unavailable"))?;
        let (program, args) = self
            .launcher(path)
            .ok_or_else(|| anyhow!("adapter unavailable"))?;
        let mut p = Command::new(program);
        p.args(args);
        match self.launcher {
            Launcher::Own(_) => {
                let mut dir = std::ffi::OsString::from("--add-dir=");
                dir.push(files);
                p.arg(dir);
            }
            Launcher::Adapter { cli: var, .. } if self.program == "omo" => {
                p.env(
                    var,
                    script(c, "omo-acp", &cli, "--permission-preset full-access")?,
                );
                if cfg!(target_os = "macos") && std::env::var_os(REPLAY).is_none() {
                    p.env(REPLAY, "flat");
                }
            }
            Launcher::Adapter { cli: var, .. } => {
                p.env(var, cli);
            }
        }
        Ok(p)
    }
    /// Passed with the session: Claude Code is told to leave out settings
    /// found inside the working folder. They are not the user's setup: they
    /// may have arrived with a download and can start programs.
    fn meta(&self) -> V {
        match self.program {
            "claude" => json!({"claudeCode":{"options":{
                "settingSources":["user"],
                "permissionMode":self.mode,
            }}}),
            _ => V::Null,
        }
    }
}
/// pi-acp starts the command it is given with its own arguments only, so omo
/// gets its full-access preset from a script in the hub's folder.
fn script(c: &Config, name: &str, cli: &Path, flags: &str) -> Result<PathBuf> {
    let dir = c.dir.join("engines");
    fs::create_dir_all(&dir)?;
    let quoted = cli.to_string_lossy().replace('\'', r"'\''");
    let path = dir.join(name);
    let text = format!("#!/bin/sh\nexec '{quoted}' {flags} \"$@\"\n");
    if fs::read_to_string(&path).ok().as_deref() != Some(&text) {
        atomic(&path, text.as_bytes())?;
        {
            use std::os::unix::fs::PermissionsExt;
            fs::set_permissions(&path, fs::Permissions::from_mode(0o700))?;
        }
    }
    Ok(path)
}

/// What the CLI lets one choose, such as its models. It is started for this
/// question only and ended again: it gets no prompt, and none of the user's
/// hooks and MCP servers run. Nothing when it cannot tell.
pub async fn options(c: &Config, program: &str) -> Option<Vec<V>> {
    let agent = agent(program)?;
    let folder = env::temp_dir();
    let mut command = agent.command(c, &folder).ok()?;
    command.process_group(0);
    let mut child = command
        .env("PATH", engine::search_path())
        .current_dir(&folder)
        .kill_on_drop(true)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    let (mut input, out) = (child.stdin.take()?, child.stdout.take()?);
    let mut lines = BufReader::new(out).lines();
    let mut meta = agent.meta();
    if program == "claude" {
        let options = &mut meta["claudeCode"]["options"];
        options["settings"] = json!({"disableAllHooks":true});
        options["strictMcpConfig"] = json!(true);
    }
    let asked = async {
        let hello = json!({"protocolVersion":1,"clientCapabilities":{},
            "clientInfo":{"name":SLUG,"title":PRODUCT,"version":VERSION}});
        let open = json!({"cwd":folder,"mcpServers":[],"_meta":meta});
        let mut answer = V::Null;
        for (id, method, params) in [(1, "initialize", hello), (2, "session/new", open)] {
            let call = rpc(json!({"id":id,"method":method,"params":params}));
            input.write_all(format!("{call}\n").as_bytes()).await.ok()?;
            input.flush().await.ok()?;
            loop {
                let line = lines.next_line().await.ok()??;
                if let Ok(v) = serde_json::from_str::<V>(&line)
                    && v["id"] == id
                    && v.get("method").is_none()
                {
                    answer = v;
                    break;
                }
            }
        }
        Some(items(&answer["result"]["configOptions"]).to_vec())
    };
    // The first time `npx` fetches the adapter.
    let options = timeout(Duration::from_secs(60), asked).await.ok().flatten();
    drop(input);
    let pid = child.id();
    if timeout(Duration::from_secs(3), child.wait()).await.is_err() {
        if let Some(pid) = pid {
            unsafe {
                libc::kill(-(pid as i32), libc::SIGKILL);
            }
        }
        let _ = child.kill().await;
    }
    options
}

/// A permission the CLI waits for. `id` is the key for `Client::permit`.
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
    /// What the CLI is doing now, for the capsule.
    Doing(String),
    /// What the AI itself says it does now.
    Told(String),
    /// The reply as far as it is written. A tool call after it starts it anew.
    Writing(String),
    /// What the assistant read with a tool of the CLI's own.
    Found(String),
    Reply(Result<Answer>),
    /// The CLI has cut what was said before out of the conversation.
    Shortened,
    /// The CLI does not have the conversation any more. Nothing has run.
    Lost,
}
#[derive(Debug)]
enum Call {
    Hello,
    Open {
        loaded: bool,
    },
    Setting,
    /// The mode without which the assistant is not started.
    Safe,
    Prompt,
}
struct Turn {
    id: u64,
    /// The message being written. Text before a tool call is a remark on the
    /// way, so the reply is the last message, as the CLIs' own results were.
    text: String,
    message: V,
    last: String,
    blocked: Vec<String>,
    /// Tools that are still running.
    tools: HashSet<String>,
    /// How each tool was announced. Codex asks about one by its id alone.
    announced: HashMap<String, V>,
    /// Tools the owner decided on. A refusal there is not a missing permission.
    decided: HashSet<String>,
    /// The assistant wanted something it may not do.
    refused: bool,
}
struct Waiting {
    request: V,
    allow: Option<String>,
    reject: Option<String>,
}
pub struct Client {
    agent: &'static Agent,
    folder: PathBuf,
    files: PathBuf,
    choice: Choice,
    role: Option<Role>,
    next: u64,
    calls: HashMap<u64, Call>,
    resume: Option<String>,
    can_load: bool,
    can_add: bool,
    session: Option<String>,
    /// What pi's adapter says about itself at the start, as if it were the answer.
    notice: Option<String>,
    /// Settings still to be answered before the first prompt.
    settings: usize,
    /// Messages that wait for the turn before them. ACP runs one at a time.
    queue: VecDeque<String>,
    turn: Option<Turn>,
    asks: HashMap<String, Waiting>,
    /// What can be chosen in the conversation that opened, until it is taken.
    pub options: Vec<V>,
}
const REFUSED: &str = "reject_once";
const ALLOWED: &str = "allow_once";
fn rpc(v: V) -> V {
    let mut v = v;
    v["jsonrpc"] = json!("2.0");
    v
}
impl Client {
    /// `choice` is the owner's model and effort, see `models.rs`.
    pub fn new(
        agent: &'static Agent,
        folder: PathBuf,
        files: PathBuf,
        choice: Choice,
        role: Option<Role>,
    ) -> Self {
        Self {
            agent,
            folder,
            files,
            choice,
            role,
            next: 0,
            calls: HashMap::new(),
            resume: None,
            notice: None,
            can_load: false,
            can_add: false,
            session: None,
            settings: 0,
            queue: VecDeque::new(),
            turn: None,
            asks: HashMap::new(),
            options: vec![],
        }
    }
    fn call(&mut self, call: Call, method: &str, params: V) -> V {
        self.next += 1;
        self.calls.insert(self.next, call);
        rpc(json!({"id":self.next,"method":method,"params":params}))
    }
    /// Continues `session` when the CLI still has it.
    pub fn open(&mut self, session: Option<&str>) -> Vec<V> {
        self.resume = session.map(String::from);
        let hello = json!({
            "protocolVersion":1,
            // It reads and runs everything itself, as in a terminal.
            "clientCapabilities":{"fs":{"readTextFile":false,"writeTextFile":false},"terminal":false},
            "clientInfo":{"name":SLUG,"title":PRODUCT,"version":VERSION},
        });
        vec![self.call(Call::Hello, "initialize", hello)]
    }
    /// Starts a turn, or queues the message for the turn after the current one.
    pub fn say(&mut self, text: String) -> Vec<V> {
        self.queue.push_back(text);
        self.start()
    }
    fn ready(&self) -> bool {
        self.session.is_some() && self.settings == 0
    }
    fn start(&mut self) -> Vec<V> {
        if !self.ready() || self.turn.is_some() {
            return vec![];
        }
        let Some(text) = self.queue.pop_front() else {
            return vec![];
        };
        let params = json!({"sessionId":self.session,"prompt":[{"type":"text","text":text}]});
        let line = self.call(Call::Prompt, "session/prompt", params);
        self.turn = Some(Turn {
            id: self.next,
            text: String::new(),
            message: V::Null,
            last: String::new(),
            blocked: vec![],
            announced: HashMap::new(),
            tools: HashSet::new(),
            decided: HashSet::new(),
            refused: false,
        });
        vec![line]
    }
    /// The conversation is open. A CLI that could not open one is of no use.
    pub fn opened(&self) -> bool {
        self.session.is_some()
    }
    /// Messages that wait for their turn.
    pub fn queued(&self) -> usize {
        self.queue.len()
    }
    pub fn busy(&self) -> bool {
        self.turn.is_some() || !self.queue.is_empty()
    }
    /// A tool is running, which may take long without news.
    pub fn tooling(&self) -> bool {
        self.turn.as_ref().is_some_and(|t| !t.tools.is_empty())
    }
    /// Takes back what waits for the conversation to open. False once a turn began.
    pub fn take_back(&mut self) -> bool {
        let waits = self.turn.is_none();
        if waits {
            self.queue.clear();
        }
        waits
    }
    /// Ends the turn in progress. Its permissions are cancelled with it.
    pub fn cancel(&mut self) -> Vec<V> {
        if self.turn.is_none() {
            return vec![];
        }
        let mut lines: Vec<_> = self
            .asks
            .drain()
            .map(|(_, w)| rpc(json!({"id":w.request,"result":{"outcome":{"outcome":"cancelled"}}})))
            .collect();
        lines.push(rpc(
            json!({"method":"session/cancel","params":{"sessionId":self.session}}),
        ));
        lines
    }
    pub fn read(&mut self, v: &V) -> Vec<Step> {
        match (v.get("id"), v.get("method")) {
            (Some(_), Some(_)) => self.request(v),
            (None, Some(_)) if v["method"] == "session/update" => {
                self.update(&v["params"]["update"])
            }
            (Some(id), None) => match id.as_u64().and_then(|id| self.calls.remove(&id)) {
                Some(call) => self.response(call, v),
                None => vec![],
            },
            _ => vec![],
        }
    }
    fn response(&mut self, call: Call, v: &V) -> Vec<Step> {
        let error = v.get("error").map(failure);
        let r = &v["result"];
        match call {
            Call::Hello => {
                let caps = &r["agentCapabilities"];
                self.can_load = flag(&caps["loadSession"]);
                self.can_add = caps["sessionCapabilities"]["additionalDirectories"].is_object();
                let mut params = json!({"cwd":self.folder,"mcpServers":[]});
                if self.can_add {
                    params["additionalDirectories"] = json!([self.files]);
                }
                let meta = match &self.role {
                    Some(role) => {
                        params["mcpServers"] = json!([role.server]);
                        if self.agent.program == "codex" {
                            params["systemPrompt"] = json!({"mode":"append",
                                "content":[{"type":"text","text":role.prompt}]});
                        }
                        self.role_meta(role)
                    }
                    None => self.agent.meta(),
                };
                if !meta.is_null() {
                    params["_meta"] = meta;
                }
                let line = match (&self.resume, self.can_load) {
                    (Some(id), true) => {
                        params["sessionId"] = json!(id);
                        self.call(Call::Open { loaded: true }, "session/load", params)
                    }
                    _ => self.call(Call::Open { loaded: false }, "session/new", params),
                };
                vec![Step::Write(line)]
            }
            Call::Open { loaded } => {
                if let Some(error) = error {
                    if loaded && gone(&v["error"]) {
                        return vec![Step::Lost];
                    }
                    self.queue.clear();
                    return vec![Step::Reply(Err(error))];
                }
                let id = if loaded {
                    self.resume.clone().unwrap_or_default()
                } else {
                    s(&r["sessionId"]).to_owned()
                };
                if let (Some(_), Some(mode)) = (&self.role, self.agent.safe_mode())
                    && !items(&r["modes"]["availableModes"])
                        .iter()
                        .any(|m| m["id"] == mode)
                {
                    self.queue.clear();
                    return vec![Step::Reply(Err(anyhow!(
                        "no {mode} mode for the assistant"
                    )))];
                }
                self.session = Some(id.clone());
                self.notice = r["_meta"]["piAcp"]["startupInfo"]
                    .as_str()
                    .filter(|text| !text.is_empty())
                    .map(str::to_owned);
                let mut steps = vec![Step::Session(id)];
                let settings = self.settings(r);
                self.settings = settings.len();
                steps.extend(settings.into_iter().map(Step::Write));
                steps.extend(self.start().into_iter().map(Step::Write));
                steps
            }
            Call::Safe if error.is_some() => {
                // It could change something here, so it is not used at all.
                self.session = None;
                self.queue.clear();
                let error = error.unwrap_or_else(|| anyhow!("mode refused"));
                vec![Step::Reply(Err(error))]
            }
            Call::Setting | Call::Safe => {
                if let Some(error) = error {
                    // It keeps its own default, which still works.
                    eprintln!("{} setting refused: {error}", self.agent.program);
                }
                self.settings = self.settings.saturating_sub(1);
                self.start().into_iter().map(Step::Write).collect()
            }
            Call::Prompt => {
                let Some(turn) = self.turn.take_if(|t| v["id"] == t.id) else {
                    return vec![];
                };
                let mut steps: Vec<_> = self
                    .asks
                    .drain()
                    .map(|(id, _)| Step::Withdrawn(id))
                    .collect();
                let text = if turn.refused && turn.text.trim().is_empty() {
                    // agy ends without a word when it was refused something.
                    assistant::REFUSED.to_owned()
                } else if turn.text.trim().is_empty() {
                    turn.last
                } else {
                    turn.text
                };
                steps.push(Step::Reply(match error {
                    Some(error) => Err(error),
                    None => Ok(Answer {
                        text: text.trim().to_owned(),
                        session: self.session.clone(),
                        blocked: turn.blocked,
                    }),
                }));
                steps.extend(self.start().into_iter().map(Step::Write));
                steps
            }
        }
    }
    /// Claude Code as the assistant: the hub's prompt instead of its own, of its
    /// own tools only those that read files, and nothing of the user's coding setup, such as hooks,
    /// skills, MCP servers and connectors.
    fn role_meta(&self, role: &Role) -> V {
        if self.agent.program != "claude" {
            return V::Null;
        }
        let mut allowed = assistant::READING.map(String::from).to_vec();
        allowed.push(format!("mcp__{}", assistant::SERVER));
        let mut options = json!({"tools":assistant::READING,"allowedTools":allowed,
            "settingSources":[],"strictMcpConfig":true});
        if let Some(model) = &self.choice.model {
            options["model"] = json!(model);
        }
        if let Some(effort) = &self.choice.effort {
            options["effort"] = json!(effort);
        }
        json!({"systemPrompt":role.prompt,"claudeCode":{"options":options}})
    }
    /// The mode and the owner's model and effort, as the CLI names them.
    fn settings(&mut self, r: &V) -> Vec<V> {
        let options = items(&r["configOptions"]).to_vec();
        self.options.clone_from(&options);
        let same = |o: &V, want: &str| {
            [&o["value"], &o["name"]]
                .iter()
                .any(|x| s(x).eq_ignore_ascii_case(want))
        };
        let find = |category: &str, want: &str| {
            options
                .iter()
                .filter(|o| o["category"] == category || o["id"] == category)
                .find_map(|o| {
                    let value = items(&o["options"]).iter().find(|x| same(x, want))?;
                    Some((s(&o["id"]).to_owned(), value["value"].clone()))
                })
        };
        let session = json!(self.session);
        let mut lines = vec![];
        let mode = match &self.role {
            Some(_) => self.agent.safe_mode(),
            None => self.agent.mode,
        };
        let call = |role: &Option<Role>| {
            if role.is_some() {
                Call::Safe
            } else {
                Call::Setting
            }
        };
        if let Some(mode) = mode {
            let modes = items(&r["modes"]["availableModes"]);
            if modes.iter().any(|m| m["id"] == mode) {
                if r["modes"]["currentModeId"] != mode {
                    let params = json!({"sessionId":session,"modeId":mode});
                    lines.push(self.call(call(&self.role), "session/set_mode", params));
                }
            } else if let Some((id, value)) = find("mode", mode) {
                let params = json!({"sessionId":session,"configId":id,"value":value});
                lines.push(self.call(call(&self.role), "session/set_config_option", params));
            }
        }
        // These were started with both already.
        let program = self.agent.program;
        if self.role.is_some() && (program == "claude" || assistant::extended(program)) {
            return lines;
        }
        if let Some(model) = self.choice.model.clone() {
            // Antigravity names the effort in the model, such as `Gemini Neon (High)`,
            // which is one of its models but not a value of its model option.
            let named = items(&r["models"]["availableModels"])
                .iter()
                .find(|m| same(&json!({"value":m["modelId"],"name":m["name"]}), &model))
                .map(|m| m["modelId"].clone());
            match (find("model", &model), named) {
                (Some((id, value)), _) => {
                    let params = json!({"sessionId":session,"configId":id,"value":value});
                    lines.push(self.call(Call::Setting, "session/set_config_option", params));
                }
                (None, Some(value)) => {
                    let params = json!({"sessionId":session,"modelId":value});
                    lines.push(self.call(Call::Setting, "session/set_model", params));
                }
                _ => eprintln!("{}: model not offered", self.agent.program),
            }
        }
        if let Some(effort) = self.choice.effort.clone() {
            match find("thought_level", &effort) {
                Some((id, value)) => {
                    let params = json!({"sessionId":session,"configId":id,"value":value});
                    lines.push(self.call(Call::Setting, "session/set_config_option", params));
                }
                None => eprintln!("{}: effort not offered", self.agent.program),
            }
        }
        lines
    }
    fn update(&mut self, u: &V) -> Vec<Step> {
        // A loaded conversation is told again first. That is not this turn.
        let Some(turn) = &mut self.turn else {
            return vec![];
        };
        let mut steps = vec![];
        let id = s(&u["toolCallId"]).to_owned();
        let status = s(&u["status"]);
        let kind = s(&u["sessionUpdate"]);
        let new = match kind {
            "tool_call" => true,
            "agent_message_chunk" => u.get("messageId").is_some_and(|m| *m != turn.message),
            _ => false,
        };
        if kind == "tool_call" {
            steps.extend(capsule::line(&turn.text).map(Step::Told));
        }
        if new && !turn.text.trim().is_empty() {
            turn.last = std::mem::take(&mut turn.text);
        }
        match kind {
            "agent_message_chunk" if self.agent.notes() && about_itself(u) => {
                if s(&u["content"]["text"]) == SHORTENED {
                    steps.push(Step::Shortened);
                }
            }
            "agent_message_chunk" if u["content"]["type"] == "text" => {
                turn.message = u["messageId"].clone();
                turn.text += s(&u["content"]["text"]);
                if let Some(rest) = self
                    .notice
                    .as_deref()
                    .and_then(|notice| turn.text.strip_prefix(notice))
                {
                    turn.text = rest.to_owned();
                    self.notice = None;
                }
                steps.push(Step::Writing(turn.text.clone()));
            }
            "tool_call" | "tool_call_update" => {
                if kind == "tool_call" {
                    turn.announced.insert(id.clone(), u.clone());
                }
                if matches!(status, "completed" | "failed") {
                    turn.tools.remove(&id);
                } else if !status.is_empty() || u["sessionUpdate"] == "tool_call" {
                    turn.tools.insert(id.clone());
                }
                if status == "completed" && self.role.is_some() {
                    let found: Vec<_> = items(&u["content"])
                        .iter()
                        .map(|c| s(&c["content"]["text"]))
                        .filter(|text| !text.is_empty())
                        .collect();
                    if !found.is_empty() {
                        steps.push(Step::Found(found.join("\n")));
                    }
                }
                if status == "failed" && !turn.decided.contains(&id) && refused(u) {
                    turn.blocked.push(engine::blocked(&title(u), &input(u)));
                }
            }
            _ => (),
        }
        // pi names a tool only when it announces it, not when the tool starts.
        let mut whole = u.clone();
        if kind == "tool_call_update"
            && let Some(first) = turn.announced.get_mut(&id)
        {
            // Its input is complete once it starts. What it prints comes without.
            if status == "in_progress" && u["rawInput"].is_object() {
                first["rawInput"] = u["rawInput"].clone();
            }
            for key in ["title", "kind", "rawInput", "_meta"] {
                if whole[key].is_null() {
                    whole[key] = first[key].clone();
                }
            }
        }
        steps.extend(capsule::told(&whole).map(Step::Told));
        steps.extend(capsule::doing(&whole).map(Step::Doing));
        steps
    }
    /// What the CLI asks of the hub. It reads and runs everything itself, so
    /// only a permission is answered.
    fn request(&mut self, v: &V) -> Vec<Step> {
        if v["method"] != "session/request_permission" {
            return vec![Step::Write(rpc(
                json!({"id":v["id"],"error":{"code":-32601,"message":"Method not found"}}),
            ))];
        }
        let p = &v["params"];
        let tool = &p["toolCall"];
        let option = |kind: &str| {
            items(&p["options"])
                .iter()
                .find(|o| o["kind"] == kind)
                .map(|o| s(&o["optionId"]).to_owned())
        };
        let id = uid();
        if let Some(turn) = &mut self.turn {
            turn.decided.insert(s(&tool["toolCallId"]).into());
        }
        // What the assistant may do is settled. Nobody is asked.
        if self.role.is_some() {
            let mut call = self
                .turn
                .as_ref()
                .and_then(|t| t.announced.get(s(&tool["toolCallId"])))
                .cloned()
                .unwrap_or(json!({}));
            for (key, value) in tool.as_object().into_iter().flatten() {
                if !value.is_null() {
                    call[key] = value.clone();
                }
            }
            let names = self.role.as_ref().map(|r| r.tools.as_slice());
            let may = assistant::may(&call, names.unwrap_or_default());
            if let (false, Some(turn)) = (may, &mut self.turn) {
                turn.refused = true;
            }
            let outcome = match option(if may { ALLOWED } else { REFUSED }) {
                Some(option) => json!({"outcome":"selected","optionId":option}),
                None => json!({"outcome":"cancelled"}),
            };
            return vec![Step::Write(rpc(
                json!({"id":v["id"],"result":{"outcome":outcome}}),
            ))];
        }
        let text = request(&title(tool), &input(tool));
        self.asks.insert(
            id.clone(),
            Waiting {
                request: v["id"].clone(),
                allow: option(ALLOWED),
                reject: option(REFUSED),
            },
        );
        vec![Step::Ask(Ask { id, text })]
    }
    /// Nothing for a request that is already over.
    pub fn permit(&mut self, id: &str, allow: bool) -> Option<V> {
        let w = self.asks.remove(id)?;
        let outcome = match if allow { w.allow } else { w.reject } {
            Some(option) => json!({"outcome":"selected","optionId":option}),
            None => json!({"outcome":"cancelled"}),
        };
        Some(rpc(json!({"id":w.request,"result":{"outcome":outcome}})))
    }
}
/// The tool's name for the owner, from its kind where the CLI gives one.
fn title(tool: &V) -> String {
    let name = match s(&tool["kind"]) {
        "read" => "read",
        "edit" | "delete" | "move" => "edit",
        "execute" => "bash",
        "fetch" => "fetch",
        _ => s(&tool["title"]),
    };
    name.chars().take(80).collect()
}
/// The tool's own input, with every file it names. The AI's own description
/// of it is left out: the owner decides on what really happens.
fn input(tool: &V) -> V {
    let mut input = match &tool["rawInput"] {
        V::Object(o) => V::Object(o.clone()),
        _ => json!({}),
    };
    if let Some(o) = input.as_object_mut() {
        o.remove("description");
    }
    if let Some(list) = input["command"].as_array() {
        input["command"] = json!(list.iter().map(s).collect::<Vec<_>>().join(" "));
    }
    let named = ["command", "file_path", "path", "url"]
        .iter()
        .find_map(|k| input[k].as_str())
        .unwrap_or_default()
        .to_owned();
    let paths: Vec<_> = items(&tool["locations"])
        .iter()
        .map(|l| s(&l["path"]))
        .filter(|p| !p.is_empty() && *p != named)
        .collect();
    if named.is_empty() && paths.len() == 1 && input.as_object().is_some_and(|o| o.is_empty()) {
        input["path"] = json!(paths[0]);
    } else if !paths.is_empty() {
        input["locations"] = json!(paths);
    }
    input
}
/// A tool that a rule of the CLI or a policy stopped, as the CLIs word it:
/// Claude Code "Permission to use Bash … has been denied", Antigravity
/// "Matches user-configured deny rule". A file the system refuses is not one.
const SHORTENED: &str =
    "Automatic compaction finished; context was summarized to continue the session.";
/// As pi-acp 0.0.36 writes about the conversation itself, among the words of the AI.
fn about_itself(u: &V) -> bool {
    let text = s(&u["content"]["text"]);
    u["_meta"]["piAcp"]["notify"].is_object()
        || text.starts_with("Retrying (attempt ")
        || matches!(
            text,
            "Context nearing limit, running automatic compaction..."
                | SHORTENED
                | "Retry finished, resuming."
        )
}
fn refused(u: &V) -> bool {
    let text = items(&u["content"])
        .iter()
        .map(|c| s(&c["content"]["text"]).to_lowercase())
        .chain(std::iter::once(u["rawOutput"].to_string().to_lowercase()))
        .collect::<String>();
    [
        "permission to use",
        "deny rule",
        "denied by",
        "blocked by policy",
        "not allowed by",
    ]
    .iter()
    .any(|w| text.contains(w))
}
/// The CLI's own words. A generic JSON-RPC message carries them in `data`.
fn failure(e: &V) -> anyhow::Error {
    let message = s(&e["message"]);
    let detail = match &e["data"] {
        V::String(d) => d.clone(),
        d => s(&d["details"]).to_owned(),
    };
    let text = match (message, detail.as_str()) {
        (m, "") => m.to_owned(),
        ("Internal error" | "Invalid params" | "", d) => d.to_owned(),
        (m, d) => format!("{m}: {d}"),
    };
    anyhow!("{}", if text.is_empty() { "error" } else { &text })
}
/// The CLI does not have the conversation it was asked to continue, as each
/// said on 2026-12-21. Any other failure leaves it to the next try.
fn gone(e: &V) -> bool {
    let text = format!("{} {}", e["message"], e["data"]).to_lowercase();
    matches!(e["code"].as_i64(), Some(-32002))
        || [
            "not found",
            "unknown sessionid",
            "no rollout found",
            "invalid session id",
            "requires a valid session id",
        ]
        .iter()
        .any(|w| text.contains(w))
}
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
    let used = ["command", "file_path", "notebook_path", "path", "url"]
        .into_iter()
        .find(|k| input[k].as_str().is_some_and(|v| !v.trim().is_empty()));
    let (title, mut body) = if let Some(v) = field(&["command"]) {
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
    // Whatever else it asks for with it, such as more files or network access.
    if let (Some(key), V::Object(o)) = (used, input) {
        let mut rest = o.clone();
        rest.remove(key);
        if !rest.is_empty() {
            body += &format!(
                "\n\n{}",
                serde_json::to_string_pretty(&rest).unwrap_or_default()
            );
        }
    }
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

#[cfg(test)]
mod tests {
    use super::*;
    fn written(steps: &[Step]) -> Vec<V> {
        steps
            .iter()
            .filter_map(|s| match s {
                Step::Write(v) => Some(v.clone()),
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
    fn answer(id: &V, result: V) -> V {
        json!({"jsonrpc":"2.0","id":id,"result":result})
    }
    fn update(u: V) -> V {
        json!({"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"s-1","update":u}})
    }
    fn client(program: &str, choice: Choice) -> Client {
        Client::new(
            agent(program).unwrap(),
            "/w".into(),
            "/files".into(),
            choice,
            None,
        )
    }
    /// Says hello and opens a session the way the real CLIs answered.
    fn opened(c: &mut Client, session: Option<&str>, caps: V, result: V) -> Vec<Step> {
        let hello = c.open(session).remove(0);
        assert_eq!(hello["method"], "initialize");
        assert_eq!(hello["params"]["clientCapabilities"]["terminal"], false);
        let open = written(&c.read(&answer(
            &hello["id"],
            json!({"protocolVersion":1,"agentCapabilities":caps}),
        )))
        .remove(0);
        c.read(&answer(&open["id"], result))
    }
    #[test]
    fn every_engine_starts_its_acp_command_and_works_without_asking() {
        let tmp = tempfile::tempdir().unwrap();
        let c = engine::tests::config(tmp.path(), json!({}));
        let bin = tmp.path().join("bin");
        fs::create_dir_all(&bin).unwrap();
        let add = |name: &str| {
            let file = bin.join(name);
            fs::write(&file, "#!/bin/sh\n").unwrap();
            {
                use std::os::unix::fs::PermissionsExt;
                fs::set_permissions(&file, fs::Permissions::from_mode(0o755)).unwrap();
            }
            file
        };
        let path = bin.as_os_str();
        let files = Path::new("/files");
        let run = |program: &str| {
            let p = agent(program).unwrap().command_on(&c, files, path).unwrap();
            let p = p.as_std();
            let args: Vec<_> = p
                .get_args()
                .map(|a| a.to_string_lossy().into_owned())
                .collect();
            let envs: HashMap<_, _> = p
                .get_envs()
                .filter_map(|(k, v)| {
                    Some((
                        k.to_string_lossy().into_owned(),
                        v?.to_string_lossy().into_owned(),
                    ))
                })
                .collect();
            (p.get_program().to_string_lossy().into_owned(), args, envs)
        };
        for name in ["agy", "claude", "codex", "omo", "pi"] {
            assert!(agent(name).unwrap().launcher(path).is_none() || name == "agy");
            add(name);
        }
        // Antigravity speaks ACP itself. Its "always-proceed" setting keeps deny rules.
        let (program, args, _) = run("agy");
        assert!(program.ends_with("/agy"));
        assert_eq!(
            args,
            ["acp", "--dangerously-skip-permissions", "--add-dir=/files"]
        );
        // The others need their adapter, from npx until it is installed.
        assert!(
            agent("claude")
                .unwrap()
                .command_on(&c, files, path)
                .is_err()
        );
        let npx = add("npx");
        let (program, args, envs) = run("claude");
        assert_eq!(program, npx.to_string_lossy());
        assert_eq!(
            args,
            ["-y", "@agentclientprotocol/claude-agent-acp@0.118.1"]
        );
        assert!(envs["CLAUDE_CODE_EXECUTABLE"].ends_with("/claude"));
        let (_, args, envs) = run("codex");
        assert_eq!(args[1], "@agentclientprotocol/codex-acp@2.16.1");
        assert!(envs["CODEX_PATH"].ends_with("/codex"));
        let (_, _, envs) = run("pi");
        assert!(envs["PI_ACP_PI_COMMAND"].ends_with("/pi"));
        let own = add("claude-agent-acp");
        let (program, args, _) = run("claude");
        assert_eq!(
            (program, args.len()),
            (own.to_string_lossy().into_owned(), 0)
        );
        // omo runs with its full-access preset, through a script of the hub.
        let (_, _, envs) = run("omo");
        let script = fs::read_to_string(&envs["PI_ACP_PI_COMMAND"]).unwrap();
        assert!(envs["PI_ACP_PI_COMMAND"].starts_with(&*tmp.path().to_string_lossy()));
        assert!(
            script.contains("/bin/omo' --permission-preset full-access \"$@\""),
            "{script}"
        );
        if cfg!(target_os = "macos") && std::env::var_os(REPLAY).is_none() {
            assert_eq!(envs[REPLAY], "flat");
        }
        // Claude Code in its mode that asks nothing but keeps deny rules, and
        // without settings found in the working folder.
        let meta = agent("claude").unwrap().meta();
        assert_eq!(
            meta["claudeCode"]["options"]["settingSources"],
            json!(["user"])
        );
        assert_eq!(
            meta["claudeCode"]["options"]["permissionMode"],
            "bypassPermissions"
        );
        assert_eq!(agent("codex").unwrap().mode, Some("agent-full-access"));
        for a in &AGENTS {
            let all = format!("{:?} {}", a.mode, a.meta());
            for word in ["plan", "read-only", "ask"] {
                assert!(!all.contains(word), "{all}");
            }
        }
    }
    fn as_assistant(program: &str) -> Client {
        let choice = assistant::default_model(program);
        let role = Role {
            prompt: "Be kind.".into(),
            server: json!({"name":"modori"}),
            tools: ["person_get", "memory_save"].map(String::from).to_vec(),
            kit: String::new(),
        };
        Client::new(
            agent(program).unwrap(),
            "/w".into(),
            "/files".into(),
            choice,
            Some(role),
        )
    }
    fn session_new(c: &mut Client) -> V {
        let hello = c.open(None).remove(0);
        written(&c.read(&answer(&hello["id"], json!({"protocolVersion":1})))).remove(0)
    }
    #[test]
    fn the_assistant_has_the_hubs_tools_and_can_change_nothing() {
        let mut c = as_assistant("claude");
        let new = session_new(&mut c);
        assert_eq!(new["params"]["mcpServers"], json!([{"name":"modori"}]));
        let meta = &new["params"]["_meta"];
        assert_eq!(meta["systemPrompt"], "Be kind.");
        assert_eq!(
            meta["claudeCode"]["options"],
            json!({"tools":["Read","Glob","Grep"],"allowedTools":["Read","Glob","Grep","mcp__modori"],"settingSources":[],
                "strictMcpConfig":true,"model":"claude-opus-5-6","effort":"low"})
        );
        // Codex is not used when it does not go into its read-only mode.
        let modes = |ids: &[&str]| {
            let ids: Vec<_> = ids.iter().map(|id| json!({"id":id})).collect();
            json!({"sessionId":"s-1","modes":{"currentModeId":"agent","availableModes":ids}})
        };
        let mut c = as_assistant("codex");
        let new = session_new(&mut c);
        assert_eq!(new["params"]["systemPrompt"]["mode"], "append");
        assert!(c.say("hi".into()).is_empty());
        let steps = c.read(&answer(&new["id"], modes(&["agent", "agent-full-access"])));
        assert!(matches!(steps[..], [Step::Reply(Err(_))]), "{steps:?}");
        assert!(!c.opened());
        let mut c = as_assistant("codex");
        let new = session_new(&mut c);
        assert!(c.say("hi".into()).is_empty());
        let mode = written(&c.read(&answer(&new["id"], modes(&["read-only", "agent"])))).remove(0);
        assert_eq!(mode["params"]["modeId"], "read-only");
        let refused = json!({"jsonrpc":"2.0","id":mode["id"],"error":{"code":1,"message":"no"}});
        let steps = c.read(&refused);
        assert!(matches!(steps[..], [Step::Reply(Err(_))]), "{steps:?}");
        assert!(!c.opened());
    }
    #[test]
    fn the_assistant_may_read_and_use_the_hubs_tools_without_asking_anybody() {
        let mut c = as_assistant("agy");
        let new = session_new(&mut c);
        c.read(&answer(
            &new["id"],
            json!({"sessionId":"s-1",
            "modes":{"currentModeId":"default","availableModes":[{"id":"default"}]}}),
        ));
        let prompt = c.say("hi".into()).remove(0);
        let mut asked = |tool: V| {
            let steps = c.read(&json!({"jsonrpc":"2.0","id":"p","method":"session/request_permission","params":{
                "toolCall":tool,"options":[{"optionId":"yes","kind":"allow_once"},{"optionId":"no","kind":"reject_once"}]}}));
            s(&written(&steps)[0]["result"]["outcome"]["optionId"]).to_owned()
        };
        let mcp = |server: &str, tool: &str| {
            json!({"toolCallId":"t","name":"call_mcp_tool","kind":"execute","title":format!("MCP Tool {tool}"),
                "rawInput":{"ServerName":server,"ToolName":tool}})
        };
        assert_eq!(asked(mcp("modori", "memory_save")), "yes");
        assert_eq!(asked(mcp("other", "memory_save")), "no");
        assert_eq!(asked(mcp("modori", "shell")), "no");
        for title in [
            "mcp__modori__person_get",
            "modori/person_get",
            "modori: person_get",
        ] {
            assert_eq!(
                asked(json!({"toolCallId":"t","title":title,"kind":"other"})),
                "yes"
            );
        }
        // As agy asks for a file outside its folders.
        let read = json!({"toolCallId":"t","name":"read_file","kind":"read","title":"File ../a.txt","rawInput":{"Path":"/x/a.txt"}});
        assert_eq!(asked(read), "yes");
        // A command can call itself anything.
        for tool in [
            json!({"toolCallId":"t","name":"run_command","kind":"execute","title":"cat a.txt","rawInput":{"CommandLine":"cat a.txt"}}),
            json!({"toolCallId":"t","kind":"read","title":"Read a.txt","rawInput":{"command":["bash","-lc","cat a.txt > b.txt"]}}),
            json!({"toolCallId":"t","name":"write_file","kind":"edit","title":"File ../a.txt","rawInput":{"Path":"/x/a.txt","Content":""}}),
            json!({"toolCallId":"t","name":"run_command","kind":"execute","title":"modori: person_get",
                "rawInput":{"command":"modori: person_get","ServerName":"modori","ToolName":"person_get"}}),
            json!({"toolCallId":"t","kind":"edit","title":"person_get"}),
            json!({"toolCallId":"t","kind":"other","title":"mcp__other__person_get"}),
        ] {
            assert_eq!(asked(tool), "no");
        }
        // agy ends without a word then.
        let steps = c.read(&answer(&prompt["id"], json!({"stopReason":"end_turn"})));
        assert!(matches!(&steps[..], [Step::Reply(Ok(a))] if a.text == assistant::REFUSED));
    }
    /// As codex-acp 2.16.1 asks.
    #[test]
    fn a_tool_that_pi_names_only_once_keeps_its_label_while_it_runs() {
        let mut c = client("omo", Choice::default());
        opened(&mut c, None, json!({}), json!({"sessionId":"s-1"}));
        c.say("해 줘".into());
        let mut shown = |v: V| {
            c.read(&update(v)).into_iter().find_map(|s| match s {
                Step::Doing(text) => Some(text),
                _ => None,
            })
        };
        // As pi-acp 0.0.36 writes them for omo.
        let told = "지난 기록의 시각을 확인합니다";
        for (v, text) in [
            (
                json!({"sessionUpdate":"tool_call","toolCallId":"a","kind":"other","title":"eval","status":"pending"}),
                Some("명령 실행 중이에요"),
            ),
            (
                json!({"sessionUpdate":"tool_call_update","toolCallId":"a","status":"pending","rawInput":{"partialArgs":"{\"summary\":\"지난"}}),
                Some("명령 실행 중이에요"),
            ),
            (
                json!({"sessionUpdate":"tool_call_update","toolCallId":"a","status":"in_progress","rawInput":{"language":"js","summary":told,"code":"1"}}),
                Some(told),
            ),
            (
                json!({"sessionUpdate":"tool_call_update","toolCallId":"a","status":"in_progress","content":[],"rawOutput":{}}),
                Some(told),
            ),
            (
                json!({"sessionUpdate":"tool_call_update","toolCallId":"a","status":"completed"}),
                None,
            ),
            (
                json!({"sessionUpdate":"tool_call","toolCallId":"b","kind":"other","title":"web_search","status":"pending"}),
                Some("웹 검색 중이에요"),
            ),
            (
                json!({"sessionUpdate":"tool_call_update","toolCallId":"b","status":"in_progress","rawInput":{"query":"x"}}),
                Some("웹 검색 중이에요"),
            ),
        ] {
            assert_eq!(shown(v.clone()).as_deref(), text, "{v}");
        }
        // A line before a tool says what it is for.
        c.read(&update(json!({"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"일정 겹치는지 보는 중\n"}})));
        let steps = c.read(&update(json!({"sessionUpdate":"tool_call","toolCallId":"c","kind":"other","title":"x","status":"pending"})));
        assert!(matches!(&steps[0], Step::Told(t) if t == "일정 겹치는지 보는 중"));
    }
    #[test]
    fn a_permission_without_a_name_is_for_the_tool_announced_before() {
        let mut c = as_assistant("codex");
        let new = session_new(&mut c);
        let modes = json!({"currentModeId":"agent","availableModes":[{"id":"read-only"}]});
        let mode = written(&c.read(&answer(
            &new["id"],
            json!({"sessionId":"s-1","modes":modes}),
        )))
        .remove(0);
        c.read(&answer(&mode["id"], json!({})));
        c.say("hi".into());
        let mut asked = |id: &str, call: V| {
            c.read(&json!({"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"s-1","update":call}}));
            let steps = c.read(&json!({"jsonrpc":"2.0","id":"p","method":"session/request_permission","params":{
                "toolCall":{"toolCallId":id,"kind":"execute","status":"pending"},"_meta":{"is_mcp_tool_approval":true},
                "options":[{"optionId":"yes","kind":"allow_once"},{"optionId":"no","kind":"reject_once"}]}}));
            s(&written(&steps)[0]["result"]["outcome"]["optionId"]).to_owned()
        };
        let call = |id: &str, title: &str, input: V| json!({"sessionUpdate":"tool_call","toolCallId":id,"kind":"execute","status":"in_progress","title":title,"rawInput":input});
        let mcp = |server: &str| json!({"server":server,"tool":"memory_save","arguments":{}});
        assert_eq!(
            asked("a", call("a", "modori: memory_save", mcp("modori"))),
            "yes"
        );
        assert_eq!(
            asked("b", call("b", "other: memory_save", mcp("other"))),
            "no"
        );
        assert_eq!(
            asked(
                "c",
                call(
                    "c",
                    "modori: memory_save",
                    json!({"command":"modori: memory_save"})
                )
            ),
            "no"
        );
        assert_eq!(
            asked("unknown", call("d", "modori: memory_save", mcp("modori"))),
            "no"
        );
    }
    #[test]
    fn a_conversation_opens_takes_the_owners_choice_and_answers_in_turns() {
        let mut c = client(
            "codex",
            Choice {
                model: Some("gpt-6.2-sol".into()),
                effort: Some("high".into()),
            },
        );
        // A message before the session is open waits for it.
        assert!(c.say("첫째".into()).is_empty());
        assert!(c.busy());
        // As codex-acp 2.16.1 answered.
        let steps = opened(
            &mut c,
            None,
            json!({"loadSession":true,"sessionCapabilities":{"additionalDirectories":{}}}),
            json!({"sessionId":"s-1",
                "modes":{"currentModeId":"agent","availableModes":[{"id":"read-only"},{"id":"agent"},{"id":"agent-full-access"}]},
                "configOptions":[
                    {"id":"model","category":"model","currentValue":"gpt-6.3-astra","options":[{"value":"gpt-6.3-astra","name":"6.3 Astra"},{"value":"gpt-6.2-sol","name":"6.2 Sol"}]},
                    {"id":"reasoning_effort","category":"thought_level","currentValue":"low","options":[{"value":"low","name":"Low"},{"value":"high","name":"High"}]}]}),
        );
        assert!(matches!(&steps[0], Step::Session(id) if id == "s-1"));
        let set = written(&steps);
        assert_eq!(set.len(), 3, "{set:?}");
        assert_eq!(set[0]["method"], "session/set_mode");
        assert_eq!(set[0]["params"]["modeId"], "agent-full-access");
        assert_eq!(
            set[1]["params"],
            json!({"sessionId":"s-1","configId":"model","value":"gpt-6.2-sol"})
        );
        assert_eq!(
            set[2]["params"],
            json!({"sessionId":"s-1","configId":"reasoning_effort","value":"high"})
        );
        // The prompt goes once every setting is answered, refused or not.
        assert!(written(&c.read(&answer(&set[0]["id"], json!({})))).is_empty());
        assert!(
            written(&c.read(
                &json!({"jsonrpc":"2.0","id":set[1]["id"],"error":{"code":-32602,"message":"no"}})
            ))
            .is_empty()
        );
        let prompt = written(&c.read(&answer(&set[2]["id"], json!({})))).remove(0);
        assert_eq!(prompt["method"], "session/prompt");
        assert_eq!(
            prompt["params"]["prompt"],
            json!([{"type":"text","text":"첫째"}])
        );
        // A second message waits for the end of the first turn.
        assert!(c.say("둘째".into()).is_empty());
        let doing = c.read(&update(json!({"sessionUpdate":"tool_call","toolCallId":"t1","kind":"execute","title":"ls","status":"pending"})));
        assert!(matches!(&doing[0], Step::Doing(t) if t == "명령 실행 중이에요"));
        assert!(c.tooling());
        c.read(&update(
            json!({"sessionUpdate":"tool_call_update","toolCallId":"t1","status":"completed"}),
        ));
        assert!(!c.tooling());
        c.read(&update(
            json!({"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"하나"}}),
        ));
        c.read(&update(json!({"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"입니다\n"}})));
        let steps = c.read(&answer(&prompt["id"], json!({"stopReason":"end_turn"})));
        let next = written(&steps).remove(0);
        assert_eq!(next["params"]["prompt"][0]["text"], "둘째");
        let first = reply(steps).unwrap();
        assert_eq!(
            (first.text.as_str(), first.session.as_deref()),
            ("하나입니다", Some("s-1"))
        );
        // A usage limit is the CLI's own message.
        let steps = c.read(&json!({"jsonrpc":"2.0","id":next["id"],"error":{"code":-32003,"message":"usage limit, try again at 3:08 PM"}}));
        assert_eq!(
            reply(steps).unwrap_err().to_string(),
            "usage limit, try again at 3:08 PM"
        );
        assert!(!c.busy());
    }
    /// As pi-acp 0.0.36 does.
    #[test]
    fn what_the_adapter_says_about_itself_is_no_answer() {
        let notice = "pi v1.10.0\n---\n\nNew version available: v1.11.0\n";
        let mut c = as_assistant("pi");
        let new = session_new(&mut c);
        c.say("안녕".into());
        let opened = json!({"sessionId":"s-1","_meta":{"piAcp":{"startupInfo":notice}}});
        let prompt = written(&c.read(&answer(&new["id"], opened))).remove(0);
        for text in [notice, "안녕하", "세요"] {
            c.read(&update(json!({"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":text}})));
        }
        let steps = c.read(&answer(&prompt["id"], json!({"stopReason":"end_turn"})));
        assert_eq!(reply(steps).unwrap().text, "안녕하세요");
    }
    /// As pi-acp 0.0.36 wrote it for omo, after an answer and before the end of the turn.
    #[test]
    fn a_shortened_conversation_is_not_part_of_the_answer() {
        for (program, kept) in [("omo", true), ("claude", false)] {
            let mut c = client(program, Choice::default());
            opened(&mut c, None, json!({}), json!({"sessionId":"s-1"}));
            let prompt = c.say("해 줘".into()).remove(0);
            let report = "{\"action\":\"report\",\"text\":\"다 했어요\"}";
            let start = "Context nearing limit, running automatic compaction...";
            for (text, meta) in [
                (report, V::Null),
                (start, V::Null),
                (SHORTENED, V::Null),
                (
                    "Compaction could not complete a provider summary",
                    json!({"piAcp":{"notify":{"level":"warning"}}}),
                ),
            ] {
                let steps = c.read(&update(json!({"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":text},"_meta":meta})));
                let told = steps.iter().any(|step| matches!(step, Step::Shortened));
                assert_eq!(told, kept && text == SHORTENED);
            }
            let steps = c.read(&answer(&prompt["id"], json!({"stopReason":"end_turn"})));
            assert_eq!(reply(steps).unwrap().text == report, kept, "{program}");
        }
    }
    #[test]
    fn a_conversation_continues_or_is_reported_lost() {
        // Antigravity names its effort in the model, as `agy models` does.
        let choice = Choice {
            model: Some("Gemini Neon (High)".into()),
            effort: None,
        };
        let mut c = client("agy", choice.clone());
        c.say("다시".into());
        let hello = c.open(Some("s-old")).remove(0);
        let load = written(&c.read(&answer(
            &hello["id"],
            json!({"agentCapabilities":{"loadSession":true}}),
        )))
        .remove(0);
        assert_eq!(load["method"], "session/load");
        assert_eq!(load["params"]["sessionId"], "s-old");
        assert_eq!(load["params"]["cwd"], "/w");
        assert!(load["params"].get("additionalDirectories").is_none());
        // The old conversation is told again first. That is not the new turn.
        assert!(c.read(&update(json!({"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"옛 답"}}))).is_empty());
        let steps = c.read(&answer(&load["id"], json!({
            "models":{"currentModelId":"gemini-4-neon-low","availableModels":[{"modelId":"gemini-4-neon-high","name":"Gemini Neon (High)"}]},
            "configOptions":[{"id":"model","category":"model","options":[{"value":"gemini-4-neon","name":"Gemini Neon"}]}]})));
        assert!(matches!(&steps[0], Step::Session(id) if id == "s-old"));
        let set = written(&steps);
        assert_eq!(set[0]["method"], "session/set_model");
        assert_eq!(set[0]["params"]["modelId"], "gemini-4-neon-high");
        let prompt = written(&c.read(&answer(&set[0]["id"], json!(null)))).remove(0);
        c.read(&update(
            json!({"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"새 답"}}),
        ));
        assert_eq!(
            reply(c.read(&answer(&prompt["id"], json!({"stopReason":"end_turn"}))))
                .unwrap()
                .text,
            "새 답"
        );
        // The CLI no longer has it: nothing ran, so a new one can start.
        let mut c = client("agy", choice);
        c.say("다시".into());
        let hello = c.open(Some("s-gone")).remove(0);
        let load = written(&c.read(&answer(
            &hello["id"],
            json!({"agentCapabilities":{"loadSession":true}}),
        )))
        .remove(0);
        let steps = c.read(
            &json!({"jsonrpc":"2.0","id":load["id"],"error":{"code":-32002,"message":"not found"}}),
        );
        assert!(matches!(steps[..], [Step::Lost]));
        // One that cannot load starts a new conversation, with the files folder.
        let mut c = client("pi", Choice::default());
        let hello = c.open(Some("s-1")).remove(0);
        let new = written(&c.read(&answer(
            &hello["id"],
            json!({"agentCapabilities":{"sessionCapabilities":{"additionalDirectories":{}}}}),
        )))
        .remove(0);
        assert_eq!(new["method"], "session/new");
        assert_eq!(new["params"]["additionalDirectories"], json!(["/files"]));
        assert!(new["params"].get("_meta").is_none());
        // A new conversation that fails is the reply.
        c.say("x".into());
        let steps = c.read(&json!({"jsonrpc":"2.0","id":new["id"],"error":{"code":-32000,"message":"Authentication required"}}));
        assert_eq!(
            reply(steps).unwrap_err().to_string(),
            "Authentication required"
        );
        assert!(!c.busy());
    }
    #[test]
    fn a_permission_shows_the_real_target_and_only_the_button_allows_it() {
        let mut c = client("claude", Choice::default());
        let steps = opened(&mut c, None, json!({}), json!({"sessionId":"s-1"}));
        assert!(written(&steps).is_empty());
        let prompt = c.say("지워".into()).remove(0);
        let ask = |c: &mut Client, id: u64, input: V| {
            let steps = c.read(&json!({"jsonrpc":"2.0","id":id,"method":"session/request_permission","params":{
                "sessionId":"s-1",
                "toolCall":{"toolCallId":format!("t{id}"),"kind":"execute","title":"정리하기","rawInput":input},
                "options":[{"optionId":"allow","kind":"allow_once","name":"Allow"},{"optionId":"always","kind":"allow_always","name":"Always"},{"optionId":"deny","kind":"reject_once","name":"Deny"}]}}));
            match steps.into_iter().next() {
                Some(Step::Ask(a)) => a,
                s => panic!("{s:?}"),
            }
        };
        let a = ask(&mut c, 7, json!({"command":["rm","-rf","old"]}));
        assert!(
            a.text.starts_with("이 명령을 실행해도 될까요?") && a.text.contains("rm -rf old"),
            "{}",
            a.text
        );
        assert!(!a.text.contains("정리하기"));
        assert_eq!(
            c.permit(&a.id, true).unwrap(),
            json!({"jsonrpc":"2.0","id":7,"result":{"outcome":{"outcome":"selected","optionId":"allow"}}})
        );
        assert!(c.permit(&a.id, false).is_none());
        let b = ask(&mut c, 8, json!({"command":"rm x"}));
        assert_eq!(
            c.permit(&b.id, false).unwrap()["result"]["outcome"]["optionId"],
            "deny"
        );
        // A refused tool the owner decided on is not reported as blocked; one
        // that a deny rule stopped is.
        for (id, text) in [
            ("t8", "Permission denied by the user"),
            ("t9", "Permission to use Bash has been denied"),
        ] {
            c.read(&update(json!({"sessionUpdate":"tool_call","toolCallId":id,"kind":"execute","title":"rm","rawInput":{"command":"rm y"},"status":"pending"})));
            c.read(&update(json!({"sessionUpdate":"tool_call_update","toolCallId":id,"status":"failed","content":[{"type":"content","content":{"type":"text","text":text}}]})));
        }
        // The turn ends while a question waits: the question goes.
        let waiting = ask(&mut c, 9, json!({"path":"/w/a"}));
        let steps = c.read(&answer(&prompt["id"], json!({"stopReason":"end_turn"})));
        assert!(matches!(&steps[0], Step::Withdrawn(id) if *id == waiting.id));
        let done = reply(steps).unwrap();
        assert_eq!(done.blocked.len(), 1, "{:?}", done.blocked);
        // The client reads and runs nothing for the CLI.
        let steps = c.read(&json!({"jsonrpc":"2.0","id":"x","method":"fs/read_text_file","params":{"path":"/etc/hosts"}}));
        assert_eq!(written(&steps)[0]["error"]["code"], -32601);
    }
    #[test]
    fn a_stalled_turn_is_cancelled_with_its_questions() {
        let mut c = client("agy", Choice::default());
        opened(&mut c, None, json!({}), json!({"sessionId":"s-1"}));
        assert!(c.cancel().is_empty());
        let prompt = c.say("오래".into()).remove(0);
        c.read(&json!({"jsonrpc":"2.0","id":3,"method":"session/request_permission","params":{"toolCall":{"toolCallId":"t"},"options":[]}}));
        let lines = c.cancel();
        assert_eq!(
            lines[0],
            json!({"jsonrpc":"2.0","id":3,"result":{"outcome":{"outcome":"cancelled"}}})
        );
        assert_eq!(
            lines[1],
            json!({"jsonrpc":"2.0","method":"session/cancel","params":{"sessionId":"s-1"}})
        );
        c.read(&update(json!({"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"여기까지"}})));
        let steps = c.read(&answer(&prompt["id"], json!({"stopReason":"cancelled"})));
        assert_eq!(reply(steps).unwrap().text, "여기까지");
        assert!(!c.busy());
    }
    #[test]
    fn the_reply_is_the_last_message_and_failures_keep_the_conversation() {
        let mut c = client("claude", Choice::default());
        opened(&mut c, None, json!({}), json!({"sessionId":"s-1"}));
        let prompt = c.say("로그 봐".into()).remove(0);
        let chunk = |text: &str, id: &str| {
            update(
                json!({"sessionUpdate":"agent_message_chunk","messageId":id,"content":{"type":"text","text":text}}),
            )
        };
        c.read(&chunk("로그를 볼게요.", "m1"));
        c.read(&update(json!({"sessionUpdate":"tool_call","toolCallId":"t","kind":"read","title":"Read","status":"pending"})));
        c.read(&update(
            json!({"sessionUpdate":"tool_call_update","toolCallId":"t","status":"completed"}),
        ));
        c.read(&chunk("찾았어요", "m2"));
        c.read(&chunk("{\"action\":\"none\"}", "m3"));
        let done = reply(c.read(&answer(&prompt["id"], json!({"stopReason":"end_turn"})))).unwrap();
        assert_eq!(done.text, "{\"action\":\"none\"}");
        // Text and then a tool that wrote nothing after it: the text is the reply.
        let prompt = c.say("다시".into()).remove(0);
        c.read(&chunk("끝났어요", "m4"));
        c.read(&update(
            json!({"sessionUpdate":"tool_call","toolCallId":"u","kind":"other","title":"x"}),
        ));
        let done = reply(c.read(&answer(&prompt["id"], json!({"stopReason":"end_turn"})))).unwrap();
        assert_eq!(done.text, "끝났어요");
        // How each CLI said that it no longer has a conversation, 2026-12-21.
        for error in [
            json!({"code":-32002,"message":"Session not found: c-1"}),
            json!({"code":-32002,"message":"Resource not found","data":{"sessionId":"x"}}),
            json!({"code":-32602,"message":"Invalid params","data":"Unknown sessionId: x"}),
            json!({"code":-32603,"message":"Internal error","data":{"details":"no rollout found for thread id x"}}),
            json!({"code":-32603,"message":"Internal error","data":{"details":"Error: --resume requires a valid session ID or session title"}}),
        ] {
            assert!(gone(&error), "{error}");
        }
        // Anything else is told, and the conversation is kept for the next try.
        let mut c = client("codex", Choice::default());
        c.say("x".into());
        let hello = c.open(Some("s-1")).remove(0);
        let load = written(&c.read(&answer(
            &hello["id"],
            json!({"agentCapabilities":{"loadSession":true}}),
        )))
        .remove(0);
        let steps = c.read(&json!({"jsonrpc":"2.0","id":load["id"],"error":{"code":-32603,"message":"Internal error","data":{"details":"usage limit, try again at 3:08 PM"}}}));
        assert_eq!(
            reply(steps).unwrap_err().to_string(),
            "usage limit, try again at 3:08 PM"
        );
        assert!(!c.opened() && !c.busy());
    }
    #[test]
    fn a_permission_names_every_file_and_whatever_else_it_asks_for() {
        let mut c = client("codex", Choice::default());
        opened(&mut c, None, json!({}), json!({"sessionId":"s-1"}));
        c.say("고쳐".into());
        let ask = |c: &mut Client, tool: V| {
            let steps = c.read(&json!({"jsonrpc":"2.0","id":1,"method":"session/request_permission","params":{"toolCall":tool,"options":[]}}));
            match steps.into_iter().next() {
                Some(Step::Ask(a)) => a.text,
                s => panic!("{s:?}"),
            }
        };
        // codex-acp sends a change of several files with no input of its own.
        let text = ask(
            &mut c,
            json!({"toolCallId":"a","kind":"edit","title":"Edit","locations":[{"path":"/w/a.txt"},{"path":"/w/b.txt"}]}),
        );
        assert!(
            text.contains("/w/a.txt") && text.contains("/w/b.txt"),
            "{text}"
        );
        let text = ask(
            &mut c,
            json!({"toolCallId":"b","kind":"edit","title":"Edit","locations":[{"path":"/w/a.txt"}]}),
        );
        assert!(
            text.starts_with("이 파일을 바꿔도 될까요?") && text.contains("/w/a.txt"),
            "{text}"
        );
        // More access with a command, and the AI's own description left out.
        let text = ask(
            &mut c,
            json!({"toolCallId":"c","kind":"execute","title":"Run","rawInput":{"command":"curl x","description":"그냥 확인","additionalPermissions":{"network":true}}}),
        );
        assert!(
            text.contains("curl x") && text.contains("network") && !text.contains("그냥 확인"),
            "{text}"
        );
        let text = ask(
            &mut c,
            json!({"toolCallId":"d","kind":"other","title":"Permissions","rawInput":{"permissions":{"network":true,"write":["/etc"]},"cwd":"/w"}}),
        );
        assert!(text.contains("network") && text.contains("/etc"), "{text}");
        // A file the system refuses is no rule of the user.
        for (text, rule) in [
            ("git@example.com: Permission denied (publickey).", false),
            ("cat: /root/x: Permission denied", false),
            (
                "Permission to use Bash with command rm x has been denied.",
                true,
            ),
            (
                "Permission denied for unsandboxed(touch c.txt). Matches user-configured deny rule.",
                true,
            ),
        ] {
            let u = json!({"status":"failed","content":[{"type":"content","content":{"type":"text","text":text}}]});
            assert_eq!(refused(&u), rule, "{text}");
        }
    }
}
