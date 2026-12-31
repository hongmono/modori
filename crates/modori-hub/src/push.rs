//! Wakes phones through the relay named in branding.json, see relay/README.md. A request
//! holds the phone's sealed handle and nothing else. Without a relay address no request
//! leaves this file. An extension may send pushes of its own to other apps at the same time.
use super::*;
use std::collections::HashMap;
use tokio::time::Instant;

const RELAY: &str = env!("BRAND_PUSH_RELAY");
/// A relay over its own daily quota may answer without saying for how long.
const LIMIT_PAUSE: Duration = Duration::from_secs(3600);
/// A message waits this part of a minute for the owner to read it.
const GRACE: u32 = 30;
const DAY: Duration = Duration::from_secs(86400);

/// In the order they are sent.
#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
pub(super) enum Signal {
    Message,
    Reads,
    Widgets,
}
use Signal::*;
impl Signal {
    const ALL: [Self; 3] = [Message, Reads, Widgets];
    fn path(self) -> &'static str {
        match self {
            Message => "message",
            Reads => "reads",
            Widgets => "widgets",
        }
    }
    /// Reads and widgets share 200 signals a day, so they are grouped over some minutes.
    fn minutes(self) -> u32 {
        match self {
            Message => 0,
            Reads => 1,
            Widgets => 30,
        }
    }
}

pub(super) struct Push {
    pub relay: String,
    /// The waiting time everything here is counted in. Tests shorten it.
    pub minute: Duration,
    pending: Vec<Signal>,
    /// The first message of `pending`, as its number among the deliveries.
    first: Option<i64>,
    wake: Arc<tokio::sync::Notify>,
}
impl Default for Push {
    fn default() -> Self {
        // Only the test build takes another address, for a relay on this computer.
        let local = if cfg!(feature = "test-serve") {
            setting("PUSH_RELAY")
        } else {
            None
        };
        Self {
            relay: local.unwrap_or_else(|| RELAY.into()),
            minute: Duration::from_secs(60),
            pending: vec![],
            first: None,
            wake: Default::default(),
        }
    }
}

#[derive(Clone, Debug, PartialEq)]
enum Answer {
    Sent,
    /// The relay will never accept this handle again. The app has to register.
    Gone,
    Limit(Duration),
    Failed,
}
impl Answer {
    /// What the hub status says. None means that the last signal went through.
    fn problem(&self) -> Option<&'static str> {
        match self {
            Self::Sent => None,
            Self::Gone => Some("expired"),
            Self::Limit(_) => Some("limit"),
            Self::Failed => Some("unreachable"),
        }
    }
}

/// One signal for one phone.
struct Slot {
    due: Option<Instant>,
    /// Nothing is sent before this. A signal that comes earlier waits instead of getting lost.
    open: Instant,
    retried: bool,
    /// The oldest delivery that this signal is about.
    from: Option<i64>,
}
impl Slot {
    fn new(now: Instant) -> Self {
        Self {
            due: None,
            open: now,
            retried: false,
            from: None,
        }
    }
    fn ask(&mut self, now: Instant) {
        self.due = Some(now.max(self.open));
        self.retried = false;
    }
    /// Nothing is left to tell this phone.
    fn rest(&mut self) {
        self.due = None;
        self.from = None;
    }
    fn answered(&mut self, answer: &Answer, signal: Signal, now: Instant, minute: Duration) {
        self.due = None;
        match answer {
            Answer::Sent => self.open = now + minute * signal.minutes(),
            Answer::Gone => (),
            Answer::Limit(wait) => {
                self.open = now + *wait;
                self.due = Some(self.open);
            }
            // Once more after a minute. After that the next signal is enough.
            Answer::Failed if !self.retried => {
                self.retried = true;
                self.due = Some(now + minute);
            }
            Answer::Failed => self.retried = false,
        }
    }
}

