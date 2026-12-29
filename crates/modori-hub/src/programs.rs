//! Programs an extension keeps running.
//!
//! The code is in `programs/<id>/` of the working folder and runs there as the
//! hub's user. Turning off the extension or its switch stops them.
use super::*;
use files::{Deliver, Program, Secret};
use sha2::{Digest, Sha256};
use std::collections::{HashMap, VecDeque};
use std::process::Stdio;
use tokio::{
    io::{AsyncBufReadExt, AsyncRead, AsyncWriteExt, BufReader},
    process::Command,
    time::{Instant, sleep, timeout},
};

const LINE: usize = 40 * 1024;
const LINES: usize = 50;
const BUFFER: usize = 48 * 1024;
const WAKES: usize = 30;
/// How long a program that is turned off runs when the owner asks for one run.
const ONCE: Duration = Duration::from_secs(30);
const HOUR: Duration = Duration::from_secs(3600);
/// Waits before a program that keeps running is started again. After the last
/// one it stays off until it is changed or turned on again.
const RETRY: [u64; 3] = if cfg!(test) { [0, 0, 0] } else { [5, 30, 120] };
const HEALTHY: Duration = Duration::from_secs(600);
const RUN_LIMIT: Duration = Duration::from_secs(600);
const CODE: &[&str] = &[
    "py", "js", "mjs", "cjs", "ts", "sh", "rb", "pl", "php", "lua", "swift", "go", "rs", "ps1",
    "bat", "cmd",
];

pub(super) fn validate(p: &Program) -> Result<(), String> {
    let Some(program) = p.run.first() else {
        return Err("program.run이 비어 있음".into());
    };
    if p.run.len() > 40
        || p.run.iter().any(|a| a.len() > 4096 || a.contains('\0'))
        || program.trim().is_empty()
    {
        return Err("program.run은 [\"python3\",\"main.py\"] 형식".into());
    }
    if p.every.is_some_and(|m| !(1..=10080).contains(&m)) {
        return Err("program.every는 1~10080분".into());
    }
    if p.gather.is_some_and(|m| m > 1440) {
        return Err("program.gather는 0~1440분".into());
    }
    if p.limit.is_some_and(|n| !(1..=1000).contains(&n)) {
        return Err("program.limit은 한 시간에 1~1000번".into());
    }
    if p.live
        .as_deref()
        .is_some_and(|v| v != "tasks" || p.every.is_some())
    {
        return Err("program.live는 every 없이 계속 도는 프로그램의 \"tasks\"만".into());
    }
    if p.room.as_ref().is_some_and(|r| !valid_id(r)) {
        return Err("program.room이 잘못됨".into());
    }
    if p.prompt.as_ref().is_some_and(|t| t.len() > 16384) {
        return Err("program.prompt가 너무 김".into());
    }
    if p.every.is_some() && p.deliver == Deliver::Talk {
        return Err("deliver가 talk이면 every를 쓸 수 없음".into());
    }
    secrets_ok(&p.secrets)
}
pub(super) fn secrets_ok(secrets: &[Secret]) -> Result<(), String> {
    if !secrets.is_empty() {
        input::form(&secret_form("x", "x", secrets)).map_err(|_| {
            "secrets는 name(영문 소문자로 시작, 20자)과 label(45자)을 가진 10개 이하의 목록"
                .to_owned()
        })?;
    }
    Ok(())
}
fn secret_form(id: &str, name: &str, secrets: &[Secret]) -> V {
    json!({"key":key(id),"title":format!("**{name}** 확장에 필요한 값을 넣어 주세요. 이 컴퓨터의 비밀 파일에만 저장하고 대화에는 남기지 않아요."),
        "fields":secrets.iter().map(|x| json!({"name":x.name,"label":x.label,"type":"secret"})).collect::<Vec<_>>()})
}
fn key(id: &str) -> String {
    format!("program.{id}")
}
/// Forms with such a key belong to the hub. The engine may not send or answer one.
pub(super) fn reserved(body: &V) -> bool {
    s(&body["key"]).starts_with("program.")
}
/// Whether something from outside the hub carries a key that the hub acts on by
/// itself. The owner would press a button that does something else than it says.
pub(super) fn forged(body: &V) -> bool {
    let own = |v: &V| {
        ["program.", "modori-hub-", room::PERMISSION]
            .iter()
            .any(|k| s(&v["key"]).starts_with(k))
    };
    own(body) || items(&body["blocks"]).iter().any(own)
}

