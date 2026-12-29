use anyhow::{ensure, Result};
use rusqlite::{params, Connection, OpenFlags, OptionalExtension};
use serde_json::{Map, Value};
use std::{
    fs,
    path::{Path, PathBuf},
    sync::{Arc, Mutex},
};

/// The file to open. Versions before 0.3.2 gave it another name, so the only other
/// database beside it gets this name first. When that fails it stays as it is and
/// is used, until a later start can rename it.
fn renamed(path: &str) -> PathBuf {
    let new = PathBuf::from(path);
    match earlier(&new) {
        Some(old) if rename(&old, &new).is_err() => old,
        _ => new,
    }
}
fn earlier(new: &Path) -> Option<PathBuf> {
    let kind = new.extension()?;
    if new.exists() {
        return None;
    }
    let mut others = fs::read_dir(new.parent()?)
        .ok()?
        .filter_map(|f| Some(f.ok()?.path()))
        .filter(|f| f.extension() == Some(kind));
    let old = others.next()?;
    others.next().is_none().then_some(old)
}
fn rename(old: &Path, new: &Path) -> Result<()> {
    // Leaving WAL brings everything from `-wal` into the file and removes `-wal` and `-shm`,
    // so that one rename is enough. SQLite refuses it while another program has the file open.
    let db = Connection::open_with_flags(old, OpenFlags::SQLITE_OPEN_READ_WRITE)?;
    let mode: String = db.pragma_update_and_check(None, "journal_mode", "DELETE", |r| r.get(0))?;
    ensure!(mode == "delete", "The file is in use");
    db.close().map_err(|(_, e)| e)?;
    Ok(fs::rename(old, new)?)
}

#[derive(Clone)]
pub(crate) struct Database(pub(crate) Arc<Mutex<Connection>>);