impl Store {
    fn relayed(&self) -> bool {
        !self.push.relay.is_empty() && !self.c.dev
    }
    /// Nothing to wake: no extension, and no phone registered for the relay.
    pub(super) fn no_phones(&self) -> Result<bool> {
        Ok(!self.provided("notify")
            && (!self.relayed()
                || self.scalar("SELECT count(*) FROM push_handles WHERE dead=0", [])? == 0))
    }
    /// Never waits for the relay. `direct` is for an extension that sends its own pushes.
    pub(super) fn wake_phones(&mut self, signal: Signal, mut direct: V) -> Result<()> {
        if self.relayed() {
            if signal == Message && self.push.first.is_none() {
                self.push.first = Some(self.scalar(
                    "SELECT coalesce(max(seq) FILTER (WHERE json_extract(data,'$.messageId')=?),max(seq),0) FROM deliveries WHERE audience='phone'",
                    [s(&direct["id"])],
                )?);
            }
            if !self.push.pending.contains(&signal) {
                self.push.pending.push(signal);
            }
            self.push.wake.notify_one();
        }
        if self.provided("notify") {
            if self.relayed() && signal == Message {
                let skip = self.rung_by_relay()?;
                if !skip.is_empty() {
                    direct["skip"] = json!(skip);
                }
            }
            self.rpc("notify", direct)?;
        }
        Ok(())
    }
    /// Whether the owner has not yet read one of the messages from this delivery on.
    fn unheard(&self, from: i64) -> Result<bool> {
        Ok(self.scalar(
            "SELECT count(*) FROM deliveries d LEFT JOIN messages m ON m.id=json_extract(d.data,'$.messageId')
             LEFT JOIN owner_reads o ON o.room=json_extract(d.data,'$.channelId')
             WHERE d.audience='phone' AND d.seq>=? AND coalesce(json_extract(d.data,'$.messageSeq'),m.seq,9e18)>coalesce(o.readSeq,0)",
            [from],
        )? > 0)
    }
    /// Two apps of this hub on one phone must not both ring. These are the other apps on phones
    /// the relay reaches. `ring_other` rings them for each message the relay did not deliver.
    fn rung_by_relay(&self) -> Result<Vec<String>> {
        Ok(self
            .prepare(
                "SELECT device FROM push_direct WHERE node IN
                 (SELECT node FROM push_handles WHERE dead=0)",
            )?
            .query_map([], |r| r.get(0))?
            .collect::<rusqlite::Result<_>>()?)
    }
    /// False when this phone has no other app. Then the relay has to try again.
    fn ring_other(&mut self, device: &str) -> Result<bool> {
        if !self.provided("notify") {
            return Ok(false);
        }
        let only: Vec<String> = self
            .prepare("SELECT device FROM push_direct WHERE node=(SELECT node FROM push_handles WHERE device=?)")?
            .query_map([device], |r| r.get(0))?
            .collect::<rusqlite::Result<_>>()?;
        if only.is_empty() {
            return Ok(false);
        }
        self.rpc("notify", json!({"id":"1","read":false,"only":only}))?;
        Ok(true)
    }
    /// Remembers which phone an app registered with the extension is on.
    pub(super) fn push_direct(&self, device: &V, node: Option<String>) -> Result<()> {
        if self.relayed()
            && let (Some(device), Some(node)) = (device.as_str(), node)
        {
            self.execute(
                "INSERT OR REPLACE INTO push_direct VALUES(?,?)",
                [device, &node],
            )?;
        }
        Ok(())
    }
    /// Both ways a phone can register. An app takes projectId if it is its own, else the relay.
    pub(super) fn push_info(&mut self) -> Result<V> {
        let direct = self.rpc("push", V::Null);
        if !self.relayed() {
            return direct;
        }
        // An extension without push may not know the question at all.
        let mut info = direct.unwrap_or_default();
        if !flag(&info["enabled"]) {
            // Apps before the relay stop at a projectId that is not theirs.
            info = json!({"enabled":true,"projectId":""});
        }
        merge(
            &mut info,
            json!({"relay":self.push.relay,"phones":self.push_phones()?}),
        );
        Ok(info)
    }
    fn push_phones(&self) -> Result<Vec<V>> {
        self.rows(
            "SELECT device,problem,quietProblem,at FROM push_handles ORDER BY rowid",
            [],
        )
    }
    /// For `status` on the hub's computer. Null without a relay.
    pub(super) fn push_status(&self) -> Result<V> {
        if !self.relayed() {
            return Ok(V::Null);
        }
        let mut phones = self.push_phones()?;
        phones.iter_mut().for_each(|p| remove(p, "device"));
        Ok(json!({"relay":self.push.relay,"phones":phones}))
    }
    /// The app gives its handle again and again. `handle: null` forgets the phone.
    pub(super) fn push_device(&self, b: &V, node: Option<String>) -> Result<V> {
        fields(b, "device handle")?;
        let device = s(&b["device"]);
        if !regex::Regex::new("^[a-f0-9-]{36}$")?.is_match(device) {
            return Err(fail(400, "invalid device"));
        }
        if b["handle"].is_null() {
            self.execute("DELETE FROM push_handles WHERE device=?", [device])?;
            return Ok(json!({"ok":true}));
        }
        if !self.relayed() {
            return Err(fail(403, "disabled"));
        }
        let handle = s(&b["handle"]);
        if !(1..=2048).contains(&handle.len())
            || !handle
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || c == b'_' || c == b'-')
        {
            return Err(fail(400, "invalid handle"));
        }
        let dead = self.scalar(
            "SELECT count(*) FROM push_handles WHERE device=? AND handle=? AND dead=1",
            [device, handle],
        )?;
        if dead > 0 {
            return Ok(json!({"ok":false,"renew":true}));
        }
        self.execute(
            "INSERT INTO push_handles(device,handle) VALUES(?,?) ON CONFLICT(device) DO UPDATE
             SET handle=excluded.handle,dead=0,problem=NULL,quietProblem=NULL,at=NULL WHERE handle<>excluded.handle",
            [device, handle],
        )?;
        self.execute(
            "UPDATE push_handles SET node=? WHERE device=?",
            params![node, device],
        )?;
        Ok(json!({"ok":true}))
    }
    /// The handle is named too: the app may have replaced it while the request was running.
    fn push_result(&mut self, phone: &Phone, signal: Signal, answer: &Answer) -> Result<()> {
        let column = if signal == Message {
            "problem"
        } else {
            "quietProblem"
        };
        let before: Option<Option<String>> = self
            .query_row(
                &format!("SELECT {column} FROM push_handles WHERE device=? AND handle=?"),
                [&phone.device, &phone.handle],
                |r| r.get(0),
            )
            .optional()?;
        let problem = answer.problem();
        // The log names the change only, never the phone.
        let changed = before.is_some_and(|b| b.as_deref() != problem);
        if changed {
            eprintln!(
                "phone alerts ({}): {}",
                signal.path(),
                problem.unwrap_or("working")
            );
        }
        self.execute(
            &format!("UPDATE push_handles SET {column}=?,at=?,dead=max(dead,?) WHERE device=? AND handle=?"),
            params![problem, now(), *answer == Answer::Gone, phone.device, phone.handle],
        )?;
        Ok(())
    }
}

