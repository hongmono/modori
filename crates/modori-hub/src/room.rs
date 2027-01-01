//! One worker per channel keeps the chosen AI CLI running between messages and
//! speaks ACP with it (`acp.rs`). A message that arrives while it works is its
//! next turn, a permission it needs becomes a question in the chat, a turn
//! without news is cancelled, and a later message continues the same
//! conversation even when the process has ended in between. The assistant of the
//! main chat stays running: it starts with the hub and again when it ends.
use super::acp::{self, Ask, Step};
use super::capsule::{self, Capsule};
use super::care::{self, Trouble};
use super::engine::{self, Answer, Handover, Ledger};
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
/// The main chat, whose assistant is kept running.
pub const MAIN: &str = "chat";
/// How often the hub looks whether that assistant runs, and the first wait
/// before it is started again. The wait doubles up to `AGAIN`.
const WATCH: Duration = if cfg!(test) {
    Duration::from_millis(100)
} else {
    Duration::from_secs(5)
};
const AGAIN: Duration = Duration::from_secs(300);
/// Opening a conversation without a message takes no longer than this.
const OPENING: Duration = Duration::from_secs(120);
pub const PERMISSION: &str = "modori-permission-";
/// In place of a reply that holds nothing with a source.
const UNSURE: &str = "그건 지금 확인할 수 없어요.";
const YES: &str = "허락";
/// How long a cancelled turn may take to end before its process is ended, at
/// most. A short stall time in the settings shortens it too.
const CANCEL: Duration = Duration::from_secs(30);
const NO: &str = "거절";

