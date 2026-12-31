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

/// Off, or deleted by the owner. Neither runs commands.
pub(super) fn inactive(ext: &V) -> bool {
    ext["enabled"] == false || flag(&ext["deleted"])
}

/// The switch for watchers sits beside them, not in the channel list.
fn channel_surfaces(entry: &V) -> Vec<&str> {
    items(&entry["surfaces"])
        .iter()
        .filter(|surface| surface["kind"] != "watchers")
        .map(|surface| s(&surface["id"]))
        .collect()
}

const LISTED: u8 = 3;

/// Tasks, alerts and pinned channels used to be drawn above the others, whatever
/// the saved order said. They start from there until the owner first saves an order
/// that holds every channel. Tasks and alerts that arrive later also start on top.
fn front(row: &V, prefs: &V, pinned: impl Fn(&str) -> bool) -> u8 {
    let unified = flag(&prefs["@unified"]);
    if unified && items(&prefs["@order"]).contains(&row["id"]) {
        return LISTED;
    }
    let surface = &row["surfaces"][0];
    match (s(&surface["kind"]), s(&surface["id"])) {
        ("tasks", _) => 0,
        ("alerts", _) | (_, "alerts") => 1,
        (_, id) if !unified && pinned(id) => 2,
        _ => LISTED,
    }
}

impl Store {
    fn preferences_file(&self) -> PathBuf {
        self.c.dir.join("extension-preferences.json")
    }

    pub(super) fn save_preferences(&self, prefs: &V) -> Result<()> {
        atomic(&self.preferences_file(), &serde_json::to_vec(prefs)?)
    }