struct Phone {
    device: String,
    handle: String,
}

async fn send(
    client: &reqwest::Client,
    relay: &str,
    signal: Signal,
    handle: &str,
    minute: Duration,
) -> Answer {
    let request = client
        .post(format!("{relay}/v1/wake/{}", signal.path()))
        .body(handle.to_owned());
    let Ok(answer) = request.send().await else {
        return Answer::Failed;
    };
    match answer.status().as_u16() {
        200..=299 => Answer::Sent,
        400 | 410 => Answer::Gone,
        429 => {
            let wait = answer
                .headers()
                .get("retry-after")
                .and_then(|v| v.to_str().ok()?.parse().ok())
                .map_or(LIMIT_PAUSE, Duration::from_secs);
            Answer::Limit(wait.clamp(minute, DAY))
        }
        _ => Answer::Failed,
    }
}

async fn other_rang(h: &Hub, device: &str) -> bool {
    let device = device.to_owned();
    h.run(move |st| st.ring_other(&device))
        .await
        .unwrap_or(false)
}

/// The only place that talks to the relay. It holds no lock while it waits, so a slow or
/// missing relay never delays a chat.
pub(super) async fn run(h: Hub) -> Result<()> {
    let (relay, minute, wake) = h
        .run(|st| Ok((st.push.relay.clone(), st.push.minute, st.push.wake.clone())))
        .await?;
    if relay.is_empty() {
        return Ok(());
    }
    let client = reqwest::Client::builder()
        .redirect(reqwest::redirect::Policy::none())
        .timeout(Duration::from_secs(10))
        .build()?;
    let mut slots: HashMap<(String, Signal), Slot> = HashMap::new();
    loop {
        let next = slots.values().filter_map(|s| s.due).min();
        tokio::select! {
            _ = wake.notified() => (),
            _ = tokio::time::sleep_until(next.unwrap_or_else(Instant::now)), if next.is_some() => (),
        }
        let read = h.run(|st| {
            let phones = st
                .prepare("SELECT device,handle FROM push_handles WHERE dead=0 ORDER BY rowid")?
                .query_map([], |r| {
                    Ok(Phone {
                        device: r.get(0)?,
                        handle: r.get(1)?,
                    })
                })?
                .collect::<rusqlite::Result<Vec<_>>>()?;
            let first = st.push.first.take();
            Ok((phones, std::mem::take(&mut st.push.pending), first))
        });
        let Ok((phones, signals, first)) = read.await else {
            eprintln!("phone alerts: database unavailable");
            tokio::time::sleep(minute).await;
            wake.notify_one();
            continue;
        };
        slots.retain(|(device, _), _| phones.iter().any(|p| p.device == *device));
        let now = Instant::now();
        for phone in &phones {
            for signal in &signals {
                let slot = slots
                    .entry((phone.device.clone(), *signal))
                    .or_insert_with(|| Slot::new(now));
                // Who reads it at once, here or on another device, needs no alert.
                let grace = if *signal == Message {
                    minute / GRACE
                } else {
                    Duration::ZERO
                };
                slot.ask(now + grace);
                slot.from = slot.from.or(first.filter(|_| *signal == Message));
                // Over the daily limit. The other app rings now, so nothing may follow later.
                if *signal == Message && slot.open > now && other_rang(&h, &phone.device).await {
                    slot.rest();
                }
            }
        }
        for phone in phones {
            for signal in Signal::ALL {
                let key = (phone.device.clone(), signal);
                if !slots
                    .get(&key)
                    .and_then(|s| s.due)
                    .is_some_and(|due| due <= Instant::now())
                {
                    continue;
                }
                if let Some(from) = slots.get(&key).and_then(|s| s.from)
                    && !h.run(move |st| st.unheard(from)).await.unwrap_or(true)
                {
                    slots.entry(key).and_modify(Slot::rest);
                    continue;
                }
                let answer = send(&client, &relay, signal, &phone.handle, minute).await;
                if let Some(slot) = slots.get_mut(&key) {
                    slot.answered(&answer, signal, Instant::now(), minute);
                    if slot.due.is_none() {
                        slot.from = None;
                    }
                    if signal == Message
                        && answer != Answer::Sent
                        && other_rang(&h, &phone.device).await
                    {
                        slot.rest();
                    }
                }
                // A phone that wakes for a message fetches the read positions with it.
                if signal == Message
                    && answer == Answer::Sent
                    && let Some(reads) = slots.get_mut(&(phone.device.clone(), Reads))
                {
                    reads.due = None;
                }
                let gone = answer == Answer::Gone;
                let result = Phone {
                    device: phone.device.clone(),
                    handle: phone.handle.clone(),
                };
                if h.run(move |st| st.push_result(&result, signal, &answer))
                    .await
                    .is_err()
                {
                    eprintln!("phone alerts: status not saved");
                }
                if gone {
                    break;
                }
            }
        }
    }
}

#[cfg(test)]
#[path = "tests/push.rs"]
mod tests;