#[derive(Default)]
pub(super) struct Status {
    /// Also true while a program with `every` waits for its next run.
    running: bool,
    last: Option<String>,
    error: Option<String>,
    run: bool,
    /// Running one time although it is turned off.
    once: bool,
    wakes: VecDeque<Instant>,
    sent: i64,
    /// Lines on their way to the program, such as answers.
    pub outbox: Vec<V>,
    viewed: Option<Instant>,
}
#[derive(Clone)]
struct Plan {
    id: String,
    name: String,
    hash: String,
    dir: PathBuf,
    program: Program,
    room: String,
    secrets: Option<PathBuf>,
    once: bool,
}

/// Changes when the code or the way it is started changes. Files the program
/// writes itself do not count.
fn fingerprint(dir: &Path, p: &Program) -> (String, Duration) {
    fn walk(dir: &Path, depth: usize, out: &mut Vec<PathBuf>) {
        for e in fs::read_dir(dir).into_iter().flatten().flatten() {
            let (path, name) = (e.path(), e.file_name().to_string_lossy().into_owned());
            if name.starts_with('.')
                || matches!(name.as_str(), "__pycache__" | "node_modules" | "venv")
                || out.len() >= 2000
            {
                continue;
            }
            match e.file_type() {
                Ok(t) if t.is_dir() && depth < 6 => walk(&path, depth + 1, out),
                Ok(t) if t.is_file() => {
                    if path
                        .extension()
                        .is_some_and(|x| CODE.iter().any(|c| x.eq_ignore_ascii_case(c)))
                    {
                        out.push(path)
                    }
                }
                _ => (),
            }
        }
    }
    let mut files = vec![];
    walk(dir, 0, &mut files);
    files.sort();
    let mut hash = Sha256::new();
    hash.update(format!("{p:?}"));
    let mut age = HOUR;
    for f in files {
        let Ok(m) = f.metadata() else { continue };
        let time = m.modified().ok();
        hash.update(format!("{}|{}|{time:?}", f.display(), m.len()));
        if let Some(t) = time {
            age = age.min(t.elapsed().unwrap_or(HOUR));
        }
    }
    (format!("{:x}", hash.finalize()), age)
}

