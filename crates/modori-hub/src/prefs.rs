//! The settings of the app, kept by the hub, so that they can be changed by words
//! and are the same on every device of the owner.
//!
//! The app does what a setting says, so the app also says which ones it has: each
//! device sends its list with the values it uses. A new setting of the app needs
//! nothing here. A value belongs to all devices or to one, which then goes first.
use super::*;
use std::collections::BTreeMap;

/// What the assistant is like is kept in its profile and not by a device.
const PROFILE: &str = "assistant.";
/// Under a change that was made by words.
const UNDO: &str = "되돌리기";
const EVERYWHERE: &str = "모든 기기";
/// Longest list of one device.
const MOST: usize = 120;

fn plain(v: &V) -> bool {
    v.is_boolean() || v.is_i64() || v.as_str().is_some_and(|t| t.chars().count() <= 2000)
}
/// A model writes `true`, `"true"` or the word that the user sees.
fn text(v: &V) -> String {
    v.as_str().map_or_else(|| v.to_string(), str::to_owned)
}
/// The value among those a setting can have.
fn pick(setting: &V, wanted: &V) -> Option<V> {
    let wanted = text(wanted);
    if setting["options"].is_null() {
        let wanted = wanted.trim();
        let fits = match s(&setting["id"]) {
            "assistant.color" => {
                wanted.len() == 7
                    && wanted.starts_with('#')
                    && wanted[1..].bytes().all(|b| b.is_ascii_hexdigit())
            }
            "assistant.tone" => wanted.encode_utf16().count() <= 2000,
            "assistant.address" => wanted.encode_utf16().count() <= 100 && !wanted.contains('\n'),
            _ => {
                !wanted.is_empty() && wanted.encode_utf16().count() <= 100 && !wanted.contains('\n')
            }
        };
        return (fits && !wanted.chars().any(|c| c.is_control() && c != '\n'))
            .then(|| json!(wanted));
    }
    let options = items(&setting["options"]);
    let by = |key: &str| options.iter().find(|o| text(&o[key]) == wanted);
    by("value")
        .or_else(|| by("label"))
        .map(|o| o["value"].clone())
}
/// The word for a value.
fn word(setting: &V, value: &V) -> String {
    let option = items(&setting["options"])
        .iter()
        .find(|o| o["value"] == *value);
    match option {
        Some(o) => s(&o["label"]).to_owned(),
        None if s(value).is_empty() && value.is_string() => "없음".into(),
        None => text(value),
    }
}
fn listed(list: &V) -> Result<()> {
    let list = list.as_array().ok_or_else(|| fail(400, "invalid list"))?;
    check(list.len() <= MOST, 400)?;
    let mut seen = std::collections::HashSet::new();
    for e in list {
        fields(e, "id name group about options value each own")?;
        let id = s(&e["id"]);
        check(
            (1..=40).contains(&id.len())
                && id.bytes().all(|b| b.is_ascii_alphanumeric())
                && seen.insert(id),
            400,
        )?;
        label(&e["name"], 60)?;
        label(&e["group"], 60)?;
        check(
            e["about"].is_null() || e["about"].as_str().is_some_and(|t| t.len() <= 600),
            400,
        )?;
        let options = items(&e["options"]);
        check((2..=24).contains(&options.len()), 400)?;
        for o in options {
            fields(o, "value label")?;
            label(&o["label"], 60)?;
            check(plain(&o["value"]), 400)?;
        }
        check(options.iter().any(|o| o["value"] == e["value"]), 400)?;
    }
    Ok(())
}

/// A device and what its app can be set to.
struct Device {
    id: String,
    name: String,
    list: Vec<V>,
}
impl Device {
    fn setting(&self, id: &str) -> Option<&V> {
        self.list.iter().find(|e| e["id"] == id)
    }
}

