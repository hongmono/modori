//! Android can wake the notification worker without starting a Flutter engine.
use crate::{storage::Database, transport::Transport};
use anyhow::{ensure, Result};
use jni::{
    objects::{JObject, JString},
    sys::jstring,
    JNIEnv,
};
use std::time::Duration;

async fn background(base: String, path: String, body: String) -> Result<String> {
    let h = Transport::new(base, false, Database::open(":memory:", "{}")?)?;
    let (route, query) = path
        .split_once('?')
        .map_or((path.as_str(), None), |(p, q)| (p, Some(q)));
    ensure!(
        matches!(route, "usage" | "push" | "deliveries" | "devices"),
        "unsupported"
    );
    let mut url = h.url(&[route])?;
    ensure!(
        url.scheme() == "https" && url.host_str().is_some_and(|s| s.ends_with(".ts.net")),
        "host"
    );
    url.set_query(query);
    let data = if body.is_empty() {
        None
    } else {
        Some(serde_json::from_str(&body)?)
    };
    let result =
        tokio::time::timeout(Duration::from_secs(7), h.request(url, data, 200, false)).await??;
    Ok(result.to_string())
}

#[no_mangle]
pub extern "system" fn Java_app_modori_BackgroundCore_request(
    mut env: JNIEnv,
    _this: JObject,
    base: JString,
    path: JString,
    body: JString,
) -> jstring {
    let run = || -> Result<jstring> {
        let base = env.get_string(&base)?.into();
        let path = env.get_string(&path)?.into();
        let body = env.get_string(&body)?.into();
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()?;
        let payload = runtime.block_on(background(base, path, body))?;
        Ok(env.new_string(payload)?.into_raw())
    };
    match std::panic::catch_unwind(std::panic::AssertUnwindSafe(run)) {
        Ok(Ok(output)) => output,
        _ => {
            let _ = env.throw_new("java/io/IOException", "Background sync failed");
            std::ptr::null_mut()
        }
    }
}
