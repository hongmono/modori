use super::{tailnet::Conn, *};
use axum::{
    Json, Router,
    body::{Body, to_bytes},
    extract::{
        ConnectInfo, DefaultBodyLimit, FromRequest, FromRequestParts, Multipart, Query, Request,
        State,
        ws::{Message, WebSocketUpgrade},
    },
    http::{HeaderMap, StatusCode},
    response::{IntoResponse, Response, Sse, sse::Event},
};
use modori_protocol::APP_HEADER;
use percent_encoding::{NON_ALPHANUMERIC, percent_decode_str, utf8_percent_encode};
use std::convert::Infallible;
use tokio::time::timeout;

const LIMIT: usize = 112 * 1024 * 1024;
#[derive(Clone)]
struct Endpoint {
    hub: Hub,
    engine: bool,
}
pub(super) fn router(hub: Hub, engine: bool) -> Router {
    Router::new()
        .fallback(handler)
        .layer(DefaultBodyLimit::max(LIMIT))
        .with_state(Endpoint { hub, engine })
}
fn local(hub: Hub) -> Result<()> {
    use std::os::unix::fs::{FileTypeExt, MetadataExt, PermissionsExt};
    let p = &hub.c.socket;
    if let Some(dir) = p.parent() {
        fs::create_dir_all(dir)?
    }
    if let Ok(meta) = p.symlink_metadata() {
        ensure!(meta.file_type().is_socket(), "occupied socket path");
        match std::os::unix::net::UnixStream::connect(p) {
            Err(e)
                if e.kind() == std::io::ErrorKind::ConnectionRefused
                    && p.symlink_metadata()?.ino() == meta.ino() =>
            {
                fs::remove_file(p)?
            }
            _ => anyhow::bail!("engine socket in use"),
        }
    }
    let listener = tokio::net::UnixListener::bind(p)?;
    fs::set_permissions(p, fs::Permissions::from_mode(0o600))?;
    tokio::spawn(async move {
        let _ = axum::serve(listener, router(hub, true)).await;
    });
    Ok(())
}
pub async fn serve(hub: Hub) -> Result<()> {
    let listener = door::listen(("127.0.0.1", hub.c.port)).await?;
    if !hub.c.dev {
        local(hub.clone())?;
        engine::start(hub.clone())?;
        programs::start(hub.clone());
        kit::start(hub.clone());
        let h = hub.clone();
        tokio::spawn(async move {
            if push::run(h).await.is_err() {
                eprintln!("phone alerts unavailable");
            }
        });
    }
    let h = hub.clone();
    tokio::spawn(async move {
        let delay = Duration::from_millis(
            setting("POLL_MS")
                .and_then(|x| x.parse().ok())
                .unwrap_or(15000)
                .max(100),
        );
        loop {
            let before = files::stamp(&h.c);
            match h.run(|st| st.run_schedules(ms())).await {
                Ok(true) => h.notify(),
                Ok(false) => (),
                Err(_) => eprintln!("schedule check failed"),
            }
            match h.run(|st| st.ring(commitments::clock())).await {
                Ok(true) => h.notify(),
                Ok(false) => (),
                Err(e) => eprintln!("reminder check failed: {e}"),
            }
            match h.run(Store::offer).await {
                Ok(true) => h.notify(),
                Ok(false) => (),
                Err(e) => eprintln!("offer failed: {e}"),
            }
            if h.run(|st| {
                if !st.c.dev {
                    st.poll_files()?;
                    st.poll_screens()?;
                    st.widget_expire()?;
                    st.tick()?
                }
                if st.plugin.is_some()
                    || !st.c.dev && data::file(&st.c, "tasks").is_file()
                    || st.lists_work()
                {
                    st.refresh()?
                }
                if !st.c.dev {
                    st.widget_signal()?
                }
                Ok(())
            })
            .await
            .is_err()
            {
                eprintln!("extension refresh failed")
            }
            // A file someone has just finished writing does not wait for the next round.
            let next = tokio::time::Instant::now() + delay;
            let mut last = before;
            while tokio::time::Instant::now() < next {
                tokio::time::sleep(delay.min(Duration::from_secs(1))).await;
                let now = files::stamp(&h.c);
                if now != before && now == last {
                    break;
                }
                last = now;
            }
        }
    });
    let address = listener.local_addr()?;
    println!("{PRODUCT} hub listening on http://{address}");
    if cfg!(feature = "test-serve") {
        eprintln!("TEST BUILD: every local program is trusted");
    } else if !hub.c.dev {
        tokio::spawn(hub.tailnet.clone().watch(address.port(), tailnet::CHECK));
    }
    let app = router(hub, false).into_make_service_with_connect_info::<Conn>();
    axum::serve(listener, app).await?;
    Ok(())
}
fn header<'a>(h: &'a HeaderMap, k: &str) -> Option<&'a str> {
    let mut it = h.get_all(k).iter();
    let v = it.next()?.to_str().ok()?;
    it.next().is_none().then_some(v)
}
fn num(x: &str) -> Result<i64> {
    let i = x.parse::<i64>().map_err(|_| fail(400, "invalid number"))?;
    check((0..=9007199254740991).contains(&i), 400)?;
    Ok(i)
}
async fn handler(State(ep): State<Endpoint>, Query(q): Query<V>, req: Request) -> Response {
    let no_store = matches!(
        req.uri().path(),
        "/v1/character"
            | "/v1/profile"
            | "/v1/capabilities"
            | "/v1/watchers"
            | "/v1/extensions"
            | "/v1/commands"
            | "/v1/engine"
            | "/v1/engines"
            | "/v1/sessions"
            | "/v1/schedules"
            | "/v1/memory"
            | "/v1/memories"
            | "/v1/knowledge"
            | "/v1/commitments"
            | "/v1/settings"
    );
    // Wait for accepted writes (including multipart uploads) before restarting.
    let _write = if req.method() == "POST" {
        match ep.hub.writes.clone().try_read_owned() {
            Ok(guard) => Some(guard),
            Err(_) => return StatusCode::SERVICE_UNAVAILABLE.into_response(),
        }
    } else {
        None
    };
    let mut resp = match dispatch(ep, q, req).await {
        Ok(r) => r,
        Err(e) => {
            let (status, msg) = if let Some(f) = e.downcast_ref::<Failure>() {
                (f.0, f.1.as_str())
            } else {
                (500, "messaging failed")
            };
            (
                StatusCode::from_u16(status).unwrap_or(StatusCode::INTERNAL_SERVER_ERROR),
                Json(match tailnet::explain(msg) {
                    Some(text) => json!({"error":msg,"message":text}),
                    None => json!({"error":msg}),
                }),
            )
                .into_response()
        }
    };
    resp.headers_mut()
        .entry("cache-control")
        .or_insert(axum::http::HeaderValue::from_static(if no_store {
            "no-store"
        } else {
            "private, no-store"
        }));
    resp
}
async fn input(req: Request) -> Result<(V, Vec<(String, Vec<u8>)>)> {
    let invalid = || fail(400, "invalid input");
    let mut files = vec![];
    let bytes = if header(req.headers(), "content-type")
        .unwrap_or("")
        .starts_with("multipart/form-data")
    {
        let bare = matches!(req.uri().path(), "/v1/profile/avatar" | "/v1/channel-icons");
        let mut form = Multipart::from_request(req, &())
            .await
            .map_err(|_| invalid())?;
        let mut body = None;
        while let Some(part) = form.next_field().await.map_err(|_| invalid())? {
            match part.name() {
                Some("file") => {
                    check(files.len() < 10, 400)?;
                    let name = part.file_name().ok_or_else(invalid)?.to_owned();
                    files.push((name, part.bytes().await.map_err(|_| invalid())?.to_vec()))
                }
                Some("body") => body = Some(part.bytes().await.map_err(|_| invalid())?),
                _ => (),
            }
        }
        if bare {
            return Ok((V::Null, files));
        }
        body.ok_or_else(invalid)?
    } else {
        to_bytes(req.into_body(), LIMIT)
            .await
            .map_err(|_| fail(413, "too large"))?
    };
    Ok((
        serde_json::from_slice(&bytes).map_err(|_| invalid())?,
        files,
    ))
}
async fn dispatch(ep: Endpoint, q: V, req: Request) -> Result<Response> {
    let Endpoint { hub: h, engine } = ep;
    let c = &h.c;
    let get = req.method() == "GET";
    let post = req.method() == "POST";
    let path = req.uri().path();
    let headers = req.headers();
    let app = header(headers, APP_HEADER) == Some("1");
    let health = get && path == "/v1/health";
    if !engine {
        let conn = req.extensions().get::<ConnectInfo<Conn>>().map(|c| &c.0);
        h.tailnet.admit(c, conn, headers, health).await?;
    }
    // From here on the caller is the owner, the engine or a read-only developer.
    let node = if !engine
        && post
        && (matches!(path, "/v1/devices" | "/v1/settings") || path.starts_with("/v1/rooms/"))
    {
        h.tailnet.node(headers).await
    } else {
        None
    };
    if !engine && health {
        let mut info = json!({"ok":true,"service":"modori-hub"});
        if let Some(token) = envvar("MODORI_WORKER_PROBE")
            && header(headers, "x-hub-probe") == Some(&token)
        {
            h.run(|st| st.scalar("SELECT count(*) FROM rooms", []))
                .await?;
            info["instance"] = json!(token);
            info["version"] = json!(update::VERSION);
        }
        return Ok(Json(info).into_response());
    }
    if !engine && path == "/v1/session-requests" {
        check(!c.dev, 401)?;
        check(app, 403)?;
        check(post && envvar("MODORI_SUPERVISOR").is_some(), 404)?;
        let body = serde_json::from_slice(
            &to_bytes(req.into_body(), 65536)
                .await
                .map_err(|_| fail(413, "too large"))?,
        )
        .map_err(|_| fail(400, "invalid request"))?;
        return Ok(
            Json(tokio::task::spawn_blocking(move || supervisor::enqueue(body)).await??)
                .into_response(),
        );
    }
    if !engine && path == "/v1/hub-update" {
        check(!c.dev, 401)?;
        check(app, 403)?;
        if get {
            return Ok(Json(update::status(c).await).into_response());
        }
        check(post, 405)?;
        let body: V = serde_json::from_slice(
            &to_bytes(req.into_body(), 256)
                .await
                .map_err(|_| fail(400, "invalid request"))?,
        )
        .map_err(|_| fail(400, "invalid request"))?;
        fields(&body, "version")?;
        return Ok(Json(update::request(h, s(&body["version"])).await?).into_response());
    }
    if !engine && path == "/v1/voice" {
        check(app && !c.dev, 403)?;
        check(post, 405)?;
        return Ok(Json(voice::session(c).await?).into_response());
    }
    if !engine && path == "/v1/call" {
        check(app && !c.dev, 403)?;
        check(post, 405)?;
        return Ok(Json(call::session(c)?).into_response());
    }
    if !engine && path == "/v1/alerts" {
        check(get && app && !c.dev, 403)?;
        let since = q.get("since").map(|v| num(s(v))).transpose()?;
        let (mut parts, _) = req.into_parts();
        let ws = WebSocketUpgrade::from_request_parts(&mut parts, &())
            .await
            .map_err(|_| fail(400, "invalid upgrade"))?;
        return Ok(ws
            .max_message_size(8192)
            .on_upgrade(move |mut ws| async move {
                // Keep this subscription across sends and pings. A read on another device
                // changes badge counts without advancing the delivery cursor.
                let mut wake = h.wake.subscribe();
                let mut cursor = since;
                let mut wait = false;
                loop {
                    if wait {
                        tokio::select! {
                            msg = ws.recv() => {
                                if matches!(msg,Some(Ok(Message::Ping(_)|Message::Pong(_)))) {continue}
                                break
                            }
                            _ = timeout(Duration::from_secs(22), wake.changed()) => {}
                        }
                    }
                    wake.borrow_and_update();
                    // On reconnect always return the read snapshot, including when caught up.
                    let Ok(batch) = h.run(move |st| st.deliveries(false,cursor,true)).await else { break };
                    cursor = Some(n(&batch["cursor"]));
                    wait = items(&batch["events"]).len() < 100;
                    if !matches!(
                        timeout(
                            Duration::from_secs(30),
                            ws.send(Message::Text(batch.to_string().into()))
                        )
                        .await,
                        Ok(Ok(()))
                    ) {
                        break;
                    }
                }
            }));
    }
    let path = if engine {
        path.strip_prefix('/').unwrap_or(path)
    } else {
        let path = path.strip_prefix("/v1/").ok_or(fail(404, "not found"))?;
        if matches!(
            path,
            "watchers" | "extensions" | "profile" | "profile/avatar" | "character"
        ) || path.starts_with("screens/")
        {
            if c.dev {
                return Err(fail(404, "not found"));
            }
            if post && !app {
                return Err(fail(403, "disabled"));
            }
        }
        if post && matches!(path, "commands" | "engine") {
            return Err(fail(404, "not found"));
        }
        if post {
            check(!c.dev && (app || path == "requests"), 403)?
        }
        path
    };
    let parts = path
        .split('/')
        .map(|x| {
            percent_decode_str(x)
                .decode_utf8()
                .map(|v| v.into_owned())
                .map_err(|_| fail(400, "invalid path"))
        })
        .collect::<Result<Vec<_>>>()?;
    let route = parts.iter().map(String::as_str).collect::<Vec<_>>();
    if get {
        match route.as_slice() {
            ["character"] if !engine && !c.dev => {
                let mut state = h.run(|st| st.character()).await?;
                state["work"] = if let Some(fresh) = fresh_tasks(&h).await? {
                    // A program that has stopped writing must not look like news.
                    if fresh {
                        h.run(|st| Ok(st.file_work())).await?
                    } else {
                        V::Null
                    }
                } else if h.direct_activity() {
                    h.activity("work").await.unwrap_or_default()
                } else {
                    V::Null
                };
                return Ok(Json(state).into_response());
            }
            ["sessions"] if !engine && !c.dev && fresh_tasks(&h).await?.is_some() => {
                return Ok(Json(h.run(|st| st.rpc("sessions", V::Null)).await?).into_response());
            }
            ["sessions"] if !engine && h.direct_activity() => {
                return Ok(Json(h.activity("sessions").await?).into_response());
            }
            ["engines"] if !engine && !c.dev => {
                return Ok(Json(engine::choices(c).await).into_response());
            }
            ["machine"] if !engine && !c.dev => {
                let folder = c.dir.clone();
                let state = tokio::task::spawn_blocking(move || machine::status(&folder)).await??;
                return Ok(Json(state).into_response());
            }
            // An engine of the hub is described by the hub. The local provider
            // describes only an assistant outside it.
            ["engine"] if !engine && !c.dev && models::runs(c).is_some() => {
                return Ok(Json(models::status(c).await).into_response());
            }
            ["commands"] if !engine && !c.dev && models::runs(c).is_some() => {
                let list = h
                    .run(|st| Ok(st.dashboard(&["commands"], &V::Null)))
                    .await?;
                // Commands that are sent as they are, from the provider or from
                // a commands file, speak to the assistant outside the hub, such
                // as its `/compact`. The hub's engine would take them as a prompt.
                let mut commands: Vec<V> = list
                    .map(|v| items(&v["commands"]).to_vec())
                    .unwrap_or_default();
                commands.retain(|c| {
                    !(c["action"] == "terminal" || models::request(s(&c["command"])).is_some())
                });
                commands.extend(models::commands(c).await);
                return Ok(Json(json!({"commands":commands})).into_response());
            }
            ["service"] if engine => {
                let mut info = json!({
                    "version":update::VERSION,"port":c.port,"engine":c.engine()
                });
                with_push(&h, &mut info).await;
                return Ok(Json(info).into_response());
            }
            ["status", room] if engine => {
                let mut info = engine::status(&h, room)?;
                with_push(&h, &mut info).await;
                return Ok(Json(info).into_response());
            }
            ["deliveries"] => {
                let since = q.get("since").map(|v| num(s(v))).transpose()?;
                return Ok(Json(
                    deliver(
                        &h,
                        engine,
                        since,
                        q["wait"] == "1",
                        !engine && !c.dev && q["preview"] == "1",
                    )
                    .await?,
                )
                .into_response());
            }
            ["stream"] => {
                let latest = q["since"] == "latest";
                let last = if latest {
                    h.run(|st| st.scalar("SELECT coalesce(max(id),0) FROM events", []))
                        .await?
                } else {
                    num(header(headers, "last-event-id").unwrap_or(s(&q["since"]))).unwrap_or(0)
                };
                return Ok(stream(h, last, latest));
            }
            ["calls", id] if engine => {
                check(valid_id(id), 400)?;
                return Ok(call_stream(&h, id));
            }
            ["files", id] if id.starts_with("character-") => {
                check(!engine && !c.dev, 404)?;
                let id = id.to_string();
                return h.run(move |st| st.character_file(&id)).await;
            }
            ["files", id] => return file(&h, id, &q, header(headers, "range")).await,
            ["spaces", id, "html"] => {
                let id = id.to_string();
                let v = q.get("version").map(|x| num(s(x))).transpose()?;
                let html = h.run(move |st| st.html(&id, v)).await?;
                return Ok((
                    [
                        ("content-type", "text/html; charset=utf-8"),
                        ("content-disposition", "attachment; filename=\"space.html\""),
                        ("content-security-policy", "sandbox; default-src 'none'; script-src 'none'; style-src 'unsafe-inline'; img-src data: blob:; media-src data: blob:; font-src data:; connect-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'"),
                        ("x-content-type-options", "nosniff"),
                        ("referrer-policy", "no-referrer"),
                        ("cross-origin-resource-policy", "same-origin"),
                    ],
                    html,
                )
                    .into_response());
            }
            ["app", cmd] if !engine => return release(cmd, &q).await,
            _ => (),
        }
    }
    check(get || post, 404)?;
    if post
        && matches!(
            route.as_slice(),
            ["deliveries", _, _]
                | ["messages", _, _]
                | ["screens", _, _]
                | ["spaces"]
                | ["spaces", "create-html"]
        )
        && !engine
        && !matches!(route.as_slice(), ["screens", _, "actions"])
    {
        return Err(fail(404, "not found"));
    }
    let (body, files) =
        if post && !(engine && matches!(route.as_slice(), ["messages", _, "received"])) {
            input(req).await?
        } else {
            (V::Null, vec![])
        };
    if post && !engine && route == ["engines"] {
        check(files.is_empty(), 400)?;
        fields(&body, "engine")?;
        let h = h.clone();
        tokio::task::spawn_blocking(move || engine::choose(&h.c, s(&body["engine"]))).await??;
        return Ok(Json(json!({"ok":true})).into_response());
    }
    if post && !engine && route == ["character"] {
        check(!c.dev && files.is_empty(), 400)?;
        let handle = h.clone();
        let result = h.run(move |st| st.change_character(handle, body)).await?;
        h.notify();
        return Ok(Json(result).into_response());
    }
    if post && !engine && route == ["channel-icons"] {
        check(files.len() == 1, 400)?;
        let data = files.into_iter().next().unwrap().1;
        let icon = tokio::task::spawn_blocking(move || looks::prepare(data)).await??;
        return Ok(Json(h.run(move |st| st.save_icon(icon)).await?).into_response());
    }
    if post && engine && route == ["assistant", "tools"] {
        check(files.is_empty() && !c.dev, 400)?;
        let result = assistant::tool(&h, &body).await?;
        return Ok(Json(result).into_response());
    }
    let edited = post && !engine && route == ["knowledge"];
    let created = post && route == ["requests"];
    let drawn = post && !c.dev && matches!(route[0], "widgets" | "spaces");
    let tapped =
        !engine && post && route[0] == "widgets" && route.last().is_some_and(|r| *r == "actions");
    let result = h
        .run(move |st| {
            let path = parts.iter().map(String::as_str).collect::<Vec<_>>();
            let path = path.as_slice();
            if get {
                return match path {
                    ["profile"] if !st.c.dev => Ok(json!(st.c.profile)),
                    ["capabilities"] => st.capabilities(),
                    ["channel-icons"] => st.icons(),
                    ["knowledge"] if !engine && !st.c.dev => st.about(&q),
                    ["commitments"] if !engine && !st.c.dev => st.commitments(commitments::clock()),
                    ["settings"] if engine && !st.c.dev => st.setting_list(&json!({})),
                    ["screens", id] if !engine && !st.c.dev => st.screen_page(id, q.get("cursor").and_then(V::as_str).unwrap_or("0")),
                    ["watchers"] if !st.c.dev => st.watchers(),
                    ["rooms"] => st.directory(engine),
                    ["rooms", id, "messages"] => {
                        let mut page = st.page(id, num(q["before"].as_str().unwrap_or("9007199254740991"))?)?;
                        if !engine {
                            input::attach(&mut page)
                        }
                        Ok(page)
                    }
                    ["spaces"] => Ok(json!({"spaces":st.spaces(engine&&q["archived"]=="1")?})),
                    ["spaces", id] => st.show(id, &q, engine),
                    ["widgets"] if engine => st.widget_index(q["archived"] == "1"),
                    ["widgets", id] if engine => st.widget_show(id),
                    ["widgets", id, "art"] if engine => st.widget_art_preview(id, &q),
                    ["widgets", id, "art", key] if !st.c.dev => st.widget_art(id, key),
                    ["widgets"] if !st.c.dev => st.widget_feed(q["refresh"] == "1"),
                    ["events"] => Ok(json!({"events":st.events(num(q["since"].as_str().unwrap_or("0"))?)?})),
                    _ if !engine => st.dashboard(path, &q),
                    _ => Err(fail(404, "not found")),
                };
            }
            match path {
                ["profile"] if !engine => {
                    check(files.is_empty(),400)?;
                    st.save_profile(body)
                }
                ["knowledge"] if !engine && !st.c.dev => {
                    check(files.is_empty(),400)?;
                    st.counting(|| st.change_about(&body))
                }
                ["commitments"] if !engine && !st.c.dev => {
                    check(files.is_empty(),400)?;
                    st.change_commitment(&body, commitments::clock())
                }
                ["settings"] if !engine && !st.c.dev => {
                    check(files.is_empty(),400)?;
                    st.settings_device(&body, node)
                }
                // The assistant in a terminal, on the owner's word.
                ["settings"] if engine && !st.c.dev => {
                    fields(&body, "changes on room")?;
                    let room = body["room"].as_str().unwrap_or("chat").to_owned();
                    check(valid_id(&room) && !st.c.transcript(&room), 400)?;
                    let mut change = body;
                    remove(&mut change, "room");
                    let done = st.transactionally(|| st.setting_change(&change, &room))?;
                    st.apply_later()?;
                    Ok(done)
                }
                ["profile","avatar"] if !engine => st.upload_avatar(files),
                [target @ ("extensions" | "watchers")] if !engine || *target == "watchers" => {
                    check(files.is_empty(),400)?;
                    st.control(target, body)
                }
                ["channels", id] if !engine => {
                    check(files.is_empty(),400)?;
                    st.save_look(id, &body)
                }
                ["channel-icons", id, "delete"] => {
                    check(files.is_empty(),400)?;
                    st.delete_icon(id, &body)
                }
                ["events"] if engine => {
                    let channel = body.get("channelId").and_then(V::as_str).unwrap_or("chat");
                    check(valid_id(channel) && body.is_object() && body.to_string().len() <= 65536, 400)?;
                    st.emit("engine", json!({"kind":"event","timestamp":now(),"channelId":channel,"payload":body,"wake":true,"requiresApproval":true}))?;
                    Ok(json!({"queued":true}))
                }
                // Only the hub asks for what a program needs, a login or a permission.
                ["rooms", _, "form" | "login" | "ask" | "send"] if engine && programs::forged(&body) => Err(fail(403, "reserved key")),
                ["rooms", id, cmd] => {
                    let said = matches!(*cmd, "send" | "answer");
                    if said && !engine {
                        st.setting_spoke(node.as_deref())?;
                    }
                    let done = st.command(engine, id, cmd, &body, files)?;
                    st.apply_later()?;
                    Ok(done)
                }
                ["deliveries", seq, stage] if engine => st.received(num(seq)?, s(&body["messageId"]), stage),
                ["messages", seq, "received"] if engine => st.received_chat(num(seq)?),
                ["navigation"] if !engine => st.navigation(&body),
                ["screens", id, "actions"] if !engine && !st.c.dev => {
                    check(files.is_empty(),400)?;
                    st.screen_action(id, &body)
                }
                ["screens", id, cmd] if engine => st.screen(id, cmd, &body),
                ["spaces"] if engine => st.create_space(&body, false),
                ["spaces", "create-html"] if engine => st.create_space(&body, true),
                ["spaces", id, cmd] => {
                    check(!st.c.transcript(id) && if engine { !matches!(*cmd, "actions" | "send") } else { matches!(*cmd, "place" | "actions" | "archive" | "data" | "send") }, 403)?;
                    st.edit_space(id, cmd, &body, engine, !engine && q["paged"] == "1")
                }
                ["widgets"] if engine => st.widget_create(&body),
                ["widgets", id, "actions"] if !engine => st.widget_action(id, &body),
                ["widgets", id, "style"] if !engine => st.widget_style(id, &body),
                ["widgets", id, cmd] if engine => st.widget_edit(id, cmd, &body),
                ["requests"] if !engine => st.rpc("enqueue", body),
                ["devices"] if !engine && body.get("handle").is_some() => st.push_device(&body, node),
                ["devices"] if !engine => {
                    if !flag(&st.rpc("push", V::Null)?["enabled"]) {
                        return Err(fail(403, "disabled"));
                    }
                    let token = s(&body["token"]);
                    if token.is_empty() || token.len() > 4096 {
                        return Err(fail(400, "invalid token"));
                    }
                    if let Some(d) = body.get("device")
                        && !regex::Regex::new("^[a-f0-9-]{36}$")?.is_match(s(d))
                    {
                        return Err(fail(400, "invalid device"));
                    }
                    let device = body["device"].clone();
                    let result = st.rpc("devices", body)?;
                    st.push_direct(&device, node)?;
                    Ok(result)
                }
                _ => Err(fail(404, "not found")),
            }
        })
        .await?;
    if edited {
        h.turns.changed();
    }
    if post {
        h.notify()
    }
    if drawn {
        let _ = h.run(|st| st.widget_signal()).await;
    }
    if tapped {
        let h = h.clone();
        tokio::spawn(async move {
            tokio::time::sleep(Duration::from_millis(widgets::ACTION_MS as u64 + 100)).await;
            let _ = h
                .run(|st| {
                    st.widget_expire()?;
                    st.widget_signal()
                })
                .await;
            h.notify()
        });
    }
    Ok((
        if created {
            StatusCode::CREATED
        } else {
            StatusCode::OK
        },
        Json(result),
    )
        .into_response())
}
/// Adds `phoneAlerts` where a relay is in use, so a failing one is seen without a phone.
async fn with_push(h: &Hub, info: &mut V) {
    if let Ok(state) = h.run(|st| st.push_status()).await
        && !state.is_null()
    {
        info["phoneAlerts"] = state;
    }
}
/// How long a request waits for that. The app gives up after 8 seconds.
const LIVE_WAIT: Duration = Duration::from_secs(3);
/// Some when files fill the tasks screen. A program that declares `live` gets a
/// moment to write what is going on right now, and false means that the file is
/// more than a minute old. A program may also leave an unchanged file alone.
async fn fresh_tasks(h: &Hub) -> Result<Option<bool>> {
    let (own, live) = h
        .run(|st| {
            let own = st.has_file("tasks") && !st.provided("sessions");
            Ok((own, own && st.ask_live("tasks")))
        })
        .await?;
    if live {
        let path = data::file(&h.c, "tasks");
        let old = |limit| {
            path.metadata()
                .and_then(|m| m.modified())
                .ok()
                .and_then(|t| t.elapsed().ok())
                .is_some_and(|age| age > Duration::from_millis(limit))
        };
        let until = tokio::time::Instant::now() + LIVE_WAIT;
        while old(3000) && tokio::time::Instant::now() < until {
            tokio::time::sleep(Duration::from_millis(100)).await;
        }
        // Each row says itself when it was last checked.
        return Ok(Some(!old(60_000)));
    }
    Ok(own.then_some(true))
}
async fn deliver(
    h: &Hub,
    engine: bool,
    since: Option<i64>,
    wait: bool,
    preview: bool,
) -> Result<V> {
    let mut wake = h.wake.subscribe();
    let read = move |st: &mut Store| st.deliveries(engine, since, preview);
    let batch = h.run(read).await?;
    if wait && since.is_some() && items(&batch["events"]).is_empty() {
        let _ = timeout(Duration::from_secs(22), wake.changed()).await;
        return h.run(read).await;
    }
    Ok(batch)
}
/// Holds a voice call open for its agent, see `call.rs`.
fn call_stream(h: &Hub, id: &str) -> Response {
    let mut heard = h.calls.open(id);
    let output = async_stream::stream! {
        yield Ok::<_,Infallible>(Event::default().data(json!({"type":"open"}).to_string()));
        loop {
            match timeout(Duration::from_secs(5), heard.recv()).await {
                Ok(Some(v)) => yield Ok(Event::default().data(v.to_string())),
                Ok(None) => break,
                // Writing is how an agent that is gone is noticed.
                Err(_) => yield Ok(Event::default().comment("")),
            }
        }
    };
    Sse::new(output).into_response()
}
fn stream(h: Hub, mut last: i64, latest: bool) -> Response {
    let mut wake = h.wake.subscribe();
    let mut writing = h.writing.reader();
    let output = async_stream::stream! {
        if latest {
            yield Ok::<_,Infallible>(Event::default().event("ready").data(last.to_string()));
        }
        let mut ping = tokio::time::Instant::now();
        loop {
            let Ok(events) = h.run(move |st| st.events(last)).await else {break};
            let full = events.len() == 500;
            for e in events {
                last = e.id;
                yield Ok(Event::default().id(last.to_string()).event(&e.kind).data(serde_json::to_string(&e).unwrap()));
                ping = tokio::time::Instant::now();
            }
            if full {continue}
            if ping.elapsed() >= Duration::from_secs(25) {
                yield Ok(Event::default().event("ping").data(""));
                ping = tokio::time::Instant::now();
            }
            // A local provider can publish a catalog without a matching HTTP request.
            let next = tokio::time::Instant::now() + Duration::from_secs(1);
            loop {
                for draft in writing.news() {
                    yield Ok(Event::default().event("chat.writing").data(draft.to_string()));
                }
                tokio::select! {
                    _ = tokio::time::sleep_until(next) => break,
                    _ = wake.changed() => break,
                    // What comes in quick succession goes out together.
                    _ = writing.changed() => tokio::time::sleep(Duration::from_millis(40)).await,
                }
            }
        }
    };
    Sse::new(output).into_response()
}

