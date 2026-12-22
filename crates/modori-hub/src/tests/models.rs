//! The chip above the input shows and changes the model of the engine in use.
use super::*;
use crate::models::{self, tests as fixtures};

/// A provider like the owner's, which describes an assistant in a terminal.
fn with_provider() -> (tempfile::TempDir, Hub) {
    let (tmp, st) = fixture();
    let mut c = st.c.clone();
    drop(st);
    let engine = json!({"provider":"anthropic-subscription","model":"claude-opus-5-5","thinking":"low","actualModel":null,"at":null});
    let commands = json!({"commands":[
        {"group":"모델","command":"/model anthropic-subscription/claude-opus-5-5","label":"Opus 5.5","description":"","action":"terminal"},
        {"group":"생각 수준","command":"/thinking low","label":"낮음","description":"","action":"terminal"},
        {"group":"세션","command":"/compact","label":"압축","description":"","action":"terminal"},
        {"group":"스킬","command":"/paint","label":"그리기","description":"","action":"compose","insert":"그리기 스킬 써서 "}]});
    let script = format!(
        r#"while read -r line; do
  case "$line" in
    *'"method":"init"'*) echo '{{"result":{{}}}}';;
    *'"method":"engine"'*) echo '{{"result":{engine}}}';;
    *'"method":"commands"'*) echo '{{"result":{commands}}}';;
    *) echo '{{"result":[]}}';;
  esac
done"#
    );
    c.settings["provider"] = json!({"id":"own","program":"sh","args":["-c",script]});
    (tmp, hub(Store::open(c).unwrap()))
}
fn use_engine(h: &Hub, name: &str) {
    *h.c.engine.lock().unwrap() = name.into();
}
fn lists(h: &Hub) {
    models::keep(&h.c, "agy:", models::parse_agy(fixtures::AGY));
    models::keep(&h.c, "codex:", models::parse_codex(&fixtures::codex()));
    models::keep(
        &h.c,
        "omo:anthropic",
        models::parse_table(fixtures::TABLE, "anthropic"),
    );
}
fn entries(list: &V, group: &str) -> Vec<String> {
    items(&list["commands"])
        .iter()
        .filter(|c| c["group"] == group)
        .map(|c| s(&c["command"]).to_owned())
        .collect()
}
async fn change(h: &Hub, program: &str, text: &str) -> Result<models::Choice, String> {
    let (kind, value) = models::request(text).unwrap();
    models::change(&h.c, program, kind, value).await
}

#[tokio::test]
async fn the_provider_describes_only_the_assistant_outside_the_hub() {
    let (_tmp, h) = with_provider();
    lists(&h);
    use_engine(&h, "external");
    let (code, engine) = req(&h, "engine", USER, true, None).await;
    assert_eq!(code, 200);
    assert_eq!(engine["model"], "claude-opus-5-5");
    let (_, list) = req(&h, "commands", USER, true, None).await;
    assert_eq!(items(&list["commands"]).len(), 4, "{list}");
    assert_eq!(entries(&list, "세션"), ["/compact"]);

    // The hub's own Antigravity, with the same provider.
    use_engine(&h, "agy");
    change(&h, "agy", "/model Gemini Carbon (High)")
        .await
        .unwrap();
    let (_, engine) = req(&h, "engine", USER, true, None).await;
    assert_eq!(
        engine,
        json!({"provider":"agy","model":"Gemini Carbon","thinking":"high","actualModel":null,"at":null})
    );
    let (_, list) = req(&h, "commands", USER, true, None).await;
    // The terminal's own commands would reach Antigravity as a prompt.
    assert!(entries(&list, "세션").is_empty());
    assert_eq!(entries(&list, "스킬"), ["/paint"]);
    assert_eq!(
        entries(&list, "모델"),
        [
            "/model Gemini Neon",
            "/model Gemini Carbon",
            "/model Orchestrator (Neon)",
            "/model Orchestrator (Carbon)",
            "/model Claude Opus 5.5"
        ]
    );
    assert_eq!(
        entries(&list, "생각 수준"),
        ["/thinking low", "/thinking medium", "/thinking high"]
    );
    let now = items(&list["commands"])
        .iter()
        .filter(|c| c["description"].as_str().unwrap().starts_with("지금"))
        .map(|c| s(&c["command"]))
        .collect::<Vec<_>>();
    assert_eq!(now, ["/model Gemini Carbon", "/thinking high"]);
    // Every entry is one the app sends at once and shows in the chip's menu.
    for c in items(&list["commands"]) {
        let command = s(&c["command"]);
        assert!(command.trim() == command && !command.contains('\n'));
    }
}

