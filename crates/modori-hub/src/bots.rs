//! Which AI answers in a channel. Most channels are the assistant's. A channel
//! of an extension can name another AI, and every piece of work that is handed
//! over has a hidden channel of its own, see `works.rs`. Both talk to their AI
//! in the way the hub always did, with that AI's own tools and permissions.
use super::*;
use std::collections::HashMap;

#[derive(Clone, PartialEq, Debug)]
pub struct Bot {
    pub program: String,
    pub choice: models::Choice,
    /// Where it works. The assistant's working folder when nothing is named.
    pub folder: Option<PathBuf>,
    /// For work: the channel that asked for it, which hears of its questions
    /// and its end.
    pub home: Option<String>,
}
pub type Bots = Arc<Mutex<HashMap<String, Bot>>>;

/// `"ai"` of a channel: the name alone, or with a model and effort.
#[derive(serde::Deserialize, Clone)]
#[serde(untagged)]
pub enum Named {
    Name(String),
    Full(Full),
}
#[derive(serde::Deserialize, Clone)]
#[serde(deny_unknown_fields)]
pub struct Full {
    program: String,
    model: Option<String>,
    effort: Option<String>,
    folder: Option<String>,
}
/// `~` is the user's own folder.
pub fn path(text: &str) -> Option<PathBuf> {
    let text = text.trim();
    let path = match text.strip_prefix('~') {
        Some(rest) => home().ok()?.join(rest.trim_start_matches(['/', '\\'])),
        None => PathBuf::from(text),
    };
    path.is_absolute().then_some(path)
}
impl Named {
    pub fn bot(&self) -> Result<Bot, String> {
        let (program, model, effort, folder) = match self {
            Self::Name(name) => (name, &None, &None, &None),
            Self::Full(f) => (&f.program, &f.model, &f.effort, &f.folder),
        };
        if !engine::ENGINES.iter().any(|(id, _)| id == program) {
            return Err("ai는 claude, codex, agy, omo, pi 중 하나".into());
        }
        let folder = folder
            .as_ref()
            .map(|f| path(f).ok_or("ai의 folder는 전체 경로나 ~로 시작하는 경로"))
            .transpose()?;
        Ok(Bot {
            program: program.clone(),
            choice: models::Choice {
                model: model.clone(),
                effort: effort.clone(),
            },
            folder,
            home: None,
        })
    }
}
impl Config {
    pub fn bot(&self, room: &str) -> Option<Bot> {
        self.bots.lock().ok()?.get(room).cloned()
    }
    /// The channels of extensions that name an AI. Work stays as it is.
    pub fn name_bots(&self, named: Vec<(String, Bot)>) {
        if let Ok(mut bots) = self.bots.lock() {
            bots.retain(|_, b| b.home.is_some());
            bots.extend(named);
        }
    }
    pub fn add_bot(&self, room: &str, bot: Bot) {
        if let Ok(mut bots) = self.bots.lock() {
            bots.insert(room.into(), bot);
        }
    }
}