impl Store {
    fn secrets_file(&self, id: &str) -> PathBuf {
        self.secrets_dir().join(format!("{}.json", key(id)))
    }
    fn set_error(&mut self, id: &str, text: Option<&str>) {
        self.programs.entry(id.into()).or_default().error = text.map(str::to_owned)
    }
    fn switched_on(&self, id: &str, p: &Program, prefs: &V) -> bool {
        prefs[key_pref(id)].as_bool().unwrap_or(p.enabled)
    }
    /// What should run now. Everything else is stopped.
    fn plans(&mut self) -> Result<Vec<Plan>> {
        if !self.files_active() {
            return Ok(vec![]);
        }
        let prefs = self.preferences()?;
        let entries: Vec<_> = self
            .files
            .entries
            .iter()
            .flat_map(|e| {
                e.programs.iter().map(|(id, name, p)| {
                    (
                        id.clone(),
                        e.id.clone(),
                        name.clone(),
                        p.clone(),
                        e.channels.first().map(|c| c.id.clone()),
                    )
                })
            })
            .collect();
        self.programs
            .retain(|id, _| entries.iter().any(|e| e.0 == *id));
        let mut plans = vec![];
        for (id, extension, name, program, first) in entries {
            let off = self
                .c
                .extensions
                .iter()
                .find(|e| e["id"] == extension)
                .is_none_or(extensions::inactive);
            let on = self.switched_on(&id, &program, &prefs);
            let once = !on && self.programs.get(&id).is_some_and(|x| x.run || x.once);
            if off || !on && !once {
                if !on {
                    self.set_error(&id, None)
                }
                let x = self.programs.entry(id).or_default();
                x.run = false;
                continue;
            }
            let dir = self.c.workspace().join("programs").join(&extension);
            if !dir.is_dir() {
                self.set_error(&id, Some("programs 폴더에 코드가 없어요"));
                continue;
            }
            let (hash, age) = fingerprint(&dir, &program);
            let stopped = self.state(&format!("stopped:{id}"))?;
            if stopped["hash"] == hash {
                self.set_error(&id, stopped["error"].as_str());
                continue;
            }
            if !stopped.is_null() {
                self.set_state(&format!("stopped:{id}"), V::Null)?
            }
            let secrets = if program.secrets.is_empty() {
                None
            } else {
                let file = self.secrets_file(&id);
                let saved = read_json(&file).unwrap_or_default();
                if program
                    .secrets
                    .iter()
                    .any(|x| s(&saved[&x.name]).is_empty())
                {
                    self.ask_secrets(&id, &name, &program.secrets)?;
                    self.set_error(&id, Some("필요한 값을 채팅에서 넣어 주세요"));
                    continue;
                }
                Some(file)
            };
            let room = program.room.clone().or(first).unwrap_or("chat".into());
            let open = self.scalar(
                "SELECT count(*) FROM rooms WHERE id=? AND id NOT IN (SELECT id FROM hidden_rooms)",
                [&room],
            )? != 0;
            // Half-written code is left alone until it has been still for a moment.
            if age < Duration::from_secs(2) {
                continue;
            }
            plans.push(Plan {
                id,
                name,
                hash,
                dir,
                program,
                room: if open { room } else { "chat".into() },
                secrets,
                once,
            })
        }
        Ok(plans)
    }
    fn ask_secrets(&mut self, id: &str, name: &str, secrets: &[Secret]) -> Result<()> {
        let state = format!("asked:{id}");
        let names = json!(secrets.iter().map(|x| &x.name).collect::<Vec<_>>());
        let asked = self.state(&state)?;
        if asked["names"] == names {
            let open = self.rows(
                "SELECT data FROM messages WHERE id=? AND coalesce(json_extract(data,'$.closed'),0)=0",
                [s(&asked["message"])],
            )?;
            if !open.is_empty() {
                return Ok(());
            }
        }
        let sent = self.command(
            true,
            "chat",
            "form",
            &secret_form(id, name, secrets),
            vec![],
        )?;
        self.set_state(&state, json!({"names":names,"message":sent["id"]}))
    }
    /// The file with what a tool needs. Nothing while the owner has yet to fill it in.
    pub(super) fn tool_secrets(
        &mut self,
        id: &str,
        name: &str,
        secrets: &[Secret],
    ) -> Result<Option<PathBuf>> {
        let file = self.secrets_file(id);
        let saved = read_json(&file).unwrap_or_default();
        if secrets.iter().any(|x| s(&saved[&x.name]).is_empty()) {
            self.ask_secrets(id, name, secrets)?;
            return Ok(None);
        }
        Ok(Some(file))
    }
    pub(super) fn drop_secrets(&self, id: &str) {
        let _ = fs::remove_file(self.secrets_file(id));
    }
    /// The program says that a saved value no longer works.
    pub(super) fn expire_secrets(&mut self, id: &str) -> Result<()> {
        self.drop_secrets(id);
        self.set_state(&format!("asked:{id}"), V::Null)
    }
    pub(super) fn has_programs(&self) -> bool {
        self.files
            .entries
            .iter()
            .any(|e| e.programs.iter().any(|(_, _, p)| p.listed))
    }
    /// The app shows the row id in its question, so it is the name when possible.
    fn program_rows(&self) -> Vec<(String, &str, &(String, String, Program))> {
        let list: Vec<_> = self
            .files
            .entries
            .iter()
            .flat_map(|e| e.programs.iter().map(|p| (e.id.as_str(), p)))
            .filter(|(_, p)| p.2.listed)
            .collect();
        list.iter()
            .map(|(extension, p)| {
                let alone = list.iter().filter(|(_, x)| x.1 == p.1).count() == 1;
                (
                    if alone { p.1.clone() } else { p.0.clone() },
                    *extension,
                    *p,
                )
            })
            .collect()
    }
    pub(super) fn is_program(&self, row: &V) -> bool {
        self.program_rows().iter().any(|(name, _, _)| row == name)
    }
    /// Tells the program that fills an app screen that the owner is looking at it.
    pub(super) fn ask_live(&mut self, screen: &str) -> bool {
        let id = self
            .files
            .entries
            .iter()
            .flat_map(|e| &e.programs)
            .find(|(_, _, p)| p.live.as_deref() == Some(screen))
            .map(|(id, _, _)| id.clone());
        let Some(id) = id else { return false };
        let st = self.programs.entry(id).or_default();
        if !st.running {
            return false;
        }
        if st
            .viewed
            .is_none_or(|t| t.elapsed() >= Duration::from_millis(1500))
        {
            st.viewed = Some(Instant::now());
            st.outbox.push(json!({"view":screen}));
        }
        true
    }
    pub(super) fn program_list(&self) -> Result<V> {
        let prefs = self.preferences()?;
        let rows: Vec<_> = self
            .program_rows()
            .into_iter()
            .map(|(row, extension, (id, name, p))| {
                let st = self.programs.get(id);
                let last = match st.and_then(|x| x.last.as_ref()) {
                    Some(at) => json!(at),
                    None => self.state(&format!("last:{id}"))?,
                };
                Ok(json!({"id":row,"name":name,"extensionId":extension,"enabled":self.switched_on(id,p,&prefs),
                    "running":st.is_some_and(|x| x.running),"pending":st.is_some_and(|x| x.run),
                    "lastEventAt":last,"error":st.and_then(|x| x.error.clone())}))
            })
            .collect::<Result<_>>()?;
        Ok(json!({"items":rows}))
    }
    pub(super) fn switch_program(&mut self, body: &V) -> Result<V> {
        let id = self
            .program_rows()
            .into_iter()
            .find(|(row, _, _)| body["id"] == *row)
            .map(|(_, _, p)| p.0.clone())
            .ok_or_else(|| fail(404, "not found"))?;
        if let Some(on) = body["enabled"].as_bool() {
            let mut prefs = self.preferences()?;
            prefs[key_pref(&id)] = json!(on);
            self.save_preferences(&prefs)?;
        } else {
            self.programs.entry(id.clone()).or_default().run = true;
        }
        // Turning it on, or asking for a run, gives a failed program another chance.
        self.set_state(&format!("stopped:{id}"), V::Null)?;
        self.set_error(&id, None);
        Ok(json!({"ok":true}))
    }
    fn give_up(&mut self, plan: &Plan, why: &str) -> Result<()> {
        self.set_state(
            &format!("stopped:{}", plan.id),
            json!({"hash":plan.hash,"error":format!("계속 실패해서 멈췄어요: {why}")}),
        )?;
        let text = format!(
            "⚠️ **{}** 프로그램이 계속 실패해서 멈췄어요. 저절로 다시 켜지 않아요.\n\n마지막 오류: {why}\n\n\"{} 고쳐 줘\"라고 하시면 기록을 보고 고칠게요.",
            plan.name, plan.name
        );
        self.command(true, "chat", "send", &json!({"text":text}), vec![])?;
        Ok(())
    }
    /// The time of its last news, which the app shows after a restart too.
    fn seen(&mut self, id: &str) -> Result<()> {
        let at = now();
        self.set_state(&format!("last:{id}"), json!(at))?;
        self.programs.entry(id.into()).or_default().last = Some(at);
        Ok(())
    }
    /// Sends what has been gathered, unless the assistant has enough to do.
    fn release(&mut self, plan: &Plan, text: &[String], omitted: usize) -> Result<bool> {
        let p = &plan.program;
        let joined = text.join("\n");
        match p.deliver {
            Deliver::None => (),
            Deliver::Post => {
                self.command(true, &plan.room, "send", &json!({"text":joined}), vec![])?;
            }
            Deliver::Assistant | Deliver::Talk => {
                // An engine outside the hub keeps its own place in the list.
                let sent = self.programs.get(&plan.id).map_or(0, |p| p.sent);
                let busy =
                    !engine::external(&self.c) && engine::finished(&self.c, sent) == Some(false);
                let st = self.programs.entry(plan.id.clone()).or_default();
                while st.wakes.front().is_some_and(|t| t.elapsed() > HOUR) {
                    st.wakes.pop_front();
                }
                if st.wakes.len() >= p.limit.unwrap_or(WAKES) || busy {
                    return Ok(false);
                }
                st.wakes.push_back(Instant::now());
                let talk = p.deliver == Deliver::Talk;
                if talk {
                    self.command(
                        true,
                        &plan.room,
                        "send",
                        &json!({"text":joined,"author":plan.room}),
                        vec![],
                    )?;
                }
                let mut event = json!({"kind":"program","extensionId":plan.id,"name":plan.name,"channelId":plan.room,
                    "timestamp":now(),"text":p.prompt.as_deref().unwrap_or(if talk {"상대방의 말에 답한다."} else {"새 소식을 짧게 알려 준다."}),
                    "lines":text,"wake":true});
                if omitted > 0 {
                    event["omitted"] = json!(omitted)
                }
                if talk {
                    event["reply"] = json!(true)
                }
                self.emit("engine", event)?;
                let sent = self.scalar(
                    "SELECT max(seq) FROM deliveries WHERE audience='engine'",
                    [],
                )?;
                self.programs.entry(plan.id.clone()).or_default().sent = sent;
            }
        }
        self.seen(&plan.id)?;
        Ok(true)
    }
}
fn key_pref(id: &str) -> String {
    format!("program:{id}")
}

