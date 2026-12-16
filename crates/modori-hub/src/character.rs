// Only a server-built rig can be published. The last active rig and candidate
// survive renderer errors, interrupted requests and handover to/from the TS hub.
use super::*;
use axum::response::{IntoResponse, Response};
use std::io::Read;
mod generate;
pub(crate) mod rig;

#[derive(Default)]
pub(super) struct State {
    busy: bool,
    failed: bool,
}

fn uuid(value: &str) -> bool {
    uuid::Uuid::try_parse(value).is_ok_and(|id| id.to_string() == value)
}

impl Store {
    pub(super) fn character(&self) -> Result<V> {
        let mut status = json!({"current":null,"preview":null,"busy":self.character.busy,"failed":self.character.failed,"enabled":envvar("MODORI_CHARACTER_KEY_FILE").is_some()});
        let mut q = self.prepare("SELECT slot,id FROM character_rigs WHERE assistant=?")?;
        let mut rows = q.query([&self.c.profile.assistant_id])?;
        while let Some(row) = rows.next()? {
            let key = match row.get::<_, String>(0)?.as_str() {
                "active" => "current",
                "preview" => "preview",
                _ => continue,
            };
            status[key] = row.get::<_, String>(1)?.into();
        }
        Ok(status)
    }

    pub(super) fn character_file(&self, name: &str) -> Result<Response> {
        let (key, ext) = name
            .strip_prefix("character-")
            .and_then(|k| k.split_once('.'))
            .ok_or_else(|| fail(404, "not found"))?;
        check(uuid(key), 404)?;
        let (sql, mime) = match ext {
            "riv" => (
                "SELECT riv FROM character_rigs WHERE assistant=? AND id=?",
                "application/octet-stream",
            ),
            "png" => (
                "SELECT portrait FROM character_rigs WHERE assistant=? AND id=?",
                "image/png",
            ),
            _ => return Err(fail(404, "not found")),
        };
        let bytes: Vec<u8> = self
            .query_row(sql, params![self.c.profile.assistant_id, key], |r| r.get(0))
            .optional()?
            .ok_or_else(|| fail(404, "not found"))?;
        Ok((
            [
                ("content-type", mime),
                ("x-content-type-options", "nosniff"),
                ("cache-control", "private, no-store"),
            ],
            bytes,
        )
            .into_response())
    }

    pub(super) fn change_character(&mut self, hub: Hub, body: V) -> Result<V> {
        let action = s(&body["action"]);
        let assistant = self.c.profile.assistant_id.clone();
        match action {
            "apply" | "reset" => {
                fields(
                    &body,
                    if action == "apply" {
                        "action id"
                    } else {
                        "action"
                    },
                )?;
                let id = s(&body["id"]);
                check(action == "reset" || uuid(id), 400)?;
                check(!self.character.busy, 409)?;
                self.transactionally(||{
                    if action=="apply" {
                        check(self.execute("UPDATE OR REPLACE character_rigs SET slot='active' WHERE assistant=? AND slot='preview' AND id=?",params![assistant,id])?==1,409)?;
                    } else {
                        self.execute("DELETE FROM character_rigs WHERE assistant=? AND slot='active'",[&assistant])?;
                    }
                    self.change("navigation","chat.updated")
                })?;
                self.character.failed = false;
            }
            "generate" | "import" => {
                let paid = action == "generate";
                fields(
                    &body,
                    if paid {
                        "action prompt reference"
                    } else {
                        "action reference"
                    },
                )?;
                let prompt = s(&body["prompt"]).trim().to_owned();
                check(
                    !paid || (body["prompt"].is_string() && prompt.encode_utf16().count() <= 600),
                    400,
                )?;
                let reference = if let Some(path) = body.get("reference") {
                    let id = s(path)
                        .strip_prefix("/v1/files/")
                        .filter(|k| uuid(k))
                        .ok_or_else(|| fail(400, "invalid reference"))?;
                    Some(id)
                } else {
                    None
                };
                check(!self.character.busy, 409)?;
                if paid {
                    check(envvar("MODORI_CHARACTER_KEY_FILE").is_some(), 403)?;
                }
                check(!prompt.is_empty() || reference.is_some(), 400)?;
                let path = if let Some(id) = reference {
                    check(self.scalar("SELECT count(*) FROM attachments WHERE id=? AND json_extract(data,'$.filename') LIKE 'avatar.%' AND json_extract(data,'$.contentType') LIKE 'image/%' AND json_extract(data,'$.size') <= 10485760",[id])?==1,400)?;
                    Some(self.c.dir.join("attachments").join(id))
                } else {
                    None
                };
                self.character = State {
                    busy: true,
                    failed: false,
                };
                // Do not tie a paid operation to the lifetime of the HTTP request.
                tokio::spawn(async move {
                    let result = render(paid, prompt, path).await;
                    let _=hub.run(move|st|{
                        st.character.busy=false;
                        st.character.failed=result.and_then(|(riv,portrait)|{
                            st.execute("INSERT OR REPLACE INTO character_rigs(assistant,slot,id,riv,portrait) VALUES(?,'preview',?,?,?)",params![assistant,uid(),riv,portrait])?;
                            Ok(())
                        }).is_err();
                        Ok(())
                    }).await;
                });
            }
            _ => return Err(fail(400, "invalid action")),
        }
        self.character()
    }
}

async fn render(paid: bool, prompt: String, path: Option<PathBuf>) -> Result<(Vec<u8>, Vec<u8>)> {
    let reference = tokio::task::spawn_blocking(move || {
        path.map(|p| -> Result<_> {
            ensure!(p.symlink_metadata()?.is_file(), "invalid attachment");
            let mut bytes = Vec::new();
            fs::File::open(p)?.take(10485761).read_to_end(&mut bytes)?;
            ensure!(bytes.len() <= 10485760, "oversize");
            Ok(bytes)
        })
        .transpose()
    })
    .await??;
    let source = if paid {
        generate::image(prompt, reference).await?
    } else {
        reference.ok_or_else(|| anyhow!("missing image"))?
    };
    tokio::task::spawn_blocking(move || rig::assemble(&source)).await?
}
