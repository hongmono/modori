use super::*;
use chrono::{Datelike, Timelike};
use std::collections::{HashMap, HashSet};

pub(super) fn bounded(v: &V, max: usize) -> Result<()> {
    fn visit(v: &V, depth: usize, count: &mut usize) -> Result<()> {
        *count += 1;
        check(depth <= 16 && *count <= 8192, 400)?;
        if let Some(o) = v.as_object() {
            for (k, x) in o {
                check(
                    !matches!(k.as_str(), "prototype" | "__proto__" | "constructor"),
                    400,
                )?;
                visit(x, depth + 1, count)?
            }
        }
        for x in items(v) {
            visit(x, depth + 1, count)?
        }
        Ok(())
    }
    visit(v, 0, &mut 0)?;
    check(v.to_string().len() <= max, 400)
}
pub(super) fn patch(base: &mut V, delta: &V) -> Result<()> {
    let obj = delta.as_object().ok_or(fail(400, "invalid patch"))?;
    if !base.is_object() {
        *base = json!({})
    }
    for (k, v) in obj {
        if v.is_null() {
            base.as_object_mut().unwrap().remove(k);
        } else if v.is_object() {
            patch(&mut base[k], v)?
        } else {
            base[k] = v.clone()
        }
    }
    Ok(())
}
pub(super) fn fallback() -> V {
    json!({"schemaVersion":1,"widgets":[{"id":"update","type":"text","label":"앱을 업데이트하면 이 화면을 볼 수 있어요."}]})
}
fn time(v: &V) -> Result<i64> {
    let t = s(v);
    check(
        t.len() == 5
            && t.as_bytes()[2] == b':'
            && t.bytes()
                .enumerate()
                .all(|(i, c)| i == 2 || c.is_ascii_digit()),
        400,
    )?;
    let h = t[..2].parse::<i64>()?;
    let m = t[3..].parse::<i64>()?;
    check(h < 24 && m < 60, 400)?;
    Ok(h * 60 + m)
}
pub(super) fn visible(d: &V, now: chrono::DateTime<Utc>) -> Result<bool> {
    let p = s(&d["placement"]);
    check(matches!(p, "sidebar" | "hidden" | "pinned"), 400)?;
    let w = &d["schedule"];
    if w.is_null() {
        return Ok(p != "hidden");
    }
    fields(w, "from to days")?;
    let (from, to) = (time(&w["from"])?, time(&w["to"])?);
    let mut days = HashSet::new();
    check(
        from != to
            && !items(&w["days"]).is_empty()
            && items(&w["days"])
                .iter()
                .all(|i| (1..=7).contains(&n(i)) && days.insert(n(i))),
        400,
    )?;
    let kst = now + chrono::Duration::hours(9);
    let day = kst.weekday().number_from_monday() as i64;
    let at = (kst.hour() * 60 + kst.minute()) as i64;
    Ok(p != "hidden"
        && if from < to {
            days.contains(&day) && at >= from && at < to
        } else {
            at >= from && days.contains(&day) || at < to && days.contains(&((day + 5) % 7 + 1))
        })
}
fn due(d: &V) -> Result<Option<i64>> {
    let r = &d["refresh"];
    if r.is_null() {
        return Ok(None);
    }
    fields(r, "kind prompt everyMinutes")?;
    label(&r["prompt"], 500)?;
    let m = n(&r["everyMinutes"]);
    check(r["kind"] == "engine" && (30..=10080).contains(&m), 400)?;
    Ok(Some(ms() + m * 60000))
}
fn ident(v: &V) -> Result<&str> {
    let id = s(v);
    check(
        valid_id(id)
            && id.len() <= 80
            && !id.contains('.')
            && id.as_bytes()[0].is_ascii_alphabetic(),
        400,
    )?;
    Ok(id)
}
fn note(v: &V) -> Result<()> {
    check(v.is_string() && s(v).encode_utf16().count() <= 8000, 400)
}
/// A screen document with every default filled in.
pub(super) fn checked(mut doc: V) -> Result<V> {
    validate(&mut doc)?;
    Ok(doc)
}
fn validate(doc: &mut V) -> Result<()> {
    fields(doc, "schemaVersion widgets detail")?;
    check(doc["schemaVersion"] == 1, 400)?;
    fn walk(nodes: &mut V, seen: &mut HashSet<String>, depth: usize) -> Result<()> {
        for w in nodes.as_array_mut().ok_or(fail(400, "invalid widgets"))? {
            check(
                depth <= 4 && seen.len() < 500 && seen.insert(ident(&w["id"])?.into()),
                400,
            )?;
            label(&w["label"], 500)?;
            match s(&w["type"]) {
                "section" => {
                    fields(w, "type id label collapsed children")?;
                    check(w.get("collapsed").is_none_or(V::is_boolean), 400)?;
                    walk(&mut w["children"], seen, depth + 1)?
                }
                "text" => {
                    fields(w, "type id label detail")?;
                    if let Some(t) = w.get("detail") {
                        note(t)?
                    }
                }
                "note" => {
                    fields(w, "type id label text")?;
                    note(&w["text"])?
                }
                "check" => {
                    fields(w, "type id label checked")?;
                    check(w["checked"].is_boolean(), 400)?
                }
                "button" => fields(w, "type id label")?,
                "form" => {
                    fields(w, "type id label fields")?;
                    let mut names = HashSet::new();
                    check((1..=8).contains(&items(&w["fields"]).len()), 400)?;
                    for f in items(&w["fields"]) {
                        fields(f, "id label")?;
                        check(names.insert(ident(&f["id"])?), 400)?;
                        label(&f["label"], 500)?;
                    }
                }
                "posts" => {
                    fields(
                        w,
                        "type id label layout style sort fields tags image filter",
                    )?;
                    let mut defaults = json!({"style":"filled","sort":"activity","fields":["summary"],"tags":true,"image":true});
                    merge(&mut defaults, w.take());
                    *w = defaults;
                    check(
                        matches!(s(&w["layout"]), "grid" | "timeline" | "list")
                            && matches!(s(&w["style"]), "filled" | "outlined" | "plain")
                            && matches!(s(&w["sort"]), "activity" | "title" | "date" | "dateDesc")
                            && w["fields"].is_array()
                            && items(&w["fields"]).len() <= 6
                            && w["tags"].is_boolean()
                            && w["image"].is_boolean()
                            && w.get("filter").is_none_or(V::is_array)
                            && items(&w["filter"]).len() <= 20,
                        400,
                    )?;
                    for f in items(&w["fields"]) {
                        ident(f)?;
                    }
                    for f in items(&w["filter"]) {
                        label(f, 120)?;
                    }
                }
                _ => return Err(fail(400, "invalid widget")),
            }
        }
        Ok(())
    }
    walk(&mut doc["widgets"], &mut HashSet::new(), 0)?;
    if let Some(d) = doc.get("detail") {
        fields(d, "layout blocks")?;
        check(
            matches!(s(&d["layout"]), "stack" | "columns")
                && (1..=40).contains(&items(&d["blocks"]).len()),
            400,
        )?;
        for b in items(&d["blocks"]) {
            fields(b, "type field label caption column")?;
            let f = ident(&b["field"])?;
            if let Some(c) = b.get("caption") {
                ident(c)?;
            }
            if let Some(l) = b.get("label") {
                label(l, 120)?;
            }
            check(
                b.get("column")
                    .is_none_or(|c| matches!(s(c), "main" | "side"))
                    && match s(&b["type"]) {
                        "title" | "text" => true,
                        "note" => f == "memo",
                        "checklist" => f == "items",
                        "links" => f == "sources",
                        "steps" | "media" | "platforms" | "review" => f == b["type"],
                        _ => false,
                    },
                400,
            )?
        }
    }
    check(doc.to_string().len() <= 262144, 400)
}
fn find<'a>(nodes: &'a mut V, id: &str) -> Option<&'a mut V> {
    for w in nodes.as_array_mut()? {
        if w["id"] == id {
            return Some(w);
        }
        if w["type"] == "section"
            && let Some(v) = find(&mut w["children"], id)
        {
            return Some(v);
        }
    }
    None
}
fn replace(nodes: &mut V, patch: &mut HashMap<String, V>) {
    if let Some(nodes) = nodes.as_array_mut() {
        for w in nodes {
            if let Some(next) = patch.remove(s(&w["id"])) {
                *w = next
            } else if w["type"] == "section" {
                replace(&mut w["children"], patch)
            }
        }
    }
}
fn interact(d: &mut V, b: &V) -> Result<V> {
    fields(b, "revision widgetId value")?;
    let w = find(&mut d["screen"]["widgets"], ident(&b["widgetId"])?)
        .ok_or(fail(400, "invalid widget"))?;
    let v = &b["value"];
    let wake = match s(&w["type"]) {
        "note" => {
            note(v)?;
            w["text"] = v.clone();
            false
        }
        "check" => {
            check(v.is_boolean(), 400)?;
            w["checked"] = v.clone();
            false
        }
        "button" => {
            check(b.get("value").is_none(), 400)?;
            true
        }
        "form" => {
            check(
                v.as_object()
                    .is_some_and(|o| o.len() == items(&w["fields"]).len()),
                400,
            )?;
            for f in items(&w["fields"]) {
                label(&v[s(&f["id"])], 8000)?;
            }
            true
        }
        _ => return Err(fail(400, "invalid action")),
    };
    let mut event = json!({"action":w["type"],"widgetId":w["id"],"label":w["label"],"wake":wake,"requiresApproval":wake});
    if b.get("value").is_some() {
        event["value"] = v.clone()
    }
    Ok(event)
}
impl Store {
    fn present(&self, r: &V) -> Result<V> {
        let mut d: V = serde_json::from_str(s(&r["data"]))?;
        let info = json!({"roomId":d["id"],"visible":visible(&d,Utc::now())?,"contentVersion":r["contentVersion"],"lastAttempt":r["attempted"],"refreshFailed":r["failed"]==1});
        merge(&mut d, info);
        Ok(d)
    }
    pub fn spaces(&self, archived: bool) -> Result<Vec<V>> {
        if archived {
            return self.rows("SELECT id,json_extract(data,'$.title') title,json_extract(data,'$.revision') revision FROM spaces WHERE archived=1 AND coalesce(json_extract(data,'$.kind'),'')<>'widget' ORDER BY rowid", []);
        }
        self.rows("SELECT json_remove(s.data,'$.screen','$.data') data,contentVersion,attempted,failed FROM spaces s LEFT JOIN navigation n ON n.id=s.id WHERE archived=0 AND coalesce(json_extract(s.data,'$.kind'),'')<>'widget' ORDER BY n.position IS NULL,n.position,s.rowid", [])?.iter().map(|r| self.present(r)).collect()
    }
    pub fn show(&mut self, id: &str, q: &V, engine: bool) -> Result<V> {
        let mut d = if self.c.managed(id) {
            let mut p = json!({"id":id});
            if !engine && q["paged"] == "1" {
                p["page"] = q.clone()
            }
            self.rpc("show", p)?
        } else {
            self.show_native(id, q)?
        };
        if engine && q["source"] == "1" && d["kind"] == "html" {
            d["html"] = json!(self.html(id, None)?)
        }
        Ok(d)
    }
    fn show_native(&self, id: &str, q: &V) -> Result<V> {
        let mut d =
            self.present(&self.one("SELECT * FROM spaces WHERE archived=0 AND id=?", [id])?)?;
        fn binds(nodes: &V) -> bool {
            items(nodes)
                .iter()
                .any(|w| w["type"] == "posts" || binds(&w["children"]))
        }
        if d["kind"] == "html" {
            d["history"] = json!(self.rows(
                "SELECT version,created FROM space_html WHERE id=? ORDER BY version DESC",
                [id]
            )?)
        } else if !d["screen"]["detail"].is_null() || binds(&d["screen"]["widgets"]) {
            let mut posts = self.rows(
                "SELECT r.id,r.title,r.tags,p.meta,(SELECT substr(json_extract(data,'$.text'),1,4000) FROM messages WHERE room=r.id ORDER BY seq LIMIT 1) text,(SELECT json_extract(a.value,'$.id') FROM messages m,json_each(m.data,'$.attachments') a WHERE m.room=r.id AND json_extract(a.value,'$.contentType') LIKE 'image/%' ORDER BY m.seq LIMIT 1) image FROM rooms r LEFT JOIN post_meta p ON p.id=r.id WHERE r.forum=? AND r.id NOT IN (SELECT id FROM hidden_rooms) ORDER BY r.activity DESC,r.id",
                [id],
            )?;
            for p in &mut posts {
                p["tags"] = serde_json::from_str(s(&p["tags"]))?;
                let mut values = json!({"summary":s(&p["text"]).trim().lines().next().unwrap_or("").chars().take(180).collect::<String>()});
                if let Some(meta) = p["meta"].as_str() {
                    merge(&mut values, serde_json::from_str(meta)?)
                }
                p["fields"] = values;
                p["detail"] =
                    json!({"title":p["title"],"description":p["text"],"checked":[],"memo":""});
                remove(p, "meta text")
            }
            d["posts"] = V::Array(posts);
            self.fill_board(id, &mut d, q)?
        }
        Ok(d)
    }
    pub fn html(&self, id: &str, version: Option<i64>) -> Result<String> {
        if let Some(v) = version {
            positive(&json!(v))?;
        }
        self.query_row("SELECT source FROM space_html h JOIN spaces d ON d.id=h.id WHERE d.id=? AND archived=0 AND json_extract(d.data,'$.kind')='html' AND h.version=coalesce(?,json_extract(d.data,'$.htmlVersion'))", params![id, version], |r| r.get(0)).optional()?.ok_or(fail(404, "not found"))
    }
    pub(super) fn save_html(&self, id: &str, html: &str) -> Result<i64> {
        check(
            !html.trim().is_empty() && !html.contains('\0') && html.len() <= 1048576,
            400,
        )?;
        let v = self.scalar(
            "SELECT coalesce(max(version),0)+1 FROM space_html WHERE id=?",
            [id],
        )?;
        self.execute(
            "INSERT INTO space_html VALUES(?,?,?,?)",
            params![id, v, html, now()],
        )?;
        self.execute(
            "DELETE FROM space_html WHERE id=? AND version<=?",
            params![id, v - 20],
        )?;
        Ok(v)
    }
    fn full(&self, id: &str, d: &V) -> Result<bool> {
        Ok(d["placement"] == "pinned" && self.scalar("SELECT count(*) FROM spaces WHERE id<>? AND archived=0 AND json_extract(data,'$.placement')='pinned'", [id])? >= 3)
    }
    pub fn create_space(&self, b: &V, html: bool) -> Result<V> {
        self.insert_space(format!("space-{}", uid()), b, html)
    }
    // A manifest may seed stable spaces once. A restart never overwrites owner edits
    // or brings back an archived document.
    pub fn seed_extensions(&self) -> Result<()> {
        for ext in items(&self.c.settings["extensions"]) {
            for seed in items(&ext["documents"]) {
                let id = s(&seed["id"]);
                ensure!(valid_id(id), "invalid document id");
                if self.scalar("SELECT count(*) FROM spaces WHERE id=?", [id])? == 0 {
                    let mut doc = seed.clone();
                    remove(&mut doc, "id");
                    self.insert_space(id.to_owned(), &doc, doc.get("html").is_some())?;
                }
            }
        }
        Ok(())
    }
    pub(super) fn insert_space(&self, id: String, b: &V, html: bool) -> Result<V> {
        self.transactionally(|| {
            let title = label(&b["title"], 120)?;
            let mut d = json!({"id":id,"revision":1,"attached":true,"forum":true,"placement":"sidebar","schedule":null,"refresh":null});
            if html {
                fields(b, "title html data")?;
                let data = b.get("data").cloned().unwrap_or(json!({}));
                bounded(&data, 65536)?;
                let mut value = json!({});
                patch(&mut value, &data)?;
                merge(&mut d, json!({"kind":"html","htmlVersion":self.save_html(&id,s(&b["html"]))?,"data":value,"screen":fallback()}))
            } else {
                fields(b, "title screen placement schedule refresh")?;
                merge(&mut d, b.clone())
            }
            d["title"] = json!(title);
            validate(&mut d["screen"])?;
            check(!self.full(&id, &d)?, 409)?;
            self.execute("INSERT OR IGNORE INTO rooms(id,title,tags) VALUES(?,?,'[]')", [&id, title])?;
            self.execute("INSERT INTO spaces(id,data,due) VALUES(?,?,?)", params![id, d, due(&d)?])?;
            self.change(&id, "space.updated")?;
            self.show_native(&id, &V::Null)
        })
    }
    fn space_event(&self, d: &V, p: V) -> Result<()> {
        let mut e = json!({"kind":"space","spaceId":d["id"],"channelId":d["id"],"revision":d["revision"],"timestamp":now()});
        merge(&mut e, p);
        self.emit("engine", e)
    }
    pub fn tick(&mut self) -> Result<()> {
        if self.provided("tick") {
            self.rpc("tick", V::Null)?;
            return Ok(());
        }
        self.transactionally(|| {
            for r in self.rows(
                "SELECT data FROM spaces WHERE archived=0 AND due<=?",
                [ms()],
            )? {
                let d: V = serde_json::from_str(s(&r["data"]))?;
                if d["refresh"]["kind"] == "engine" {
                    self.space_event(
                        &d,
                        json!({"action":"refresh","prompt":d["refresh"]["prompt"],"wake":true}),
                    )?;
                    self.execute(
                        "UPDATE spaces SET due=?,attempted=? WHERE id=?",
                        params![due(&d)?, ms(), s(&d["id"])],
                    )?;
                }
            }
            Ok(())
        })
    }
    pub fn posts_changed(&mut self, id: &str, thread: Option<&str>) -> Result<()> {
        if self.c.managed(id) {
            self.rpc("posts", json!({"id":id,"thread":thread}))?;
        } else if self.execute(
            "UPDATE spaces SET contentVersion=contentVersion+1 WHERE id=? AND archived=0",
            [id],
        )? > 0
        {
            self.change(id, "space.updated")?
        }
        Ok(())
    }
    pub fn screen(&mut self, id: &str, cmd: &str, b: &V) -> Result<V> {
        if cmd == "meta" {
            let r = self.one(
                "SELECT forum FROM rooms WHERE id=? AND forum IS NOT NULL",
                [id],
            )?;
            let fields = b.as_object().ok_or(fail(400, "invalid meta"))?;
            check(fields.len() <= 20, 400)?;
            for (k, v) in fields {
                ident(&json!(k))?;
                check(
                    k.len() <= 40 && v.is_string() && s(v).encode_utf16().count() <= 500,
                    400,
                )?
            }
            self.execute(
                "INSERT OR REPLACE INTO post_meta VALUES(?,?)",
                params![id, b],
            )?;
            self.posts_changed(s(&r["forum"]), None)?;
            return Ok(json!({"id":id,"saved":true}));
        }
        check(cmd == "set", 404)?;
        if self.c.managed(id) {
            return self.rpc("attach", json!({"id":id,"body":b}));
        }
        fields(b, "revision screen")?;
        let old = self.rows("SELECT data,archived FROM spaces WHERE id=?", [id])?;
        let mut revision = 1;
        if let Some(row) = old.first() {
            let prev: V = serde_json::from_str(s(&row["data"]))?;
            check(flag(&prev["attached"]), 409)?;
            if row["archived"] == 0 {
                return self.edit_space(id, "set", b, true, false);
            }
            revision += n(&prev["revision"])
        }
        check(b["revision"] == 0, 409)?;
        self.one(
            "SELECT title FROM rooms WHERE id=? OR forum=? LIMIT 1",
            [id, id],
        )?;
        let forum = self.scalar("SELECT count(*) FROM rooms WHERE forum=?", [id])? > 0;
        let mut d = json!({"id":id,"title":id,"forum":forum,"attached":true,"revision":revision,"placement":"sidebar","schedule":null,"refresh":null,"screen":b["screen"]});
        validate(&mut d["screen"])?;
        self.transactionally(|| {
            self.execute(
                "INSERT OR REPLACE INTO spaces(id,data) VALUES(?,?)",
                params![id, d],
            )?;
            self.change(id, "space.updated")?;
            self.show_native(id, &V::Null)
        })
    }