pub(super) fn start(h: Hub) {
    tokio::spawn(async move {
        struct Live {
            hash: String,
            task: tokio::task::JoinHandle<()>,
            stop: tokio::sync::watch::Sender<bool>,
        }
        let mut live: HashMap<String, Live> = HashMap::new();
        let mut wake = h.wake.subscribe();
        loop {
            let plans = match h.run(|st| st.plans()).await {
                Ok(plans) => plans,
                Err(_) => {
                    eprintln!("cannot read the programs of extensions");
                    sleep(Duration::from_secs(5)).await;
                    continue;
                }
            };
            for id in live.keys().cloned().collect::<Vec<_>>() {
                let wanted = plans.iter().any(|p| {
                    p.id == id && format!("{}{}{}", p.hash, p.room, p.once) == live[&id].hash
                });
                if !wanted || live[&id].task.is_finished() {
                    let old = live.remove(&id).unwrap();
                    let _ = old.stop.send(true);
                    let _ = timeout(Duration::from_secs(12), old.task).await;
                }
            }
            // New code starts after the assistant has finished writing it.
            if h.running.load(std::sync::atomic::Ordering::Relaxed) == 0 {
                for plan in plans {
                    if !live.contains_key(&plan.id) {
                        let (stop, rx) = tokio::sync::watch::channel(false);
                        live.insert(
                            plan.id.clone(),
                            Live {
                                hash: format!("{}{}{}", plan.hash, plan.room, plan.once),
                                task: tokio::spawn(supervise(h.clone(), plan, rx)),
                                stop,
                            },
                        );
                    }
                }
            }
            sleep(Duration::from_millis(500)).await;
            let _ = timeout(Duration::from_secs(3), wake.changed()).await;
        }
    });
}
async fn take_run(h: &Hub, id: &str) -> bool {
    let id = id.to_owned();
    h.run(move |st| Ok(std::mem::take(&mut st.programs.entry(id).or_default().run)))
        .await
        .unwrap_or_default()
}
async fn note(h: &Hub, plan: &Plan, running: bool, error: Option<String>) {
    let id = plan.id.clone();
    let _ = h
        .run(move |st| {
            let x = st.programs.entry(id).or_default();
            x.running = running;
            x.error = error;
            Ok(())
        })
        .await;
}
async fn supervise(h: Hub, plan: Plan, mut stop: tokio::sync::watch::Receiver<bool>) {
    let log = Log::new(&h.c, &plan);
    let mut failures = 0;
    if plan.once {
        let once = |on: bool| {
            let id = plan.id.clone();
            h.run(move |st| {
                let x = st.programs.entry(id).or_default();
                (x.run, x.once) = (false, on);
                Ok(())
            })
        };
        let _ = once(true).await;
        note(&h, &plan, true, None).await;
        let why = match run(&h, &plan, &log, &mut stop).await {
            End::Exited(why) => why,
            _ => None,
        };
        let _ = once(false).await;
        return note(&h, &plan, false, why).await;
    }
    let ran = format!("ran:{}", plan.id);
    loop {
        if let Some(minutes) = plan.program.every {
            let (key, id, bad) = (ran.clone(), plan.id.clone(), failures > 0);
            let last = h
                .run(move |st| {
                    let x = st.programs.entry(id).or_default();
                    x.running = true;
                    if !bad {
                        x.error = None
                    }
                    st.state(&key)
                })
                .await
                .unwrap_or_default();
            let due = n(&last) + minutes as i64 * 60_000;
            while ms() < due && !take_run(&h, &plan.id).await {
                tokio::select! {
                    _ = stop.changed() => return note(&h, &plan, false, None).await,
                    _ = sleep(Duration::from_secs(1)) => (),
                }
            }
            let key = ran.clone();
            let _ = h.run(move |st| st.set_state(&key, json!(ms()))).await;
        }
        take_run(&h, &plan.id).await;
        note(&h, &plan, true, None).await;
        let begun = Instant::now();
        let end = run(&h, &plan, &log, &mut stop).await;
        let why = match end {
            End::Stopped => {
                note(&h, &plan, false, None).await;
                return;
            }
            End::Again => {
                failures = 0;
                continue;
            }
            End::Exited(None) if plan.program.every.is_some() => {
                failures = 0;
                let id = plan.id.clone();
                let _ = h.run(move |st| st.seen(&id)).await;
                continue;
            }
            End::Exited(None) => "프로그램이 스스로 끝났어요".to_owned(),
            End::Exited(Some(why)) => why,
        };
        log.line("hub", &why);
        if begun.elapsed() > HEALTHY {
            failures = 0
        }
        failures += 1;
        let limit = if plan.program.every.is_some() {
            RETRY.len()
        } else {
            RETRY.len() + 1
        };
        note(&h, &plan, false, Some(why.clone())).await;
        if failures >= limit {
            let end = plan.clone();
            let _ = h.run(move |st| st.give_up(&end, &why)).await;
            h.notify();
            return;
        }
        if plan.program.every.is_none() {
            tokio::select! {
                _ = stop.changed() => return,
                _ = sleep(Duration::from_secs(RETRY[failures - 1])) => (),
            }
        }
    }
}
enum End {
    Stopped,
    /// The owner asked for a run while it was running.
    Again,
    Exited(Option<String>),
}
/// The values that may appear nowhere.
pub(super) fn hidden(file: &Path) -> Vec<String> {
    read_json(file)
        .ok()
        .and_then(|v| {
            Some(
                v.as_object()?
                    .values()
                    .filter_map(V::as_str)
                    .filter(|v| v.len() >= 4)
                    .map(str::to_owned)
                    .collect(),
            )
        })
        .unwrap_or_default()
}
struct Log {
    path: PathBuf,
    hidden: Vec<String>,
}
impl Log {
    fn new(c: &Config, plan: &Plan) -> Self {
        let hidden = plan.secrets.as_deref().map(hidden).unwrap_or_default();
        let dir = c.workspace().join("logs");
        let _ = fs::create_dir_all(&dir);
        Self {
            path: dir.join(format!("{}.log", plan.id)),
            hidden,
        }
    }
    fn clean(&self, text: &str) -> String {
        self.hidden
            .iter()
            .fold(text.to_owned(), |t, v| t.replace(v, "•••"))
    }
    fn line(&self, kind: &str, text: &str) {
        use std::io::Write;
        if self.path.metadata().is_ok_and(|m| m.len() > 512 * 1024) {
            let _ = fs::rename(&self.path, self.path.with_extension("old.log"));
        }
        if let Ok(mut f) = fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(&self.path)
        {
            let _ = writeln!(
                f,
                "{} {kind}: {}",
                chrono::Local::now().format("%m-%d %H:%M:%S"),
                self.clean(text)
            );
        }
    }
}
/// One line of at most `LINE` bytes. The rest of a longer one is dropped. What
/// has been read of an unfinished line stays in `out` when this is cancelled.
async fn read_line(r: &mut BufReader<impl AsyncRead + Unpin>, out: &mut Vec<u8>) -> Option<String> {
    loop {
        let chunk = r.fill_buf().await.ok()?;
        if chunk.is_empty() {
            let rest = std::mem::take(out);
            return (!rest.is_empty()).then(|| String::from_utf8_lossy(&rest).into_owned());
        }
        let end = chunk.iter().position(|b| *b == b'\n');
        let part = &chunk[..end.unwrap_or(chunk.len())];
        let room = LINE.saturating_sub(out.len());
        out.extend_from_slice(&part[..part.len().min(room)]);
        let used = end.map_or(chunk.len(), |i| i + 1);
        r.consume(used);
        if end.is_some() {
            let line = std::mem::take(out);
            return Some(String::from_utf8_lossy(&line).trim().to_owned());
        }
    }
}
fn command(h: &Hub, plan: &Plan) -> Result<Command> {
    let mut p = launch(h, &plan.dir, &plan.program.run, plan.secrets.as_deref())?;
    if plan.once {
        p.env("MODORI_RUN_ONCE", "1");
    }
    Ok(p)
}
/// A program of an extension, behind the guard and without anything of the hub.
pub(super) fn launch(
    h: &Hub,
    dir: &Path,
    run: &[String],
    secrets: Option<&Path>,
) -> Result<Command> {
    let guard = envvar("MODORI_PROGRAM_GUARD").map_or_else(env::current_exe, |p| Ok(p.into()))?;
    let name = &run[0];
    let program = if name.contains(['/', '\\']) {
        dir.join(name)
    } else {
        engine::executable(name)
            .ok_or_else(|| anyhow!("`{name}`이(가) 이 컴퓨터에 설치되어 있지 않아요"))?
    };
    let mut p = Command::new(guard);
    p.arg("program-guard")
        .arg(program)
        .args(&run[1..])
        .current_dir(dir)
        .env_clear();
    // Nothing of the hub's own settings, sockets and tokens is passed on.
    for k in [
        "HOME", "USER", "LOGNAME", "LANG", "LC_ALL", "TZ", "TMPDIR", "SHELL",
    ] {
        if let Some(v) = env::var_os(k) {
            p.env(k, v);
        }
    }
    p.env("PATH", engine::tool_path(&h.c))
        .env("PYTHONUNBUFFERED", "1")
        .env("PYTHONDONTWRITEBYTECODE", "1")
        .env("MODORI_WORKSPACE", h.c.workspace())
        .env("MODORI_DATA", h.c.workspace().join("data"));
    if let Some(file) = secrets {
        p.env("MODORI_SECRETS", file);
    }
    p.stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    Ok(p)
}
async fn run(
    h: &Hub,
    plan: &Plan,
    log: &Log,
    stop: &mut tokio::sync::watch::Receiver<bool>,
) -> End {
    let _ = fs::create_dir_all(h.c.workspace().join("data"));
    let mut child = match command(h, plan).and_then(|mut c| Ok(c.spawn()?)) {
        Ok(child) => child,
        Err(e) => return End::Exited(Some(e.to_string())),
    };
    log.line("hub", "시작");
    let mut input = child.stdin.take();
    let mut out = BufReader::new(child.stdout.take().unwrap());
    let mut err = BufReader::new(child.stderr.take().unwrap());
    let p = &plan.program;
    let quiet = match p.deliver {
        Deliver::Assistant => Duration::from_secs(2),
        _ => Duration::from_millis(1500),
    };
    let gap = match (p.deliver, p.gather) {
        (_, Some(m)) => Duration::from_secs(m * 60),
        (Deliver::Assistant, None) => Duration::from_secs(60),
        (Deliver::Post, None) => Duration::from_secs(3),
        _ => Duration::ZERO,
    };
    let mut buffer: VecDeque<String> = VecDeque::new();
    let (mut omitted, mut arrived, mut sent) = (0, Instant::now(), None::<Instant>);
    let (mut reading, mut errors) = (true, true);
    let (mut part, mut err_part) = (vec![], vec![]);
    let mut last = String::new();
    let mut tick = tokio::time::interval(Duration::from_millis(500));
    let limit = sleep(if plan.once && p.every.is_none() {
        ONCE
    } else if p.every.is_some() {
        RUN_LIMIT
    } else {
        Duration::from_secs(86400 * 3650)
    });
    tokio::pin!(limit);
    let mut end = None;
    while reading || errors {
        tokio::select! {
            line = read_line(&mut out, &mut part), if reading => match line {
                None => reading = false,
                Some(line) if line.is_empty() => (),
                Some(line) => {
                    let line = log.clean(&line);
                    let value: V = serde_json::from_str(&line).unwrap_or_default();
                    if value["secrets"] == "expired" {
                        log.line("out", "비밀 값 만료");
                        let id = plan.id.clone();
                        let _ = h.run(move |st| st.expire_secrets(&id)).await;
                        h.notify();
                        continue;
                    }
                    log.line("out", &line);
                    // Something is wrong, or right again, while it keeps running.
                    if let Some(error) = value.get("error").filter(|_| value.as_object().map(|m| m.len()) == Some(1)) {
                        let (id, text) = (plan.id.clone(), error.as_str().map(|t| t.chars().take(200).collect::<String>()));
                        let _ = h.run(move |st| { st.set_error(&id, text.as_deref()); Ok(()) }).await;
                        continue;
                    }
                    if p.deliver == Deliver::None {
                        let id = plan.id.clone();
                        let _ = h.run(move |st| st.seen(&id)).await;
                        continue;
                    }
                    let text = value["text"].as_str().map_or(line.clone(), str::to_owned);
                    if buffer.is_empty() { arrived = Instant::now() }
                    buffer.push_back(if p.deliver == Deliver::Assistant {line} else {text});
                    while buffer.len() > LINES || buffer.iter().map(String::len).sum::<usize>() > BUFFER {
                        buffer.pop_front();
                        omitted += 1;
                    }
                }
            },
            line = read_line(&mut err, &mut err_part), if errors => match line {
                None => errors = false,
                Some(line) => if !line.is_empty() {
                    last = log.clean(&line).chars().take(200).collect();
                    log.line("err", &line);
                }
            },
            _ = tick.tick() => {
                if !buffer.is_empty() && arrived.elapsed() >= quiet && sent.is_none_or(|t| t.elapsed() >= gap) {
                    let (lines, count, own) = (buffer.iter().cloned().collect::<Vec<_>>(), omitted, plan.clone());
                    match h.run(move |st| st.release(&own, &lines, count)).await {
                        Ok(true) => {
                            buffer.clear();
                            omitted = 0;
                            h.notify();
                            sent = Some(Instant::now());
                        }
                        Ok(false) => (),
                        Err(_) => { log.line("hub", "소식을 전달하지 못함"); buffer.clear() }
                    }
                }
                let id = plan.id.clone();
                let (replies, again) = h.run(move |st| {
                    let x = st.programs.entry(id).or_default();
                    Ok((std::mem::take(&mut x.outbox), std::mem::take(&mut x.run)))
                }).await.unwrap_or_default();
                if let Some(pipe) = input.as_mut() {
                    for reply in replies {
                        let line = format!("{reply}\n");
                        if timeout(Duration::from_secs(5), pipe.write_all(line.as_bytes())).await.is_err() {
                            log.line("hub", "답을 읽지 않음");
                        }
                    }
                }
                if again && p.every.is_none() { end = Some(End::Again); break }
            }
            _ = stop.changed() => { end = Some(End::Stopped); break }
            _ = &mut limit => {
                let late = p.every.is_some().then(|| "10분 안에 끝나지 않아 멈췄어요".into());
                end = Some(End::Exited(late));
                break
            }
        }
    }
    // The guard stops the program and everything it started when its input closes.
    drop(input);
    let status = timeout(Duration::from_secs(10), child.wait()).await;
    if status.is_err() {
        let _ = child.kill().await;
    }
    if !buffer.is_empty() && !matches!(end, Some(End::Stopped)) {
        // The assistant may be busy. What a finished run found must not be lost.
        for _ in 0..120 {
            let (lines, own) = (buffer.iter().cloned().collect::<Vec<_>>(), plan.clone());
            match h.run(move |st| st.release(&own, &lines, omitted)).await {
                Ok(false) => (),
                _ => break,
            }
            tokio::select! {
                _ = stop.changed() => break,
                _ = sleep(Duration::from_secs(5)) => (),
            }
        }
        h.notify();
    }
    log.line("hub", "끝");
    if let Some(end) = end {
        return end;
    }
    match status {
        Ok(Ok(code)) if code.success() => End::Exited(None),
        _ if !last.is_empty() => End::Exited(Some(last)),
        Ok(Ok(code)) => End::Exited(Some(format!("종료 코드 {}", code.code().unwrap_or(-1)))),
        _ => End::Exited(Some("상태를 알 수 없이 끝났어요".into())),
    }
}

