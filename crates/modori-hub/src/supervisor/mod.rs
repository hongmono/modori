//! Optional, private service plan. The stable launcher owns jobs and ingress so
//! replacing a signed messaging worker never creates a second Kakao session.
use super::*;
use std::{
    collections::{HashMap, HashSet},
    os::unix::fs::MetadataExt,
    process::Stdio,
};
use tokio::{
    process::Command,
    task::JoinSet,
    time::{Instant, sleep},
};
mod bridge;
mod requests;
mod schedule;
pub use requests::enqueue;

#[derive(Default, serde::Deserialize)]
#[serde(deny_unknown_fields)]
struct Job {
    id: String,
    argv: Vec<String>,
    cwd: PathBuf,
    env: HashMap<String, String>,
    stdout: Option<PathBuf>,
    stderr: Option<PathBuf>,
    #[serde(default)]
    cron: Vec<String>,
    interval: Option<i64>,
    ingress: Option<bridge::Ingress>,
    timeout: Option<u64>,
    #[serde(default)]
    abandon: bool,
}
impl Job {
    fn persistent(&self) -> bool {
        self.cron.is_empty() && self.interval.is_none()
    }
    fn calendar(&self) -> Result<Vec<schedule::Calendar>> {
        self.cron
            .iter()
            .map(|s| schedule::Calendar::parse(s))
            .collect()
    }
}
fn plan(path: &Path) -> Result<Vec<Job>> {
    let m = path.symlink_metadata()?;
    ensure!(
        path.is_absolute()
            && m.is_file()
            && m.uid() == unsafe { libc::geteuid() }
            && m.mode() & 0o077 == 0,
        "unsafe plan"
    );
    let jobs: Vec<Job> = serde_json::from_slice(&fs::read(path)?)?;
    let mut ids = HashSet::new();
    for job in &jobs {
        ensure!(
            !job.id.is_empty()
                && job
                    .id
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b == b'-')
                && ids.insert(&job.id)
        );
        ensure!(
            job.cwd.is_dir()
                && job
                    .argv
                    .first()
                    .is_some_and(|x| Path::new(x).is_absolute() && Path::new(x).is_file()),
            "job unavailable: {}",
            job.id
        );
        if let Some(b) = &job.ingress {
            ensure!(
                job.persistent()
                    && b.socket.parent() == path.parent()
                    && b.socket.file_name()
                        == Some(std::ffi::OsStr::new(&format!("{}.sock", job.id)))
            );
        }
        if !job.persistent() {
            schedule::next(&job.calendar()?, job.interval, Utc::now().timestamp())?;
        }
    }
    Ok(jobs)
}
fn dir() -> Result<PathBuf> {
    let path =
        PathBuf::from(envvar("MODORI_SUPERVISOR").ok_or_else(|| anyhow!("invalid argument"))?);
    Ok(path
        .parent()
        .ok_or_else(|| anyhow!("invalid argument"))?
        .to_owned())
}
pub fn schedules() -> Result<V> {
    Ok(V::Array(schedule::list(&dir()?)?))
}
pub fn check_plan(path: &Path) -> Result<()> {
    plan(path)?;
    Ok(())
}
fn log(path: Option<&PathBuf>) -> Result<Stdio> {
    Ok(match path {
        None => Stdio::null(),
        Some(p) => fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(p)?
            .into(),
    })
}
fn signal_group(pid: u32, signal: i32) {
    // The child leads its own group. Never signal the launcher's group.
    if pid > 1 {
        unsafe {
            libc::kill(-(pid as i32), signal);
        }
    }
}
fn group_gone(pid: i32) -> bool {
    // EPERM does not establish that an old worker has exited.
    pid > 1
        && unsafe { libc::kill(-pid, 0) } != 0
        && std::io::Error::last_os_error().raw_os_error() == Some(libc::ESRCH)
}
type Stop = tokio::sync::watch::Receiver<bool>;
async fn execute(job: &Job, stop: &mut Stop) -> Result<()> {
    let marker = dir()?.join(format!("{}.pid", job.id));
    if marker.exists() {
        let old = fs::read_to_string(&marker)?.parse::<i32>()?;
        ensure!(group_gone(old), "old job still running");
    }
    let mut cmd = Command::new(&job.argv[0]);
    cmd.args(&job.argv[1..])
        .current_dir(&job.cwd)
        .env_clear()
        .envs(&job.env)
        .process_group(0)
        .kill_on_drop(true)
        .stdin(Stdio::null())
        .stdout(log(job.stdout.as_ref())?)
        .stderr(log(job.stderr.as_ref())?);
    if let Some(b) = &job.ingress {
        cmd.env("MODORI_BRIDGE_SOCKET", &b.socket);
    }
    let mut child = cmd.spawn()?;
    let pid = child.id().ok_or_else(|| anyhow!("invalid argument"))?;
    if let Err(e) = atomic(&marker, pid.to_string().as_bytes()) {
        signal_group(pid, libc::SIGKILL);
        return Err(e);
    }
    let ended = tokio::select! {
        status=child.wait()=>Some(status?),
        _=stop.changed()=>None,
        _=sleep(Duration::from_secs(job.timeout.unwrap_or(3600))),if !job.persistent()=>None,
    };
    if ended.is_none() || !job.abandon {
        signal_group(pid, libc::SIGTERM);
        let deadline = Instant::now() + Duration::from_secs(6);
        loop {
            child.try_wait()?;
            if group_gone(pid as i32) {
                break;
            }
            if Instant::now() >= deadline {
                signal_group(pid, libc::SIGKILL);
                break;
            }
            sleep(Duration::from_millis(100)).await;
        }
    }
    child.wait().await?;
    if !job.abandon {
        // Keep the marker on uncertain shutdown. The next attempt rechecks it.
        ensure!(group_gone(pid as i32), "job group has not drained");
    }
    fs::remove_file(marker)?;
    ensure!(
        ended.is_some_and(|status| status.success()),
        "job stopped: {}",
        job.id
    );
    Ok(())
}

