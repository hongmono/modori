use crate::{api::*, events, storage::Database, transport::Transport};
use axum::{
    extract::{
        ws::{Message, WebSocketUpgrade},
        State,
    },
    http::{HeaderMap, StatusCode, Uri},
    response::IntoResponse,
    routing::{get, post},
    Json, Router,
};
use serde_json::{json, Value};
use std::sync::{Arc, Mutex};
use tokio::time::{timeout, Duration};

async fn serve(app: Router) -> String {
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let base = format!("http://{}", listener.local_addr().unwrap());
    tokio::spawn(async move { axum::serve(listener, app).await.unwrap() });
    base
}
fn hub(base: String) -> Transport {
    Transport::new(base, true, Database::open(":memory:", "{}").unwrap()).unwrap()
}

#[tokio::test]
async fn reconnect_replays_after_checkpoint_and_skips_stale_events() {
    let calls = Arc::new(Mutex::new(Vec::new()));
    let log = calls.clone();
    let base=serve(Router::new().route("/v1/stream",get(move|uri:Uri,headers:HeaderMap|async move{
        assert_eq!(headers[modori_protocol::APP_HEADER],"1");
        log.lock().unwrap().push(uri.query().unwrap().to_owned());
        if uri.query()==Some("since=latest") {
            "event: ready\r\ndata: 9\r\n\r\nevent: chat.writing\ndata: {\"room\":\"chat\"}\n\nevent: chat.updated\nid: 10\ndata: {}\n\n"
        }else{
            "id: 10\nevent: chat.updated\n\nid: 8\nevent: task.updated\n\nid: 11\nevent: session.updated\n\nid: 12\nevent: chat.updated\ndata: {\"subject\":\"navigation\"}\n\n"
        }
    }))).await;
    let feed = events::subscribe(hub(base), false);
    for expected in [
        "writing {}",
        "spaces",
        "chat",
        "writing {\"room\":\"chat\"}",
        "chat",
        "sessions",
        "spaces",
        "chat",
    ] {
        assert_eq!(
            timeout(Duration::from_secs(4), feed.next())
                .await
                .unwrap()
                .unwrap(),
            expected
        );
    }
    assert_eq!(*calls.lock().unwrap(), ["since=latest", "since=10"]);
    feed.cancel.cancel();
    assert!(feed.next().await.is_none());
}

#[tokio::test]
async fn websocket_acknowledges_only_after_delivery_and_orders_batch() {
    let calls = Arc::new(Mutex::new(Vec::new()));
    let log = calls.clone();
    let base=serve(Router::new().route("/v1/alerts",get(move|ws:WebSocketUpgrade,uri:Uri,headers:HeaderMap|async move{
        assert_eq!(headers[modori_protocol::APP_HEADER],"1");
        log.lock().unwrap().push(uri.query().unwrap_or("").to_owned());
        ws.on_upgrade(|mut ws|async move{
            let body=json!({"cursor":3,"events":[{"seq":3,"channelId":"chat"},{"seq":2,"channelId":"chat"},{"seq":3,"channelId":"chat"}]});
            ws.send(Message::Text(body.to_string().into())).await.unwrap();
        })
    }))).await;
    let h = hub(base.clone());
    let key = format!("macCursor.{base}");
    let feed = events::subscribe(h.clone(), true);
    for attempt in 0..3 {
        let row = timeout(Duration::from_secs(4), feed.next())
            .await
            .unwrap()
            .unwrap();
        let value: Value = serde_json::from_str(&row).unwrap();
        if attempt < 2 {
            assert_eq!(value["events"][0]["seq"], 2);
            assert_eq!(value["events"].as_array().unwrap().len(), 2);
            assert_eq!(h.db.cursor(&key).unwrap(), None);
        } else {
            assert_eq!(value["events"], json!([]));
            assert_eq!(h.db.cursor(&key).unwrap(), Some(3));
        }
        feed.ack.send(attempt != 0).await.unwrap();
    }
    assert_eq!(*calls.lock().unwrap(), ["", "", "since=3"]);
}

