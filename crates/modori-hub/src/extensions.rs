//! Public channel layout for a standalone hub. An owner installation delegates
//! its catalog and preferences to the same local provider as the legacy hub.
use super::*;
use modori_protocol::ExtensionChange;
use std::collections::{HashMap, HashSet};

/// Listed but off until the owner turns it on. An installation that registers
/// its own alerts extension or channel keeps its own settings.
pub(super) fn builtin_alerts(settings: &V) -> Option<V> {
    let taken = items(&settings["extensions"])
        .iter()
        .any(|e| e["id"] == "alerts" || items(&e["channels"]).iter().any(|c| c["id"] == "alerts"));
    (!taken).then(|| {
        json!({"id":"alerts","name":"알림","description":"새 소식 모음. 꺼도 기록은 남아요","enabled":false,
            "channels":[{"id":"alerts","title":"알림","kind":"chat","readOnly":true}],
            "surfaces":[{"kind":"alerts","id":"alerts"}]})
    })
}

fn bad_change() -> anyhow::Error {
    fail(400, "invalid control")
}

impl Store {
    fn preferences_file(&self) -> PathBuf {
        self.c.dir.join("extension-preferences.json")
    }

    fn preferences(&self) -> Result<V> {
        let file = self.preferences_file();
        if file.try_exists()? {
            let prefs = read_json(file)?;
            check(prefs.is_object(), 503)?;
            Ok(prefs)
        } else {
            Ok(json!({}))
        }
    }

    pub fn load_extension_preferences(&mut self) -> Result<()> {
        let prefs = self.preferences()?;
        for ext in &mut self.c.extensions {
            if let Some(enabled) = prefs[s(&ext["id"])].as_bool() {
                ext["enabled"] = json!(enabled);
            }
        }
        Ok(())
    }

    pub fn capabilities(&mut self) -> Result<V> {
        let profile = json!(self.c.profile);
        let mut extensions = if let Some(provider) = self.controls_provider().map(str::to_owned) {
            let mut registry = self.rpc("extensions", json!({"screens":self.screen_list()}))?;
            let entries = registry
                .as_array_mut()
                .ok_or_else(|| fail(503, "extensions unavailable"))?;
            // Earlier installs have one aggregate manifest. New installs have
            // one per channel. Neither may override a disabled provider entry.
            for ext in &self.c.extensions {
                if ext["id"] != provider && !entries.iter().any(|e| e["id"] == ext["id"]) {
                    entries.push(ext.clone());
                }
            }
            registry
        } else {
            V::Array(self.local_extensions(&self.preferences()?)?)
        };
        // A screen's own name comes from its file. A name the owner chose wins.
        for ext in extensions.as_array_mut().into_iter().flatten() {
            for surface in ext["surfaces"].as_array_mut().into_iter().flatten() {
                if surface["kind"] == "screen"
                    && let Some(title) = self
                        .query_row(
                            "SELECT label FROM navigation WHERE id=?",
                            [s(&surface["id"])],
                            |r| r.get::<_, Option<String>>(0),
                        )
                        .optional()?
                        .flatten()
                {
                    surface["title"] = json!(title);
                }
            }
        }
        self.quiet = items(&extensions)
            .iter()
            .filter(|e| e["enabled"] == false)
            .flat_map(|e| items(&e["surfaces"]))
            .filter(|surface| surface["kind"] == "alerts")
            .map(|surface| s(&surface["id"]).to_owned())
            .collect();
        Ok(
            json!({"assistantId":self.c.profile.assistant_id,"profile":profile,"extensions":extensions}),
        )
    }

    /// An alerts feed that is off still stores what arrives. It never reaches a
    /// device, and what is unread there stays out of the badge total.
    pub(super) fn sync_quiet(&mut self) -> Result<()> {
        self.capabilities().map(drop)
    }

    /// A channel that asks for phone notifications, unless the owner turned it off.
    pub(super) fn notifies(&self, room: &str) -> bool {
        flag(&self.c.channel(room)["notify"]) && !self.quiet.contains(room)
    }

