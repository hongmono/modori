//! Public OCI ingress. Never reuse the app/engine router on these sockets.
use super::*;
use axum::{
    Router,
    body::{Body, to_bytes},
    extract::{Request, State},
    http::{Method, StatusCode},
    response::{IntoResponse, Response},
};
use std::net::Ipv4Addr;
use tokio::net::TcpListener;

#[derive(Clone, serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Ingress {
    pub bind: Ipv4Addr,
    pub port: u16,
    pub socket: PathBuf,
}
#[derive(Clone)]
struct Endpoint {
    kakao: bool,
    client: reqwest::Client,
}
fn allowed(kakao: bool, path: &str) -> bool {
    matches!(
        path,
        "/health"
            | "/mcp"
            | "/register"
            | "/token"
            | "/revoke"
            | "/authorize"
            | "/.well-known/oauth-authorization-server"
            | "/.well-known/oauth-authorization-server/mcp"
            | "/.well-known/oauth-protected-resource"
            | "/.well-known/oauth-protected-resource/mcp"
    ) || kakao
        && matches!(
            path,
            "/upload"
                | "/authorize/login"
                | "/authorize/decide"
                | "/.well-known/openid-configuration"
        )
}
async fn route(State(ep): State<Endpoint>, req: Request) -> Response {
    let path = req.uri().path();
    if !allowed(ep.kakao, path)
        || !matches!(
            *req.method(),
            Method::GET | Method::POST | Method::DELETE | Method::OPTIONS
        )
    {
        return StatusCode::NOT_FOUND.into_response();
    }
    let limit = if path == "/upload" {
        101 * 1024 * 1024
    } else {
        4 * 1024 * 1024
    };
    let mut request = ep.client.request(
        req.method().clone(),
        format!("http://localhost{}", req.uri().path_and_query().unwrap()),
    );
    for name in [
        "authorization",
        "content-type",
        "accept",
        "cookie",
        "origin",
        "user-agent",
        "mcp-protocol-version",
        "mcp-session-id",
        "last-event-id",
    ] {
        if let Some(value) = req.headers().get(name) {
            request = request.header(name, value);
        }
    }
    let Ok(bytes) = to_bytes(req.into_body(), limit).await else {
        return StatusCode::PAYLOAD_TOO_LARGE.into_response();
    };
    let Ok(reply) = request.body(bytes).send().await else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    let mut response = Response::builder().status(reply.status());
    for (name, v) in reply.headers() {
        if !matches!(
            name.as_str(),
            "connection"
                | "keep-alive"
                | "transfer-encoding"
                | "upgrade"
                | "trailer"
                | "proxy-authenticate"
                | "proxy-authorization"
                | "te"
        ) {
            response = response.header(name, v);
        }
    }
    response
        .body(Body::from_stream(reply.bytes_stream()))
        .unwrap()
}
fn router(kakao: bool, socket: &Path) -> Result<Router> {
    let client = reqwest::Client::builder()
        .no_proxy()
        .unix_socket(socket.to_owned())
        .redirect(reqwest::redirect::Policy::none())
        .timeout(Duration::from_secs(255))
        .build()?;
    Ok(Router::new()
        .fallback(route)
        .with_state(Endpoint { kakao, client }))
}
pub async fn bind(id: &str, cfg: &Ingress) -> Result<(TcpListener, Router)> {
    ensure!(
        cfg.bind.is_loopback()
            || u32::from(cfg.bind) >> 22 == u32::from(Ipv4Addr::new(100, 64, 0, 0)) >> 22
    );
    ensure!(matches!(
        (id, cfg.port),
        ("modori-bridge", 17851) | ("kakao-bridge", 17841)
    ));
    Ok((
        TcpListener::bind((cfg.bind, cfg.port)).await?,
        router(id == "kakao-bridge", &cfg.socket)?,
    ))
}
#[cfg(test)]
mod tests {
    use super::*;
    use tower::ServiceExt;
    #[tokio::test]
    async fn public_ingress_is_closed_to_management() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let path = dir.path().join("test.sock");
        let listener = tokio::net::UnixListener::bind(&path)?;
        let fake = Router::new().fallback(|r: Request| async move {
            assert_eq!(r.headers()["authorization"], "Bearer fake");
            assert!(r.headers().get("tailscale-user-login").is_none());
            assert_eq!(r.uri(), "/mcp?test=1");
            Response::builder()
                .status(302)
                .header("location", "http://127.0.0.1:17861/v1/health")
                .header("set-cookie", "a=1")
                .header("set-cookie", "b=2")
                .body(Body::empty())
                .unwrap()
        });
        tokio::spawn(async move {
            let _ = axum::serve(listener, fake).await;
        });
        for kakao in [false, true] {
            let router = router(kakao, &path)?;
            for p in [
                "/v1/hub-update",
                "/v1/requests",
                "/v1/session-requests",
                "/mcp/../v1/health",
                "/%76%31/rooms",
                "/engine",
            ] {
                assert_eq!(
                    router
                        .clone()
                        .oneshot(Request::builder().uri(p).body(Body::empty())?)
                        .await?
                        .status(),
                    404
                );
            }
            assert_eq!(allowed(kakao, "/upload"), kakao);
            let res = router
                .oneshot(
                    Request::builder()
                        .uri("/mcp?test=1")
                        .header("authorization", "Bearer fake")
                        .header("tailscale-user-login", "fake")
                        .body(Body::empty())?,
                )
                .await?;
            assert_eq!(res.status(), 302);
            assert_eq!(res.headers().get_all("set-cookie").iter().count(), 2);
        }
        Ok(())
    }
}
