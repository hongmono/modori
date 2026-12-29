//! `/v1/knowledge`: what the assistant knows, as its owner sees and changes it
//! in the app. The owner reads everything here, also what the assistant leaves
//! out of its answers. The rules of `knowledge.rs` hold for every change.
use super::*;
use knowledge::{Asked, OWNER, SENSITIVE};
use std::collections::HashMap;

const PAGE: usize = 100;

impl Store {
    /// Everything but the memories, of which there may be thousands: those come
    /// in pages of one `kind`, or as what the search for `q` found.
    pub fn about(&self, q: &V) -> Result<V> {
        if let Some(kind) = q["kind"].as_str() {
            return self.memory_page(kind, q);
        }
        let people = self.rows(
            "SELECT p.id,p.name,p.relation,(SELECT json_group_array(name) FROM person_names WHERE person=p.id) aliases FROM people p ORDER BY p.id<>'owner', p.updated DESC",
            [],
        )?;
        let mut facts: HashMap<String, Vec<V>> = HashMap::new();
        let mut waiting = vec![];
        let names: HashMap<&str, &V> = people.iter().map(|p| (s(&p["id"]), p)).collect();
        for f in self.rows(
            "SELECT f.*,m.room,m.seq FROM person_facts f LEFT JOIN messages m ON m.id=f.message ORDER BY f.until IS NOT NULL, f.since DESC, f.rowid DESC",
            [],
        )? {
            let mut row = json!({"id":f["id"],"field":f["field"],"value":f["value"],"since":f["since"],
                "private":SENSITIVE.contains(&s(&f["field"])),"said":f["source"] == "told"});
            if f["field"] == "birthday"
                && let Some(age) = knowledge::age(s(&f["value"]))
            {
                row["age"] = json!(age);
            }
            Self::origin(&mut row, &f);
            if !f["until"].is_null() {
                row["until"] = f["until"].clone();
            } else if f["state"] == "proposed" {
                row["person"] = f["person"].clone();
                row["name"] = names.get(s(&f["person"])).map_or(V::Null, |p| p["name"].clone());
                waiting.push(row);
                continue;
            }
            facts.entry(s(&f["person"]).into()).or_default().push(row);
        }
        let mut list = vec![];
        for p in &people {
            let id = s(&p["id"]);
            let aliases: V = serde_json::from_str(s(&p["aliases"]))?;
            list.push(
                json!({"id":id,"name":p["name"],"relation":p["relation"],"aliases":aliases,
                "facts":facts.remove(id).unwrap_or_default()}),
            );
        }
        let owner = list.iter().position(|p| p["id"] == OWNER);
        let me = owner.map(|i| list.remove(i));
        waiting.extend(self.told_memories("m.state='proposed'", params![])?);
        let memories = self.memories_with(s(&q["q"]))?;
        let kinds: serde_json::Map<String, V> = self
            .rows(
                "SELECT kind,count(*) n FROM memories WHERE state<>'proposed' GROUP BY kind",
                [],
            )?
            .iter()
            .map(|k| (s(&k["kind"]).to_owned(), k["n"].clone()))
            .collect();
        Ok(json!({
            "me":me.unwrap_or(json!({"id":OWNER,"name":"","relation":"","aliases":[],"facts":[]})),
            "people":list,"waiting":waiting,"memories":memories,"kinds":kinds
        }))
    }
    /// Where in the chat it was said, when that message is still there.
    fn origin(row: &mut V, from: &V) {
        if !from["room"].is_null() {
            row["at"] = json!({"room":from["room"],"seq":from["seq"]});
        }
    }
    fn told_memories(&self, which: &str, with: impl rusqlite::Params) -> Result<Vec<V>> {
        let rows = self.rows(
            &format!("SELECT m.*,c.room,c.seq said FROM memories m LEFT JOIN messages c ON c.id=m.message WHERE {which}"),
            with,
        )?;
        Ok(rows
            .iter()
            .map(|m| {
                let mut row = json!({"id":m["id"],"text":m["text"],"since":knowledge::day(s(&m["created"])),
                    "said":m["source"] == "told"});
                Self::origin(&mut row, &json!({"room":m["room"],"seq":m["said"]}));
                for key in ["happened", "until"] {
                    if !m[key].is_null() {
                        row[key] = m[key].clone();
                    }
                }
                row
            })
            .collect())
    }
    /// Memories that hold the words of `q`.
    fn memories_with(&self, words: &str) -> Result<Vec<V>> {
        let Some(find) = knowledge::matching(words) else {
            return Ok(vec![]);
        };
        self.told_memories(
            &format!("m.state<>'proposed' AND m.seq IN (SELECT rowid FROM knowledge_index WHERE knowledge_index MATCH ? AND kind='memory' ORDER BY rank LIMIT {PAGE}) ORDER BY m.until IS NOT NULL, m.seq DESC"),
            [find],
        )
    }
    /// A page of one kind, the latest day first. `more` is the `skip` of the next.
    fn memory_page(&self, kind: &str, q: &V) -> Result<V> {
        let skip: usize = q["skip"].as_str().map_or(Ok(0), |n| {
            n.parse().map_err(|_| fail(400, "skip is a number"))
        })?;
        let mut rows = self.told_memories(
            "m.state<>'proposed' AND m.kind=? ORDER BY coalesce(m.happened,m.created) DESC, m.seq DESC LIMIT ? OFFSET ?",
            params![kind, PAGE as i64 + 1, skip as i64],
        )?;
        let more = (rows.len() > PAGE).then_some(skip + PAGE);
        rows.truncate(PAGE);
        Ok(json!({"memories":rows,"more":more}))
    }
    /// Tells the app to offer the screen once something is known, so that a new
    /// hub shows only the conversation.
    pub fn offers_about(&self) -> Result<V> {
        let known = self.scalar(
            "SELECT EXISTS(SELECT 1 FROM memories)+EXISTS(SELECT 1 FROM people)",
            [],
        )?;
        if self.c.dev || known == 0 {
            return Ok(V::Null);
        }
        Ok(json!({"waiting":self.guesses()?}))
    }
    fn guesses(&self) -> Result<i64> {
        self.scalar(
            "SELECT (SELECT count(*) FROM memories WHERE state='proposed')+(SELECT count(*) FROM person_facts WHERE state='proposed' AND until IS NULL)",
            [],
        )
    }
    /// The app shows the screen and how many guesses wait. It hears when `f`
    /// changes that.
    pub fn counting(&self, f: impl FnOnce() -> Result<V>) -> Result<V> {
        let before = self.offers_about()?;
        let done = f()?;
        if self.offers_about()? != before {
            self.change("navigation", "space.updated")?;
        }
        Ok(done)
    }
    /// One change by the owner: `add` a fact, or `correct`, `confirm`, `end` or
    /// `delete` a memory, a fact or a person.
    pub fn change_about(&self, b: &V) -> Result<V> {
        fields(b, "action id person field value relation")?;
        let (action, id) = (s(&b["action"]), s(&b["id"]));
        let told = Asked {
            told: true,
            messages: vec![],
        };
        if action == "add" && b["field"].is_null() {
            // A new person, whose name nobody else may have by accident.
            let new = json!({"name":b["value"],"new":true,"relation":b["relation"]});
            return self.knowledge("person_save", &new, &told);
        }
        self.transactionally(|| {
            match (action, id.split('_').next()) {
                ("add", _) => {
                    let person = s(&b["person"]);
                    check(
                        person == OWNER
                            || self.scalar("SELECT count(*) FROM people WHERE id=?", [person])? == 1,
                        404,
                    )?;
                    self.add_fact(person, s(&b["field"]), &b["value"])?;
                }
                (_, Some("m")) => {
                    let change = match action {
                        "correct" => json!({"id":id,"text":b["value"]}),
                        "confirm" => json!({"id":id,"confirm":true}),
                        "end" => json!({"id":id,"close":true}),
                        "delete" => json!({"id":id,"delete":true}),
                        _ => return Err(fail(400, "unknown action")),
                    };
                    self.memory_update(&change, &told)?;
                }
                (_, Some("f")) => self.change_fact(action, id, &b["value"])?,
                ("correct", Some("p")) => {
                    let name = knowledge::short(&b["value"], "name", 60)?;
                    let relation = match s(&b["relation"]).trim() {
                        "" => "",
                        _ => knowledge::short(&b["relation"], "relation", 60)?,
                    };
                    check(
                        self.execute(
                            "UPDATE people SET name=?,relation=?,updated=? WHERE id=? AND id<>'owner'",
                            params![name, relation, now(), id],
                        )? == 1,
                        404,
                    )?;
                }
                ("delete", Some("p")) => {
                    check(
                        self.scalar("SELECT count(*) FROM people WHERE id=?", [id])? == 1,
                        404,
                    )?;
                    self.forget_person(id)?;
                }
                _ => return Err(fail(400, "unknown action")),
            }
            Ok(json!({"ok":true}))
        })
    }
}
