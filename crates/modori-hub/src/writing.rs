//! Replies while they are written. The app shows them at once and puts the whole
//! message in their place when it comes. They are kept in memory only: after a
//! restart the message itself is what counts. An app that does not know the event
//! `chat.writing` leaves it out and gets whole replies as before.
use super::*;
use std::collections::BTreeMap;
use tokio::sync::watch;

#[derive(Clone)]
pub struct Writing(watch::Sender<BTreeMap<String, Draft>>);
#[derive(Clone, Default)]
pub struct Draft {
    /// Counts the changes, so that each reader tells only what is new.
    turn: u64,
    /// Nothing once it is over.
    text: Option<String>,
    /// The message that took its place.
    message: Option<String>,
}
impl Default for Writing {
    fn default() -> Self {
        Self(watch::channel(BTreeMap::new()).0)
    }
}
impl Writing {
    /// Before the first word the text is empty, and the app shows that somebody writes.
    pub fn show(&self, room: &str, text: &str) {
        self.change(room, |d| {
            let new = d.text.as_deref() != Some(text);
            d.text = Some(text.into());
            d.message = None;
            new
        });
    }
    /// The reply is whole, or will not come.
    pub fn over(&self, room: &str, message: Option<&str>) {
        self.change(room, |d| {
            let open = d.text.take().is_some();
            // The end of the turn does not take back which message it became.
            if open {
                d.message = message.map(str::to_owned);
            }
            open
        });
    }
    fn change(&self, room: &str, f: impl FnOnce(&mut Draft) -> bool) {
        self.0.send_if_modified(|all| {
            let d = all.entry(room.into()).or_default();
            let new = f(d);
            d.turn += u64::from(new);
            new
        });
    }
    pub fn reader(&self) -> Reader {
        let from = self.0.subscribe();
        // What ended before is of no use to somebody who comes now.
        let seen = from
            .borrow()
            .iter()
            .filter(|(_, d)| d.text.is_none())
            .map(|(room, d)| (room.clone(), d.turn))
            .collect();
        Reader { from, seen }
    }
}
pub struct Reader {
    from: watch::Receiver<BTreeMap<String, Draft>>,
    seen: BTreeMap<String, u64>,
}
impl Reader {
    /// Returns when something changed since `news`.
    pub async fn changed(&mut self) {
        if self.from.changed().await.is_err() {
            std::future::pending::<()>().await;
        }
    }
    pub fn news(&mut self) -> Vec<V> {
        let all = self.from.borrow_and_update();
        let mut out = vec![];
        for (room, d) in all.iter() {
            if self.seen.insert(room.clone(), d.turn) != Some(d.turn) {
                out.push(json!({"room":room,"text":d.text,"message":d.message}));
            }
        }
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn a_reader_hears_the_latest_state_once() {
        let w = Writing::default();
        w.show("chat", "하나");
        w.over("chat", None);
        let mut late = w.reader();
        assert!(late.news().is_empty());
        w.show("chat", "둘");
        w.show("chat", "둘 셋");
        assert_eq!(
            late.news(),
            [json!({"room":"chat","text":"둘 셋","message":null})]
        );
        assert!(late.news().is_empty());
        w.over("chat", Some("m1"));
        w.over("chat", None);
        assert_eq!(
            late.news(),
            [json!({"room":"chat","text":null,"message":"m1"})]
        );
    }
}
