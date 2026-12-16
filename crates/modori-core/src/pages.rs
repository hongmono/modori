//! The most recent page is safe to reuse only for the exact room revision.
//! Keep message contents out of the on-disk settings store.
use std::collections::VecDeque;

#[derive(Default)]
pub(crate) struct Pages(VecDeque<(String, String, String)>);
impl Pages {
    pub fn save(&mut self, room: String, version: String, page: &str) {
        self.0.retain(|(key, _, _)| key != &room);
        if page.len() <= 1024 * 1024 {
            self.0.push_front((room, version, page.to_owned()));
            self.0.truncate(5);
        }
    }
    pub fn get(&mut self, room: &str, version: &str) -> Option<String> {
        let index = self.0.iter().position(|(id, _, _)| id == room)?;
        let item = self.0.remove(index)?;
        if item.1 != version {
            return None;
        }
        let raw = item.2.clone();
        self.0.push_front(item);
        Some(raw)
    }
    pub fn evict(&mut self, room: &str) {
        self.0.retain(|(id, _, _)| id != room);
    }
}
