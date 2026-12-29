//! Which process opened a connection to the loopback port?
//!
//! Headers can be written by anyone, but the operating system knows who owns
//! each end of a local connection. No extra rights are needed to read it.
//! An error means "cannot tell" and must never be treated as a yes.
use super::*;
use std::net::{SocketAddr, SocketAddrV4};

/// True only when the running tailscaled itself opened `peer` -> `hub`.
pub(super) async fn is_tailscaled(peer: SocketAddr, hub: SocketAddr) -> Result<bool> {
    let (SocketAddr::V4(peer), SocketAddr::V4(hub)) = (peer, hub) else {
        return Ok(false);
    };
    os::is_tailscaled(peer, hub).await
}

/// The other process on a local socket, as recorded by the system.
async fn daemon(path: &str) -> Result<(i32, u32)> {
    let cred = tokio::net::UnixStream::connect(path).await?.peer_cred()?;
    Ok((cred.pid().ok_or(anyhow!("unknown daemon"))?, cred.uid()))
}

/// macOS does not show a program the connections of other accounts, and gives
/// an unsigned program like ours no list at all, not even through netstat. What
/// it does show is every socket of our own account. Tailscale runs as root, so
/// a connection that nobody in our account holds is taken for Tailscale's.
///
/// This keeps out the programs of this account. The computer's other accounts
/// have to be trusted.
mod os {
    use super::*;
    use std::{ffi::c_void, io, mem::size_of};

    const PROC_ALL_PIDS: u32 = 1;
    const PROC_UID_ONLY: u32 = 4;
    const FD_SOCKET: u32 = 2;
    const FD_SOCKET_INFO: i32 = 3;
    const ESTABLISHED: i32 = 4;

    pub async fn is_tailscaled(peer: SocketAddrV4, hub: SocketAddrV4) -> Result<bool> {
        let (holders, open) = tokio::task::spawn_blocking(move || -> Result<_> {
            let uid = unsafe { libc::geteuid() };
            let mut holders = Vec::new();
            for pid in pids(PROC_UID_ONLY, uid)? {
                if state(pid, peer, hub)?.is_some() {
                    holders.push(pid);
                }
            }
            // Last, so that a program that has already let go is not missed.
            let own = state(std::process::id() as i32, hub, peer)?;
            Ok((holders, own.ok_or(anyhow!("own connection not listed"))?))
        })
        .await??;
        let daemon = daemon("/var/run/tailscaled.socket").await.ok();
        if !holders.is_empty() {
            // The App Store version runs as the signed-in user, inside its app.
            return Ok(holders.iter().all(|pid| {
                executable(*pid).starts_with("/Applications/Tailscale.app/Contents/PlugIns/")
                    || daemon.is_some_and(|d| d.0 == *pid)
            }));
        }
        // Root sees every account, so nobody holding it means it is gone.
        if open != ESTABLISHED || unsafe { libc::geteuid() } == 0 {
            return Ok(false);
        }
        // The standalone version is a system extension. macOS protects that folder.
        let extension = || -> Result<bool> {
            Ok(pids(PROC_ALL_PIDS, 0)?
                .into_iter()
                .map(executable)
                .any(|p| {
                    p.starts_with("/Library/SystemExtensions/")
                        && p.components().any(|c| {
                            c.as_os_str()
                                .to_string_lossy()
                                .starts_with("io.tailscale.ipn.")
                        })
                }))
        };
        Ok(daemon.is_some_and(|d| d.1 == 0) || extension()?)
    }
    fn pids(kind: u32, uid: u32) -> Result<Vec<i32>> {
        let mut list = vec![0i32; 32768];
        let size = (list.len() * size_of::<i32>()) as i32;
        let got = unsafe { libc::proc_listpids(kind, uid, list.as_mut_ptr().cast(), size) };
        ensure!(got > 0 && got < size, "process list unavailable");
        list.truncate(got as usize / size_of::<i32>());
        list.retain(|pid| *pid > 0);
        Ok(list)
    }
    /// State of the connection `from` -> `to` if process `pid` holds it.
    fn state(pid: i32, from: SocketAddrV4, to: SocketAddrV4) -> Result<Option<i32>> {
        const FD: usize = size_of::<libc::proc_fdinfo>();
        let mut fds: Vec<libc::proc_fdinfo> = Vec::new();
        loop {
            let room = (fds.capacity() * 2).max(1024);
            fds.reserve(room);
            let size = (room * FD) as i32;
            let got = unsafe {
                // A program without open files answers 0 and leaves errno alone.
                *libc::__error() = 0;
                libc::proc_pidinfo(
                    pid,
                    libc::PROC_PIDLISTFDS,
                    0,
                    fds.as_mut_ptr().cast::<c_void>(),
                    size,
                )
            };
            if got <= 0 {
                let error = io::Error::last_os_error();
                // It ended in the meantime.
                if matches!(error.raw_os_error(), None | Some(0) | Some(libc::ESRCH)) {
                    return Ok(None);
                }
                return Err(error.into());
            }
            if got < size {
                unsafe { fds.set_len(got as usize / FD) };
                break;
            }
        }
        for fd in fds.iter().filter(|fd| fd.proc_fdtype == FD_SOCKET) {
            // struct socket_fdinfo of <sys/proc_info.h>
            let mut info = [0u8; 792];
            let got = unsafe {
                libc::proc_pidfdinfo(
                    pid,
                    fd.proc_fd,
                    FD_SOCKET_INFO,
                    info.as_mut_ptr().cast(),
                    info.len() as i32,
                )
            };
            if got != info.len() as i32 {
                continue;
            }
            if let Some((a, b, state)) = tcp(&info)
                && (a, b) == (from, to)
            {
                return Ok(Some(state));
            }
        }
        Ok(None)
    }
    /// Local end, remote end and state of an IPv4 TCP socket.
    fn tcp(info: &[u8; 792]) -> Option<(SocketAddrV4, SocketAddrV4, i32)> {
        let int = |at: usize| i32::from_ne_bytes(info[at..at + 4].try_into().unwrap());
        let end = |ip: usize, port: usize| {
            let ip: [u8; 4] = info[ip + 12..ip + 16].try_into().unwrap();
            SocketAddrV4::new(ip.into(), u16::from_be_bytes([info[port], info[port + 1]]))
        };
        // soi_kind is SOCKINFO_TCP
        (int(256) == 2).then(|| (end(312, 268), end(296, 264), int(344)))
    }
    fn executable(pid: i32) -> PathBuf {
        let mut buf = vec![0u8; libc::PROC_PIDPATHINFO_MAXSIZE as usize];
        let len = unsafe { libc::proc_pidpath(pid, buf.as_mut_ptr().cast(), buf.len() as u32) };
        buf.truncate(len.max(0) as usize);
        PathBuf::from(String::from_utf8_lossy(&buf).into_owned())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn another_local_program_is_not_tailscaled() {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let hub = listener.local_addr().unwrap();
        let client = tokio::net::TcpStream::connect(hub).await.unwrap();
        let (_server, peer) = listener.accept().await.unwrap();
        assert_eq!(peer, client.local_addr().unwrap());
        assert!(!is_tailscaled(peer, hub).await.unwrap());
        // A closed or unknown connection is not a yes either.
        let gone = "127.0.0.1:1".parse().unwrap();
        assert!(!is_tailscaled(gone, hub).await.unwrap_or(false));
        drop(client);
        tokio::time::sleep(Duration::from_millis(50)).await;
        assert!(!is_tailscaled(peer, hub).await.unwrap_or(false));
    }
}