struct Live {
    wire: acp::Client,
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
    /// The owner's changes of the knowledge it was started after.
    changes: u64,
    /// The assistant's tools and what is set up in the app, as it was told.
    kit: String,
    /// A new conversation in which nothing was said yet.
    fresh: bool,
    /// The prompt of an assistant that can only be told it with the first message.
    told: Option<String>,
    since: Instant,
    /// The assistants that run in this hub, this one included.
    count: Arc<std::sync::atomic::AtomicUsize>,
}
impl Drop for Live {
    fn drop(&mut self) {
        self.count
            .fetch_sub(1, std::sync::atomic::Ordering::Relaxed);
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
    /// When the hub ended a turn that had stalled.
    cancelled: Option<Instant>,
    /// The owner said more about it, and the turn is ended for that. What it
    /// wrote so far is not told.
    overtaken: bool,
    /// Turns that have ended. Each answers its own message, in order.
    answered: usize,
    /// When the app was last shown what is being written.
    drawn: Option<Instant>,
    /// Said before the assistant handed something over. It is the reply when
    /// nothing comes after it.
    before: Option<String>,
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
            cancelled: None,
            overtaken: false,
            answered: 0,
            drawn: None,
            before: None,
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
    /// When the kept assistant may be started again, and the wait after that.
    next: Instant,
    wait: Duration,
    /// When the foreman may be asked for the chat's brief again.
    brief: Instant,
    care: tokio::sync::watch::Receiver<std::collections::BTreeMap<String, Trouble>>,
}
/// The work whose permission the owner answered. The question was asked in the
/// channel that the work belongs to.
pub fn asker(event: &V) -> Option<&str> {
    let key = s(&event["key"]).strip_prefix(PERMISSION)?;
    key.split_once('.').map(|(work, _)| work)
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
            care: h.care.reader(),
            h,
            name,
            ledger,
            slots,
            live: None,
            work: None,
            later: VecDeque::new(),
            idle: Instant::now(),
            told: false,
            next: Instant::now(),
            wait: WATCH,
            brief: Instant::now(),
        };
        let main = r.name == MAIN || r.foreman();
        let mut watch = tokio::time::interval(WATCH);
        watch.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
        const TICK: Duration = Duration::from_secs(1);
        let mut tick = tokio::time::interval(TICK);
        tick.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
        loop {
            if r.work.is_none()
                && r.trouble().is_none()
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
                // What waited for the end of a trouble may go on.
                Ok(()) = r.care.changed(), if !r.later.is_empty() => (),
                _ = tick.tick(), if live => r.tick(TICK).await,
                _ = watch.tick(), if main && r.work.is_none() => r.keep().await,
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
        .position(|e| engine::acknowledged(e) || matches!(s(&e["kind"]), "edit" | "task"))
        .unwrap_or(0);
    later.remove(owner)
}
/// What was said about one task as one request: the newest, with the others in it.
fn joined(mut all: Vec<V>) -> Option<V> {
    all.sort_by_key(|e| n(&e["seq"]));
    let mut newest = all.pop()?;
    let mut earlier = vec![];
    for mut event in all {
        earlier.extend(items(&event["earlier"]).to_vec());
        remove(&mut event, "earlier");
        earlier.push(event);
    }
    earlier.extend(items(&newest["earlier"]).to_vec());
    if !earlier.is_empty() {
        earlier.sort_by_key(|e| n(&e["seq"]));
        newest["earlier"] = json!(earlier);
    }
    Some(newest)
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
/// Whether this process stays while nobody writes: the foreman, and the assistant
/// of the main chat, unless the settings say how long an AI may be idle.
fn stays(c: &Config, room: &str, program: &str) -> bool {
    if room == foreman::ROOM {
        return c.settings["idleMinutes"].is_null();
    }
    room == MAIN
        && c.settings["idleMinutes"].is_null()
        && c.engine().as_deref() == Some(program)
        && (assistant::plays(c, program, room) || cfg!(test) && c.settings["keep"] == true)
}
impl Room {
    fn foreman(&self) -> bool {
        self.name == foreman::ROOM
    }
    /// The AI of this channel, or the one the owner chose.
    fn adapter(&self) -> Result<Option<Box<dyn engine::Adapter>>> {
        match self.h.c.bot(&self.name) {
            Some(bot) => engine::named(&self.h.c, &bot.program),
            None => engine::adapter(&self.h.c),
        }
    }
    /// Whether the hub looks after the AI of this channel, see `care.rs`.
    fn cared(&self) -> bool {
        (self.name == MAIN || self.foreman()) && care::on(&self.h.c)
    }
    /// Why nothing can be done here now.
    fn trouble(&self) -> Option<Trouble> {
        if !self.cared() {
            return None;
        }
        let adapter = self.adapter().ok().flatten()?;
        self.h.care.trouble(adapter.program())
    }
    /// Keeps a request until the trouble is over.
    fn hold(&mut self, event: V) {
        if engine::acknowledged(&event) && !flag(&event["tried"]) {
            self.h.care.waiting();
        }
        self.later.push_back(event);
    }
    /// omo could not shorten its conversation, so it has not begun with the request.
    fn too_long(&self, answer: &Result<Answer>) -> bool {
        const TIMES: i64 = 3;
        let why = answer.as_ref().err().map(|e| e.to_string());
        why.is_some_and(|w| w.contains("compaction did not complete"))
            && !self.replied()
            && self
                .work
                .as_ref()
                .is_some_and(|w| !w.events.is_empty() && n(&w.events[0]["retries"]) < TIMES)
    }
    /// It mostly works a little later. Seen on 2026-12-31.
    async fn once_more(&mut self) {
        let Some(work) = &mut self.work else { return };
        let mut events = std::mem::take(&mut work.events);
        for event in &mut events {
            event["retries"] = json!(n(&event["retries"]) + 1);
            if self.name == foreman::ROOM {
                event["interrupted"] = json!(true);
            }
        }
        eprintln!("a conversation could not be shortened; its request is tried again");
        self.finish().await;
        sleep(if cfg!(test) {
            Duration::from_millis(50)
        } else {
            Duration::from_secs(30)
        })
        .await;
        for event in events.into_iter().rev() {
            self.later.push_front(event);
        }
    }
    /// The AI could not do what it was asked, and it is not the fault of the
    /// request. It is done when the trouble is over.
    async fn set_aside(&mut self, trouble: Trouble) {
        let (Some(live), Some(work)) = (&self.live, &mut self.work) else {
            return;
        };
        let program = live.program.clone();
        let mut events = std::mem::take(&mut work.events);
        // What is only tried again is nothing new to the user.
        let asked = events
            .iter()
            .any(|e| engine::acknowledged(e) && !flag(&e["tried"]));
        for event in &mut events {
            event["tried"] = json!(true);
            if self.name == foreman::ROOM {
                event["interrupted"] = json!(true);
            }
        }
        // It reads its login only when it starts.
        self.close(true).await;
        self.finish().await;
        if self.foreman() {
            // Part of it may be done, which a restart must not forget.
            for event in events.into_iter().rev() {
                self.later.push_front(event);
            }
        } else {
            self.put_back(events);
        }
        self.h.care.failed(&program, trouble, asked);
    }
    /// Its conversation begins anew each day. What matters is in the memory.
    fn daily(&self, program: &str) -> bool {
        self.foreman() || assistant::plays(&self.h.c, program, &self.name)
    }
    fn kept(&self) -> bool {
        self.live
            .as_ref()
            .is_some_and(|l| stays(&self.h.c, &self.name, &l.program))
    }
    /// Starts the assistant of the main chat before anyone writes, and again
    /// when it has ended, was exchanged or a new day begins.
    async fn keep(&mut self) {
        if self.foreman()
            && Instant::now() >= self.brief
            && self.trouble().is_none()
            && recall::due(&self.h.c)
        {
            // When it fails it is asked for again later.
            self.brief = Instant::now() + Duration::from_secs(1800);
            let _ = self.h.run(|st| st.ask_brief()).await;
            self.h.notify();
        }
        if let Some(live) = &self.live {
            let c = &self.h.c;
            let other = !self.foreman() && c.engine().as_deref() != Some(live.program.as_str());
            let file = engine::session_file(c, &live.program, &self.name);
            let old = live.choice != models::chosen_in(c, &live.program, &self.name)
                || !live.fresh && self.daily(&live.program) && assistant::yesterday(&file);
            let stuck = !live.wire.opened() && live.since.elapsed() >= OPENING;
            if other || self.kept() && (old || stuck) {
                self.close(stuck).await;
            } else {
                if live.wire.opened() && live.since.elapsed() >= Duration::from_secs(60) {
                    self.wait = WATCH;
                }
                return;
            }
        }
        if Instant::now() < self.next || self.trouble().is_some() {
            return;
        }
        let Some(adapter) = self.adapter().ok().flatten() else {
            return;
        };
        if !stays(&self.h.c, &self.name, adapter.program()) {
            return;
        }
        self.next = Instant::now() + self.wait;
        self.wait = (self.wait * 2).min(AGAIN);
        let started = async {
            ensure!(adapter.alive(), "it is not installed");
            engine::prepare(&self.h, adapter.program());
            let session = adapter.session(&self.h.c, &self.name)?;
            self.wake(adapter.as_ref(), session).await
        };
        if let Err(e) = started.await {
            eprintln!("cannot keep {} running: {e}", adapter.program());
        }
    }
    /// Starts the CLI and opens the conversation, without a message.
    async fn wake(&mut self, adapter: &dyn engine::Adapter, session: Option<String>) -> Result<()> {
        let program = adapter.program();
        // A new process of the assistant gets its prompt and tools anew.
        let role = if self.foreman() {
            Some(foreman::role(&self.h).await?)
        } else if assistant::plays(&self.h.c, program, &self.name) {
            Some(assistant::role(&self.h, program, &self.name).await?)
        } else {
            None
        };
        let lines = self.launch(adapter, session, role)?;
        self.write(lines).await;
        Ok(())
    }
    /// The channel this work belongs to. Nothing for a channel of its own.
    fn home(&self) -> Option<String> {
        self.h.c.bot(&self.name)?.home
    }
    /// Where the owner sees questions. The foreman's channel is not seen, so what
    /// it handed over asks where the foreman itself does.
    fn face(&self) -> String {
        // Work is seen in its thread.
        if works::is(&self.name) {
            return self.name.clone();
        }
        match self.home() {
            Some(home) if home == foreman::ROOM => self
                .h
                .c
                .bot(&home)
                .and_then(|b| b.home)
                .unwrap_or(MAIN.into()),
            Some(home) => home,
            None => self.name.clone(),
        }
    }
    /// Says that a request was not done. For work this is its end.
    async fn say(&self, text: String) -> Result<()> {
        if self.foreman() {
            let event = self.work.as_ref().and_then(|w| w.events.last());
            foreman::report(&self.h, event.unwrap_or(&V::Null), "stopped", text).await;
            return Ok(());
        }
        if self.home().is_some() {
            works::report(&self.h, &self.name, "stopped", text).await;
            return Ok(());
        }
        engine::post(&self.h, &self.name, text).await
    }
    /// The assistant stopped this work.
    async fn halt(&mut self) {
        if let Some(work) = &mut self.work {
            work.replied = true;
            self.close(true).await;
            self.finish().await;
        }
        for event in std::mem::take(&mut self.later) {
            self.ledger.finish(n(&event["seq"]));
        }
    }
    /// The owner wants this task stopped. The foreman stays for the others.
    async fn drop_task(&mut self, task: &V) {
        let (gone, stay): (Vec<_>, Vec<_>) = std::mem::take(&mut self.later)
            .into_iter()
            .partition(|e| e["task"] == *task);
        self.later = stay.into();
        for event in gone {
            self.done(&event);
        }
        let Some(work) = &mut self.work else { return };
        if work.events.iter().any(|e| e["task"] == *task) {
            work.replied = true;
            let Some(live) = &mut self.live else { return };
            if live.wire.take_back() {
                return self.finish().await;
            }
            work.cancelled = Some(Instant::now());
            let lines = live.wire.cancel();
            self.write(lines).await;
        }
    }
    /// The request and those it took in are finished.
    fn done(&self, event: &V) {
        for event in items(&event["earlier"]).iter().chain([event]) {
            self.ledger.finish(n(&event["seq"]));
        }
    }
    /// Whether the owner says more about the task the foreman is busy with.
    fn overtakes(&self, event: &V) -> bool {
        event["kind"] == "task"
            && self.foreman()
            && self.work.as_ref().is_some_and(|w| {
                w.cancelled.is_none()
                    && !w.replied
                    && w.events.iter().any(|e| e["task"] == event["task"])
            })
    }
    /// Ends the turn in progress, so that the foreman goes on at once with what
    /// the owner has said now.
    async fn overtake(&mut self, event: V) {
        let (Some(live), Some(work)) = (&mut self.live, &mut self.work) else {
            return self.later.push_back(event);
        };
        let mut all = std::mem::take(&mut work.events);
        all.push(event);
        if let Some(event) = joined(all) {
            self.later.push_front(event);
        }
        work.overtaken = true;
        work.replied = true;
        if live.wire.take_back() {
            // It has not read what was said in the chat either.
            if self.h.run(|st| st.hear_again()).await.is_err() {
                eprintln!("cannot tell the foreman the chat again");
            }
            return self.finish().await;
        }
        work.cancelled = Some(Instant::now());
        let lines = live.wire.cancel();
        self.write(lines).await;
    }
    async fn event(&mut self, event: V) {
        let seq = n(&event["seq"]);
        if event["kind"] == "halt" {
            if self.foreman() {
                self.drop_task(&event["task"]).await;
            } else {
                self.halt().await;
            }
            return self.ledger.finish(seq);
        }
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
    async fn request(&mut self, mut event: V) {
        let seq = n(&event["seq"]);
        if self.ledger.cut(seq) && self.foreman() {
            // It can find out by itself how far this got.
            event["interrupted"] = json!(true);
        } else if self.ledger.cut(seq) && event["kind"] == "call" {
            // The record stays as it was written down.
            return self.ledger.finish(seq);
        } else if self.ledger.cut(seq) {
            if std::mem::replace(&mut self.told, true) {
                return self.ledger.finish(seq);
            }
            let text = "일하던 중에 허브가 다시 시작됐어요. 같은 일을 두 번 하지 않도록 멈췄어요. 어디까지 됐는지 확인한 뒤 다시 말씀해 주세요.";
            if self.say(text.into()).await.is_err() {
                eprintln!("cannot post the interrupted work");
            }
            return self.ledger.finish(seq);
        }
        if event["kind"] == "order" {
            // It may have been stopped before its turn came.
            let id = self.name.clone();
            if !matches!(self.h.run(move |st| st.work_wanted(&id)).await, Ok(true)) {
                return self.ledger.finish(seq);
            }
        }
        // It may have been asked for more than once while other work went on.
        if event["kind"] == "brief" && !recall::due(&self.h.c) {
            return self.ledger.finish(seq);
        }
        if self.foreman()
            && let Some(id) = event["task"].as_str().map(str::to_owned)
            && !matches!(self.h.run(move |st| st.task_wanted(&id)).await, Ok(true))
        {
            return self.done(&event);
        }
        if self.work.is_none() && !self.foreman() && foreman::only_handed(&event) {
            if self.h.run(move |st| st.show_handed(&event)).await.is_err() {
                eprintln!("cannot show what was handed over");
            }
            self.h.notify();
            return self.ledger.finish(seq);
        }
        if self.work.is_none() {
            // A limit may have gone, so what the owner writes is tried once.
            let once = engine::acknowledged(&event) && !flag(&event["tried"]);
            match self.trouble() {
                Some(Trouble::Full(_)) if once => (),
                Some(_) => return self.hold(event),
                None => (),
            }
            let event = match event["kind"] == "task" {
                true => {
                    // All that was said about it meanwhile is done in one go.
                    let (mut all, stay): (Vec<_>, Vec<_>) = std::mem::take(&mut self.later)
                        .into_iter()
                        .partition(|e| e["kind"] == "task" && e["task"] == event["task"]);
                    self.later = stay.into();
                    all.push(event);
                    joined(all).unwrap_or_default()
                }
                false => event,
            };
            return self.begin(event).await;
        }
        if self.overtakes(&event) {
            return self.overtake(event).await;
        }
        // What the user says now belongs to the work. A schedule is its own task,
        // and an answer to the other side of a conversation goes there alone.
        let talk = self
            .work
            .as_ref()
            .is_some_and(|w| w.events.iter().any(|e| flag(&e["reply"])));
        let own = !engine::acknowledged(&event) && !matches!(s(&event["kind"]), "edit" | "order");
        if own || talk || self.foreman() || self.live.is_none() {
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
            "The user sent this while you were working on the earlier request, which has ended since. Take it into account. The same rules for the reply apply.{context}\nEvent: {event}"
        );
        if let Some(work) = &mut self.work {
            if let (Some(old), Ok(new)) = (&mut work.handover, handover) {
                old.mark = old.mark.max(new.mark);
            }
            work.capsule.joined(&event);
            self.h.turns.add(&self.name, &event);
            work.events.push(event.clone());
        }
        self.said(&event).await;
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
            let bot = self.h.c.bot(&self.name);
            let adapter = self.adapter().ok().flatten();
            // Switched to the assistant outside the hub, which reads it itself.
            if bot.is_none() && adapter.is_none() && engine::external(&self.h.c) {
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
            // Work does not wait for an AI that may never come.
            if works::is(&self.name) {
                let name = adapter.as_ref().map_or("AI", |a| a.name());
                let text = format!(
                    "{name}을(를) 실행하지 못했어요. 이 컴퓨터에 깔려 있는지 확인해 주세요."
                );
                let _ = self.say(text).await;
                return self.ledger.finish(n(&event["seq"]));
            }
            // Nothing ran yet, so this request is safe to try again.
            if !std::mem::replace(&mut reported, true) {
                let name = adapter.as_ref().map_or("AI", |a| a.name());
                // Claude Code, Codex, omo and pi also need their ACP adapter.
                let node = if adapter
                    .as_ref()
                    .is_some_and(|a| a.program() != "agy" && a.acp().is_some())
                {
                    " Node.js 22 이상도 필요해요."
                } else {
                    ""
                };
                let text = format!(
                    "{name}을(를) 실행하지 못했어요. 허브를 설치한 컴퓨터에 깔려 있는지 확인해 주세요.{node} 실행할 수 있게 되면 이 요청을 이어서 처리해요."
                );
                let _ = engine::post(&self.h, &self.face(), text).await;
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
        let role = assistant::plays(&self.h.c, program, &self.name);
        // Another engine, or another model or effort since it started. The
        // conversation goes on in the new process.
        if self.live.as_ref().is_some_and(|l| {
            l.program != program
                || l.choice != models::chosen_in(&self.h.c, program, &self.name)
                || self.daily(program)
                    && !l.fresh
                    && assistant::yesterday(&engine::session_file(&self.h.c, program, &self.name))
        }) {
            self.close(false).await;
        }
        // The assistant's own prompt says what it knows. After a change in the
        // app the conversation goes on in a new process, which reads it again.
        let mut news = String::new();
        if (role || self.foreman())
            && let Some(live) = &self.live
        {
            if role && live.changes != self.h.turns.changes() {
                news += assistant::EDITED;
            }
            if live.kit != assistant::kit(&self.h, &self.name).await? {
                news += assistant::CHANGED;
            }
        }
        if !news.is_empty() {
            self.close(false).await;
        }
        // A custom program runs once per request.
        if adapter.acp().is_none() {
            engine::turn(&self.h, &self.ledger, adapter, event).await?;
            return Ok(false);
        }
        ensure!(adapter.alive(), "engine unavailable");
        engine::prepare(&self.h, program);
        let handover = Handover::new(&self.h, program, &self.name, event).await?;
        let session = adapter.session(&self.h.c, &self.name)?;
        let files = engine::file_problems(&self.h).await;
        self.ask_engine(adapter, event, &handover, session, &news)
            .await?;
        engine::received(&self.h, event).await;
        let mut capsule = match self.foreman() {
            true => Capsule::foreman(&self.h, event),
            false => Capsule::new(&self.h, &self.name, Some(event)),
        };
        capsule.show(capsule::THINKING).await;
        if assistant::checked(&self.h.c, &self.name)
            && !event["call"].is_object()
            && (engine::acknowledged(event) || event["kind"] == "work")
        {
            self.h.writing.show(&self.name, "");
        }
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
        news: &str,
    ) -> Result<()> {
        let program = adapter.program();
        if self.live.is_none() {
            self.wake(adapter, session).await?;
        }
        let (fresh, told) = match &self.live {
            Some(live) => (live.fresh, live.told.clone()),
            None => anyhow::bail!("engine unavailable"),
        };
        let plays = assistant::plays(&self.h.c, program, &self.name);
        // The assistant is given no standing files. What it has to know is in its own prompt.
        let mut before = if plays {
            let mut text = String::new();
            if let Some(prompt) = told {
                text = format!("<instructions>\n{prompt}\n</instructions>\n");
            }
            text + news
        } else {
            engine::standing(&self.h.c, program, &self.name, fresh)
        };
        before += &handover.text(&self.h, program, &self.name, fresh).await?;
        let prompt = engine::prompt(&self.h, program, true, &before, event).await?;
        self.ledger.begin(n(&event["seq"]))?;
        self.h.turns.add(&self.name, event);
        self.said(event).await;
        let mut lines = vec![];
        if let Some(live) = &mut self.live {
            live.fresh = false;
            live.told = None;
            lines = live.wire.say(prompt);
        }
        self.write(lines).await;
        Ok(())
    }
    fn launch(
        &mut self,
        adapter: &dyn engine::Adapter,
        session: Option<String>,
        role: Option<assistant::Role>,
    ) -> Result<Vec<V>> {
        let program = adapter.program();
        let agent = adapter.acp().ok_or_else(|| anyhow!("unknown engine"))?;
        let kit = role.as_ref().map(|r| r.kit.clone()).unwrap_or_default();
        let told = role
            .as_ref()
            .filter(|_| assistant::told(program))
            .map(|r| r.prompt.clone());
        let choice = models::chosen_in(&self.h.c, program, &self.name);
        let files = self.h.c.dir.join("attachments");
        // In an empty folder no project's files are around.
        let (command, folder) = if self.foreman()
            && let Some(role) = &role
        {
            let command = foreman::command(&self.h.c, agent, &files, role)?;
            let folder = command.as_std().get_current_dir().map(Path::to_path_buf);
            (command, folder.unwrap_or_default())
        } else if let Some(role) = &role {
            let folder = assistant::folder(&self.h.c).join("work");
            let mut command = agent.assistant(&self.h.c, &files, role, &choice)?;
            command.current_dir(&folder);
            (command, folder)
        } else {
            let folder = self
                .h
                .c
                .bot(&self.name)
                .and_then(|b| b.folder)
                .unwrap_or(self.h.c.workspace());
            let mut command = agent.command(&self.h.c, &files)?;
            command.current_dir(&folder);
            (command, folder)
        };
        // The foreman works with all of its own tools, so no role limits it.
        let role = role.filter(|_| !self.foreman());
        let mut wire = acp::Client::new(agent, folder, files, choice.clone(), role);
        let place =
            engine::session_dir(&self.h.c).join(format!("{}.process", engine::safe(&self.name)));
        end_left(&place);
        let mut child = engine::spawn(&self.h, &self.face(), command)?;
        if let Some(pid) = child.id() {
            let _ = atomic(&place, json!([pid, born(pid)]).to_string().as_bytes());
        }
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
        self.h
            .assistants
            .fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        self.live = Some(Live {
            wire,
            program: program.into(),
            name: adapter.name().into(),
            child,
            input: Some(input),
            lines,
            errors,
            fresh: session.is_none(),
            told,
            count: self.h.assistants.clone(),
            since: Instant::now(),
            session,
            spoke: false,
            changes: self.h.turns.changes(),
            kit,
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
        let options = std::mem::take(&mut live.wire.options);
        if !options.is_empty() {
            models::offered(&self.h.c, &live.program, &options);
        }
        if let Some(work) = &mut self.work {
            work.quiet = Duration::ZERO;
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
                Step::Doing(text) => {
                    if text != capsule::WRITING {
                        self.spoken();
                    }
                    if let Some(work) = &mut self.work {
                        work.capsule.does(text).await;
                    }
                }
                Step::Told(text) => {
                    if let Some(work) = &mut self.work {
                        work.capsule.says(text).await;
                    }
                }
                Step::Writing(text) => self.writing(&text).await,
                Step::Found(text) => self.h.turns.opened(&self.name, &text),
                // Without a message it only failed to open the conversation.
                Step::Reply(Err(e)) if self.work.is_none() => {
                    if let Some(live) = &self.live {
                        eprintln!("{} did not open a conversation: {e}", live.program);
                        if let Some(trouble) = care::trouble(&e.to_string())
                            && self.cared()
                        {
                            self.h.care.failed(&live.program, trouble, false);
                        }
                    }
                    return self.close(true).await;
                }
                Step::Reply(answer) => {
                    let trouble = answer
                        .as_ref()
                        .err()
                        .and_then(|e| care::trouble(&e.to_string()))
                        .filter(|_| self.cared() && !self.replied());
                    match trouble {
                        Some(trouble) => return self.set_aside(trouble).await,
                        None if self.too_long(&answer) => return self.once_more().await,
                        None => self.reply(answer).await,
                    }
                }
                Step::Shortened => {
                    if self.foreman() && self.h.run(|st| st.hear_again()).await.is_err() {
                        eprintln!("cannot tell the foreman the chat again");
                    }
                }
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
    /// What was said lately and the event itself are sources of the reply.
    async fn said(&self, event: &V) {
        if !assistant::checked(&self.h.c, &self.name) {
            return;
        }
        let room = self.name.clone();
        let rows = self
            .h
            .run(move |st| {
                st.rows(
                    &format!("SELECT json_extract(data,'$.text') text FROM messages WHERE {} ORDER BY seq DESC LIMIT 30", spoken::TALK),
                    [room],
                )
            })
            .await
            .unwrap_or_default();
        let mut said: String = rows
            .iter()
            .map(|r| format!("{}\n", s(&r["text"])))
            .collect();
        // The digits of an ID or of the time it was sent say nothing about the world.
        let mut told = event.clone();
        if let Some(fields) = told.as_object_mut() {
            fields.retain(|key, _| {
                !matches!(key.as_str(), "id" | "seq" | "key" | "timestamp" | "askedIn")
                    && !key.ends_with("Id")
            });
        }
        said += &told.to_string();
        self.h.turns.said(&self.name, said);
    }
    /// How the reply to this event is checked. Nothing where it is not.
    fn mode(&self, event: &V) -> Option<guess::Mode> {
        assistant::checked(&self.h.c, &self.name).then(|| match s(&event["kind"]) {
            "work" | "program" | "schedule" | "action" => guess::Mode::Report,
            _ => guess::Mode::Answer,
        })
    }
    /// Shows the reply in the app while it is written.
    async fn writing(&mut self, raw: &str) {
        // Often enough to look like writing, and seldom enough to cost nothing.
        const EACH: Duration = Duration::from_millis(50);
        if self.home().is_some() || self.foreman() {
            return;
        }
        let Some(work) = &mut self.work else { return };
        let event = work.events.get(work.answered).or(work.events.last());
        let event = event.cloned().unwrap_or_default();
        let raw_kind = raw.trim_start();
        if raw_kind.starts_with("look")
            || engine::acknowledged(&event)
                && ["talk", "fact"].iter().any(|k| raw_kind.starts_with(k))
        {
            work.before = Some(raw.into());
        }
        let quiet = work.drawn.is_some_and(|at| at.elapsed() < EACH);
        // An answer to the other side of a conversation is not for the owner. A
        // JSON object becomes a question or a file only when it is whole.
        if quiet
            || flag(&event["reply"])
            || event["kind"] == "call"
            || raw.trim_start().starts_with(['{', '`'])
        {
            return;
        }
        let text = match self.mode(&event) {
            Some(mode) => {
                let sources = self.h.turns.known(&self.name);
                guess::judge(raw, false, &sources, mode).text
            }
            None => raw.trim().to_owned(),
        };
        if let Some(work) = &mut self.work {
            work.drawn = Some(Instant::now());
        }
        if !text.is_empty() {
            self.h
                .writing
                .show(&spoken::place(&event, &self.name), &text);
            self.h.calls.tell(&event, "writing", &text);
        }
    }
    /// What was said before a tool is whole now, so the app shows all of it.
    fn spoken(&self) {
        let Some(work) = &self.work else { return };
        let Some(before) = &work.before else { return };
        if assistant::checked(&self.h.c, &self.name) {
            let sources = self.h.turns.known(&self.name);
            let text = guess::judge(before, true, &sources, guess::Mode::Answer).text;
            if let Some(event) = work.events.get(work.answered).or(work.events.last())
                && event["kind"] != "call"
            {
                self.h
                    .writing
                    .show(&spoken::place(event, &self.name), &text);
                self.h.calls.tell(event, "writing", &text);
            }
        }
    }
    /// The reply with only what the chat can know, see `guess.rs`.
    async fn certain(&mut self, event: &V, mut answer: Answer, handed: bool) -> Answer {
        let Some(mode) = self.mode(event) else {
            return answer;
        };
        let action = engine::action(&answer.text);
        let before = self.work.as_mut().and_then(|w| w.before.take());
        match before.filter(|_| action["action"] == "none" && mode == guess::Mode::Answer) {
            Some(before) => answer.text = before,
            None if action.is_object() => return answer,
            None => (),
        }
        let sources = self.h.turns.known(&self.name);
        let judged = guess::judge(&answer.text, true, &sources, mode);
        if judged.failed {
            eprintln!("held back a sentence without a source");
        }
        if mode == guess::Mode::Report {
            answer.text = match judged.failed {
                // The report says it right, in the user's language.
                true if matches!(s(&event["kind"]), "work" | "action") => s(&event["text"]).into(),
                // The text of the others tells the AI what to do. Nobody else may see it.
                true if judged.text.is_empty() => UNSURE.into(),
                _ => judged.text,
            };
            return answer;
        }
        answer.text = judged.text;
        if judged.look && !handed {
            let (event, room) = (event.clone(), self.name.clone());
            let started = self.h.run(move |st| st.look_up(&event, &room)).await;
            if started.is_err() {
                eprintln!("cannot start looking something up");
            }
        }
        answer
    }
    /// Whether the user wrote something and would read nothing. Once per message:
    /// an AI that says nothing again has decided so.
    async fn unsaid(&self, event: &V, answer: &Answer) -> bool {
        if !engine::acknowledged(event)
            || event["unsaid"].is_object()
            || !answer.blocked.is_empty()
            || engine::action(&answer.text)["action"] != "none" && !answer.text.trim().is_empty()
        {
            return false;
        }
        // What the hub showed about a setting stands for the answer.
        let id = event["id"].as_str().or(event["messageId"].as_str());
        let (room, id) = (self.name.clone(), id.unwrap_or_default().to_owned());
        let shown = self.h.run(move |st| st.setting_said(&room, &id)).await;
        !shown.unwrap_or_default()
    }
    /// Lets the AI answer in its own words what it left without any.
    async fn ask_words(&mut self, mut event: V, handed: bool) {
        let done = match handed {
            true => {
                "What you handed over is being done: do not hand it over again. Tell them what you are doing about what they wrote. "
            }
            false => "Return none again only when it needs no answer at all. ",
        };
        let text = format!(
            "You ended without a word to the user, who has read nothing since they wrote this. Answer it now in your own words, as it fits what they said. {done}The same rules for the reply apply.\nEvent: {event}"
        );
        event["unsaid"] = json!({"handed":handed});
        if let Some(work) = &mut self.work {
            work.events.push(event);
        }
        if let Some(live) = &mut self.live {
            let lines = live.wire.say(text);
            self.write(lines).await;
        }
        if let Some(work) = &mut self.work {
            work.capsule.show(capsule::THINKING).await;
        }
    }
    async fn reply(&mut self, answer: Result<Answer>) {
        let (Some(live), Some(work)) = (&self.live, &mut self.work) else {
            return;
        };
        let turn = work.answered;
        work.answered += 1;
        work.cancelled = None;
        // Nothing to say after work of its own, or after more than one answer.
        if work.overtaken
            || (work.events.is_empty() || work.replied)
                && answer.as_ref().is_ok_and(|a| a.text.trim().is_empty())
        {
            return;
        }
        let (mut answer, failed) = engine::explain(&live.name, answer);
        if !failed {
            let session = answer.session.clone().or(live.session.clone());
            engine::remember(
                &self.h,
                &live.program,
                &self.name,
                session,
                work.handover.as_ref(),
            );
            self.h.care.well(&live.program);
        }
        work.replied = true;
        let own = json!({"channelId":self.name});
        let event = work
            .events
            .get(turn)
            .or(work.events.last())
            .cloned()
            .unwrap_or(own);
        if event["kind"] == "call" {
            self.h.turns.handed(&self.name);
            if !failed {
                spoken::tidied(&self.h, &event, &answer.text).await;
            }
            if let Some(work) = &mut self.work {
                work.capsule.replied().await;
            }
            return;
        }
        if !failed {
            // What was started for this message is not for the next one.
            let handed = self.h.turns.handed(&self.name) || flag(&event["unsaid"]["handed"]);
            answer = self.certain(&event, answer, handed).await;
            if self.unsaid(&event, &answer).await {
                return self.ask_words(event, handed).await;
            }
        }
        let (Some(live), Some(work)) = (&self.live, &mut self.work) else {
            return;
        };
        if self.name == foreman::ROOM {
            foreman::answered(&self.h, &event, answer, failed).await;
        } else if works::is(&self.name) {
            // An answer to an earlier message, while a later one is still to come.
            if !live.wire.busy() || failed {
                works::answered(&self.h, &self.name, answer, failed).await;
            } else {
                works::between(&self.h, &self.name, answer.text).await;
            }
        } else if failed && self.name == MAIN && care::on(&self.h.c) && engine::acknowledged(&event)
        {
            care::failed(&self.h, &event, answer.text).await;
        } else {
            engine::deliver(&self.h, &live.name, &event, answer, &mut work.files).await;
        }
        work.capsule.replied().await;
        // A message that came during the work still has its own turn to go.
        if live.wire.busy() {
            work.capsule.show(capsule::THINKING).await;
        }
    }
    async fn finish(&mut self) {
        for id in self.waiting() {
            self.withdraw(&id, "더 이상 필요하지 않아요").await;
        }
        self.h.turns.end(&self.name);
        self.h.writing.over(&self.name, None);
        let Some(mut work) = self.work.take() else {
            return;
        };
        // Whatever ended the work, the capsule goes. Without a reply the
        // receipt goes too.
        work.capsule.clear(!work.replied).await;
        for event in &work.events {
            self.done(event);
            // Nothing more comes, also when it was not answered at all.
            if event["call"].is_object() {
                let place = spoken::place(event, &self.name);
                self.h.writing.over(&place, None);
                self.h.calls.tell(event, "over", "");
            }
        }
        drop(work);
        self.idle = Instant::now();
        // One that could not open a conversation would leave the next message waiting.
        if self.live.as_ref().is_some_and(|l| !l.wire.opened())
            || !self.kept()
                && (self.h.assistants.load(std::sync::atomic::Ordering::Relaxed) > KEPT
                    || works::is(&self.name)
                    || minutes(&self.h.c, "idleMinutes", 30.).is_zero())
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
        if !errors.trim().is_empty() {
            let tail: String = errors.chars().rev().take(2000).collect();
            eprintln!(
                "{} ended: {}",
                live.program,
                tail.chars().rev().collect::<String>()
            );
        }
        if self.work.is_none() {
            return;
        }
        // It never started to speak, so it did nothing.
        if !live.spoke {
            return self.failed(&live.program.clone()).await;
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
        let Ok(Some(adapter)) = engine::named(&self.h.c, program) else {
            return;
        };
        let _ = fs::remove_file(engine::session_file(
            &self.h.c,
            adapter.program(),
            &self.name,
        ));
        let Some(mut work) = self.work.take() else {
            // Nobody waits. The kept assistant opens a new one.
            self.next = Instant::now();
            return;
        };
        work.asks.clear();
        let Some(event) = work.events.first().cloned() else {
            return;
        };
        let result = match &work.handover {
            Some(handover) => {
                self.ask_engine(adapter.as_ref(), &event, handover, None, "")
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
        let _ = self.say(answer.text).await;
        if let Some(work) = &mut self.work {
            work.replied = true;
        }
        self.finish().await;
    }
    async fn permission(&mut self, ask: Ask) {
        let room = self.face();
        let mut text = ask.text;
        let mut key = format!("{PERMISSION}{}", uid());
        if self.home().is_some() {
            key = format!("{PERMISSION}{}.{}", self.name, uid());
        }
        if self.foreman() {
            let event = self.work.as_ref().and_then(|w| w.events.last());
            let title = s(&event.unwrap_or(&V::Null)["title"]).to_owned();
            text = format!("맡긴 일 **{title}**\n{text}");
        }
        let ask = Ask { id: ask.id, text };
        let body =
            json!({"key":key,"question":ask.text,"options":[YES,NO],"multi":false,"other":false});
        let posted = self
            .h
            .run(move |st| st.command(true, &room, "ask", &body, vec![]))
            .await;
        self.h.notify();
        match (posted, &mut self.work) {
            (Ok(v), Some(work)) => {
                // The question took the capsule away, like a reply does.
                work.capsule.replied().await;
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
            let _ = engine::post(&self.h, &self.face(), text.into()).await;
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
        let room = self.face();
        let body =
            json!({"messageId":old.message,"text":format!("{}\n\n_{why}_", old.text),"clear":true});
        let _ = self
            .h
            .run(move |st| st.command(true, &room, "edit", &body, vec![]))
            .await;
        self.h.notify();
    }
    async fn tick(&mut self, passed: Duration) {
        let kept = self.kept();
        let Some(live) = &self.live else { return };
        let Some(work) = &mut self.work else {
            if !kept && self.idle.elapsed() >= minutes(&self.h.c, "idleMinutes", 30.) {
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
        // No news for this long means it hangs, such as on a command that never
        // ends. A running tool may take longer. The turn is cancelled, and the
        // process ended when it does not even answer that.
        let mut stall = minutes(&self.h.c, "stallMinutes", 5.);
        if live.wire.tooling() {
            stall *= 4;
        }
        if let Some(at) = work.cancelled {
            if at.elapsed() >= CANCEL.min(stall) {
                // Messages still waiting for their turn go to the next process.
                let queued = live.wire.queued();
                self.close(true).await;
                let more = self
                    .work
                    .as_mut()
                    .map(|w| {
                        let all = w.events.len();
                        let keep = all.saturating_sub(queued).max(1).min(all);
                        w.events.split_off(keep)
                    })
                    .unwrap_or_default();
                self.put_back(more);
                return self.finish().await;
            }
        } else if !stall.is_zero() && work.quiet >= stall {
            work.cancelled = Some(Instant::now());
            let text = format!(
                "{}이(가) {}분 넘게 아무 진행이 없어 멈췄어요. 필요하면 다시 말씀해 주세요.",
                live.name,
                stall.as_secs().div_ceil(60)
            );
            // The notice is the reply. What it wrote so far still comes.
            work.replied = true;
            let event = work.events.last().filter(|e| engine::acknowledged(e));
            match event.cloned() {
                Some(event) if self.name == MAIN && care::on(&self.h.c) => {
                    care::failed(&self.h, &event, text).await;
                }
                _ => drop(self.say(text).await),
            }
            let lines = self
                .live
                .as_mut()
                .map(|l| l.wire.cancel())
                .unwrap_or_default();
            return self.write(lines).await;
        }
        let limit = if works::is(&self.name) || self.name == foreman::ROOM {
            minutes(&self.h.c, "workMinutes", 240.).as_secs() / 60
        } else {
            engine::minutes(&self.h.c)
        };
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
        // The CLI runs in a group of its own, with its adapter and the commands
        // it started, so all of them go.
        let group = {
            let pid = live.child.id();
            move |signal| {
                if let Some(pid) = pid {
                    unsafe {
                        libc::kill(-(pid as i32), signal);
                    }
                }
            }
        };
        if now {
            group(libc::SIGTERM);
        }
        live.input = None;
        if timeout(Duration::from_secs(5), live.child.wait())
            .await
            .is_err()
        {
            group(libc::SIGKILL);
            let _ = live.child.kill().await;
        }
    }
}

/// When a process started, which tells it from a later one with its number.
fn born(pid: u32) -> Option<u64> {
    use sysinfo::{Pid, ProcessRefreshKind, ProcessesToUpdate, System};
    let pid = Pid::from_u32(pid);
    let mut system = System::new().ok()?;
    system.refresh_processes_specifics(
        ProcessesToUpdate::Some(&[pid]),
        true,
        ProcessRefreshKind::nothing(),
    );
    system.process(pid).map(|p| p.start_time())
}
/// Ends the CLI that a hub which was killed left behind for this channel. It
/// would go on with work nobody hears of, and omo opens no conversation that
/// another process has open.
fn end_left(place: &Path) {
    let Ok(v) = read_json(place) else { return };
    let _ = fs::remove_file(place);
    let (Some(pid), Some(then)) = (v[0].as_u64(), v[1].as_u64()) else {
        return;
    };
    // Often the adapter has gone and only the CLI goes on. As long as somebody of
    // the group lives, its number is given to no other process.
    if pid < 2 || born(pid as u32).is_some_and(|now| now != then) {
        return;
    }
    for (signal, wait) in [(libc::SIGTERM, 30), (libc::SIGKILL, 10)] {
        unsafe {
            libc::kill(-(pid as i32), signal);
        }
        for _ in 0..wait {
            if unsafe { libc::kill(-(pid as i32), 0) } != 0 {
                return;
            }
            std::thread::sleep(Duration::from_millis(100));
        }
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn a_process_left_by_another_hub_is_ended_and_no_other() {
        use std::os::unix::process::CommandExt;
        let tmp = tempfile::tempdir().unwrap();
        let place = tmp.path().join("chat.process");
        let run = || {
            let mut c = std::process::Command::new("/bin/sleep");
            c.arg("60").process_group(0).spawn().unwrap()
        };
        let mut other = run();
        fs::write(&place, json!([other.id(), 1]).to_string()).unwrap();
        end_left(&place);
        assert!(other.try_wait().unwrap().is_none());
        fs::write(&place, json!([other.id(), born(other.id())]).to_string()).unwrap();
        let reap = std::thread::spawn(move || other.wait().unwrap());
        end_left(&place);
        assert!(!reap.join().unwrap().success());
    }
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
