use super::*;
use std::{
    io::{BufRead, BufReader, Write},
    process::{Child, Command, Stdio},
    sync::mpsc,
};

pub struct Plugin {
    child: Child,
    controls: Option<String>,
    /// What it answers. Without a list it answers everything.
    methods: Option<Vec<String>>,
    rx: mpsc::Receiver<String>,
}
impl Drop for Plugin {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}
impl Plugin {
    pub fn start(c: &Config) -> Result<Option<Self>> {
        // Also support installations using the original inline program.
        let mut programs = c
            .settings
            .get("provider")
            .into_iter()
            .chain(items(&c.settings["extensions"]))
            .filter(|v| v["program"].is_string());
        let Some(program) = programs.next() else {
            return Ok(None);
        };
        ensure!(
            programs.next().is_none(),
            "only one local provider supported"
        );
        Ok(Some(Self::spawn(c, program)?))
    }
    fn spawn(c: &Config, program: &V) -> Result<Self> {
        let mut child = Command::new(s(&program["program"]))
            .args(items(&program["args"]).iter().map(s))
            .env("MODORI_HUB_DB", &c.db)
            .env("MODORI_HUB_DEV_BYPASS", if c.dev { "1" } else { "0" })
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()?;
        let reader = BufReader::new(child.stdout.take().unwrap());
        let (tx, rx) = mpsc::sync_channel(1);
        std::thread::spawn(move || {
            for line in reader.lines().map_while(Result::ok) {
                if tx.send(line).is_err() {
                    break;
                }
            }
        });
        let mut plugin = Self {
            child,
            rx,
            controls: None,
            methods: None,
        };
        let init = plugin.call("init", json!({}))?;
        if !c.dev && flag(&init["controls"]) {
            plugin.controls = Some(s(&program["id"]).to_owned());
        }
        plugin.methods = init["methods"]
            .as_array()
            .map(|list| list.iter().map(|v| s(v).to_owned()).collect());
        Ok(plugin)
    }
    fn call(&mut self, method: &str, params: V) -> Result<V> {
        let input = self.child.stdin.as_mut().unwrap();
        writeln!(input, "{}", json!({"method":method,"params":params}))?;
        input.flush()?;
        let line = self.rx.recv_timeout(Duration::from_secs(30)).map_err(|_| {
            let _ = self.child.kill();
            fail(503, "extension unavailable")
        })?;
        let mut result: V = serde_json::from_str(&line)?;
        if result.get("status").is_some() {
            return Err(fail(n(&result["status"]) as u16, s(&result["error"])));
        }
        Ok(result["result"].take())
    }
}
impl Store {
    /// Whether the local provider answers this. An extension file that stands for
    /// one of its extensions answers with files instead.
    pub(super) fn provided(&self, method: &str) -> bool {
        let Some(plugin) = &self.plugin else {
            return false;
        };
        let extension = match method {
            "tasks" | "sessions" => "tasks",
            "usage" => "usage",
            "schedules" | "memories" | "memory" | "commands" => "library",
            "watchers" | "updateWatcher" => "watchers",
            _ => "",
        };
        !self.has_file(extension)
            && plugin
                .methods
                .as_ref()
                .is_none_or(|list| list.iter().any(|m| m == method))
    }
    pub fn rpc(&mut self, method: &str, mut p: V) -> Result<V> {
        if self.provided(method) {
            if matches!(method, "refresh" | "tick") {
                // It leaves these channels alone.
                p = json!({"files":self.files.entries.iter().flat_map(|e| {
                    std::iter::once(&e.id).chain(e.channels.iter().map(|c| &c.id))
                }).collect::<Vec<_>>()});
            }
            return self.plugin.as_mut().unwrap().call(method, p);
        }
        Ok(match method {
            "tasks" => self.file_tasks(),
            "requests" | "refresh" => json!([]),
            "tick" | "notify" => json!({}),
            "usage" if let Some(usage) = self.file_usage() => usage,
            "usage" => {
                json!({"at":null,"stale":true,"five":{"pct":null,"resetsAt":null},"week":{"pct":null,"resetsAt":null}})
            }
            "sessions" => self.file_sessions()?,
            "push" => json!({"enabled":false}),
            "devices" | "enqueue" => return Err(fail(403, "bridge disabled")),
            _ => return Err(fail(404, "not found")),
        })
    }
    pub(super) fn controls_provider(&self) -> Option<&str> {
        self.plugin.as_ref()?.controls.as_deref()
    }
    pub fn watchers(&mut self) -> Result<V> {
        let own = self.files_active() && self.has_programs();
        let provider = self.controls_provider().is_some() && self.provided("watchers");
        check(own || provider, 404)?;
        let mut list = if own {
            self.program_list()?
        } else {
            json!({"items":[]})
        };
        if provider {
            // One that has moved to a file is listed once.
            let rows = list["items"].as_array_mut().unwrap();
            let mut all = items(&self.rpc("watchers", V::Null)?["items"]).to_vec();
            all.retain(|w| !rows.iter().any(|r| r["id"] == w["id"]));
            rows.splice(0..0, all);
        }
        Ok(list)
    }
    pub fn control(&mut self, target: &str, body: V) -> Result<V> {
        if target == "extensions" {
            let change: modori_protocol::ExtensionChange =
                serde_json::from_value(body).map_err(|_| fail(400, "invalid control"))?;
            self.change_extension(change)?;
            self.change("navigation", "chat.updated")?;
            return Ok(json!({"ok":true}));
        }
        let own = self.files_active() && self.has_programs();
        let provider = self.controls_provider().is_some() && self.provided("updateWatcher");
        check(own || provider, 404)?;
        if !body["id"].is_string()
            || body.as_object().map(|m| m.len()) != Some(2)
            || !(body["enabled"].is_boolean() || body["run"] == true)
        {
            return Err(fail(400, "invalid control"));
        }
        if own && (!provider || self.is_program(&body["id"])) {
            return self.switch_program(&body);
        }
        self.rpc("updateWatcher", body)
    }
    pub fn refresh(&mut self) -> Result<()> {
        self.services = self.rpc("refresh", V::Null)?;
        let mut next = vec![];
        for t in items(&self.rpc("tasks", V::Null)?) {
            next.push(("task", t["id"].clone(), json!({"state":t["state"],"needsInput":t["needsInput"],"check":t["check"]["state"],"title":t["title"]})))
        }
        for r in items(&self.rpc("requests", V::Null)?) {
            next.push((
                "request",
                r["id"].clone(),
                json!({"state":r["state"],"title":r["title"]}),
            ))
        }
        for v in items(&self.services) {
            next.push((
                "service",
                v["id"].clone(),
                json!({"ok":v["ok"],"name":v["name"]}),
            ))
        }
        self.record(next)?;
        self.watch_work()
    }
    pub fn record(&self, next: Vec<(&str, V, V)>) -> Result<()> {
        self.transactionally(|| {
            let baseline = self.scalar("SELECT count(*) FROM snapshot", [])? == 0;
            let time = now();
            for (kind, id, mut data) in next {
                let key = format!("{kind}:{}", s(&id));
                let old: Option<V> = self
                    .query_row("SELECT value FROM snapshot WHERE key=?", [&key], |r| {
                        r.get(0)
                    })
                    .optional()?;
                if old.as_ref() == Some(&data) {
                    continue;
                }
                self.execute(
                    "INSERT OR REPLACE INTO snapshot VALUES(?,?)",
                    params![key, data],
                )?;
                if !baseline {
                    let suffix = if let Some(previous) = old {
                        data["previous"] = previous;
                        "changed"
                    } else {
                        "added"
                    };
                    self.execute(
                        "INSERT INTO events(at,type,subject,data) VALUES(?,?,?,?)",
                        params![time, format!("{kind}.{suffix}"), s(&id), data],
                    )?;
                }
            }
            Ok(())
        })
    }
    pub fn dashboard(&mut self, route: &[&str], q: &V) -> Result<V> {
        match route {
            ["tasks", id] => items(&self.rpc("tasks", V::Null)?)
                .iter()
                .find(|t| t["id"] == *id)
                .cloned()
                .ok_or(fail(404, "not found")),
            ["tasks"] | ["dashboard"] => {
                let mut tasks = items(&self.rpc("tasks", V::Null)?).to_vec();
                for t in &mut tasks {
                    remove(t, "runIn checks activity")
                }
                if route[0] == "tasks" {
                    if let Some(state) = q.get("state") {
                        if !matches!(s(state), "active" | "later" | "done") {
                            return Err(fail(400, "state must be active, later or done"));
                        }
                        tasks.retain(|t| &t["state"] == state)
                    }
                    return Ok(json!({"tasks":tasks}));
                }
                let needs = tasks
                    .iter()
                    .filter(|t| flag(&t["needsInput"]))
                    .collect::<Vec<_>>();
                let count = |state: &str| tasks.iter().filter(|t| t["state"] == state).count();
                let active = tasks
                    .iter()
                    .filter(|t| t["state"] == "active" && !flag(&t["needsInput"]))
                    .take(3)
                    .collect::<Vec<_>>();
                let queued = items(&self.rpc("requests", V::Null)?)
                    .iter()
                    .filter(|r| r["state"] == "queued")
                    .count();
                let usage = self.rpc("usage", V::Null)?;
                let attention = if self.lists_work() {
                    self.attention(&tasks)?
                } else {
                    needs.len()
                };
                Ok(
                    json!({"generatedAt":now(),"needsInput":needs,"active":active,"counts":{"active":count("active"),"later":count("later"),"done":count("done"),"needsInput":attention,"queuedRequests":queued},"usage":usage,"services":self.services}),
                )
            }
            ["commands" | "engine"] if self.c.dev => Err(fail(404, "not found")),
            ["commands" | "engine"] if self.provided(route[0]) => self.rpc(route[0], V::Null),
            ["commands"] => {
                let mut commands = self.file_commands();
                for extension in &self.c.extensions {
                    if extensions::inactive(extension) {
                        continue;
                    }
                    for name in items(&extension["commands"]).iter().filter_map(V::as_str) {
                        let name = name.trim_start_matches('/');
                        if commands.iter().any(|c| c["command"] == format!("/{name}")) {
                            continue;
                        }
                        let about = self.command_named(name).map_or("", |c| &c.description);
                        commands.push(json!({"group":extension["id"],"command":format!("/{name}"),
                            "label":name,"description":about,"action":"compose","insert":format!("/{name} ")}));
                    }
                }
                Ok(json!({"commands":commands}))
            }
            ["engine"] => Ok(json!({"provider":self.c.engine(),
                "model":null,"thinking":null,"actualModel":null,"at":null})),
            ["today"] if !self.c.dev => Ok(match self.file_today() {
                V::Null => json!({"events":[],"notices":[]}),
                today => today,
            }),
            ["requests"] => Ok(json!({"requests":self.rpc("requests",V::Null)?})),
            ["push"] if self.c.dev => Ok(json!({"enabled":false})),
            ["push"] => self.push_info(),
            ["schedules" | "memories" | "memory"] if self.builtin_library() => {
                self.library(route[0], q)
            }
            #[cfg(unix)]
            ["schedules"] if !self.c.dev && envvar("MODORI_SUPERVISOR").is_some() => {
                self.rpc("schedules", json!({"jobs":supervisor::schedules()?}))
            }
            ["usage" | "sessions" | "schedules" | "memories" | "memory"] => {
                self.rpc(route[0], q.clone())
            }
            _ => Err(fail(404, "not found")),
        }
    }
}

