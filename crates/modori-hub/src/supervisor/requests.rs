use super::*;
use std::io::{BufRead, BufReader, Write};
pub fn enqueue(body: V) -> Result<V> {
    let root = envvar("MODORI_HOME").ok_or(fail(503, "missing home"))?;
    append(&Path::new(&root).join("state/modori-requests.jsonl"), body)
}
fn append(path: &Path, body: V) -> Result<V> {
    fields(&body, "id at host hostname thread cwd text")?;
    let id = s(&body["id"]);
    let thread = &body["thread"];
    let text = s(&body["text"]);
    check(
        regex::Regex::new("^req_[a-z0-9]{8,64}$")?.is_match(id)
            && body["host"] == "mac"
            && chrono::DateTime::parse_from_rfc3339(s(&body["at"])).is_ok()
            && (thread.is_null()
                || regex::Regex::new("^[a-zA-Z0-9:_-]{1,128}$")?.is_match(s(thread)))
            && s(&body["hostname"]).len() <= 255
            && s(&body["cwd"]).len() <= 4096
            && !text.trim().is_empty()
            && text.encode_utf16().count() <= 8000,
        400,
    )?;
    let mut file = fs::OpenOptions::new()
        .create(true)
        .read(true)
        .append(true)
        .open(path)?;
    file.lock()?;
    let mut reader = BufReader::new(&file);
    let mut line = String::new();
    while reader.read_line(&mut line)? > 0 {
        check(line.ends_with('\n'), 503)?;
        if let Ok(old) = serde_json::from_str::<V>(&line)
            && old["id"] == id
        {
            check(old == body, 409)?;
            file.sync_data()?;
            return Ok(json!({"id":id,"ok":true,"duplicate":true}));
        }
        line.clear();
    }
    let mut bytes = serde_json::to_vec(&body)?;
    bytes.push(b'\n');
    ensure!(file.write(&bytes)? == bytes.len());
    file.sync_data()?;
    Ok(json!({"ok":true,"id":id}))
}
#[test]
fn idempotent_queue_preserves_cursor() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let path = dir.path().join("requests.jsonl");
    let initial = b"{\"id\":\"req_1\"}\n";
    fs::write(&path, initial)?;
    let mut body = json!({"id":"req_abc12345","at":now(),"thread":"mcp:abcdef-456","host":"mac","text":"hello\n한글","cwd":"/tmp","hostname":"mac"});
    assert!(flag(&append(&path, body.clone())?["ok"]));
    assert!(flag(&append(&path, body.clone())?["duplicate"]));
    body["text"] = json!("collision");
    assert!(append(&path, body.clone()).is_err());
    body["id"] = json!("req_agent_1234");
    assert!(append(&path, body).is_err());
    assert!(fs::read(&path)?.starts_with(initial));
    assert_eq!(fs::read_to_string(path)?.lines().count(), 2);
    Ok(())
}