impl Database {
    pub fn open(path: &str, legacy: &str) -> Result<Self> {
        let mut db = Connection::open(renamed(path))?;
        db.execute_batch("PRAGMA journal_mode=WAL;
            CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY, value TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS outgoing(id TEXT PRIMARY KEY,server TEXT,room TEXT,body TEXT);
            CREATE TABLE IF NOT EXISTS outgoing_files(id TEXT, name TEXT, data BLOB);
            CREATE TABLE IF NOT EXISTS pending_reads(server TEXT, room TEXT, seq INTEGER NOT NULL, PRIMARY KEY(server,room));")?;
        let tx = db.transaction()?;
        if tx.pragma_query_value(None, "user_version", |row| row.get::<_, i64>(0))? == 0 {
            for (key, value) in serde_json::from_str::<Map<String, Value>>(legacy)? {
                tx.execute(
                    "INSERT OR IGNORE INTO settings VALUES (?,?)",
                    params![key, value.to_string()],
                )?;
            }
            tx.pragma_update(None, "user_version", 1)?;
        }
        tx.commit()?;
        Ok(Self(Arc::new(Mutex::new(db))))
    }

    pub fn snapshot(&self) -> Result<String> {
        let db = self.0.lock().unwrap();
        let mut stmt = db.prepare("SELECT key,value FROM settings")?;
        let mut rows = stmt.query([])?;
        let mut out = Map::new();
        while let Some(row) = rows.next()? {
            out.insert(
                row.get(0)?,
                serde_json::from_str(&row.get::<_, String>(1)?)?,
            );
        }
        Ok(serde_json::to_string(&out)?)
    }

    pub fn put(&self, key: &str, value: &str) -> Result<()> {
        self.0.lock().unwrap().execute(
            "INSERT OR REPLACE INTO settings VALUES (?,?)",
            params![key, value],
        )?;
        Ok(())
    }

    pub fn cursor(&self, key: &str) -> Result<Option<i64>> {
        Ok(self
            .0
            .lock()
            .unwrap()
            .query_row(
                "SELECT CAST(value AS INTEGER) FROM settings WHERE key=?",
                [key],
                |r| r.get(0),
            )
            .optional()?)
    }

    // Receipts are monotonic and idempotent. Only sends with server-side idempotency can also be replayed.
    pub fn enqueue(&self, server: &str, room: &str, seq: i64) -> Result<()> {
        self.0.lock().unwrap().execute("INSERT INTO pending_reads VALUES (?,?,?) ON CONFLICT(server,room) DO UPDATE SET seq=max(seq,excluded.seq)",params![server,room,seq])?;
        Ok(())
    }
    pub fn pending(&self, server: &str) -> Result<Vec<(String, i64)>> {
        let db = self.0.lock().unwrap();
        let mut stmt =
            db.prepare("SELECT room,seq FROM pending_reads WHERE server=? ORDER BY rowid")?;
        let rows = stmt.query_map([server], |r| Ok((r.get(0)?, r.get(1)?)))?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }
    pub fn acknowledge(&self, server: &str, room: &str, seq: i64) -> Result<()> {
        self.0.lock().unwrap().execute(
            "DELETE FROM pending_reads WHERE server=? AND room=? AND seq<=?",
            params![server, room, seq],
        )?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    const NEW: &str = "modori.sqlite3";
    const FORMER: &str = "former.sqlite3";

    fn files(dir: &Path) -> Vec<String> {
        let mut all: Vec<_> = fs::read_dir(dir)
            .unwrap()
            .map(|f| f.unwrap().file_name().into_string().unwrap())
            .collect();
        all.sort();
        all
    }
    fn open(dir: &Path) -> Database {
        Database::open(dir.join(NEW).to_str().unwrap(), "{}").unwrap()
    }
    /// What an app of an earlier version leaves when it is killed: the last changes are only in `-wal`.
    fn leave(dir: &Path) {
        let running = tempfile::tempdir().unwrap();
        let db = Connection::open(running.path().join(FORMER)).unwrap();
        db.execute_batch("PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0;
            CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL);
            PRAGMA user_version=1; PRAGMA wal_checkpoint;
            INSERT INTO settings VALUES ('serverUrl','\"https://hub.test\"'),('draft','\"쓰던 글\"');").unwrap();
        for name in files(running.path()) {
            fs::copy(running.path().join(&name), dir.join(&name)).unwrap();
        }
        assert_eq!(files(dir).len(), 3);
    }
    fn kept(db: &Database) -> bool {
        serde_json::from_str::<Value>(&db.snapshot().unwrap()).unwrap()
            == serde_json::json!({"serverUrl":"https://hub.test","draft":"쓰던 글"})
    }

    #[test]
    fn a_file_of_an_earlier_version_is_renamed_with_its_last_changes() {
        let dir = tempfile::tempdir().unwrap();
        leave(dir.path());
        let db = open(dir.path());
        assert!(kept(&db));
        db.put("draft", r#""새 글""#).unwrap();
        drop(db);
        assert_eq!(files(dir.path()), [NEW]);
        assert!(open(dir.path()).snapshot().unwrap().contains("새 글"));
    }
    #[test]
    fn a_new_installation_has_only_the_new_file() {
        let dir = tempfile::tempdir().unwrap();
        drop(open(dir.path()));
        assert_eq!(files(dir.path()), [NEW]);
    }
    #[test]
    fn a_file_that_cannot_be_renamed_is_used_where_it_is() {
        let dir = tempfile::tempdir().unwrap();
        leave(dir.path());
        let other = Connection::open(dir.path().join(FORMER)).unwrap();
        other
            .query_row("SELECT count(*) FROM settings", [], |r| r.get::<_, i64>(0))
            .unwrap();
        let db = open(dir.path());
        assert!(kept(&db));
        assert!(!dir.path().join(NEW).exists());
        drop((db, other));
        assert!(kept(&open(dir.path())));
        assert!(!dir.path().join(FORMER).exists());
    }
    #[test]
    fn nothing_is_renamed_when_it_is_not_clear_which_file_it_was() {
        let dir = tempfile::tempdir().unwrap();
        leave(dir.path());
        fs::write(dir.path().join("other.sqlite3"), "").unwrap();
        assert_eq!(open(dir.path()).snapshot().unwrap(), "{}");
        assert!(dir.path().join(FORMER).exists());
    }
}