fn range(value: &str, len: u64) -> Option<(u64, u64)> {
    let (a, b) = value.strip_prefix("bytes=")?.split_once('-')?;
    let start = if a.is_empty() {
        len.saturating_sub(b.parse::<u64>().ok()?)
    } else {
        a.parse::<u64>().ok()?
    };
    let end = if a.is_empty() || b.is_empty() {
        len.checked_sub(1)?
    } else {
        b.parse::<u64>().ok()?.min(len.checked_sub(1)?)
    };
    (start <= end).then_some((start, end))
}
async fn file(h: &Hub, id: &str, q: &V, request: Option<&str>) -> Result<Response> {
    use tokio::io::{AsyncReadExt, AsyncSeekExt};
    check(valid_id(id), 404)?;
    let path = h.c.dir.join("attachments").join(id);
    let id = id.to_owned();
    let meta = h
        .run(move |st| {
            st.query_row("SELECT data FROM attachments WHERE id=?", [id], |r| {
                r.get::<_, V>(0)
            })
            .optional()?
            .ok_or(fail(404, "not found"))
        })
        .await?;
    let name = s(&meta["filename"]);
    let mut mime = s(&meta["contentType"]);
    let mp3 = q["format"] == "mp3";
    let wave = q["waveform"] == "1";
    let mut f = tokio::fs::File::open(&path)
        .await
        .map_err(|_| fail(404, "not found"))?;
    let mut data = None;
    let mut len = f.metadata().await?.len();
    if mp3 || wave {
        check(
            mime.starts_with("audio/")
                || regex::Regex::new(r"(?i)\.(m4a|mp3|wav|ogg|oga|opus|aac|flac)$")?.is_match(name),
            404,
        )?;
        static LOCK: tokio::sync::Mutex<()> = tokio::sync::Mutex::const_new(());
        let _guard = LOCK.lock().await;
        let mut ff = tokio::process::Command::new("ffmpeg");
        let max = if wave {
            16 * 1024 * 1024
        } else {
            64 * 1024 * 1024
        };
        ff.kill_on_drop(true)
            .args([
                "-nostdin",
                "-v",
                "error",
                "-protocol_whitelist",
                "file",
                "-format_whitelist",
                "mov,mp3,wav,ogg,aac,flac,matroska",
                "-threads",
                "1",
                "-i",
            ])
            .arg(path)
            .args([
                "-map",
                "0:a:0",
                "-map_metadata",
                "-1",
                "-fs",
                &max.to_string(),
            ])
            .args(if wave {
                ["-ar", "1000", "-ac", "1", "-f", "s16le"]
            } else {
                ["-ac", "2", "-b:a", "96k", "-f", "mp3"]
            })
            .arg("pipe:1")
            .stderr(std::process::Stdio::null());
        let err = || {
            fail(
                422,
                if wave {
                    "waveform unavailable"
                } else {
                    "audio unavailable"
                },
            )
        };
        let result = timeout(Duration::from_secs(if wave { 8 } else { 30 }), ff.output())
            .await
            .map_err(|_| err())?
            .map_err(|_| err())?;
        let bytes = result.stdout;
        if !result.status.success() || bytes.len() < 2 || bytes.len() >= max {
            return Err(err());
        }
        if wave {
            let mut peaks = vec![0u16; 80];
            let duration = bytes.len() / 2;
            for (i, x) in bytes.as_chunks::<2>().0.iter().enumerate() {
                let p = &mut peaks[i * 80 / duration];
                *p = (*p).max(i16::from_le_bytes([x[0], x[1]]).unsigned_abs())
            }
            let max = (*peaks.iter().max().unwrap()).max(1) as f64;
            return Ok(Json(json!({"durationMs":duration,"peaks":peaks.into_iter().map(|v|(100.*(v as f64/max).sqrt()).round() as u8).collect::<Vec<_>>()})).into_response());
        }
        len = bytes.len() as u64;
        data = Some(bytes);
        mime = "audio/mpeg"
    }
    let mut r = Response::builder()
        .header("accept-ranges", "bytes")
        .header(
            "content-type",
            if mime == "audio/x-m4a" {
                "audio/mp4"
            } else {
                mime
            },
        )
        .header("x-content-type-options", "nosniff")
        .header("content-security-policy", "default-src 'none'; sandbox")
        .header(
            "content-disposition",
            format!(
                "attachment; filename*=UTF-8''{}",
                utf8_percent_encode(name, NON_ALPHANUMERIC)
            ),
        );
    let (offset, count) = if let Some(request) = request {
        let Some((start, end)) = range(request, len) else {
            return Ok(Response::builder()
                .status(416)
                .header("content-range", format!("bytes */{len}"))
                .body(Body::empty())?);
        };
        r = r
            .status(206)
            .header("content-range", format!("bytes {start}-{end}/{len}"));
        (start, end - start + 1)
    } else {
        (0, len)
    };
    let body = if let Some(bytes) = data {
        Body::from(axum::body::Bytes::from(bytes).slice(offset as usize..(offset + count) as usize))
    } else {
        f.seek(std::io::SeekFrom::Start(offset)).await?;
        Body::from_stream(tokio_util::io::ReaderStream::new(f.take(count)))
    };
    Ok(r.header("content-length", count).body(body)?)
}
async fn release(cmd: &str, q: &V) -> Result<Response> {
    if cmd == "macos" || cmd == "latest" && q["platform"] == "macos" {
        let err = || fail(404, "no macOS release published");
        let dir = PathBuf::from(
            setting("MAC_RELEASES")
                .or_else(|| envvar("MODORI_MAC_RELEASES"))
                .ok_or_else(err)?,
        );
        let m = read_json(dir.join("latest.json")).map_err(|_| err())?;
        let meta: modori_protocol::AppRelease =
            serde_json::from_value(m.clone()).map_err(|_| err())?;
        if m["platform"] != "macos"
            || meta.size == 0
            || meta.version_code <= 0
            || !regex::Regex::new("^[a-f0-9]{64}$")?.is_match(&meta.sha256)
            || !regex::Regex::new(r"^\d+\.\d+\.\d+$")?.is_match(&meta.version_name)
        {
            return Err(err());
        }
        let f = tokio::fs::File::open(dir.join(format!("{}.zip", meta.sha256)))
            .await
            .map_err(|_| err())?;
        if f.metadata().await?.len() != meta.size {
            return Err(err());
        }
        if cmd == "latest" {
            return Ok(Json(m).into_response());
        }
        return Ok(Response::builder()
            .header("content-type", "application/zip")
            .header("content-length", meta.size)
            .header("content-disposition", "attachment; filename=\"Modori.zip\"")
            .body(Body::from_stream(tokio_util::io::ReaderStream::new(f)))?);
    }
    let err = || fail(404, "no release published");
    check(matches!(cmd, "latest" | "apk"), 404)?;
    let repo = setting("GITHUB_REPO").ok_or_else(err)?;
    let token = setting("GITHUB_TOKEN")
        .or_else(|| fs::read_to_string(setting("GITHUB_TOKEN_FILE")?).ok())
        .ok_or_else(err)?;
    let client = reqwest::Client::builder()
        .https_only(true)
        .user_agent(concat!(env!("BRAND_SLUG"), "-hub"))
        .redirect(reqwest::redirect::Policy::none())
        .timeout(Duration::from_secs(120))
        .build()?;
    let fetch = |url: String, accept: &'static str| {
        let client = &client;
        let token = token.trim();
        async move {
            if !url.starts_with("https://api.github.com/") {
                return Err(err());
            }
            let mut res = client
                .get(&url)
                .bearer_auth(token)
                .header("accept", accept)
                .send()
                .await
                .map_err(|_| err())?;
            if let Some(h) = res.headers().get("location") {
                res = client.get(h.to_str()?).send().await.map_err(|_| err())?
            }
            Ok::<_, anyhow::Error>(res)
        }
    };
    let index = fetch(
        format!("https://api.github.com/repos/{repo}/releases/latest"),
        "application/vnd.github+json",
    )
    .await?
    .json::<V>()
    .await
    .map_err(|_| err())?;
    let asset = |name: &str| {
        items(&index["assets"])
            .iter()
            .find(|v| v["name"] == name)
            .map(|a| s(&a["url"]).to_owned())
            .ok_or_else(err)
    };
    let apk = asset("modori.apk")?;
    let mut meta = fetch(asset("release.json")?, "application/octet-stream")
        .await?
        .json::<modori_protocol::AppRelease>()
        .await
        .map_err(|_| err())?;
    meta.extra.clear();
    if cmd == "latest" {
        return Ok(Json(meta).into_response());
    }
    let res = fetch(apk, "application/octet-stream").await?;
    if !res.status().is_success() {
        return Err(fail(
            502,
            &format!("GitHub answered {}", res.status().as_u16()),
        ));
    }
    Ok(Response::builder()
        .header("content-type", "application/vnd.android.package-archive")
        .header("content-length", res.content_length().unwrap_or(meta.size))
        .header(
            "content-disposition",
            format!("attachment; filename=\"modori-{}.apk\"", meta.version_name),
        )
        .body(Body::from_stream(res.bytes_stream()))?)
}
