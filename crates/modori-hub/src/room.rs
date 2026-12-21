//! One worker per channel keeps the chosen AI CLI running between messages.
//! A message that arrives while it works is passed on at once, a permission it
//! needs becomes a question in the chat, and a later message continues the same
//! conversation even when the process has ended in between.
use super::capsule::{self, Capsule};
use super::engine::{self, Answer, Handover, Ledger};
use super::live::{self, Ask, Step, Wire};
use super::*;
use std::collections::VecDeque;
use tokio::{
    io::{AsyncBufReadExt, AsyncReadExt, AsyncWriteExt, BufReader},
    process::{Child, ChildStdin},
    sync::{OwnedRwLockReadGuard, OwnedSemaphorePermit, Semaphore, mpsc},
    time::{Instant, sleep, timeout},
};

/// Channels that may work at the same time.
pub const AT_ONCE: usize = 4;
/// Idle processes that may stay for the next message.
const KEPT: usize = 3;
static RUNNING: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
const PERMISSION: &str = "modori-permission-";
const YES: &str = "허락";
const NO: &str = "거절";

struct Live {
    wire: Box<dyn Wire>,
    program: String,
    name: String,
    child: Child,
    /// Nothing once it is closed, which tells the CLI to end.
    input: Option<ChildStdin>,
    lines: mpsc::UnboundedReceiver<String>,
    errors: tokio::task::JoinHandle<String>,
    session: Option<String>,
    /// The CLI has spoken the protocol. Without this it never took the request.
    spoke: bool,
    /// The model and effort it was started with.
    choice: models::Choice,
}
impl Drop for Live {
    fn drop(&mut self) {
        RUNNING.fetch_sub(1, std::sync::atomic::Ordering::Relaxed);
    }
}
/// Held while a channel works. An update of the hub waits for it.
struct Turn {
    _writes: OwnedRwLockReadGuard<()>,
    _slot: OwnedSemaphorePermit,
    count: Arc<std::sync::atomic::AtomicUsize>,
}
impl Drop for Turn {
    fn drop(&mut self) {
        self.count
            .fetch_sub(1, std::sync::atomic::Ordering::Relaxed);
    }
}
struct Work {
    _turn: Turn,
    /// Empty when the CLI resumed by itself, such as after a background command.
    events: Vec<V>,
    handover: Option<Handover>,
    /// Problems with files of the working folder that the user knows about.
    files: Vec<String>,
    asks: Vec<Waiting>,
    /// Time spent on the work itself, without waiting for the user.
    spent: Duration,
    quiet: Duration,
    replied: bool,
    capsule: Capsule,
}
impl Work {
    fn new(
        turn: Turn,
        events: Vec<V>,
        handover: Option<Handover>,
        files: Vec<String>,
        capsule: Capsule,
    ) -> Self {
        Self {
            _turn: turn,
            events,
            handover,
            files,
            asks: vec![],
            spent: Duration::ZERO,
            quiet: Duration::ZERO,
            replied: false,
            capsule,
        }
    }
}
struct Waiting {
    ask: String,
    message: String,
    text: String,
    since: Instant,
}
struct Room {
    h: Hub,
    name: String,
    ledger: Ledger,
    slots: Arc<Semaphore>,
    live: Option<Live>,
    work: Option<Work>,
    later: VecDeque<V>,
    idle: Instant,
    /// Already said that a restart cut the work short.
    told: bool,
}
pub fn start(
    h: Hub,
    name: String,
    ledger: Ledger,
    slots: Arc<Semaphore>,
) -> mpsc::UnboundedSender<V> {
    let (send, mut queue) = mpsc::unbounded_channel();
    tokio::spawn(async move {
        let mut r = Room {
            h,
            name,
            ledger,
            slots,
            live: None,
            work: None,
            later: VecDeque::new(),
            idle: Instant::now(),
            told: false,
        };
        const TICK: Duration = Duration::from_secs(1);
        let mut tick = tokio::time::interval(TICK);
        tick.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
        loop {
            if r.work.is_none()
                && let Some(event) = first(&mut r.later)
            {
                r.event(event).await;
                continue;
            }
            let live = r.live.is_some();
            tokio::select! {
                event = queue.recv() => match event {
                    Some(event) => r.event(event).await,
                    None => break,
                },
                line = next(&mut r.live) => match line {
                    Some(line) => r.line(&line).await,
                    None => r.ended().await,
                },
                _ = tick.tick(), if live => r.tick(TICK).await,
            }
        }
    });
    send
}
/// What the owner typed or pressed comes before what programs and schedules
/// sent, so a busy watcher never holds up the chat. Each keeps its own order.
fn first(later: &mut VecDeque<V>) -> Option<V> {
    let owner = later
        .iter()
        .position(|e| engine::acknowledged(e) || e["kind"] == "edit")
        .unwrap_or(0);
    later.remove(owner)
}
async fn next(live: &mut Option<Live>) -> Option<String> {
    match live {
        Some(live) => live.lines.recv().await,
        None => std::future::pending().await,
    }
}
fn minutes(c: &Config, key: &str, default: f64) -> Duration {
    let value = c.settings[key].as_f64().unwrap_or(default).clamp(0., 1440.);
    Duration::from_secs_f64(value * 60.)
}
impl Room {
    async fn event(&mut self, event: V) {
        let seq = n(&event["seq"]);
        // Every prompt carries the current profile, so its change needs no turn.
        if event["wake"] == false || event["kind"] == "profile_changed" {
            return self.ledger.finish(seq);
        }
        if s(&event["key"]).starts_with(PERMISSION) {
            // An answer in words comes back when nothing waits for it.
            match self.decision(event).await {
                Some(event) => return self.request(event).await,
                None => return,
            }
        }
        self.request(event).await
    }
    async fn request(&mut self, event: V) {
        let seq = n(&event["seq"]);
        if self.ledger.cut(seq) {
            if std::mem::replace(&mut self.told, true) {
                return self.ledger.finish(seq);
            }
            let text = "일하던 중에 허브가 다시 시작됐어요. 같은 일을 두 번 하지 않도록 멈췄어요. 어디까지 됐는지 확인한 뒤 다시 말씀해 주세요.";
            if engine::post(&self.h, &self.name, text.into())
                .await
                .is_err()
            {
                eprintln!("cannot post the interrupted work");
            }
            return self.ledger.finish(seq);
        }
        if self.work.is_none() {
            return self.begin(event).await;
        }
        // What the user says now belongs to the work. A schedule is its own task,
        // and an answer to the other side of a conversation goes there alone.
        let talk = self
            .work
            .as_ref()
            .is_some_and(|w| w.events.iter().any(|e| flag(&e["reply"])));
        let own = !engine::acknowledged(&event) && event["kind"] != "edit";
        if own || talk || self.live.is_none() {
            return self.later.push_back(event);
        }
        self.tell(event).await
    }
    /// Passes a message on to the work in progress.
    async fn tell(&mut self, event: V) {
        if self.ledger.begin(n(&event["seq"])).is_err() {
            return self.later.push_back(event);
        }
        let handover = match &self.live {
            Some(live) => Handover::new(&self.h, &live.program, &self.name, &event).await,
            None => return,
        };
        engine::received(&self.h, &event).await;
        let context = engine::context(&self.h, &event).await.unwrap_or_default();
        let text = format!(
            "The user sent this while you were working. Take it into account, and answer it in the same reply when you are still working on the earlier request. The same rules for the reply apply.{context}\nEvent: {event}"
        );
        if let Some(work) = &mut self.work {
            if let (Some(old), Ok(new)) = (&mut work.handover, handover) {
                old.mark = old.mark.max(new.mark);
            }
            work.capsule.joined(&event);
            work.events.push(event);
        }
        if let Some(live) = &mut self.live {
            let lines = live.wire.say(text);
            self.write(lines).await;
        }
    }
    async fn turn(&self) -> Option<Turn> {
        let slot = self.slots.clone().acquire_owned().await.ok()?;
        let writes = self.h.writes.clone().read_owned().await;
        let count = self.h.running.clone();
        count.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        Some(Turn {
            _writes: writes,
            _slot: slot,
            count,
        })
    }
    /// Starts a request. It waits here until the CLI can be started at all.
    async fn begin(&mut self, event: V) {
        let mut delay = 1;
        let mut reported = false;
        loop {
            let Some(turn) = self.turn().await else {
                return;
            };
            // The owner may have chosen another engine since the last request.
            let adapter = engine::adapter(&self.h.c).ok().flatten();
            // Switched to the assistant outside the hub, which reads it itself.
            if adapter.is_none() && engine::external(&self.h.c) {
                return self.ledger.finish(n(&event["seq"]));
            }
            let result = match &adapter {
                Some(a) => self.open(a.as_ref(), &event, turn).await,
                None => {
                    drop(turn);
                    Err(anyhow!("no engine"))
                }
            };
            match result {
                Ok(true) => return,
                Ok(false) => return self.ledger.finish(n(&event["seq"])),
                Err(_) => (),
            }
            // Nothing ran yet, so this request is safe to try again.
            if !std::mem::replace(&mut reported, true) {
                let name = adapter.as_ref().map_or("AI", |a| a.name());
                let text = format!(
                    "{name}을(를) 실행하지 못했어요. 허브를 설치한 컴퓨터에 깔려 있는지 확인해 주세요. 실행할 수 있게 되면 이 요청을 이어서 처리해요."
                );
                let _ = engine::post(&self.h, &self.name, text).await;
            }
            eprintln!("engine delivery {} pending", n(&event["seq"]));
            sleep(Duration::from_secs(delay)).await;
            delay = (delay * 2).min(300);
        }
    }
    /// True while the request is being worked on, false when it is finished.
    /// Err means that nothing was started.
    async fn open(&mut self, adapter: &dyn engine::Adapter, event: &V, turn: Turn) -> Result<bool> {
        let program = adapter.program();
        // Another engine, or another model or effort since it started. The
        // conversation goes on in the new process.
        if self
            .live
            .as_ref()
            .is_some_and(|l| l.program != program || l.choice != models::chosen(&self.h.c, program))
        {
            self.close(false).await;
        }
        // A custom engine, and one with no protocol for staying running.
        if !engine::handed_over(program)
            || live::wire(program, Path::new(""), Default::default()).is_none()
        {
            engine::turn(&self.h, &self.ledger, adapter, event).await?;
            return Ok(false);
        }
        ensure!(adapter.alive(), "engine unavailable");
        engine::prepare(&self.h, program);
        let handover = Handover::new(&self.h, program, &self.name, event).await?;
        let session = adapter.session(&self.h.c, &self.name)?;
        let files = engine::file_problems(&self.h).await;
        self.ask_engine(adapter, event, &handover, session).await?;
        engine::received(&self.h, event).await;
        let mut capsule = Capsule::new(&self.h, &self.name, Some(event));
        capsule.show(capsule::THINKING).await;
        self.work = Some(Work::new(
            turn,
            vec![event.clone()],
            Some(handover),
            files,
            capsule,
        ));
        Ok(true)
    }
    async fn ask_engine(
        &mut self,
        adapter: &dyn engine::Adapter,
        event: &V,
        handover: &Handover,
        session: Option<String>,
    ) -> Result<()> {
        let program = adapter.program();
        let fresh = self.live.is_none() && session.is_none();
        let mut before = engine::standing(&self.h.c, program, &self.name, fresh);
        before += &handover.text(&self.h, program, &self.name, fresh).await?;
        let prompt = engine::prompt(&self.h, true, &before, event).await?;
        let seq = n(&event["seq"]);
        self.ledger.begin(seq)?;
        let mut lines = vec![];
        if self.live.is_none() {
            match self.launch(adapter, session) {
                Ok(open) => lines = open,
                Err(err) => {
                    self.ledger.undo(seq);
                    return Err(err);
                }
            }
        }
        if let Some(live) = &mut self.live {
            lines.extend(live.wire.say(prompt));
        }
        self.write(lines).await;
        Ok(())
    }
    fn launch(&mut self, adapter: &dyn engine::Adapter, session: Option<String>) -> Result<Vec<V>> {
        let program = adapter.program();
        let choice = models::chosen(&self.h.c, program);
        let mut wire = live::wire(program, &self.h.c.workspace(), choice.clone())
            .ok_or_else(|| anyhow!("unknown engine"))?;
        let session = session.or_else(|| engine::names_its_session(program).then(uid));
        let mut command = engine::engine_command(program);
        command.args(wire.args(session.as_deref(), &self.h.c.dir.join("attachments")));
        let mut child = engine::spawn(&self.h, &self.name, command)?;
        let (Some(input), Some(out), Some(err)) =
            (child.stdin.take(), child.stdout.take(), child.stderr.take())
        else {
            anyhow::bail!("engine pipes unavailable")
        };
        let (send, lines) = mpsc::unbounded_channel();
        tokio::spawn(async move {
            let mut out = BufReader::new(out);
            let mut line = vec![];
            while out.read_until(b'\n', &mut line).await.is_ok_and(|n| n > 0) {
                if send
                    .send(String::from_utf8_lossy(&line).into_owned())
                    .is_err()
                {
                    break;
                }
                line.clear();
            }
        });
        // Read to the end so that the CLI never waits, but only keep the start.
        let errors = tokio::spawn(async move {
            let mut text = vec![];
            let mut err = err;
            let _ = (&mut err).take(64 * 1024).read_to_end(&mut text).await;
            let text = String::from_utf8_lossy(&text).into_owned();
            let _ = tokio::io::copy(&mut err, &mut tokio::io::sink()).await;
            text
        });
        let open = wire.open(session.as_deref());
        RUNNING.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        self.live = Some(Live {
            wire,
            program: program.into(),
            name: adapter.name().into(),
            child,
            input: Some(input),
            lines,
            errors,
            session,
            spoke: false,
            choice,
        });
        Ok(open)
    }
    /// A CLI that has gone closes its input. `ended` then says what happened.
    async fn write(&mut self, lines: Vec<V>) {
        if let Some(input) = self.live.as_mut().and_then(|l| l.input.as_mut()) {
            let text: String = lines.iter().map(|v| format!("{v}\n")).collect();
            let _ = timeout(Duration::from_secs(15), async {
                input.write_all(text.as_bytes()).await?;
                input.flush().await
            })
            .await;
        }
    }
    async fn line(&mut self, line: &str) {
        let Some(live) = &mut self.live else { return };
        let Ok(v) = serde_json::from_str::<V>(line) else {
            return;
        };
        live.spoke = true;
        let steps = live.wire.read(&v);
        let busy = live.wire.busy();
        if self.work.is_none() && busy {
            let Some(turn) = self.turn().await else {
                return;
            };
            self.work = Some(Work::new(
                turn,
                vec![],
                None,
                engine::file_problems(&self.h).await,
                Capsule::new(&self.h, &self.name, None),
            ));
        }
        if let Some(work) = &mut self.work {
            work.quiet = Duration::ZERO;
            if let Some(text) = capsule::doing(&v) {
                work.capsule.show(text).await;
            }
        }
        for step in steps {
            match step {
                Step::Write(v) => self.write(vec![v]).await,
                Step::Session(id) => {
                    if let Some(live) = &mut self.live {
                        live.session = Some(id)
                    }
                }
                Step::Ask(ask) => self.permission(ask).await,
                Step::Withdrawn(id) => self.withdraw(&id, "더 이상 필요하지 않아요").await,
                Step::Reply(answer) => self.reply(answer).await,
                Step::Lost => {
                    let program = self.live.as_ref().map(|l| l.program.clone());
                    return self.lost(&program.unwrap_or_default()).await;
                }
            }
        }
        if self.live.as_ref().is_some_and(|l| !l.wire.busy()) {
            self.finish().await;
        }
    }
    async fn reply(&mut self, answer: Result<Answer>) {
        let (Some(live), Some(work)) = (&self.live, &mut self.work) else {
            return;
        };
        // Nothing to say after work of its own, or after more than one answer.
        if (work.events.is_empty() || work.replied)
            && answer.as_ref().is_ok_and(|a| a.text.trim().is_empty())
        {
            return;
        }
        let (answer, failed) = engine::explain(&live.name, answer);
        if !failed {
            let session = answer.session.clone().or(live.session.clone());
            engine::remember(
                &self.h,
                &live.program,
                &self.name,
                session,
                work.handover.as_ref(),
            );
        }
        work.replied = true;
        let own = json!({"channelId":self.name});
        let event = work.events.last().cloned().unwrap_or(own);
        engine::deliver(&self.h, &live.name, &event, answer, &mut work.files).await;
        work.capsule.replied();
        // A message that came during the work still has its own turn to go.
        if live.wire.busy() {
            work.capsule.show(capsule::THINKING).await;
        }
    }
    async fn finish(&mut self) {
        for id in self.waiting() {
            self.withdraw(&id, "더 이상 필요하지 않아요").await;
        }
        let Some(mut work) = self.work.take() else {
            return;
        };
        // Whatever ended the work, the capsule goes. Without a reply the
        // receipt goes too.
        work.capsule.clear(!work.replied).await;
        for event in &work.events {
            self.ledger.finish(n(&event["seq"]));
        }
        drop(work);
        self.idle = Instant::now();
        if RUNNING.load(std::sync::atomic::Ordering::Relaxed) > KEPT
            || minutes(&self.h.c, "idleMinutes", 30.).is_zero()
        {
            self.close(false).await;
        }
    }
    /// The process has ended by itself.
    async fn ended(&mut self) {
        let Some(mut live) = self.live.take() else {
            return;
        };
        let _ = timeout(Duration::from_secs(5), live.child.wait()).await;
        let errors = timeout(Duration::from_secs(1), &mut live.errors)
            .await
            .ok()
            .and_then(Result::ok)
            .unwrap_or_default();
        if self.work.is_none() {
            return;
        }
        let missing = ["No conversation found", "no rollout found"]
            .iter()
            .any(|m| errors.contains(m))
            || engine::named(&self.h.c, &live.program)
                .ok()
                .flatten()
                .is_some_and(|a| a.forgot(&errors));
        if live.session.is_some() && missing && !self.replied() {
            return self.lost(&live.program.clone()).await;
        }
        if !live.spoke {
            return self.once(&live.program.clone()).await;
        }
        let answered = self.replied() && !live.wire.busy();
        self.live = Some(live);
        if !answered {
            self.reply(Err(anyhow!("실행하던 프로그램이 도중에 꺼졌어요")))
                .await;
        }
        self.live = None;
        self.finish().await;
    }
    fn replied(&self) -> bool {
        self.work.as_ref().is_some_and(|w| w.replied)
    }
    /// The CLI deleted the old conversation and did nothing yet. A new one gets
    /// the recent messages, so nothing is repeated or lost.
    async fn lost(&mut self, program: &str) {
        self.close(true).await;
        let (Some(mut work), Ok(Some(adapter))) =
            (self.work.take(), engine::named(&self.h.c, program))
        else {
            return;
        };
        let _ = fs::remove_file(engine::session_file(
            &self.h.c,
            adapter.program(),
            &self.name,
        ));
        work.asks.clear();
        let Some(event) = work.events.first().cloned() else {
            return;
        };
        let result = match &work.handover {
            Some(handover) => {
                self.ask_engine(adapter.as_ref(), &event, handover, None)
                    .await
            }
            None => Err(anyhow!("no handover")),
        };
        let more: Vec<_> = work.events.split_off(1);
        self.work = Some(work);
        self.put_back(more);
        if result.is_err() {
            self.failed(program).await;
        }
    }
    /// An older CLI ended without knowing the protocol. It has done nothing, so
    /// the request runs the simple way: one process, no questions on the way.
    async fn once(&mut self, program: &str) {
        let Some(mut work) = self.work.take() else {
            return;
        };
        let more = work.events.split_off(work.events.len().min(1));
        let mut started = false;
        if let Some(event) = work.events.first()
            && let Ok(Some(adapter)) = engine::named(&self.h.c, program)
        {
            started = engine::turn(&self.h, &self.ledger, adapter.as_ref(), event)
                .await
                .is_ok();
        }
        work.replied = started;
        self.work = Some(work);
        self.put_back(more);
        if !started {
            return self.failed(program).await;
        }
        self.finish().await;
    }
    fn put_back(&mut self, events: Vec<V>) {
        for event in events.into_iter().rev() {
            self.ledger.undo(n(&event["seq"]));
            self.later.push_front(event);
        }
    }
    async fn failed(&mut self, program: &str) {
        let name = engine::named(&self.h.c, program)
            .ok()
            .flatten()
            .map_or("AI".to_owned(), |a| a.name().to_owned());
        let (answer, _) = engine::explain(&name, Err(anyhow!("")));
        let _ = engine::post(&self.h, &self.name, answer.text).await;
        if let Some(work) = &mut self.work {
            work.replied = true;
        }
        self.finish().await;
    }
    async fn permission(&mut self, ask: Ask) {
        let room = self.name.clone();
        let body = json!({"key":format!("{PERMISSION}{}", uid()),"question":ask.text,"options":[YES,NO],"multi":false,"other":false});
        let posted = self
            .h
            .run(move |st| st.command(true, &room, "ask", &body, vec![]))
            .await;
        self.h.notify();
        match (posted, &mut self.work) {
            (Ok(v), Some(work)) => {
                // The question took the capsule away, like a reply does.
                work.capsule.replied();
                work.asks.push(Waiting {
                    ask: ask.id,
                    message: s(&v["id"]).into(),
                    text: ask.text,
                    since: Instant::now(),
                })
            }
            // Nobody can see the question, so nobody allowed it.
            _ => self.permit(&ask.id, false).await,
        }
    }
    async fn permit(&mut self, ask: &str, allow: bool) {
        if let Some(line) = self.live.as_mut().and_then(|l| l.wire.permit(ask, allow)) {
            self.write(vec![line]).await;
        }
    }
    /// The owner answered a permission. Only the button allows it. Words refuse
    /// it and reach the engine, such as "use the other file".
    async fn decision(&mut self, event: V) -> Option<V> {
        let seq = n(&event["seq"]);
        let id = s(&event["messageId"]).to_owned();
        let words = event["kind"] != "button";
        let found = self.work.as_mut().and_then(|work| {
            let at = work.asks.iter().position(|a| a.message == id)?;
            Some(work.asks.remove(at))
        });
        let Some(waiting) = found else {
            if words {
                return Some(event);
            }
            engine::received(&self.h, &event).await;
            let text = "이 요청은 이미 끝났어요. 아직 필요한 일이면 다시 말씀해 주세요.";
            let _ = engine::post(&self.h, &self.name, text.into()).await;
            self.ledger.finish(seq);
            return None;
        };
        self.permit(&waiting.ask, !words && event["label"] == YES)
            .await;
        if words {
            self.tell(event).await;
        } else {
            engine::received(&self.h, &event).await;
            self.ledger.finish(seq);
        }
        None
    }
    fn waiting(&self) -> Vec<String> {
        self.work
            .iter()
            .flat_map(|w| w.asks.iter().map(|a| a.ask.clone()))
            .collect()
    }
    /// Closes a question nobody has to answer any more.
    async fn withdraw(&mut self, ask: &str, why: &str) {
        let Some(work) = &mut self.work else { return };
        let Some(at) = work.asks.iter().position(|a| a.ask == ask) else {
            return;
        };
        let old = work.asks.remove(at);
        let room = self.name.clone();
        let body =
            json!({"messageId":old.message,"text":format!("{}\n\n_{why}_", old.text),"clear":true});
        let _ = self
            .h
            .run(move |st| st.command(true, &room, "edit", &body, vec![]))
            .await;
        self.h.notify();
    }
    async fn tick(&mut self, passed: Duration) {
        let Some(live) = &self.live else { return };
        let Some(work) = &mut self.work else {
            if self.idle.elapsed() >= minutes(&self.h.c, "idleMinutes", 30.) {
                self.close(false).await;
            }
            return;
        };
        if !work.asks.is_empty() {
            let limit = minutes(&self.h.c, "permissionMinutes", 30.);
            let over: Vec<_> = work
                .asks
                .iter()
                .filter(|a| a.since.elapsed() >= limit)
                .map(|a| a.ask.clone())
                .collect();
            for ask in over {
                self.withdraw(&ask, "답이 없어 거절로 처리했어요").await;
                self.permit(&ask, false).await;
            }
            return;
        }
        work.spent += passed;
        work.quiet += passed;
        work.capsule.tick().await;
        // Every sign says that the CLI has rested since its answer, only an
        // older version does not tell that it took in the last message.
        if work.replied && live.wire.stuck() && work.quiet >= Duration::from_secs(15) {
            self.close(false).await;
            return self.finish().await;
        }
        let limit = engine::minutes(&self.h.c);
        if work.spent >= Duration::from_secs(limit * 60) {
            self.reply(Err(anyhow!("{limit}분이 지나 멈췄어요"))).await;
            self.close(true).await;
            return self.finish().await;
        }
    }
    /// Closing its input ends the CLI. `now` is for one that is still working:
    /// it may stop the commands it started before it is killed.
    async fn close(&mut self, now: bool) {
        let Some(mut live) = self.live.take() else {
            return;
        };
        #[cfg(unix)]
        if now && let Some(pid) = live.child.id() {
            unsafe {
                libc::kill(pid as i32, libc::SIGTERM);
            }
        }
        live.input = None;
        if cfg!(not(unix)) && now
            || timeout(Duration::from_secs(5), live.child.wait())
                .await
                .is_err()
        {
            let _ = live.child.kill().await;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn the_owner_goes_before_programs_and_schedules() {
        let mut later: VecDeque<V> = [
            json!({"seq":1,"kind":"program"}),
            json!({"seq":2,"kind":"schedule"}),
            json!({"seq":3,"kind":"message"}),
            json!({"seq":4,"kind":"program"}),
            json!({"seq":5,"kind":"button"}),
        ]
        .into();
        let order: Vec<_> = std::iter::from_fn(|| first(&mut later))
            .map(|e| n(&e["seq"]))
            .collect();
        assert_eq!(order, [3, 5, 1, 2, 4]);
    }
}