// This optional provider talks to T3 and can wait for a remote machine. Never
// perform that RPC while holding the chat database mutex. Restart a failed
// worker on the next read, without replaying requests or starting an engine.
#[derive(Default, Clone)]
pub(super) struct Activity(Arc<Mutex<Option<Plugin>>>);
impl Hub {
    pub fn direct_activity(&self) -> bool {
        !self.c.dev
            && self.c.settings["activityProvider"]["program"].is_string()
            && envvar("MODORI_HOME").is_some()
            && envvar("MODORI_T3_DIRECT").as_deref() == Some("1")
    }
    pub async fn activity(&self, method: &'static str) -> Result<V> {
        let worker = self.run(|st| Ok(st.activity.clone())).await?;
        let config = self.c.clone();
        tokio::task::spawn_blocking(move || {
            let mut guard = worker
                .0
                .lock()
                .map_err(|_| anyhow!("activity unavailable"))?;
            if guard.is_none() {
                *guard = Some(Plugin::spawn(
                    &config,
                    &config.settings["activityProvider"],
                )?);
            }
            let result = guard.as_mut().unwrap().call(method, V::Null);
            if result.is_err() && guard.as_mut().unwrap().child.try_wait()?.is_some() {
                *guard = None;
            }
            result
        })
        .await?
        .map_err(|_| fail(503, "sessions unavailable"))
    }
}