    fn local_extensions(&self, prefs: &V) -> Result<Vec<V>> {
        let mut rows = self.c.extensions.clone();
        if self.builtin_library() {
            rows.push(json!({"id":"library","name":"예약된 일과 기억","description":"시간 맞춰 하는 일과 기억 보기",
                "enabled":prefs["library"].as_bool().unwrap_or(true),"channels":[],"spaces":[],
                "commands":[],"features":[],"surfaces":[]}));
        }
        let nav = self.rows("SELECT id,label,position FROM navigation", [])?;
        let navigation: HashMap<_, _> = nav.iter().map(|r| (s(&r["id"]), r)).collect();
        let docs = self.rows("SELECT s.id, s.archived, json_extract(s.data,'$.title') title,
            json_extract(s.data,'$.forum') forum, json_extract(s.data,'$.kind') kind FROM spaces s
            LEFT JOIN navigation n ON n.id=s.id WHERE json_extract(s.data,'$.forum')=1 OR json_extract(s.data,'$.attached')=0
            ORDER BY n.position IS NULL,n.position,s.rowid",[])?;
        let spaces: HashMap<_, _> = docs
            .iter()
            .enumerate()
            .map(|(i, d)| (s(&d["id"]), (i, d)))
            .collect();
        let mut claimed = HashSet::from([String::from("chat")]);
        for ext in &mut rows {
            // A legacy channel and its attached document are one destination.
            let mut surfaces = if let Some(explicit) = ext["surfaces"].as_array() {
                explicit.clone()
            } else {
                let mut targets = vec![];
                for ch in items(&ext["channels"]) {
                    targets.push(json!({"kind":ch["kind"],"id":ch["id"],"title":ch["title"]}));
                }
                for id in items(&ext["spaces"])
                    .iter()
                    .chain(items(&ext["managedSpaces"]))
                {
                    if !targets.iter().any(|v| v["id"] == *id) {
                        targets.push(json!({"kind":"space","id":id}));
                    }
                }
                targets
            };
            surfaces.retain_mut(|surface| {
                let id = s(&surface["id"]);
                if !valid_id(id) || !claimed.insert(id.to_owned()) {
                    return false;
                }
                let doc = spaces.get(id).map(|x| x.1);
                if doc.is_some_and(|d| d["archived"] == 1) {
                    return false;
                }
                let title = doc
                    .and_then(|d| d["title"].as_str())
                    .or_else(|| navigation.get(id).and_then(|r| r["label"].as_str()))
                    .or_else(|| surface["title"].as_str())
                    .unwrap_or(s(&ext["name"]));
                *surface = json!({"kind":surface["kind"],"id":id,"title":title});
                true
            });
            ext["surfaces"] = V::Array(surfaces);
        }
        for doc in &docs {
            let id = s(&doc["id"]);
            if doc["archived"] == 1 || claimed.contains(id) {
                continue;
            }
            let key = if rows.iter().any(|r| r["id"] == id) {
                format!("space:{id}")
            } else {
                id.to_owned()
            };
            let forum = doc["forum"] == 1;
            let kind = if forum && doc["kind"] != "html" {
                "forum"
            } else {
                "space"
            };
            rows.push(json!({"id":key,"name":doc["title"],"description":"직접 만든 채널",
              "enabled":prefs[&key].as_bool().unwrap_or(true),"channels":if forum {vec![id]} else {vec![]},
              "spaces":[id],"commands":[],"features":[],
              "surfaces":[{"kind":kind,"id":id,"title":doc["title"]}]}));
        }
        if !self.c.dev {
            for screen in self.screen_list() {
                let id = s(&screen["id"]);
                if claimed.contains(id)
                    || spaces.contains_key(id)
                    || rows.iter().any(|row| row["id"] == id)
                {
                    continue;
                }
                rows.push(json!({"id":id,"name":screen["title"],"description":screen["description"],
                    "enabled":prefs[id].as_bool().unwrap_or(true),"screens":[id],"channels":[],"spaces":[],
                    "commands":[],"features":[],"surfaces":[{"kind":"screen","id":id,"title":screen["title"]}]}));
            }
        }
        let saved: HashMap<_, _> = items(&prefs["@order"])
            .iter()
            .enumerate()
            .map(|(i, v)| (s(v), i))
            .collect();
        rows.sort_by_key(|row| {
            if let Some(pos) = saved.get(s(&row["id"])) {
                return (0, *pos);
            }
            let surface = &row["surfaces"][0];
            let id = s(&surface["id"]);
            match s(&surface["kind"]) {
                "space" | "forum" => (1, spaces.get(id).map_or(usize::MAX, |x| x.0)),
                "chat" | "alerts" => (
                    2,
                    navigation
                        .get(id)
                        .and_then(|r| r["position"].as_u64())
                        .map_or(usize::MAX, |x| x as usize),
                ),
                "" => (4, 0),
                _ => (3, 0),
            }
        });
        Ok(rows)
    }

    pub(super) fn change_extension(&mut self, change: ExtensionChange) -> Result<()> {
        if self.controls_provider().is_some() {
            let mut request = serde_json::to_value(change)?;
            request["screens"] = V::Array(self.screen_list());
            self.rpc("setExtension", request)?;
            return self.sync_quiet();
        }
        let mut prefs = self.preferences()?;
        let rows = self.local_extensions(&prefs)?;
        match change {
            ExtensionChange::Toggle { id, enabled } => {
                if !rows.iter().any(|e| e["id"] == id) {
                    return Err(bad_change());
                }
                prefs[&id] = json!(enabled);
            }
            ExtensionChange::Reorder { order } => {
                let ids: Vec<_> = rows
                    .iter()
                    .filter(|e| !items(&e["surfaces"]).is_empty())
                    .map(|e| s(&e["id"]))
                    .collect();
                let requested: HashSet<_> = order.iter().map(String::as_str).collect();
                if !(1..=500).contains(&order.len())
                    || requested.len() != order.len()
                    || !requested.iter().all(|id| ids.contains(id))
                {
                    return Err(bad_change());
                }
                let mut slots = items(&prefs["@order"]).to_vec();
                for id in ids {
                    if !slots.iter().any(|v| v == id) {
                        slots.push(json!(id))
                    }
                }
                let mut next = order.iter();
                for id in &mut slots {
                    if requested.contains(s(id)) {
                        *id = json!(next.next().ok_or_else(bad_change)?)
                    }
                }
                prefs["@order"] = V::Array(slots);
            }
        }
        atomic(&self.preferences_file(), &serde_json::to_vec(&prefs)?)?;
        self.load_extension_preferences()?;
        self.sync_quiet()
    }
}
