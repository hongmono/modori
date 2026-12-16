//! Only Rust hubs advertising messageIds can replay owner sends. Keep the exact
//! payload and file bytes until the hub acknowledges the same ID, even if the
//! client exits, the temporary picker file disappears, or the URL changes.
use crate::{api::Upload, media, transport::Transport};
use anyhow::{ensure, Result};
use rusqlite::{params, OptionalExtension};
use serde_json::{json, Value};
use std::{sync::atomic::Ordering, time::Duration};

impl Transport {
    fn forget_message(&self, id: &str) -> Result<()> {
        let mut db = self.db.0.lock().unwrap();
        let tx = db.transaction()?;
        tx.execute("DELETE FROM outgoing_files WHERE id=?", [id])?;
        tx.execute("DELETE FROM outgoing WHERE id=?", [id])?;
        tx.commit()?;
        Ok(())
    }
    async fn save_message(&self, room: &str, body: String, files: Vec<Upload>) -> Result<String> {
        let id = uuid::Uuid::new_v4().to_string();
        let mut data: Value = serde_json::from_str(&body)?;
        ensure!(data.is_object());
        data["clientId"] = json!(id);
        let mut total = 0;
        let mut blobs = vec![];
        for file in files {
            let bytes = match file.path {
                Some(path) => tokio::fs::read(path).await?,
                None => file
                    .bytes
                    .ok_or_else(|| anyhow::anyhow!("첨부 파일을 읽을 수 없어요."))?,
            };
            total += bytes.len();
            ensure!(
                total <= 110 * 1024 * 1024,
                "첨부는 한 번에 110 MB까지 가능해요."
            );
            blobs.push((file.name, bytes));
        }
        let mut db = self.db.0.lock().unwrap();
        let tx = db.transaction()?;
        tx.execute(
            "INSERT INTO outgoing VALUES (?,?,?,?)",
            params![id, self.base, room, data.to_string()],
        )?;
        for (name, bytes) in blobs {
            tx.execute(
                "INSERT INTO outgoing_files VALUES (?,?,?)",
                params![id, name, bytes],
            )?;
        }
        tx.commit()?;
        Ok(id)
    }
    async fn transmit(&self, id: &str, room: &str, body: String) -> Result<u16> {
        let files = {
            let db = self.db.0.lock().unwrap();
            let mut stmt =
                db.prepare("SELECT name,data FROM outgoing_files WHERE id=? ORDER BY rowid")?;
            let rows = stmt.query_map([id], |r| {
                Ok(Upload {
                    name: r.get(0)?,
                    path: None,
                    bytes: Some(r.get(1)?),
                })
            })?;
            rows.collect::<rusqlite::Result<Vec<_>>>()?
        };
        let url = self.url(&["rooms", room, "send"])?;
        let res = if files.is_empty() {
            self.send(
                self.client
                    .post(url)
                    .header("content-type", "application/json")
                    .body(body),
                false,
                8,
            )
            .await?
        } else {
            media::upload_response(self, url, body, files).await?
        };
        let code = res.status().as_u16();
        if code == 200 {
            let reply: Value = res.json().await?;
            ensure!(reply["id"] == format!("owner-{id}"));
            self.forget_message(id)?;
            self.pages.lock().unwrap().evict(room);
        }
        Ok(code)
    }
    async fn drain_messages(&self, foreground: Option<&str>) -> Result<()> {
        // Leave permanently rejected older rows available for recovery, without
        // letting a removed room block delivery to other rooms.
        let mut after = 0;
        loop {
            let next: Option<(i64,String, String, String)> = self
                .db
                .0
                .lock()
                .unwrap()
                .query_row(
                    "SELECT rowid,id,room,body FROM outgoing WHERE server=? AND rowid>? ORDER BY rowid LIMIT 1",
                    params![self.base, after],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
                )
                .optional()?;
            let Some((row, id, room, body)) = next else {
                return Ok(());
            };
            let code = self.transmit(&id, &room, body).await?;
            if code != 200 {
                if (400..500).contains(&code) && !matches!(code, 408 | 429) {
                    if foreground != Some(&id) {
                        after = row;
                        continue;
                    }
                    self.forget_message(&id)?;
                    anyhow::bail!("메시지를 보낼 수 없어요 ({code}).");
                }
                anyhow::bail!("전송 대기 중 ({code})");
            }
        }
    }
    pub(crate) async fn flush_messages(&self) -> Result<()> {
        if self.message_ids.load(Ordering::Acquire) {
            let Ok(_guard) = self.sending.try_lock() else {
                return Ok(());
            };
            self.drain_messages(None).await?;
        }
        Ok(())
    }
    pub(crate) async fn deliver_message(
        &self,
        room: &str,
        body: String,
        files: Vec<Upload>,
    ) -> Result<()> {
        let _guard = self.sending.lock().await;
        let id = self.save_message(room, body, files).await?;
        for delay in [0, 1, 1, 2, 3, 5, 8, 8, 8] {
            tokio::select! {_=self.closed.cancelled()=>break,_=tokio::time::sleep(Duration::from_secs(delay))=>{}}
            match self.drain_messages(Some(&id)).await {
                Ok(()) => return Ok(()),
                Err(e) => {
                    if !self.db.0.lock().unwrap().query_row(
                        "SELECT EXISTS(SELECT 1 FROM outgoing WHERE id=?)",
                        [&id],
                        |r| r.get::<_, bool>(0),
                    )? {
                        return Err(e);
                    }
                }
            }
        }
        anyhow::bail!("전송 대기 중입니다. 다시 연결되면 자동으로 보냅니다.")
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::storage::Database;
    #[tokio::test]
    async fn queued_reply_and_file_survive_restart_and_are_scoped_to_the_hub() {
        let tmp = tempfile::tempdir().unwrap();
        let db_path = tmp.path().join("app.sqlite");
        let picker = tmp.path().join("image.png");
        let url = "https://a.test";
        let open = |address: &str| {
            Transport::new(
                address.into(),
                false,
                Database::open(db_path.to_str().unwrap(), "{}").unwrap(),
            )
            .unwrap()
        };
        std::fs::write(&picker, b"preview").unwrap();
        let id = open(url)
            .save_message(
                "chat",
                json!({"text":"reply","replyTo":"original"}).to_string(),
                vec![Upload {
                    name: "image.png".to_owned(),
                    path: Some(picker.to_str().unwrap().to_owned()),
                    bytes: None,
                }],
            )
            .await
            .unwrap();
        std::fs::remove_file(picker).unwrap();
        open("https://other.test")
            .drain_messages(None)
            .await
            .unwrap();
        let h = open(url);
        let (body,bytes):(String,Vec<u8>)=h.db.0.lock().unwrap().query_row(
          "SELECT body,data FROM outgoing JOIN outgoing_files USING(id) WHERE id=? AND server=?",
          params![id,url],|r|Ok((r.get(0)?,r.get(1)?))).unwrap();
        let payload: Value = serde_json::from_str(&body).unwrap();
        assert_eq!(payload["clientId"], id);
        assert_eq!(payload["replyTo"], "original");
        assert_eq!(bytes, b"preview");
        h.forget_message(&id).unwrap();
        assert_eq!(
            h.db.0
                .lock()
                .unwrap()
                .query_row("SELECT count(*) FROM outgoing_files", [], |r| r
                    .get::<_, i64>(0))
                .unwrap(),
            0
        );
    }
}