/// `modori program-guard PROGRAM ARG...` stands between the hub and a program.
/// When the hub goes away, even by a crash, this input closes and the guard
/// stops the program together with everything it started.
pub(super) async fn guard(args: &[String]) -> Result<()> {
    let program = args.first().ok_or_else(|| anyhow!("invalid argument"))?;
    // A service manager that stops the hub's process group must not stop the
    // guard before it has cleaned up.
    unsafe {
        libc::setsid();
    }
    let mut p = Command::new(program);
    p.args(&args[1..]).stdin(Stdio::piped()).kill_on_drop(true);
    p.process_group(0);
    let mut child = match p.spawn() {
        Ok(child) => child,
        Err(e) => {
            eprintln!("{program}: {e}");
            std::process::exit(127);
        }
    };
    let pid = child.id();
    let group = move |signal: i32| {
        if let Some(pid) = pid {
            unsafe {
                libc::kill(-(pid as i32), signal);
            }
        }
    };
    let mut pipe = child.stdin.take();
    let mut input = BufReader::new(tokio::io::stdin());
    let code = loop {
        tokio::select! {
            status = child.wait() => break status?.code().unwrap_or(1),
            chunk = async { input.fill_buf().await.map(<[u8]>::to_vec) } => {
                let chunk = chunk.unwrap_or_default();
                if chunk.is_empty() {
                    group(15);
                    if timeout(Duration::from_secs(4), child.wait()).await.is_err() {
                        let _ = child.start_kill();
                    }
                    break 0;
                }
                input.consume(chunk.len());
                // A program that does not read its input must not hold the guard.
                if let Some(w) = pipe.as_mut()
                    && !matches!(timeout(Duration::from_secs(5), w.write_all(&chunk)).await, Ok(Ok(())))
                {
                    pipe = None
                }
            }
        }
    };
    group(9);
    std::process::exit(code)
}