type Db = Arc<Mutex<Connection>>;
async fn manage(job: Job, db: Db, mut stop: Stop) -> Result<()> {
    let calendar = job.calendar()?;
    let mut delay = 1;
    loop {
        if *stop.borrow() {
            return Ok(());
        }
        let slot = if job.persistent() {
            None
        } else {
            if dir()?.join("paused").exists() {
                sleep(Duration::from_secs(1)).await;
                continue;
            }
            let slot = schedule::claim(
                &mut db.lock().unwrap(),
                &job,
                &calendar,
                Utc::now().timestamp(),
            )?;
            if slot.is_none() {
                sleep(Duration::from_secs(1)).await;
                continue;
            }
            slot
        };
        let start = Instant::now();
        let ok = execute(&job, &mut stop).await.is_ok();
        if let Some(slot) = slot {
            db.lock().unwrap().execute(
                "UPDATE runs SET finished=unixepoch(),outcome=?3 WHERE id=?1 AND slot=?2",
                params![job.id, slot, if ok { "success" } else { "failed" }],
            )?;
        } else {
            if *stop.borrow() {
                return Ok(());
            }
            if start.elapsed().as_secs() > 60 {
                delay = 1;
            }
            eprintln!("{} exited; retry in {}s", job.id, delay);
            tokio::select! { _=sleep(Duration::from_secs(delay))=>{}, _=stop.changed()=>return Ok(()) }
            delay = (delay * 2).min(60);
        }
    }
}

// One job supervisor in its own process group survives long enough to drain all
// descendants when launchd stops the launcher, even on unexpected pipe EOF.
pub async fn run() -> Result<()> {
    if envvar("MODORI_SUPERVISOR").is_none() {
        return std::future::pending().await;
    }
    let mut child = Command::new(env::current_exe()?)
        .arg("supervise-jobs")
        .env("MODORI_JOB_PARENT", std::process::id().to_string())
        .env("TOKIO_WORKER_THREADS", "2")
        .process_group(0)
        .stdin(Stdio::piped())
        .spawn()?;
    let _lease = child.stdin.take();
    child.wait().await?;
    anyhow::bail!("supervisor stopped")
}

pub async fn serve() -> Result<()> {
    ensure!(envvar("MODORI_JOB_PARENT") == Some(unsafe { libc::getppid() }.to_string()));
    let path = envvar("MODORI_SUPERVISOR").ok_or_else(|| anyhow!("missing plan"))?;
    let mut term = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())?;
    let (tx, rx) = tokio::sync::oneshot::channel();
    std::thread::spawn(move || {
        use std::io::Read;
        let _ = std::io::stdin().read(&mut [0]);
        let _ = tx.send(());
    });
    let lock = fs::OpenOptions::new()
        .create(true)
        .truncate(false)
        .write(true)
        .open(dir()?.join("supervisor.lock"))?;
    lock.try_lock()?;
    let jobs = plan(Path::new(&path))?;
    let dir = dir()?;
    let db = schedule::open(&dir)?;
    let mut listeners = vec![];
    let mut active = HashSet::new();
    for job in &jobs {
        if !job.persistent() {
            schedule::register(&db, job, &job.calendar()?, Utc::now().timestamp())?;
            active.insert(job.id.clone());
        }
        if let Some(b) = &job.ingress {
            listeners.push(bridge::bind(&job.id, b).await?);
        }
    }
    for row in schedule::list(&dir)? {
        if !active.contains(s(&row["id"])) {
            db.execute("DELETE FROM jobs WHERE id=?1", [s(&row["id"])])?;
        }
    }
    let db = Arc::new(Mutex::new(db));
    let (shutdown, stop) = tokio::sync::watch::channel(false);
    let mut ingress = JoinSet::new();
    let mut tasks = JoinSet::<Result<()>>::new();
    for (listener, router) in listeners {
        ingress.spawn(async move { axum::serve(listener, router).await });
    }
    for job in jobs {
        tasks.spawn(manage(job, db.clone(), stop.clone()));
    }
    let failure = tokio::select! {
        _=rx=>false,
        _=term.recv()=>false,
        _=ingress.join_next(),if !ingress.is_empty()=>true,
        _=tasks.join_next()=>true,
    };
    shutdown.send_replace(true);
    ingress.shutdown().await;
    while tasks.join_next().await.is_some() {}
    ensure!(!failure, "job monitor failed");
    Ok(())
}