#[tokio::test]
async fn a_choice_follows_the_models_of_antigravity_and_is_kept() {
    let (tmp, st) = fixture();
    let h = hub(st);
    lists(&h);
    use_engine(&h, "agy");
    // A model keeps the effort when it has it.
    change(&h, "agy", "/model Gemini Neon (XHigh)")
        .await
        .unwrap();
    let next = change(&h, "agy", "/model Gemini Carbon").await.unwrap();
    assert_eq!(next.model.as_deref(), Some("Gemini Carbon (Medium)"));
    let next = change(&h, "agy", "/thinking high").await.unwrap();
    assert_eq!(next.model.as_deref(), Some("Gemini Carbon (High)"));
    assert!(change(&h, "agy", "/thinking xhigh").await.is_err());
    assert!(change(&h, "agy", "/model Gemini Unknown").await.is_err());
    assert_eq!(
        models::chosen(&h.c, "agy").model.as_deref(),
        Some("Gemini Carbon (High)")
    );
    // A model without levels has no effort to choose.
    change(&h, "agy", "/model Orchestrator (Neon)")
        .await
        .unwrap();
    let (_, engine) = req(&h, "engine", USER, true, None).await;
    assert_eq!(engine["model"], "Orchestrator (Neon)");
    assert_eq!(engine["thinking"], V::Null);
    let (_, list) = req(&h, "commands", USER, true, None).await;
    assert!(entries(&list, "생각 수준").is_empty());
    assert!(change(&h, "agy", "/thinking high").await.is_err());
    change(&h, "agy", "/model Gemini Neon").await.unwrap();

    // The next request opens agy's session with it, see `acp.rs`.
    assert_eq!(
        models::chosen(&h.c, "agy").model.as_deref(),
        Some("Gemini Neon (Medium)")
    );

    // After a restart of the hub.
    let c = h.c.as_ref().clone();
    drop(h);
    let h = hub(Store::open(c).unwrap());
    let (_, engine) = req(&h, "engine", USER, true, None).await;
    assert_eq!(engine["model"], "Gemini Neon");
    assert_eq!(engine["thinking"], "medium");
    let saved = read_json(tmp.path().join("engine-models.json")).unwrap();
    assert_eq!(saved["agy"]["model"], "Gemini Neon (Medium)");
    // The CLI's own settings are never written.
    assert!(!tmp.path().join("settings.json").exists());
}

#[tokio::test]
async fn each_engine_offers_what_its_cli_takes() {
    let (_tmp, st) = fixture();
    let h = hub(st);
    lists(&h);
    use_engine(&h, "claude");
    change(&h, "claude", "/model opus").await.unwrap();
    change(&h, "claude", "/thinking xhigh").await.unwrap();
    let (_, engine) = req(&h, "engine", USER, true, None).await;
    assert_eq!(engine["model"], "Opus");
    assert_eq!(engine["thinking"], "xhigh");
    let (_, list) = req(&h, "commands", USER, true, None).await;
    assert_eq!(
        entries(&list, "모델"),
        ["/model opus", "/model sonnet", "/model fable"]
    );
    assert_eq!(entries(&list, "생각 수준").len(), 5);
    assert!(change(&h, "claude", "/thinking ultra").await.is_err());

    use_engine(&h, "codex");
    change(&h, "codex", "/model gpt-6.3-astra").await.unwrap();
    change(&h, "codex", "/thinking xhigh").await.unwrap();
    // A level the other model lacks is replaced by its default.
    let next = change(&h, "codex", "/model gpt-6-luna").await.unwrap();
    assert_eq!(next.effort.as_deref(), Some("medium"));
    let (_, engine) = req(&h, "engine", USER, true, None).await;
    assert_eq!(engine["model"], "GPT-6-Luna");
    let (_, list) = req(&h, "commands", USER, true, None).await;
    assert_eq!(
        entries(&list, "생각 수준"),
        ["/thinking medium", "/thinking high"]
    );
    assert!(change(&h, "codex", "/model gpt-reserve").await.is_err());

    use_engine(&h, "omo");
    change(&h, "omo", "/model anthropic/claude-opus-5-5")
        .await
        .unwrap();
    change(&h, "omo", "/thinking high").await.unwrap();
    let (_, engine) = req(&h, "engine", USER, true, None).await;
    assert_eq!(engine["model"], "claude-opus-5-5");
    assert_eq!(engine["thinking"], "high");
    let (_, list) = req(&h, "commands", USER, true, None).await;
    assert_eq!(
        entries(&list, "모델"),
        [
            "/model anthropic/claude-opus-5-5",
            "/model anthropic/claude-haiku-3"
        ]
    );
    // Without thinking the level is not passed to the new model.
    let next = change(&h, "omo", "/model anthropic/claude-haiku-3")
        .await
        .unwrap();
    assert_eq!(next.effort, None);
    let (_, list) = req(&h, "commands", USER, true, None).await;
    assert!(entries(&list, "생각 수준").is_empty());
    // Choices are kept for each engine.
    assert_eq!(
        models::chosen(&h.c, "claude").model.as_deref(),
        Some("opus")
    );
}