    pub fn edit_space(
        &mut self,
        id: &str,
        cmd: &str,
        b: &V,
        engine: bool,
        paged: bool,
    ) -> Result<V> {
        let result = self.write_space(id, cmd, b, engine, paged)?;
        if matches!(cmd, "archive" | "restore") && self.sync_quiet().is_err() {
            eprintln!("extension settings unavailable");
        }
        Ok(result)
    }
    fn write_space(&mut self, id: &str, cmd: &str, b: &V, engine: bool, paged: bool) -> Result<V> {
        if self.c.managed(id) {
            return self.rpc("change", json!({"cmd":cmd,"id":id,"body":b,"actor":if engine{"engine"}else{"owner"},"paged":paged}));
        }
        self.transactionally(|| {
            let row = self.one("SELECT data,contentVersion FROM spaces WHERE archived=? AND id=?", params![cmd == "restore", id])?;
            let mut d: V = serde_json::from_str(s(&row["data"]))?;
            let rev = positive(&b["revision"])?;
            check(d["revision"] == rev, 409)?;
            let html = d["kind"] == "html";
            let widget = d["kind"] == "widget";
            check(!widget || engine && matches!(cmd, "data" | "archive" | "restore"), 404)?;
            let attached = flag(&d["attached"]) && !flag(&d["forum"]);
            if cmd == "archive" {
                fields(b, "revision")?;
                if !engine {
                    check(!attached, 403)?;
                    self.space_event(&d, json!({"action":"archive","id":id,"title":d["title"],"wake":false}))?
                }
                self.execute("UPDATE spaces SET archived=1,due=NULL WHERE id=?", [id])?;
                self.change(id, "space.updated")?;
                return Ok(json!({"archived":true,"id":id}));
            }
            let mut view = if paged { json!({"paged":"1"}) } else { V::Null };
            if cmd == "actions" && b["postId"].is_string() {
                let e = self.edit_post(id, &row["contentVersion"], b)?;
                self.space_event(&d, e)?;
                self.execute("UPDATE spaces SET contentVersion=contentVersion+1 WHERE id=?", [id])?;
                self.change(id, "space.updated")?;
                view["focus"] = b["postId"].clone();
                return self.show_native(id, &view);
            }
            if cmd != "data" && cmd != "send" {
                d["revision"] = json!(rev + 1)
            }
            match cmd {
                "restore" => {
                    fields(b, "revision")?;
                    if self.full(id, &d)? {
                        d["placement"] = json!("sidebar")
                    }
                    self.execute("UPDATE spaces SET archived=0,due=? WHERE id=?", params![due(&d)?, id])?;
                }
                "send" if html => {
                    fields(b, "revision name payload")?;
                    let name = s(&b["name"]);
                    check(valid_id(name) && name.len() <= 64 && name.as_bytes()[0].is_ascii_alphabetic(), 400)?;
                    bounded(&b["payload"], 16384)?;
                    self.space_event(&d, json!({"action":"html","name":name,"payload":b["payload"],"wake":true,"requiresApproval":true}))?;
                    return self.show_native(id, &V::Null);
                }
                "data" if html || widget => {
                    fields(b, "revision contentVersion patch")?;
                    check(b["contentVersion"].is_u64(), 400)?;
                    check(b["contentVersion"] == row["contentVersion"], 409)?;
                    bounded(&b["patch"], 65536)?;
                    patch(&mut d["data"], &b["patch"])?;
                    bounded(&d["data"], 65536)?;
                    self.execute("UPDATE spaces SET contentVersion=contentVersion+1 WHERE id=?", [id])?;
                }
                "set-html" if flag(&d["forum"]) => {
                    let src = if let Some(v) = b.get("version") {
                        fields(b, "revision version")?;
                        self.html(id, Some(positive(v)?))?
                    } else {
                        fields(b, "revision html")?;
                        s(&b["html"]).to_owned()
                    };
                    d["kind"] = json!("html");
                    d["htmlVersion"] = json!(self.save_html(id, &src)?);
                    d["refresh"] = V::Null;
                    d["screen"] = fallback();
                    if d["data"].is_null() {
                        d["data"] = json!({})
                    }
                    self.execute("UPDATE spaces SET due=NULL,attempted=NULL,failed=0 WHERE id=?", [id])?;
                }
                "actions" if !html => {
                    let e = interact(&mut d, b)?;
                    self.space_event(&d, e)?;
                }
                "set" if !html => {
                    fields(b, "revision screen")?;
                    d["screen"] = b["screen"].clone()
                }
                "patch" | "place" => {
                    if cmd == "place" {
                        fields(b, "revision placement schedule")?;
                        check(!attached && b.get("schedule").is_some() && b.get("placement").is_some(), 400)?
                    } else if html {
                        fields(b, "revision title placement schedule")?
                    } else {
                        fields(b, "revision title placement schedule refresh widgets detail")?
                    }
                    for k in ["placement", "schedule", "refresh"] {
                        if let Some(v) = b.get(k) {
                            d[k] = v.clone()
                        }
                    }
                    if let Some(t) = b.get("title") {
                        let t = label(t, 120)?;
                        d["title"] = json!(t);
                        self.execute("UPDATE rooms SET title=? WHERE id=?", [t, id])?;
                    }
                    if let Some(widgets) = b.get("widgets") {
                        let mut changes = json!({"schemaVersion":1,"widgets":widgets});
                        validate(&mut changes)?;
                        let mut edits = items(&changes["widgets"]).iter().map(|w| (s(&w["id"]).to_owned(), w.clone())).collect();
                        replace(&mut d["screen"]["widgets"], &mut edits);
                        check(edits.is_empty(), 409)?
                    }
                    if let Some(detail) = b.get("detail") {
                        if detail.is_null() { remove(&mut d["screen"], "detail") } else { d["screen"]["detail"] = detail.clone() }
                    }
                    if b.get("refresh").is_some() {
                        self.execute("UPDATE spaces SET due=?,attempted=NULL,failed=0 WHERE id=?", params![due(&d)?, id])?;
                    }
                    check(!self.full(id, &d)?, 409)?;
                }
                _ => return Err(fail(400, "invalid action")),
            }
            if widget { widgets::validate_doc(&d)? } else { validate(&mut d["screen"])? }
            self.execute("UPDATE spaces SET data=? WHERE id=?", params![d, id])?;
            self.change(id, "space.updated")?;
            self.show_native(id, &view)
        })
    }
    pub fn navigation(&mut self, b: &V) -> Result<V> {
        let space = b["kind"] == "space";
        check(space || b["kind"] == "chat", 400)?;
        let docs = self
            .spaces(false)?
            .into_iter()
            .filter(|d| flag(&d["forum"]) || !flag(&d["attached"]))
            .map(|d| s(&d["id"]).to_owned())
            .collect::<Vec<_>>();
        let mut available = if space { docs.clone() } else { vec![] };
        for ch in items(&self.directory(false)?["channels"]) {
            let id = s(&ch["id"]);
            if (ch["kind"] == "forum") == space
                && !flag(&self.c.channel(id)["fixed"])
                && !available.iter().any(|x| x == id)
            {
                available.push(id.into())
            }
        }
        if let Some(order) = b.get("order") {
            fields(b, "kind order")?;
            let mut requested = HashSet::new();
            let ids = items(order);
            check(
                (1..=500).contains(&ids.len())
                    && ids.iter().all(|v| {
                        valid_id(s(v))
                            && requested.insert(s(v))
                            && available.iter().any(|x| x == s(v))
                    }),
                400,
            )?;
            let mut next = ids.iter();
            self.transactionally(|| {
                for (pos, id) in available.iter().enumerate() {
                    let name = if requested.contains(id.as_str()) { s(next.next().unwrap()) } else { id.as_str() };
                    self.execute("INSERT INTO navigation(id,position) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET position=excluded.position", params![name, pos as i64])?;
                }
                if space {
                    self.change("navigation", "space.updated")?
                }
                Ok(())
            })?
        } else {
            fields(b, "kind id title revision")?;
            let id = s(&b["id"]);
            let title = label(&b["title"], 60)?;
            check(valid_id(id) && !title.chars().any(char::is_control), 400)?;
            check(available.iter().any(|x| x == id), 404)?;
            if let Some(rev) = b.get("revision") {
                positive(rev)?;
            }
            if space && docs.iter().any(|x| x == id) {
                self.edit_space(
                    id,
                    "patch",
                    &json!({"revision":b["revision"],"title":title}),
                    false,
                    false,
                )?;
            } else {
                self.execute("INSERT INTO navigation(id,label) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET label=excluded.label", [id, title])?;
            }
        }
        self.change("navigation", "chat.updated")?;
        Ok(json!({"saved":true}))
    }
}
