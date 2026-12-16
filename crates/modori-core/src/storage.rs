use anyhow::Result;
use rusqlite::{params, Connection, OptionalExtension};
use serde_json::{Map, Value};
use std::sync::{Arc, Mutex};

#[derive(Clone)]
pub(crate) struct Database(pub(crate) Arc<Mutex<Connection>>);

impl Database {
    pub fn open(path: &str, legacy: &str) -> Result<Self> {
        let mut db = Connection::open(path)?;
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