#[tokio::test]
async fn offline_receipts_survive_restart_coalesce_and_never_cross_servers() {
    let tmp = tempfile::tempdir().unwrap();
    let path = tmp.path().join("state.db");
    let path = path.to_str().unwrap();
    let calls = Arc::new(Mutex::new(Vec::new()));
    let base=serve(Router::new().route("/v1/rooms/chat/read",post(|State(log):State<Arc<Mutex<Vec<i64>>>>,Json(payload):Json<Value>|async move{
        let mut calls=log.lock().unwrap();
        calls.push(payload["seq"].as_i64().unwrap());
        (if calls.len()==1{StatusCode::SERVICE_UNAVAILABLE}else{StatusCode::OK},Json(json!({})))
    })).with_state(calls.clone())).await;
    {
        let db = Database::open(path, r#"{"draft":"초안"}"#).unwrap();
        let api = Hub(Transport::new(base.clone(), false, db.clone()).unwrap());
        assert!(api.mark_read("chat".into(), 8).await.is_err());
        db.enqueue(&base, "chat", 13).unwrap();
        db.enqueue(&base, "chat", 9).unwrap();
        db.enqueue("other", "chat", 20).unwrap();
        db.acknowledge(&base, "chat", 8).unwrap();
        db.put("draft", r#""new""#).unwrap();
    }
    let db = Database::open(path, r#"{"draft":"old"}"#).unwrap();
    assert_eq!(db.snapshot().unwrap(), r#"{"draft":"new"}"#);
    let h = Transport::new(base.clone(), false, db.clone()).unwrap();
    h.flush().await.unwrap();
    assert_eq!(*calls.lock().unwrap(), [8, 13]);
    assert!(db.pending(&base).unwrap().is_empty());
    assert_eq!(db.pending("other").unwrap().len(), 1);
}

#[tokio::test]
async fn profile_capabilities_and_redirect_policy() {
    let base=serve(Router::new()
        .route("/v1/profile",get(||async{Json(json!({"assistantId":"a","name":"Luna"}))}))
        .route("/v1/capabilities",get(||async{Json(json!({"assistantId":"a","profile":{"assistantId":"a","name":"Luna"},"extensions":[]}))}))
        .route("/v1/health",get(||async{axum::response::Redirect::temporary("/v1/profile")}))).await;
    let api = Hub(hub(base));
    assert!(api.fetch(Resource::Profile).await.unwrap().contains("Luna"));
    assert!(api
        .fetch(Resource::Capabilities)
        .await
        .unwrap()
        .contains("\"extensions\":[]"));
    assert!(api
        .fetch(Resource::Health)
        .await
        .unwrap_err()
        .to_string()
        .contains("307"));
}

#[tokio::test]
async fn cached_pages_validate_revision_and_deduplicate_by_message_id() {
    let fixture: Value = serde_json::from_str(include_str!(
        "../../../app/test/fixtures/hub/conversations.json"
    ))
    .unwrap();
    let item = fixture["pages"]["chat"]["messages"][0].clone();
    let mut newer = item.clone();
    newer["seq"] = json!(2);
    newer["id"] = json!("new");
    let response = json!({"messages":[item,newer,item],"more":null});
    let base = serve(Router::new().route(
        "/v1/rooms/chat/messages",
        get(move || async move { Json(response) }),
    ))
    .await;
    let api = Hub(hub(base));
    let page = api
        .messages("chat".into(), None, Some("a".into()))
        .await
        .unwrap();
    let data: Value = serde_json::from_str(&page).unwrap();
    assert_eq!(data["messages"][0]["seq"], 2);
    assert_eq!(data["messages"].as_array().unwrap().len(), 2);
    assert_eq!(api.cached_messages("chat".into(), "a".into()), Some(page));
    assert_eq!(api.cached_messages("chat".into(), "b".into()), None);
    assert_eq!(api.cached_messages("chat".into(), "a".into()), None);
}

#[tokio::test]
async fn attachments_obey_ranges_limits_and_never_follow_redirects() {
    let base = serve(
        Router::new()
            .route(
                "/v1/files/text",
                get(|headers: HeaderMap| async move {
                    assert_eq!(headers["range"], "bytes=0-4095");
                    (StatusCode::PARTIAL_CONTENT, "x".repeat(8192))
                }),
            )
            .route("/v1/files/big", get(|| async { "x".repeat(1025) }))
            .route(
                "/v1/files/redirect",
                get(|| async { axum::response::Redirect::temporary("/v1/files/big") }),
            ),
    )
    .await;
    assert_eq!(
        attachment(format!("{base}/v1/files/text"), true, 4096)
            .await
            .unwrap()
            .len(),
        4096
    );
    assert!(attachment(format!("{base}/v1/files/big"), false, 1024)
        .await
        .is_err());
    assert!(attachment(format!("{base}/v1/files/redirect"), false, 4096)
        .await
        .is_err());
}

#[tokio::test]
async fn one_inaccessible_room_does_not_block_other_receipts() {
    let base = serve(Router::new().route(
        "/v1/rooms/chat/read",
        post(|| async { Json(json!({"ok":true})) }),
    ))
    .await;
    let h = hub(base);
    h.db.enqueue(&h.base, "gone", 1).unwrap();
    h.db.enqueue(&h.base, "chat", 2).unwrap();
    assert!(h.flush().await.is_err());
    assert_eq!(h.db.pending(&h.base).unwrap(), vec![("gone".into(), 1)]);
}

#[tokio::test]
async fn reconnect_retries_only_supported_sends_and_reuses_message_id() {
    let ids = Arc::new(Mutex::new(Vec::new()));
    let log = ids.clone();
    let base = serve(
        Router::new()
            .route(
                "/v1/hub-update",
                get(|| async { Json(json!({"version":"1.0.0","messageIds":true})) }),
            )
            .route(
                "/v1/rooms/chat/send",
                post(move |Json(data): Json<Value>| async move {
                    let mut calls = log.lock().unwrap();
                    let id = data["clientId"].as_str().unwrap();
                    calls.push(id.to_owned());
                    if calls.len() == 1 {
                        (StatusCode::SERVICE_UNAVAILABLE, Json(json!({})))
                    } else {
                        (StatusCode::OK, Json(json!({"id":format!("owner-{id}")})))
                    }
                }),
            ),
    )
    .await;
    let hub = Hub(hub(base));
    hub.hub_update(None).await.unwrap();
    hub.action(
        "chat".into(),
        "send".into(),
        json!({"text":"one"}).to_string(),
        vec![],
    )
    .await
    .unwrap();
    hub.0.flush_messages().await.unwrap();
    let calls = ids.lock().unwrap();
    assert_eq!(calls.len(), 2);
    assert_eq!(calls[0], calls[1]);
}

/// scripts/test-public-release.py runs this against a whole release, with the hub's files beside the app's.
#[tokio::test]
#[ignore = "needs a release server"]
async fn public_builds_update_from_a_served_release() {
    let base = std::env::var("MODORI_TEST_RELEASES").unwrap();
    let code: i64 = std::env::var("MODORI_TEST_CODE").unwrap().parse().unwrap();
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("package");
    let path = path.to_str().unwrap();
    for mac in [false, true] {
        let found = crate::media::public_release(&base, mac).await.unwrap();
        assert_eq!(found["versionCode"], code);
        // What the app makes of it, as the update screen gets it.
        let seen: serde_json::Value =
            serde_json::from_str(&crate::api::latest(found.clone(), mac, true).unwrap()).unwrap();
        assert_eq!(
            seen["versionCode"], code,
            "mac={mac}: the app took no update from {found}"
        );
        if mac {
            // Mac apps up to 0.2.20 also require the platform, whatever their source.
            assert_ne!(
                crate::api::latest(found.clone(), mac, false).unwrap(),
                "null"
            );
        }
        let version = found["versionName"].as_str().unwrap();
        crate::media::public_download(&base, version, mac, path, |_, _| Ok(()))
            .await
            .unwrap();
        crate::media::verify(path, found["sha256"].as_str().unwrap())
            .await
            .unwrap();
    }
}

#[test]
fn the_app_takes_only_a_release_for_its_platform() {
    use crate::api::latest;
    let mac =
        json!({"platform":"macos","versionCode":62,"versionName":"0.2.20","sha256":"a","size":1});
    let unmarked = json!({"versionCode":62,"versionName":"0.2.20","sha256":"a","size":1});
    let android = json!({"platform":"android","versionCode":117});
    let code =
        |v: String| serde_json::from_str::<serde_json::Value>(&v).unwrap()["versionCode"].clone();
    // A public release keeps each platform in its own file.
    assert_eq!(code(latest(mac.clone(), true, true).unwrap()), 62);
    assert_eq!(code(latest(unmarked.clone(), true, true).unwrap()), 62);
    assert_eq!(code(latest(unmarked.clone(), false, true).unwrap()), 62);
    assert_eq!(latest(android.clone(), true, true).unwrap(), "null");
    // A hub marks the Mac release; anything else is not for a Mac.
    assert_eq!(code(latest(mac.clone(), true, false).unwrap()), 62);
    assert_eq!(latest(unmarked.clone(), true, false).unwrap(), "null");
    assert_eq!(latest(android.clone(), true, false).unwrap(), "null");
    assert_eq!(code(latest(android, false, false).unwrap()), 117);
    assert_eq!(
        latest(json!({"platform":"macos"}), true, true).unwrap(),
        "null"
    );
}

#[tokio::test]
async fn public_builds_read_release_files_and_treat_a_missing_one_as_no_update() {
    let base = serve(
        Router::new()
            .route(
                "/latest/download/release.json",
                get(|| async { axum::response::Redirect::temporary("/stored.json") }),
            )
            .route(
                "/stored.json",
                get(|| async { Json(json!({"versionCode":90})) }),
            )
            .route("/download/v0.2.9/modori.apk", get(|| async { "12345" })),
    )
    .await;
    let found = crate::media::public_release(&base, false).await.unwrap();
    assert_eq!(found["versionCode"], 90);
    assert!(crate::media::public_release(&base, true)
        .await
        .unwrap()
        .is_null());
    let dir = tempfile::tempdir().unwrap();
    let file = dir.path().join("modori.apk");
    let path = file.to_str().unwrap();
    crate::media::public_download(&base, "0.2.9", false, path, |_, _| Ok(()))
        .await
        .unwrap();
    assert_eq!(std::fs::read(&file).unwrap(), b"12345");
    assert!(
        crate::media::public_download(&base, "0.2.9", true, path, |_, _| Ok(()))
            .await
            .is_err()
    );
    for wrong in ["", "..", "0.2.9/../../x", "v0.2.9"] {
        let found = crate::media::public_download(&base, wrong, false, path, |_, _| Ok(())).await;
        assert!(found.is_err(), "{wrong}");
    }
}

#[tokio::test]
async fn a_release_published_after_the_info_was_read_does_not_change_the_download() {
    let newest = Arc::new(Mutex::new("0.2.21"));
    let info = |version: &str| {
        let sum = format!(
            "{:x}",
            sha2::Digest::finalize(<sha2::Sha256 as sha2::Digest>::new_with_prefix(version))
        );
        Json(
            json!({"platform":"macos","versionCode":1,"versionName":version,"sha256":sum,"size":6}),
        )
    };
    let (android, mac) = (newest.clone(), newest.clone());
    // Every package holds its version, so the wrong one has another SHA-256.
    let base = serve(
        Router::new()
            .route(
                "/latest/download/release.json",
                get(move || async move { info(*android.lock().unwrap()) }),
            )
            .route(
                "/latest/download/release-macos.json",
                get(move || async move { info(*mac.lock().unwrap()) }),
            )
            .route(
                "/download/{tag}/{name}",
                get(
                    |axum::extract::Path((tag, _)): axum::extract::Path<(String, String)>| async move {
                        tag.trim_start_matches('v').to_owned()
                    },
                ),
            ),
    )
    .await;
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("package");
    let path = path.to_str().unwrap();
    for mac in [false, true] {
        *newest.lock().unwrap() = "0.2.21";
        let known = crate::media::public_release(&base, mac).await.unwrap();
        *newest.lock().unwrap() = "0.2.22";
        let version = known["versionName"].as_str().unwrap();
        crate::media::public_download(&base, version, mac, path, |_, _| Ok(()))
            .await
            .unwrap();
        assert_eq!(std::fs::read_to_string(path).unwrap(), "0.2.21");
        crate::media::verify(path, known["sha256"].as_str().unwrap())
            .await
            .unwrap();
        // Another package is still refused and thrown away.
        crate::media::public_download(&base, "0.2.22", mac, path, |_, _| Ok(()))
            .await
            .unwrap();
        let refused = crate::media::verify(path, known["sha256"].as_str().unwrap()).await;
        assert!(refused
            .unwrap_err()
            .to_string()
            .contains("올린 파일과 달라요"));
        assert!(!std::path::Path::new(path).exists());
    }
}

#[tokio::test]
async fn widgets_use_fixed_routes_and_pictures_draw_without_files() {
    let seen = Arc::new(Mutex::new(Vec::new()));
    let (a, b, c) = (seen.clone(), seen.clone(), seen.clone());
    let base = serve(
        Router::new()
            .route(
                "/v1/widgets",
                get(move || async move {
                    a.lock().unwrap().push("feed".to_owned());
                    Json(json!({"widgets":[{"id":"w"}]}))
                }),
            )
            .route(
                "/v1/widgets/{id}/art/{key}",
                get(move |uri: Uri| async move {
                    b.lock().unwrap().push(uri.path().to_owned());
                    Json(json!({"svg":"<svg xmlns='http://www.w3.org/2000/svg'/>"}))
                }),
            )
            .route(
                "/v1/widgets/{id}/actions",
                post(move |Json(body): Json<Value>| async move {
                    c.lock().unwrap().push(body.to_string());
                    Json(json!({"ok":true}))
                }),
            ),
    )
    .await;
    let h = Hub(hub(base));
    let feed: Value = serde_json::from_str(&h.widgets().await.unwrap()).unwrap();
    assert_eq!(feed["widgets"][0]["id"], "w");
    assert!(h
        .widget_art("w".into(), "a b".into())
        .await
        .unwrap()
        .starts_with("<svg"));
    h.widget_action("w".into(), "lamp-on".into()).await.unwrap();
    assert_eq!(
        *seen.lock().unwrap(),
        ["feed", "/v1/widgets/w/art/a%20b", r#"{"action":"lamp-on"}"#]
    );

    let fonts = ArtFonts::load(vec![]);
    let png = draw_art(
        "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 4 2'><rect width='4' height='2' fill='#D97757'/></svg>".into(),
        &fonts,
        40.,
        20.,
        2.,
    )
    .unwrap();
    assert_eq!(&png[1..4], b"PNG");
    assert_eq!(&png[16..24], &[0, 0, 0, 80, 0, 0, 0, 40]);
    assert!(draw_art("<svg".into(), &fonts, 10., 10., 1.).is_err());
}

#[tokio::test]
async fn a_call_gets_one_room_and_only_from_a_call_address() {
    for (url, fits) in [
        ("wss://call.example", true),
        ("ws://127.0.0.1:7880", true),
        ("https://call.example", false),
    ] {
        let app = Router::new().route(
            "/v1/call",
            post(move |headers: HeaderMap| async move {
                assert_eq!(headers[modori_protocol::APP_HEADER], "1");
                Json(json!({"url":url,"token":"a.b.c","room":"call-1"}))
            }),
        );
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let address = listener.local_addr().unwrap();
        tokio::spawn(async move { axum::serve(listener, app).await.unwrap() });
        let ticket = Hub(hub(format!("http://{address}"))).call().await;
        assert_eq!(ticket.is_ok(), fits, "{url}");
        if let Ok(ticket) = ticket {
            assert_eq!(
                (ticket.token.as_str(), ticket.room.as_str()),
                ("a.b.c", "call-1")
            );
        }
    }
}

/// A stand-in for the hub and the speech service that follows the documented messages. It
/// answers audio with the frames of `script`, one for each piece, and keeps what it was sent.
#[derive(Clone, Default)]
struct Speech {
    seen: Arc<Mutex<Vec<String>>>,
    script: Vec<Value>,
    hang_up: bool,
}
async fn speech(script: Vec<Value>, hang_up: bool) -> (Speech, Dictation) {
    let speech = Speech {
        script,
        hang_up,
        ..Default::default()
    };
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let address = listener.local_addr().unwrap();
    let app = Router::new()
        .route("/v1/voice", post(move |headers: HeaderMap| async move {
            assert_eq!(headers[modori_protocol::APP_HEADER], "1");
            Json(json!({"key":"snx_temp_example","url":format!("ws://{address}/stream"),
                "start":{"model":"example","context":{"terms":["가나다"]}}}))
        }))
        .route("/stream", get(|State(s): State<Speech>, headers: HeaderMap, ws: WebSocketUpgrade| async move {
            s.seen.lock().unwrap().push(headers["authorization"].to_str().unwrap().into());
            ws.on_upgrade(move |mut ws| async move {
                let mut script = s.script.into_iter();
                while let Some(Ok(message)) = ws.recv().await {
                    let answer = match message {
                        Message::Text(t) => {
                            s.seen.lock().unwrap().push(t.to_string());
                            t.is_empty().then(|| json!({"tokens":[{"text":" 끝","is_final":true}]}))
                        }
                        Message::Binary(b) => {
                            s.seen.lock().unwrap().push(format!("{} bytes", b.len()));
                            let next = script.next();
                            if next.is_none() && s.hang_up { return }
                            next
                        }
                        _ => None,
                    };
                    let last = answer.as_ref().is_some_and(|a| a["tokens"][0]["text"] == " 끝");
                    if let Some(answer) = answer {
                        ws.send(Message::Text(answer.to_string().into())).await.unwrap();
                    }
                    if last {
                        let done = json!({"tokens":[],"final_audio_proc_ms":1,"total_audio_proc_ms":1,"finished":true});
                        ws.send(Message::Text(done.to_string().into())).await.unwrap();
                        return;
                    }
                }
            })
        }))
        .with_state(speech.clone());
    tokio::spawn(async move { axum::serve(listener, app).await.unwrap() });
    let api = Hub(hub(format!("http://{address}")));
    (speech, api.dictate().await)
}
async fn heard(d: &Dictation) -> Heard {
    timeout(Duration::from_secs(4), d.next_heard())
        .await
        .unwrap()
        .unwrap()
}
fn words(settled: &str, pending: &str) -> Heard {
    Heard {
        settled: settled.into(),
        pending: pending.into(),
        end: None,
    }
}
fn ended(end: VoiceEnd) -> Heard {
    Heard {
        end: Some(end),
        ..words("", "")
    }
}

#[tokio::test]
async fn speech_is_heard_while_it_is_spoken_and_ends_with_the_last_words() {
    let (server, d) = speech(
        vec![
            json!({"tokens":[{"text":"안","is_final":false},{"text":"영","is_final":false}]}),
            json!({"tokens":[{"text":"안녕","is_final":true},{"text":" 하","is_final":false}],"total_audio_proc_ms":100}),
            json!({"tokens":[]}),
        ],
        false,
    )
    .await;
    // Spoken before the stream is open.
    d.audio(vec![0; 320]);
    d.audio(vec![0; 640]);
    assert_eq!(heard(&d).await, words("", "안영"));
    assert_eq!(heard(&d).await, words("안녕", " 하"));
    d.audio(vec![0; 960]);
    assert_eq!(heard(&d).await, words("", ""));
    d.finish();
    assert_eq!(heard(&d).await, words(" 끝", ""));
    assert_eq!(heard(&d).await, ended(VoiceEnd::Finished));
    let seen = server.seen.lock().unwrap().clone();
    assert_eq!(seen[0], "Bearer snx_temp_example");
    // The key travels with the connection only.
    assert_eq!(
        serde_json::from_str::<Value>(&seen[1]).unwrap(),
        json!({"model":"example","context":{"terms":["가나다"]},
            "audio_format":"pcm_s16le","sample_rate":16000,"num_channels":1})
    );
    assert_eq!(seen[2..], ["320 bytes", "640 bytes", "960 bytes", ""]);
}

#[tokio::test]
async fn every_way_a_stream_breaks_has_its_own_reason() {
    let error = |code: i64, kind: &str| json!({"tokens":[],"error_code":code,"error_type":kind,"error_message":"x"});
    let word = json!({"tokens":[{"text":"말","is_final":true}]});
    for (script, reason) in [
        (vec![error(401, "unauthenticated")], VoiceEnd::Unavailable),
        (
            vec![error(402, "organization_balance_exhausted")],
            VoiceEnd::Quota,
        ),
        (
            vec![error(403, "temp_api_key_session_expired")],
            VoiceEnd::Limit,
        ),
        (
            vec![word.clone(), error(500, "internal_error")],
            VoiceEnd::Dropped,
        ),
        (vec![word], VoiceEnd::Dropped),
    ] {
        let (_, d) = speech(script.clone(), true).await;
        d.audio(vec![0; 320]);
        d.audio(vec![0; 320]);
        let mut last = heard(&d).await;
        if last.end.is_none() {
            last = heard(&d).await;
        }
        assert_eq!(last, ended(reason), "{script:?}");
    }
}

#[tokio::test]
async fn a_hub_without_voice_or_a_strange_address_never_opens_a_stream() {
    for answer in [
        None,
        Some(json!({"key":"k","url":"ws://voice.example/stream","start":{}})),
    ] {
        let base = serve(Router::new().route(
            "/v1/voice",
            post(move || async move {
                match answer {
                    Some(answer) => Json(answer).into_response(),
                    None => StatusCode::NOT_FOUND.into_response(),
                }
            }),
        ))
        .await;
        let d = Hub(hub(base)).dictate().await;
        d.audio(vec![0; 320]);
        assert_eq!(heard(&d).await, ended(VoiceEnd::Unavailable));
    }
}

#[tokio::test]
async fn nothing_is_asked_of_the_hub_before_the_microphone_works() {
    let (server, d) = speech(vec![], false).await;
    tokio::time::sleep(Duration::from_millis(50)).await;
    assert!(server.seen.lock().unwrap().is_empty());
    d.close();
    assert_eq!(d.next_heard().await, None);
}