impl Store {
    fn setting_devices(&self) -> Result<Vec<Device>> {
        let mut names = BTreeMap::<String, usize>::new();
        self.rows("SELECT * FROM setting_devices ORDER BY added,id", [])?
            .iter()
            .map(|r| {
                let name = s(&r["name"]).to_owned();
                let n = names.entry(name.clone()).or_default();
                *n += 1;
                Ok(Device {
                    id: s(&r["id"]).into(),
                    name: if *n == 1 { name } else { format!("{name} {n}") },
                    list: serde_json::from_str(s(&r["list"]))?,
                })
            })
            .collect()
    }
    fn setting_row(&self, device: &str, key: &str) -> Result<Option<V>> {
        let row: Option<String> = self
            .query_row(
                "SELECT value FROM settings WHERE device=? AND key=?",
                [device, key],
                |r| r.get(0),
            )
            .optional()?;
        Ok(row.map(|v| serde_json::from_str(&v)).transpose()?)
    }
    /// What was chosen for this device. Nothing where the app's own start value holds.
    fn setting_chosen(&self, device: &str, key: &str) -> Result<Option<V>> {
        Ok(match self.setting_row(device, key)? {
            Some(v) => Some(v),
            None => self.setting_row("", key)?,
        })
    }
    fn setting_now(&self, device: &Device, key: &str) -> Result<V> {
        let own = || device.setting(key).map_or(V::Null, |e| e["value"].clone());
        Ok(self.setting_chosen(&device.id, key)?.unwrap_or_else(own))
    }
    fn setting_put(&self, device: &str, key: &str, value: &V) -> Result<()> {
        self.execute(
            "INSERT OR REPLACE INTO settings(device,key,value,updated) VALUES(?,?,?,?)",
            params![device, key, value.to_string(), now()],
        )?;
        Ok(())
    }
    /// Counts the changes, so that an app sees that it has to ask for them.
    pub(super) fn setting_revision(&self) -> Result<i64> {
        self.scalar(
            "SELECT coalesce((SELECT CAST(value AS INTEGER) FROM file_state WHERE key='settings'),0)",
            [],
        )
    }
    fn settings_changed(&self) -> Result<()> {
        self.execute(
            "INSERT OR REPLACE INTO file_state VALUES('settings',?)",
            [(self.setting_revision()? + 1).to_string()],
        )?;
        self.change("navigation", "space.updated")
    }
    /// `POST /v1/settings`: a device says what it has and what the owner changed
    /// there. It gets back what was chosen for it.
    pub(super) fn settings_device(&self, b: &V, node: Option<String>) -> Result<V> {
        fields(b, "device name list set")?;
        let id = s(&b["device"]);
        check(
            id.len() == 36 && id.bytes().all(|c| c.is_ascii_hexdigit() || c == b'-'),
            400,
        )?;
        let name = label(&b["name"], 60)?;
        listed(&b["list"])?;
        let node = node.as_deref();
        self.transactionally(|| {
            // The app was installed again on the same device.
            if let Some(node) = node {
                let old = self.rows(
                    "SELECT id FROM setting_devices WHERE node=?1 AND name=?2 AND id<>?3 AND NOT EXISTS(SELECT 1 FROM setting_devices WHERE id=?3)",
                    [node, name, id],
                )?;
                if let Some(old) = old.first() {
                    let old = s(&old["id"]);
                    self.execute("UPDATE settings SET device=? WHERE device=?", [id, old])?;
                    self.execute("UPDATE setting_devices SET id=? WHERE id=?", [id, old])?;
                }
            }
            let known: Option<String> = self
                .query_row("SELECT list FROM setting_devices WHERE id=?", [id], |r| {
                    r.get(0)
                })
                .optional()?;
            let known: V = known
                .map(|l| serde_json::from_str(&l))
                .transpose()?
                .unwrap_or(json!([]));
            self.execute(
                "INSERT INTO setting_devices(id,name,node,list,added,seen) VALUES(?1,?2,?3,?4,?5,?5)
                 ON CONFLICT(id) DO UPDATE SET name=?2,node=coalesce(?3,node),list=?4,seen=?5",
                params![id, name, node, b["list"].to_string(), now()],
            )?;
            let mut changed = false;
            let mut put = |device: &str, key: &str, value: &V| {
                changed = true;
                self.setting_put(device, key, value)
            };
            for e in items(&b["list"]) {
                let key = s(&e["id"]);
                // What the owner chose there before the hub kept it stays.
                if e["own"] != true || items(&known).iter().any(|k| k["id"] == key) {
                    continue;
                }
                if e["each"] == true {
                    if self.setting_row(id, key)?.is_none() {
                        put(id, key, &e["value"])?
                    }
                } else {
                    match self.setting_chosen(id, key)? {
                        None => put("", key, &e["value"])?,
                        Some(v) if v != e["value"] => put(id, key, &e["value"])?,
                        _ => (),
                    }
                }
            }
            for (key, value) in b["set"].as_object().into_iter().flatten() {
                // A newer app may have sent it before, and an older one took its place.
                let Some(e) = items(&b["list"]).iter().find(|e| e["id"] == *key) else {
                    continue;
                };
                let value = pick(e, value).ok_or_else(|| fail(400, "invalid value"))?;
                if self.setting_chosen(id, key)?.as_ref() == Some(&value) {
                    continue;
                }
                let own = e["each"] == true || self.setting_row(id, key)?.is_some();
                put(if own { id } else { "" }, key, &value)?;
            }
            if changed {
                self.settings_changed()?
            }
            let mut values = json!({});
            for e in items(&b["list"]) {
                let key = s(&e["id"]);
                if let Some(v) = self.setting_chosen(id, key)?
                    && let Some(v) = pick(e, &v)
                {
                    values[key] = v;
                }
            }
            Ok(json!({"revision":self.setting_revision()?,"values":values}))
        })
    }
    /// The owner wrote from this device, so it is the one meant by "this phone".
    pub(super) fn setting_spoke(&self, node: Option<&str>) -> Result<()> {
        if let Some(node) = node {
            self.execute(
                "UPDATE setting_devices SET spoke=? WHERE node=?",
                [now().as_str(), node],
            )?;
        }
        Ok(())
    }
    fn setting_here(&self) -> Result<Option<String>> {
        Ok(self
            .query_row(
                "SELECT id FROM setting_devices ORDER BY spoke IS NULL,spoke DESC,seen DESC LIMIT 1",
                [],
                |r| r.get(0),
            )
            .optional()?)
    }
    /// What the assistant itself is like, in the same form.
    fn profile_settings(&self) -> Vec<V> {
        let p = &self.c.profile;
        let glyphs = [
            ("paw", "발바닥"),
            ("check", "체크"),
            ("heart", "하트"),
            ("spark", "반짝임"),
            ("avatar", "비서 캐릭터"),
        ]
        .map(|(value, label)| json!({"value":value,"label":label}));
        [
            ("name", "비서 이름", V::Null, json!(p.name)),
            ("address", "나를 부르는 말", V::Null, json!(p.address)),
            ("tone", "말투", V::Null, json!(p.tone)),
            (
                "color",
                "비서 색상",
                V::Null,
                json!(p.color.as_deref().unwrap_or_default()),
            ),
            (
                "receiptIcon",
                "전달 표시",
                json!(glyphs),
                json!(p.receipt_icon),
            ),
        ]
        .into_iter()
        .map(|(id, name, options, value)| {
            json!({"id":format!("{PROFILE}{id}"),"name":name,"group":"비서","options":options,"value":value})
        })
        .collect()
    }
    pub(super) fn setting_list(&self, b: &V) -> Result<V> {
        fields(b, "")?;
        let devices = self.setting_devices()?;
        let mut out: Vec<V> = vec![];
        for (at, device) in devices.iter().enumerate() {
            for e in &device.list {
                let id = s(&e["id"]);
                if devices[..at].iter().any(|d| d.setting(id).is_some()) {
                    continue;
                }
                let mut one = e.clone();
                remove(&mut one, "own each value");
                let on: Vec<_> = devices.iter().filter(|d| d.setting(id).is_some()).collect();
                let now = on
                    .iter()
                    .map(|d| Ok((d.name.clone(), self.setting_now(d, id)?)))
                    .collect::<Result<BTreeMap<_, _>>>()?;
                let first = now.values().next().cloned().unwrap_or_default();
                one["value"] = if now.values().all(|v| *v == first) {
                    first
                } else {
                    json!(now)
                };
                if on.len() < devices.len() {
                    one["onlyOn"] = json!(on.iter().map(|d| &d.name).collect::<Vec<_>>());
                }
                if e["each"] == true {
                    one["usually"] = json!("this device");
                }
                out.push(one);
            }
        }
        out.extend(self.profile_settings());
        let here = self.setting_here()?;
        let mut v = json!({"settings":out,"devices":devices.iter().map(|d| &d.name).collect::<Vec<_>>(),
            "thisDevice":devices.iter().find(|d| Some(&d.id) == here.as_ref()).map(|d| &d.name)});
        if devices.is_empty() {
            v["note"] = json!(
                "no app has told its settings yet: it needs version 0.2.27 or later, opened once"
            );
        }
        Ok(v)
    }
    /// Changes settings by words, says so in the chat and offers to undo it. The
    /// caller has a transaction open and calls `apply_later` after it.
    pub(super) fn setting_change(&self, b: &V, room: &str) -> Result<V> {
        fields(b, "changes on")?;
        let changes = items(&b["changes"]);
        if !(1..=20).contains(&changes.len()) {
            return Err(knowledge::wrong("`changes` needs 1 to 20 entries"));
        }
        let devices = self.setting_devices()?;
        let here = self.setting_here()?;
        let on = b["on"].as_str().unwrap_or_default().trim();
        let (mut lines, mut before, mut done) = (vec![], vec![], vec![]);
        let mut profile = json!({});
        for change in changes {
            fields(change, "id value")?;
            let id = s(&change["id"]);
            let own = self.profile_settings();
            let of_profile = own.iter().find(|e| e["id"] == id);
            let having: Vec<_> = devices.iter().filter(|d| d.setting(id).is_some()).collect();
            let Some(e) = of_profile.or_else(|| having.first().and_then(|d| d.setting(id))) else {
                return Err(knowledge::wrong(&format!(
                    "the app has no setting {id}; see setting_list"
                )));
            };
            let Some(value) = pick(e, &change["value"]) else {
                return Err(knowledge::wrong(&format!(
                    "{id} cannot be that; see its options in setting_list"
                )));
            };
            let mut line = |was: Vec<V>, place: &str| {
                let first = was.first().cloned().unwrap_or_default();
                let from = if was.iter().all(|v| *v == first) {
                    format!("{} → ", word(e, &first))
                } else {
                    String::new()
                };
                let place = if place.is_empty() {
                    String::new()
                } else {
                    format!(" ({place})")
                };
                let to = word(e, &value);
                lines.push(format!("{}: {from}{to}{place}", s(&e["name"])));
                done.push(json!({"id":id,"value":value}));
            };
            if let Some(e) = of_profile {
                if e["value"] != value {
                    let key = &id[PROFILE.len()..];
                    before.push(json!({"profile":key,"value":e["value"]}));
                    profile[key] = value.clone();
                    line(vec![e["value"].clone()], "");
                }
                continue;
            }
            let all = matches!(on, "all" | EVERYWHERE) || on.is_empty() && e["each"] != true;
            let target: Vec<_> = if all {
                having.clone()
            } else {
                let named = |d: &&&Device| {
                    if matches!(on, "" | "this") {
                        Some(&d.id) == here.as_ref()
                    } else {
                        d.name.eq_ignore_ascii_case(on)
                    }
                };
                having.iter().filter(named).copied().collect()
            };
            if target.is_empty() {
                let names: Vec<_> = having.iter().map(|d| d.name.as_str()).collect();
                return Err(knowledge::wrong(&format!(
                    "{id} is only on {}; name one of them in `on`, or all",
                    names.join(", ")
                )));
            }
            let was = target
                .iter()
                .map(|d| self.setting_now(d, id))
                .collect::<Result<Vec<_>>>()?;
            if was.iter().all(|v| *v == value) {
                continue;
            }
            let each = having
                .iter()
                .map(|d| Ok(json!([d.id, self.setting_now(d, id)?])))
                .collect::<Result<Vec<_>>>()?;
            before.push(json!({"id":id,"values":each}));
            if all {
                self.execute("DELETE FROM settings WHERE key=?", [id])?;
                self.setting_put("", id, &value)?;
            } else {
                for d in &target {
                    self.setting_put(&d.id, id, &value)?;
                }
            }
            let place = if devices.len() == 1 {
                String::new()
            } else if all && having.len() > 1 {
                EVERYWHERE.into()
            } else {
                let names: Vec<_> = target.iter().map(|d| d.name.as_str()).collect();
                names.join(", ")
            };
            line(was, &place);
        }
        if lines.is_empty() {
            return Ok(json!({"changed":[],"note":"it was like that already; tell the user"}));
        }
        self.settings_changed()?;
        if profile != json!({}) {
            self.later.replace(Some(profile));
        }
        let told = if lines.len() == 1 {
            lines.remove(0)
        } else {
            format!("설정을 바꿨어요\n- {}", lines.join("\n- "))
        };
        self.say_changed(room, &told, before)?;
        Ok(json!({"changed":done,
            "note":"The user now sees in the chat what changed, with a button to undo it. When there is nothing else to say, reply with {\"action\":\"none\"} only."}))
    }
    /// The same for the owner to read before it is done.
    pub(super) fn setting_words(&self, b: &V) -> Result<String> {
        let mut known = self.profile_settings();
        known.extend(self.setting_devices()?.into_iter().flat_map(|d| d.list));
        let lines = items(&b["changes"])
            .iter()
            .map(|c| {
                let e = known.iter().find(|e| e["id"] == c["id"]);
                let found = e.and_then(|e| Some((s(&e["name"]), word(e, &pick(e, &c["value"])?))));
                let (name, to) = found
                    .ok_or_else(|| knowledge::wrong("see setting_list for what can be set"))?;
                Ok(format!("- {name}: {to}"))
            })
            .collect::<Result<Vec<_>>>()?;
        Ok(match b["on"].as_str().filter(|on| *on != "this") {
            None | Some("") => lines.join("\n"),
            Some("all") => format!("{}\n{EVERYWHERE}", lines.join("\n")),
            Some(on) => format!("{}\n{on}", lines.join("\n")),
        })
    }
    fn say_changed(&self, room: &str, text: &str, before: Vec<V>) -> Result<()> {
        let id = uid();
        let m = json!({"id":id,"channelId":room,"author":"engine","timestamp":now(),"attachments":[],"reactions":[],"text":text,
            "question":{"key":"setting","options":[UNDO],"multi":false,"other":false},
            "setting":before});
        // As with a reminder, this is not the engine's reply: it does not end its turn.
        let seq = self.execute_insert(&id, room, &m)?;
        self.execute(
            "UPDATE rooms SET activity=?,version=? WHERE id=?",
            params![seq, uid(), room],
        )?;
        self.change(room, "chat.updated")
    }
    /// The chat already shows a change that this message of the owner asked for.
    pub(super) fn setting_said(&self, room: &str, message: &str) -> Result<bool> {
        Ok(self.scalar(
            "SELECT count(*) FROM messages WHERE room=?1 AND seq>(SELECT seq FROM messages WHERE id=?2)
             AND json_extract(data,'$.author')='engine' AND json_extract(data,'$.question.key')='setting'",
            [room, message],
        )? > 0)
    }
    /// The owner pressed the button under a change. Returns what the message says then.
    pub(super) fn setting_undo(&self, before: &V) -> Result<String> {
        let mut profile = json!({});
        for b in items(before) {
            if let Some(key) = b["profile"].as_str() {
                profile[key] = b["value"].clone();
                continue;
            }
            let (id, values) = (s(&b["id"]), items(&b["values"]));
            self.execute("DELETE FROM settings WHERE key=?", [id])?;
            let same = values.iter().all(|v| v[1] == values[0][1]);
            for v in values.iter().take(if same { 1 } else { values.len() }) {
                self.setting_put(if same { "" } else { s(&v[0]) }, id, &v[1])?;
            }
        }
        if profile != json!({}) {
            self.later.replace(Some(profile));
        }
        self.settings_changed()?;
        Ok("되돌렸어요".into())
    }
    /// What a change left for the end of its transaction.
    pub(super) fn apply_later(&mut self) -> Result<()> {
        if let Some(mut profile) = self.later.take() {
            if profile["color"] == "" {
                profile["color"] = V::Null;
            }
            self.save_profile(profile)?;
        }
        Ok(())
    }
}