    pub(super) fn preferences(&self) -> Result<V> {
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
            if items(&prefs["@deleted"]).contains(&ext["id"]) {
                ext["deleted"] = json!(true);
            } else {
                remove(ext, "deleted");
            }
        }
        Ok(())
    }

    pub fn capabilities(&mut self) -> Result<V> {
        let profile = json!(self.c.profile);
        let mut extensions = if let Some(provider) = self.controls_provider().map(str::to_owned) {
            let mut registry = self.rpc("extensions", json!({"screens":self.named_screens()}))?;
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
            self.overlay(entries)?;
            registry
        } else {
            V::Array(self.local_extensions(&self.preferences()?)?)
        };
        self.collect_manifests(&mut extensions)?;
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
        let (off, on): (Vec<_>, Vec<_>) = items(&extensions)
            .iter()
            .partition(|e| e["enabled"] == false);
        self.quiet = off
            .into_iter()
            .flat_map(|e| ["surfaces", "channels", "spaces"].map(|key| items(&e[key])))
            .flatten()
            .map(|v| v.as_str().unwrap_or(s(&v["id"])).to_owned())
            .collect();
        for surface in on.into_iter().flat_map(|e| items(&e["surfaces"])) {
            self.quiet.remove(s(&surface["id"]));
        }
        self.quiet.remove("chat");
        // Tells the app that it can delete a channel here and bring it back.
        let mut out = json!({"assistantId":self.c.profile.assistant_id,"profile":profile,"extensions":extensions,
                "channelDelete":!self.c.dev,"buttons":if self.c.dev {json!([])} else {json!(buttons::load(&self.c).0)},"knowledge":self.offers_about()?,
                "commitments":self.offers_commitments()?,"voice":voice::available(&self.c),
                "settings":if self.c.dev {V::Null} else {json!({"revision":self.setting_revision()?})}});
        if call::available(&self.c) {
            out["call"] = json!(true)
        }
        if call::operates_phone(&self.c) {
            out["phone"] = json!(true)
        }
        Ok(out)
    }

    /// A provider keeps the places and switches of everything it is told about.
    /// Extensions from files are told to it like screens.
    fn named_screens(&self) -> Vec<V> {
        let mut list = self.screen_list();
        list.extend(
            self.files
                .entries
                .iter()
                .map(|e| json!({"id":e.id,"title":e.name})),
        );
        list
    }
    /// Puts what the files say into the list of the provider.
    fn overlay(&mut self, entries: &mut Vec<V>) -> Result<()> {
        if self.files.entries.is_empty() {
            return Ok(());
        }
        let mut rows = self.local_extensions(&self.preferences()?)?;
        rows.retain(|r| self.has_file(s(&r["id"])));
        let holds = |r: &V, id: &V| items(&r["surfaces"]).iter().any(|x| x["id"] == *id);
        // Such a channel is part of its extension, not one of its own.
        entries.retain(|e| {
            let own = items(&e["surfaces"]);
            self.has_file(s(&e["id"]))
                || own.is_empty()
                || !own.iter().all(|x| rows.iter().any(|r| holds(r, &x["id"])))
        });
        for mut row in rows {
            let Some(old) = entries.iter_mut().find(|e| e["id"] == row["id"]) else {
                entries.push(row);
                continue;
            };
            row["enabled"] = old["enabled"].clone();
            if flag(&old["deleted"]) {
                row["deleted"] = json!(true)
            } else {
                remove(&mut row, "deleted")
            }
            if let Some(ext) = self.c.extensions.iter_mut().find(|e| e["id"] == row["id"]) {
                ext["enabled"] = row["enabled"].clone();
                if flag(&row["deleted"]) {
                    ext["deleted"] = json!(true)
                } else {
                    remove(ext, "deleted")
                }
            }
            *old = row;
        }
        Ok(())
    }

    /// A channel that is off or deleted still stores what arrives. It never reaches
    /// a device, and what is unread there stays out of the badge total.
    pub(super) fn sync_quiet(&mut self) -> Result<()> {
        self.capabilities().map(drop)
    }

    /// Whether a new message may wake the owner's devices.
    pub(super) fn reaches_phone(&self, room: &str, question: bool) -> Result<bool> {
        if room == "chat" || spoken::is(room) {
            return Ok(true);
        }
        // Nobody can open the channel of the foreman.
        if room == foreman::ROOM {
            return Ok(false);
        }
        // The chat tells how it ends. Everything after that is only in the thread.
        if works::is(room) {
            return Ok(question || self.work(room)?["told"] == 1);
        }
        if !question && !flag(&self.c.channel(room)["notify"]) || self.quiet.contains(room) {
            return Ok(false);
        }
        // A post is as quiet as its forum.
        let forum = self
            .query_row("SELECT forum FROM rooms WHERE id=?", [room], |r| {
                r.get::<_, Option<String>>(0)
            })
            .optional()?
            .flatten();
        Ok(forum.is_none_or(|id| !self.quiet.contains(&id)))
    }

    fn local_extensions(&self, prefs: &V) -> Result<Vec<V>> {
        let mut rows = self.c.extensions.clone();
        let listed = |rows: &[V], id: &str| rows.iter().any(|r| r["id"] == id);
        if self.builtin_library() && !listed(&rows, "library") {
            rows.push(json!({"id":"library","name":"예약된 일과 기억","description":"시간 맞춰 하는 일과 기억 보기",
                "enabled":prefs["library"].as_bool().unwrap_or(true),"channels":[],"spaces":[],
                "commands":[],"features":[],"surfaces":[]}));
        }
        if self.has_programs() && !listed(&rows, "watchers") {
            rows.push(json!({"id":"watchers","name":"계속 지켜보기","description":"확장이 돌리는 프로그램",
                "enabled":prefs["watchers"].as_bool().unwrap_or(true),"channels":[],"spaces":[],
                "commands":[],"features":[],"surfaces":[]}));
        }
        let nav = self.rows("SELECT id,label,position FROM navigation", [])?;
        let navigation: HashMap<_, _> = nav.iter().map(|r| (s(&r["id"]), r)).collect();
        let docs = self.rows("SELECT s.id, s.archived, json_extract(s.data,'$.title') title,
            json_extract(s.data,'$.forum') forum, json_extract(s.data,'$.kind') kind,
            json_extract(s.data,'$.placement') placement FROM spaces s
            LEFT JOIN navigation n ON n.id=s.id WHERE json_extract(s.data,'$.forum')=1 OR json_extract(s.data,'$.attached')=0
            ORDER BY n.position IS NULL,n.position,s.rowid",[])?;
        let spaces: HashMap<_, _> = docs
            .iter()
            .enumerate()
            .map(|(i, d)| (s(&d["id"]), (i, d)))
            .collect();
        let archived = |id: &str| spaces.get(id).is_some_and(|(_, d)| d["archived"] == 1);
        let removed = |id: &str| items(&prefs["@deleted"]).iter().any(|v| v == id);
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
            surfaces.retain(|surface| {
                let id = s(&surface["id"]);
                valid_id(id) && claimed.insert(id.to_owned())
            });
            // An archived document is a deleted channel. One of several leaves the
            // entry and is listed on its own below.
            let gone = !surfaces.is_empty() && surfaces.iter().all(|v| archived(s(&v["id"])));
            surfaces.retain_mut(|surface| {
                let id = s(&surface["id"]);
                if !gone && archived(id) {
                    claimed.remove(id);
                    return false;
                }
                let doc = spaces.get(id).map(|x| x.1);
                let title = doc
                    .and_then(|d| d["title"].as_str())
                    .or_else(|| navigation.get(id).and_then(|r| r["label"].as_str()))
                    .or_else(|| surface["title"].as_str())
                    .unwrap_or(s(&ext["name"]));
                let mut told = json!({"kind":surface["kind"],"id":id,"title":title});
                if surface["input"] == false {
                    told["input"] = json!(false);
                }
                *surface = told;
                true
            });
            ext["surfaces"] = V::Array(surfaces);
            ext["deleted"] = json!(gone || removed(s(&ext["id"])));
        }
        for doc in &docs {
            let id = s(&doc["id"]);
            if claimed.contains(id) {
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
              "spaces":[id],"commands":[],"features":[],"deleted":doc["archived"]==1,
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
                    "enabled":prefs[id].as_bool().unwrap_or(true),"deleted":removed(id),"screens":[id],"channels":[],"spaces":[],
                    "commands":[],"features":[],"surfaces":[{"kind":"screen","id":id,"title":screen["title"]}]}));
            }
        }
        for row in &mut rows {
            // Apps that cannot delete see a channel that is off.
            if flag(&row["deleted"]) {
                row["enabled"] = json!(false);
            } else {
                remove(row, "deleted");
            }
        }
        let saved: HashMap<_, _> = items(&prefs["@order"])
            .iter()
            .enumerate()
            .map(|(i, v)| (s(v), i))
            .collect();
        let pinned = |id: &str| {
            spaces
                .get(id)
                .is_some_and(|(_, d)| d["placement"] == "pinned")
        };
        rows.sort_by_cached_key(|row| {
            let first = front(row, prefs, pinned);
            if let Some(pos) = saved.get(s(&row["id"])) {
                return (first, 0, *pos);
            }
            let surface = &row["surfaces"][0];
            let id = s(&surface["id"]);
            let (group, pos) = match s(&surface["kind"]) {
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
            };
            (first, group, pos)
        });
        Ok(rows)
    }

    pub(super) fn change_extension(&mut self, change: ExtensionChange) -> Result<()> {
        match &change {
            ExtensionChange::Delete { id, deleted } => self.delete_channel(id, *deleted)?,
            ExtensionChange::Toggle { id, enabled } => {
                // An app that cannot restore turns the channel on instead.
                if *enabled && flag(&self.extension(id)?["deleted"]) {
                    self.delete_channel(id, false)?;
                }
                self.save_extension(change)?;
            }
            ExtensionChange::Reorder { .. } => self.save_extension(change)?,
        }
        self.sync_quiet()
    }

    fn extension(&mut self, id: &str) -> Result<V> {
        items(&self.capabilities()?["extensions"])
            .iter()
            .find(|e| e["id"] == id)
            .cloned()
            .ok_or_else(bad_change)
    }

    /// A channel the owner made is archived with its document, which also stops its
    /// refresh. One from the settings file or a screen file is only marked, so the
    /// file stays as it is.
    fn delete_channel(&mut self, id: &str, deleted: bool) -> Result<()> {
        let entry = self.extension(id)?;
        let surfaces = channel_surfaces(&entry);
        check(!surfaces.is_empty(), 400).map_err(|_| bad_change())?;
        if flag(&entry["deleted"]) == deleted {
            return Ok(());
        }
        let registered =
            entry["screens"].is_array() || self.c.extensions.iter().any(|e| e["id"] == id);
        if !registered || !deleted {
            for id in surfaces {
                let revision = self
                    .query_row(
                        "SELECT json_extract(data,'$.revision') FROM spaces WHERE id=? AND archived=?",
                        params![id, !deleted],
                        |r| r.get::<_, i64>(0),
                    )
                    .optional()?;
                if let Some(revision) = revision {
                    let cmd = if deleted { "archive" } else { "restore" };
                    self.edit_space(id, cmd, &json!({"revision":revision}), false, false)?;
                }
            }
        }
        if registered {
            self.save_extension(ExtensionChange::Delete {
                id: id.to_owned(),
                deleted,
            })?;
        }
        Ok(())
    }

    pub(super) fn save_extension(&mut self, change: ExtensionChange) -> Result<()> {
        if self.controls_provider().is_some() {
            let mut request = serde_json::to_value(change)?;
            request["screens"] = V::Array(self.named_screens());
            return self.rpc("setExtension", request).map(drop);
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
            ExtensionChange::Delete { id, deleted } => {
                let mut marks = items(&prefs["@deleted"]).to_vec();
                marks.retain(|v| *v != id);
                if deleted {
                    marks.push(json!(id));
                }
                prefs["@deleted"] = V::Array(marks);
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
                // Write down the places the owner sees now, then fill in the new order.
                let pinned = self.rows(
                    "SELECT id FROM spaces WHERE json_extract(data,'$.placement')='pinned'",
                    [],
                )?;
                let pinned = |id: &str| pinned.iter().any(|r| r["id"] == id);
                let mut slots: Vec<V> = rows
                    .iter()
                    .filter(|row| front(row, &prefs, pinned) < LISTED)
                    .map(|row| row["id"].clone())
                    .collect();
                for id in items(&prefs["@order"])
                    .iter()
                    .cloned()
                    .chain(ids.iter().map(|id| json!(id)))
                {
                    if !slots.contains(&id) {
                        slots.push(id)
                    }
                }
                let mut next = order.iter();
                for id in &mut slots {
                    if requested.contains(s(id)) {
                        *id = json!(next.next().ok_or_else(bad_change)?)
                    }
                }
                prefs["@order"] = V::Array(slots);
                prefs["@unified"] = json!(true);
            }
        }
        self.save_preferences(&prefs)?;
        self.load_extension_preferences()
    }
}
