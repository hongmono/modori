//! What the assistant asks for, drawn as an A2UI surface.
//!
//! The hub builds every surface itself from a checked question, login or form.
//! Message text never becomes one. The stored question and login stay as they
//! are, because older apps draw their own buttons and dialog from them.
use super::*;
use std::collections::HashSet;

/// What a field's name and label say: (secret, typed with Latin keys).
fn classify(name: &str, label: &str) -> (bool, bool) {
    let name = name.replace('_', "");
    let label = label.to_lowercase().replace([' ', '-', '_'], "");
    let says = |words: &[&str]| words.iter().any(|w| label.contains(w));
    if sensitive(&name, &label) || matches!(name.as_str(), "pin" | "passcode") {
        return (true, true);
    }
    let known = matches!(
        name.as_str(),
        "id" | "userid"
            | "user"
            | "username"
            | "login"
            | "loginid"
            | "account"
            | "email"
            | "mail"
            | "otp"
            | "totp"
            | "mfa"
            | "code"
            | "authcode"
            | "securitycode"
            | "verificationcode"
            | "verifycode"
            | "otpcode"
    ) || says(&[
        "아이디",
        "이메일",
        "사용자명",
        "인증번호",
        "인증코드",
        "일회용번호",
        "보안코드",
    ]);
    (!known, known)
}
fn sensitive(name: &str, label: &str) -> bool {
    let name = name.replace('_', "");
    let label = label.to_lowercase().replace([' ', '-', '_'], "");
    matches!(name.as_str(), "pw" | "pwd" | "pass")
        || [
            "password",
            "passwd",
            "passphrase",
            "token",
            "secret",
            "apikey",
        ]
        .iter()
        .any(|w| name.contains(w) || label.contains(w))
        || ["비밀번호", "비번", "패스워드", "암호", "토큰"]
            .iter()
            .any(|w| label.contains(w))
}
fn secret(f: &V) -> bool {
    f["secret"]
        .as_bool()
        .unwrap_or_else(|| classify(s(&f["name"]), s(&f["label"])).0)
}
fn names(fields: &[V], max: usize) -> Result<()> {
    let pattern = regex::Regex::new("^[a-z][a-z0-9_]{0,19}$")?;
    let mut seen = HashSet::new();
    check((1..=max).contains(&fields.len()), 400)?;
    for f in fields {
        let name = s(&f["name"]);
        check(pattern.is_match(name) && seen.insert(name), 400)?;
        label(&f["label"], 45)?;
        for k in ["long", "optional", "secret"] {
            check(f.get(k).is_none_or(V::is_boolean), 400)?
        }
    }
    Ok(())
}
fn key(b: &V) -> Result<&str> {
    let key = s(&b["key"]);
    check(valid_id(key) && key.len() <= 86, 400)?;
    Ok(key)
}
/// Every value of a login goes to the secret file. `secret` only decides what is hidden on screen.
pub fn login(b: &V) -> Result<V> {
    let key = key(b)?;
    let mut fields = items(&b["fields"]).to_vec();
    names(&fields, 5)?;
    for f in &mut fields {
        f["secret"] = json!(secret(f))
    }
    Ok(json!({"key":key,"fields":fields}))
}
pub fn form(b: &V) -> Result<V> {
    let key = key(b)?;
    let mut fields = vec![];
    names(items(&b["fields"]), 10)?;
    for f in items(&b["fields"]) {
        let kind = s(&f["type"]);
        let mut field = json!({"name":f["name"],"label":f["label"],"type":kind,"optional":flag(&f["optional"])});
        match kind {
            "choice" | "multi" => {
                let options = items(&f["options"]);
                check((1..=25).contains(&options.len()), 400)?;
                let mut seen = HashSet::new();
                for o in options {
                    check(seen.insert(label(o, 80)?), 400)?
                }
                field["options"] = f["options"].clone();
            }
            // A password asked for as plain text would end up in the conversation.
            "text" | "long" | "id" => check(!sensitive(s(&f["name"]), s(&f["label"])), 400)?,
            "secret" | "date" => (),
            _ => return Err(fail(400, "invalid field type")),
        }
        fields.push(field)
    }
    Ok(json!({"key":key,"fields":fields}))
}
/// The private dialog older apps show for a form. They send text for every field.
pub fn fallback(form: &V) -> V {
    let fields = items(&form["fields"]).iter().map(|f| {
        let hint = match s(&f["type"]) {
            "choice" | "multi" => {
                let options = items(&f["options"]).iter().map(s).collect::<Vec<_>>();
                format!(" ({})", options.join(", "))
            }
            "date" => " (2026-01-31)".into(),
            _ => String::new(),
        };
        json!({"name":f["name"],"label":format!("{}{hint}", s(&f["label"])),"long":f["type"]=="long","optional":f["optional"]})
    });
    json!({"key":form["key"],"fields":fields.collect::<Vec<_>>()})
}
/// Checked answers to a form.
pub struct Answers {
    /// For the event.
    pub values: serde_json::Map<String, V>,
    /// For the secret file only.
    pub secrets: serde_json::Map<String, V>,
    /// What the closed card shows, with secrets only named.
    pub rows: Vec<V>,
}
pub fn answers(form: &V, b: &V) -> Result<Answers> {
    let given = b["values"].as_object().ok_or(fail(400, "invalid input"))?;
    let fields = items(&form["fields"]);
    check(
        given.keys().all(|k| fields.iter().any(|f| f["name"] == *k)),
        400,
    )?;
    let mut out = Answers {
        values: Default::default(),
        secrets: Default::default(),
        rows: vec![],
    };
    for f in fields {
        let name = s(&f["name"]).to_owned();
        let raw = given.get(&name).unwrap_or(&V::Null);
        let options = items(&f["options"]);
        if raw.is_null() || raw == "" || raw.as_array().is_some_and(Vec::is_empty) {
            check(flag(&f["optional"]), 400)?;
            continue;
        }
        let (value, shown) = if f["type"] == "multi" {
            let picked: Vec<V> = match raw {
                V::Array(list) => list.clone(),
                // Typed into the dialog of an older app.
                V::String(t) if !options.contains(raw) => {
                    t.split(',').map(|x| json!(x.trim())).collect()
                }
                _ => vec![raw.clone()],
            };
            let mut seen = HashSet::new();
            check(
                picked
                    .iter()
                    .all(|x| options.contains(x) && seen.insert(x.to_string())),
                400,
            )?;
            let shown = picked.iter().map(s).collect::<Vec<_>>().join(", ");
            (json!(picked), shown)
        } else {
            check(
                raw.is_string() && s(raw).encode_utf16().count() <= 32000,
                400,
            )?;
            let text = s(raw);
            match s(&f["type"]) {
                "secret" => {
                    out.secrets.insert(name, raw.clone());
                    out.rows.push(json!({"label":f["label"],"value":"입력함"}));
                    continue;
                }
                "choice" => check(options.contains(raw), 400)?,
                "date" => check(
                    text.len() == 10 && chrono::NaiveDate::parse_from_str(text, "%Y-%m-%d").is_ok(),
                    400,
                )?,
                _ => check(!text.trim().is_empty() || flag(&f["optional"]), 400)?,
            }
            (raw.clone(), text.to_owned())
        };
        out.values.insert(name, value);
        out.rows.push(json!({"label":f["label"],"value":shown}));
    }
    Ok(out)
}
pub fn summary(rows: &[V]) -> String {
    let text = rows
        .iter()
        .map(|r| format!("{} {}", s(&r["label"]), s(&r["value"])))
        .collect::<Vec<_>>()
        .join(" · ");
    if text.is_empty() {
        "입력 완료".into()
    } else if text.chars().count() > 200 {
        text.chars().take(199).collect::<String>() + "…"
    } else {
        text
    }
}
/// Adds the surface the app shows for each message that asks for something.
pub fn attach(page: &mut V) {
    for m in page["messages"].as_array_mut().into_iter().flatten() {
        if let Some(surface) = surface(m) {
            m["input"] = surface
        }
    }
}
fn surface(m: &V) -> Option<V> {
    if m["author"] != "engine" {
        return None;
    }
    let mut data = json!({});
    let mut parts = vec![];
    if flag(&m["closed"]) {
        let rows = items(&m["form"]["answers"]);
        if rows.is_empty() {
            return None;
        }
        for (i, r) in rows.iter().enumerate() {
            parts.push(json!({"id":format!("row{i}"),"component":"KeyValue","key":r["label"],"value":r["value"]}))
        }
        wrap(&mut parts, "Card");
    } else if !m["form"].is_null() {
        for f in items(&m["form"]["fields"]) {
            parts.push(field(f, s(&f["type"]), &mut data))
        }
        submit(&mut parts, &data);
    } else if !m["login"].is_null() {
        for f in items(&m["login"]["fields"]) {
            let kind = match (secret(f), flag(&f["long"])) {
                (true, _) => "secret",
                (_, true) => "long",
                _ => "text",
            };
            let mut part = field(f, kind, &mut data);
            // Letters typed with the Korean layout on are never part of these.
            let (_, latin) = classify(s(&f["name"]), s(&f["label"]));
            part["keyboard"] = json!(if latin && !flag(&f["long"]) {
                "latin"
            } else {
                "text"
            });
            parts.push(part)
        }
        submit(&mut parts, &data);
    } else if !m["question"].is_null() {
        question(&m["question"], &mut data, &mut parts);
    } else {
        return None;
    }
    Some(json!({"id":"input","root":"root","components":parts,"data":data}))
}
fn wrap(parts: &mut Vec<V>, root: &str) {
    let ids: Vec<_> = parts.iter().map(|p| p["id"].clone()).collect();
    parts.push(json!({"id":"root","component":root,"children":ids}));
}
fn submit(parts: &mut Vec<V>, data: &V) {
    let values: serde_json::Map<_, _> = data
        .as_object()
        .into_iter()
        .flatten()
        .map(|(k, _)| (k.clone(), json!({"path":format!("/{k}")})))
        .collect();
    parts.push(button("send", "보내기", json!({"values":values})));
    wrap(parts, "Card");
}
fn button(id: &str, label: &str, context: V) -> V {
    json!({"id":id,"component":"Button","label":label,"action":{"event":{"name":"answer","context":context}}})
}
fn field(f: &V, kind: &str, data: &mut V) -> V {
    let name = s(&f["name"]);
    let optional = flag(&f["optional"]);
    let label = format!(
        "{}{}",
        s(&f["label"]),
        if optional { " (선택)" } else { "" }
    );
    data[name] = if kind == "multi" {
        json!([])
    } else {
        json!("")
    };
    let mut part = json!({"id":format!("field_{name}"),"label":label,"required":!optional,"value":{"path":format!("/{name}")}});
    merge(
        &mut part,
        match kind {
            "date" => json!({"component":"Date"}),
            "choice" | "multi" => {
                let options: Vec<_> = items(&f["options"])
                    .iter()
                    .map(|o| json!({"label":o,"value":o}))
                    .collect();
                json!({"component":"ChoicePicker","options":options,"variant":if kind=="multi"{"multipleSelection"}else{"mutuallyExclusive"}})
            }
            "secret" => json!({"component":"TextField","variant":"obscured","keyboard":"latin"}),
            "long" => json!({"component":"TextField","variant":"longText"}),
            "id" => json!({"component":"TextField","keyboard":"latin"}),
            _ => json!({"component":"TextField"}),
        },
    );
    part
}
fn question(q: &V, data: &mut V, parts: &mut Vec<V>) {
    let options = items(&q["options"]);
    let mut row: Vec<V> = vec![];
    let mut root: Vec<V> = vec![];
    if flag(&q["multi"]) {
        data["indices"] = json!([]);
        let options: Vec<_> = options
            .iter()
            .enumerate()
            .map(|(i, o)| json!({"label":o,"value":i}))
            .collect();
        parts.push(json!({"id":"choice","component":"ChoicePicker","options":options,"variant":"multipleSelection","required":true,"value":{"path":"/indices"}}));
        parts.push(button(
            "done",
            "선택 완료",
            json!({"indices":{"path":"/indices"}}),
        ));
        root.push(json!("choice"));
        row.push(json!("done"));
    } else {
        for (i, o) in options.iter().enumerate() {
            let id = format!("option{i}");
            let mut b = button(&id, s(o), json!({"indices":[i]}));
            b["variant"] = json!("choice");
            parts.push(b);
            row.push(json!(id));
        }
    }
    data["text"] = json!("");
    parts.push(json!({"id":"text","component":"TextField","label":"답변","variant":"longText","required":true,"value":{"path":"/text"}}));
    parts.push(button("send", "보내기", json!({"text":{"path":"/text"}})));
    // An answer in words is always possible.
    let label = if flag(&q["other"]) {
        "직접 입력"
    } else {
        "글로 답하기"
    };
    parts.push(json!({"id":"write","component":"Reveal","label":label,"children":["text","send"]}));
    row.push(json!("write"));
    parts.push(json!({"id":"row","component":"ButtonGroup","children":row}));
    root.push(json!("row"));
    parts.push(json!({"id":"root","component":"Column","children":root}));
}
