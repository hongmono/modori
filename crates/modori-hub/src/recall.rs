//! What the chat reads of the foreman's memory. omo keeps that memory as files
//! and tidies it by itself; the hub only reads. `brief.md` in the foreman's
//! folder is the short form for the chat, which the foreman writes once a day.
use super::*;

/// The longest brief that goes into the chat's prompt, in characters. More of it
/// makes the first word come later.
const BRIEF: usize = 9000;

fn home(c: &Config) -> PathBuf {
    c.dir.join("foreman")
}
/// The lines of the brief. They are the sources m1, m2 and so on.
pub fn brief(c: &Config) -> Vec<String> {
    let text = fs::read_to_string(home(c).join("desk/brief.md")).unwrap_or_default();
    let mut size = 0;
    text.lines()
        .map(str::trim)
        .filter(|l| !l.is_empty())
        .take_while(|l| {
            size += l.chars().count();
            size <= BRIEF
        })
        .map(str::to_owned)
        .collect()
}
/// Whether the brief is to be written now: once in each day that ends at four in
/// the morning, and only when there is a memory to write it from.
pub fn due(c: &Config) -> bool {
    let mark = home(c).join("brief.day");
    if fs::read_to_string(&mark).is_ok_and(|day| day == today()) {
        return false;
    }
    notes(c)
        .iter()
        .any(|p| p.to_string_lossy().contains("/notes/"))
}
pub fn written(c: &Config) -> Result<()> {
    atomic(&home(c).join("brief.day"), today().as_bytes())
}
fn today() -> String {
    (chrono::Local::now() - chrono::Duration::hours(4))
        .format("%Y-%m-%d")
        .to_string()
}
/// The files of the memory. Its instructions to omo itself are not among them.
fn notes(c: &Config) -> Vec<PathBuf> {
    let mut out = vec![];
    let mut open: Vec<PathBuf> = fs::read_dir(home(c).join("memory/agents"))
        .into_iter()
        .flatten()
        .filter_map(|e| Some(e.ok()?.path().join("repo")))
        .collect();
    while let Some(dir) = open.pop() {
        for entry in fs::read_dir(&dir).into_iter().flatten().flatten() {
            let (path, name) = (entry.path(), entry.file_name());
            let name = name.to_string_lossy();
            match entry.file_type() {
                Ok(t) if t.is_dir() && !name.starts_with('.') && name != "skills" => {
                    open.push(path)
                }
                Ok(t) if t.is_file() && name.ends_with(".md") => out.push(path),
                _ => (),
            }
        }
    }
    out.sort();
    out
}
/// The parts of the memory that hold most of the words, the best first.
pub fn search(c: &Config, query: &str) -> Vec<V> {
    let words: Vec<String> = query
        .to_lowercase()
        .split(|c: char| !c.is_alphanumeric())
        .filter(|w| w.chars().count() > 1)
        .map(str::to_owned)
        .collect();
    if words.is_empty() {
        return vec![];
    }
    let mut found: Vec<(usize, String, String)> = vec![];
    for path in notes(c) {
        let Ok(text) = fs::read_to_string(&path) else {
            continue;
        };
        let name = path.file_stem().unwrap_or_default().to_string_lossy();
        // An entry is a list item with what belongs to it, or a paragraph.
        let mut entry = String::new();
        let mut entries = vec![];
        for line in text.lines() {
            if line.trim().is_empty() || line.starts_with("- ") || line.starts_with('#') {
                entries.push(std::mem::take(&mut entry));
            }
            entry += line;
            entry.push('\n');
        }
        entries.push(entry);
        for entry in entries {
            let low = format!("{name} {entry}").to_lowercase();
            let hits: usize = words
                .iter()
                .map(|w| {
                    // A Korean word is often followed by a particle: 민수가, 민수를.
                    let stem: String = w.chars().take(w.chars().count() - 1).collect();
                    match (
                        low.contains(w.as_str()),
                        stem.chars().count() > 1 && low.contains(&stem),
                    ) {
                        (true, _) => 2,
                        (_, true) => 1,
                        _ => 0,
                    }
                })
                .sum();
            if hits > 0 && entry.trim().chars().count() > 3 {
                found.push((hits, name.to_string(), entry.trim().to_owned()));
            }
        }
    }
    found.sort_by_key(|f| std::cmp::Reverse(f.0));
    let mut size = 0;
    found
        .into_iter()
        .map(|(_, note, text)| json!({"note":note,"text":text.chars().take(700).collect::<String>()}))
        .take_while(|v| {
            size += s(&v["text"]).chars().count();
            size <= 6000
        })
        .take(12)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn the_memory_is_searched_by_entry_and_the_brief_is_due_once_a_day() {
        let (_tmp, st) = crate::tests::fixture();
        let c = &st.c;
        assert!(!due(c));
        let repo = home(c).join("memory/agents/desk-1/repo");
        fs::create_dir_all(repo.join("notes")).unwrap();
        fs::create_dir_all(repo.join("skills/x")).unwrap();
        fs::create_dir_all(home(c).join("desk")).unwrap();
        fs::write(
            repo.join("notes/people.md"),
            "# 사람\n- 민수는 커피를 안 마신다.\n  녹차만 마신다.\n- 지은은 커피를 좋아한다.\n",
        )
        .unwrap();
        fs::write(repo.join("skills/x/SKILL.md"), "민수 커피").unwrap();
        assert!(due(c));
        written(c).unwrap();
        assert!(!due(c));
        let found = search(c, "민수가 커피");
        assert_eq!(
            found[0]["text"],
            "- 민수는 커피를 안 마신다.\n  녹차만 마신다."
        );
        assert_eq!(found.len(), 2);
        assert!(search(c, "").is_empty());
        fs::write(
            home(c).join("desk/brief.md"),
            "# 나\n\n커피는 디카페인만.\n",
        )
        .unwrap();
        assert_eq!(brief(c), ["# 나", "커피는 디카페인만."]);
    }
}
