//! `buttons.json` in the working folder: what the menu shows beside its
//! settings button, in order. Each opens in a window over the conversation.
use super::*;

/// Pages of the app itself. The app names and draws them.
const OWN: [&str; 4] = ["hub", "usage", "plans", "knowledge"];
/// As many as fit beside the settings button on a phone.
const MOST: usize = 5;

/// The usable buttons, and what is wrong with the others.
pub(super) fn load(c: &Config) -> (Vec<V>, Vec<String>) {
    let broken = |why: &str| (vec![], vec![format!("buttons.json: {why}")]);
    let text = match fs::read_to_string(c.workspace().join("buttons.json")) {
        Ok(text) => text,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return (vec![], vec![]),
        Err(_) => return broken("파일을 읽을 수 없음"),
    };
    let Ok(V::Array(rows)) = serde_json::from_str::<V>(&text) else {
        return broken("JSON 배열이 아님");
    };
    let titles = screens::titles(c);
    let (mut good, mut problems) = (Vec::<V>::new(), vec![]);
    for (i, row) in rows.iter().enumerate() {
        let id = row.as_str().unwrap_or(s(&row["id"]));
        let known = row.is_string()
            || row.as_object().is_some_and(|o| {
                o.iter()
                    .all(|(k, v)| matches!(&**k, "id" | "icon") && v.is_string())
            });
        let why = if !known {
            "id 문자열이나 {\"id\",\"icon\"}이 아님"
        } else if good.iter().any(|b| b["id"] == id) {
            "겹침"
        } else if good.len() == MOST {
            "다섯 개를 넘음"
        } else if OWN.contains(&id) {
            good.push(json!({"id":id}));
            continue;
        } else if let Some(title) = titles.get(id) {
            good.push(json!({"id":id,"title":title,"icon":row["icon"]}));
            continue;
        } else {
            "hub, usage, plans, knowledge나 screens/에 있는 화면의 id가 아님"
        };
        problems.push(format!("buttons.json: {}번째 `{id}`: {why}", i + 1));
    }
    (good, problems)
}
