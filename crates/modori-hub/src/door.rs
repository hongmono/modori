//! Listening ports that dead connections cannot fill up.
//!
//! A peer can vanish without a word: a cut network, a firewall. Nothing tells us, so
//! its connection would stay for ever, and with enough of them no new one opens.
use super::*;
use socket2::{SockRef, TcpKeepalive};
use std::net::SocketAddr;
use tokio::net::{TcpListener, TcpStream};

/// Asks a silent peer after a minute whether it is still there. An open but quiet
/// connection, such as a stream of events, answers and stays.
pub struct Door(TcpListener);

pub async fn listen(at: impl tokio::net::ToSocketAddrs) -> Result<Door> {
    Ok(Door(TcpListener::bind(at).await?))
}

impl Door {
    pub fn local_addr(&self) -> std::io::Result<SocketAddr> {
        self.0.local_addr()
    }
}

impl axum::serve::Listener for Door {
    type Io = TcpStream;
    type Addr = SocketAddr;
    async fn accept(&mut self) -> (TcpStream, SocketAddr) {
        let (socket, peer) = axum::serve::Listener::accept(&mut self.0).await;
        // macOS does not take the times over from the listener, so each connection gets them.
        let _ = SockRef::from(&socket).set_tcp_keepalive(
            &TcpKeepalive::new()
                .with_time(Duration::from_secs(60))
                .with_interval(Duration::from_secs(10))
                .with_retries(3),
        );
        (socket, peer)
    }
    fn local_addr(&self) -> std::io::Result<SocketAddr> {
        self.0.local_addr()
    }
}

/// launchd allows a service 256 open files, and every connection is one.
#[cfg(unix)]
pub fn room() {
    unsafe {
        let mut limit: libc::rlimit = std::mem::zeroed();
        if libc::getrlimit(libc::RLIMIT_NOFILE, &mut limit) == 0 && limit.rlim_cur < 4096 {
            limit.rlim_cur = limit.rlim_max.min(4096);
            libc::setrlimit(libc::RLIMIT_NOFILE, &limit);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[tokio::test]
    async fn accepted_connections_are_asked_whether_they_live() -> Result<()> {
        let mut listener = listen(("127.0.0.1", 0)).await?;
        let _peer = TcpStream::connect(listener.local_addr()?).await?;
        let (socket, _) = axum::serve::Listener::accept(&mut listener).await;
        let socket = SockRef::from(&socket);
        assert!(socket.keepalive()?);
        #[cfg(unix)]
        assert_eq!(socket.tcp_keepalive_time()?, Duration::from_secs(60));
        Ok(())
    }
    #[cfg(unix)]
    #[test]
    fn a_service_may_open_more_than_256_files() {
        room();
        let mut limit: libc::rlimit = unsafe { std::mem::zeroed() };
        unsafe { libc::getrlimit(libc::RLIMIT_NOFILE, &mut limit) };
        assert!(limit.rlim_cur >= limit.rlim_max.min(4096));
    }
}
