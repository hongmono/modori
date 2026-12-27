//! A stand-in for Soniox on this computer. Nothing here reaches another machine.
use super::*;
use crate::tests::{USER, fixture, hub, req};
use axum::{Json, Router, http::HeaderMap, http::StatusCode, routing::post};

const KEY: &str = "example-long-lived-key";

type Seen = Arc<Mutex<Vec<(HeaderMap, V)>>>;
async fn soniox(status: u16, answer: V) -> (Seen, String) {
    let seen = Seen::default();
    let log = seen.clone();
    let app = Router::new().route(
        "/v1/auth/temporary-api-key",
        post(async move |headers: HeaderMap, Json(body): Json<V>| {
            log.lock().unwrap().push((headers, body));
            (StatusCode::from_u16(status).unwrap(), Json(answer))
        }),
    );
    let listener = tokio::net::TcpListener::bind(("127.0.0.1", 0))
        .await
        .unwrap();
    let url = format!("http://{}", listener.local_addr().unwrap());
    tokio::spawn(async move { axum::serve(listener, app).await.unwrap() });
    (seen, url)
}
fn configured(terms: V) -> (tempfile::TempDir, Store) {
    let (tmp, mut st) = fixture();
    let file = tmp.path().join("soniox.key");
    fs::write(&file, format!("{KEY}\n")).unwrap();
    st.c.settings = json!({"voice":{"keyFile":file,"terms":terms}});
    (tmp, st)
}

#[tokio::test]
async fn an_app_gets_a_key_for_one_stream_and_never_the_long_lived_one() {
    let (seen, api) = soniox(201, json!({"api_key":"snx_temp_example","expires_at":"x"})).await;
    let (_tmp, st) = configured(json!(["가나다 회의", " ", "Example"]));
    let answer = session_at(&st.c, &api).await.unwrap();
    assert_eq!(
        answer,
        json!({"key":"snx_temp_example","url":STREAM,"start":{
            "model":"stt-rt-v6","language_hints":["ko","en"],
            "context":{"terms":["가나다 회의","Example"]}}})
    );
    let (headers, body) = seen.lock().unwrap().pop().unwrap();
    assert_eq!(headers["authorization"], format!("Bearer {KEY}"));
    assert_eq!(
        body,
        json!({"usage_type":"transcribe_websocket","expires_in_seconds":60,
            "single_use":true,"max_session_duration_seconds":600})
    );
}

#[tokio::test]
async fn a_refusal_by_the_service_names_no_key() {
    for (status, answer) in [(401, json!({"message":KEY})), (201, json!({}))] {
        let (_, api) = soniox(status, answer).await;
        let (_tmp, st) = configured(V::Null);
        let error = session_at(&st.c, &api).await.unwrap_err();
        let error = error.downcast_ref::<Failure>().unwrap();
        assert_eq!((error.0, error.1.as_str()), (502, "voice service failed"));
    }
}

#[tokio::test]
async fn voice_is_offered_as_soon_as_the_key_file_holds_a_key() {
    let (tmp, st) = configured(V::Null);
    let h = hub(st);
    let offered = async || req(&h, "capabilities", USER, true, None).await.1["voice"].clone();
    assert_eq!(offered().await, true);
    for empty in [true, false] {
        let file = tmp.path().join("soniox.key");
        if empty {
            fs::write(&file, "\n").unwrap()
        } else {
            fs::remove_file(&file).unwrap()
        }
        assert_eq!(offered().await, false);
        let ask = req(&h, "voice", USER, true, Some(json!({}))).await;
        assert_eq!(ask.0, 404);
    }
}

#[tokio::test]
async fn only_the_owners_app_asks_for_a_key() {
    let (_tmp, st) = configured(V::Null);
    let h = hub(st);
    for (user, app, body, code) in [
        ("foreign", true, Some(json!({})), 401),
        (USER, false, Some(json!({})), 403),
        (USER, true, None, 405),
    ] {
        assert_eq!(req(&h, "voice", user, app, body).await.0, code);
    }
}

#[test]
fn too_many_words_are_cut_before_the_service_refuses_them() {
    let word = "가".repeat(1000);
    let settings = json!({"voice":{"terms":vec![word; 20]}});
    assert_eq!(terms(&settings).len(), 6);
    assert!(terms(&json!({})).is_empty());
}