#[tokio::test]
async fn the_hub_takes_the_chips_message_and_the_engine_never_sees_it() {
    let (_tmp, mut st) = fixture();
    send(&mut st, false, "첫 인사");
    let id = send(&mut st, false, "/model Gemini Carbon");
    send(&mut st, false, "/thinking ultra");
    send(&mut st, false, "안녕");
    let h = hub(st);
    lists(&h);
    use_engine(&h, "agy");
    let events = h
        .run(|st| st.deliveries(true, Some(0), false))
        .await
        .unwrap();
    let events = items(&events["events"])[1..].to_vec();
    assert!(models::answer(&h, "agy", &events[0]).await);
    assert_eq!(
        models::chosen(&h.c, "agy").model.as_deref(),
        Some("Gemini Carbon (Medium)")
    );
    let page = h.run(|st| st.page("chat", 9007199254740991)).await.unwrap();
    let mine = items(&page["messages"])
        .iter()
        .find(|m| m["id"] == id)
        .unwrap();
    // Delivered, but not read as a request that an answer follows.
    assert!(
        mine["deliveredAt"].is_string() && mine["receivedAt"].is_null(),
        "{mine}"
    );
    // A level that the model lacks is explained in the chat.
    assert!(models::answer(&h, "agy", &events[1]).await);
    let page = h.run(|st| st.page("chat", 9007199254740991)).await.unwrap();
    let last = &items(&page["messages"])[0];
    assert_eq!(last["author"], "engine");
    assert!(s(&last["text"]).contains("ultra"));
    assert!(!models::answer(&h, "agy", &events[2]).await);

    // A later engine is not told about it as part of the conversation.
    let handover = engine::Handover::new(&h, "agy", "chat", &events[2])
        .await
        .unwrap();
    let text = handover.text(&h, "agy", "chat", true).await.unwrap();
    assert!(text.contains("첫 인사"), "{text}");
    assert!(
        !text.contains("/model") && !text.contains("/thinking"),
        "{text}"
    );
}

#[tokio::test]
async fn a_commands_file_keeps_its_terminal_commands_for_the_outside_assistant_only() {
    let (_tmp, st) = fixture();
    let path = crate::data::file(&st.c, "commands");
    std::fs::create_dir_all(path.parent().unwrap()).unwrap();
    std::fs::write(
        &path,
        json!({"commands":[
            {"group":"세션","command":"/compact","label":"정리","action":"terminal"},
            {"group":"모델","command":"/model anthropic-subscription/claude-opus-5-5","label":"Opus","action":"terminal"},
            {"group":"스킬","command":"/paint","label":"그리기","action":"compose","insert":"그리기 스킬 써서 "}]})
        .to_string(),
    )
    .unwrap();
    let h = hub(st);
    lists(&h);
    use_engine(&h, "agy");
    let (_, list) = req(&h, "commands", USER, true, None).await;
    // The file was written for the terminal assistant; Antigravity would take
    // `/compact` as a prompt.
    assert!(entries(&list, "세션").is_empty(), "{list}");
    assert_eq!(entries(&list, "스킬"), ["/paint"]);
    assert!(
        entries(&list, "모델")
            .iter()
            .all(|c| !c.contains("anthropic-subscription")),
        "{list}"
    );
}

#[tokio::test]
async fn the_last_list_serves_while_an_engine_cannot_be_asked() {
    let (tmp, st) = fixture();
    let h = hub(st);
    use_engine(&h, "claude");
    // Never asked: the aliases.
    let (_, list) = req(&h, "commands", USER, true, None).await;
    assert_eq!(
        entries(&list, "모델"),
        ["/model opus", "/model sonnet", "/model fable"]
    );
    // A model that came out later shows as soon as Claude Code offers it, by its own name.
    let options = [json!({"id":"model","category":"model","options":[
        {"value":"default","name":"Default"},{"value":"opus","name":"Opus 7"},{"value":"story","name":"Story 1"}]})];
    models::offered(&h.c, "claude", &options);
    let (_, list) = req(&h, "commands", USER, true, None).await;
    assert_eq!(entries(&list, "모델"), ["/model opus", "/model story"]);
    assert_eq!(items(&list["commands"])[1]["label"], "Story 1");
    change(&h, "claude", "/model story").await.unwrap();
    let (_, engine) = req(&h, "engine", USER, true, None).await;
    assert_eq!(engine["model"], "Story 1");
    // Nothing told is not a list of nothing.
    models::offered(&h.c, "claude", &[]);
    let (_, list) = req(&h, "commands", USER, true, None).await;
    assert_eq!(entries(&list, "모델").len(), 2);

    // It is kept for the hub's next start: another folder with the same file.
    let kept = fs::read(tmp.path().join("engine-model-lists.json")).unwrap();
    let (tmp, st) = fixture();
    fs::write(tmp.path().join("engine-model-lists.json"), kept).unwrap();
    let h = hub(st);
    use_engine(&h, "claude");
    let (_, list) = req(&h, "commands", USER, true, None).await;
    assert_eq!(entries(&list, "모델"), ["/model opus", "/model story"]);
    // A broken file is no reason to fail.
    let (tmp, st) = fixture();
    fs::write(tmp.path().join("engine-model-lists.json"), "{").unwrap();
    let h = hub(st);
    use_engine(&h, "claude");
    let (_, list) = req(&h, "commands", USER, true, None).await;
    assert_eq!(entries(&list, "모델").len(), 3);
}
