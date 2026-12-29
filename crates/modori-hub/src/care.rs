//! What keeps the assistant from answering, and the way out of it. An AI cannot
//! say that its login ended or that its subscription is used up, so the hub
//! does. It says so once, as one card in the chat, and the owner gets out of it
//! there: the programs are fetched, and the login goes through the card.
//!
//! - What cannot be done meanwhile waits in its channel (`room.rs`) and is done
//!   when the trouble is over. Nothing has to be said twice.
//! - Only the assistant and its foreman are looked after. The foreman does not
//!   start before omo is signed in: it would take any key it finds on the
//!   computer, also one that costs money.
use super::*;
use std::collections::BTreeMap;
use tokio::{
    io::{AsyncBufReadExt, AsyncWriteExt, BufReader},
    sync::{mpsc, watch},
    time::{Instant, timeout},
};

/// Answers with these keys are for the hub.
const LOGIN: &str = "modori-hub-login";
const AGAIN: &str = "modori-hub-again";
const CODE: &str = "modori-hub-code-";
const RETRY: &str = "modori-hub-retry-";
/// A subscription that is used up is tried again this often.
const REST: Duration = Duration::from_secs(15 * 60);
/// The page to sign in at is good for about this long.
const LOGIN_TIME: Duration = Duration::from_secs(15 * 60);
const CARD: &str = "care.json";

#[derive(Clone, PartialEq, Debug)]
pub enum Trouble {
    /// The programs are being fetched.
    Preparing,
    /// They could not be, and why.
    Broken(String),
    SignedOut,
    /// The subscription is used up, in the words of the AI.
    Full(String),
}
enum News {
    Fetched(Result<(), String>),
    /// The owner wrote and has to wait.
    Waiting,
    Failed(String, Trouble, bool),
    Well(String),
    Pressed(&'static str),
    Code(String),
    Link(String),
    SignedIn(Result<(), String>),
}
#[derive(Clone)]
pub struct Care {
    troubles: watch::Sender<BTreeMap<String, Trouble>>,
    news: mpsc::UnboundedSender<News>,
    inbox: Arc<Mutex<Option<mpsc::UnboundedReceiver<News>>>>,
}
impl Default for Care {
    fn default() -> Self {
        let (news, inbox) = mpsc::unbounded_channel();
        Self {
            troubles: watch::channel(BTreeMap::new()).0,
            news,
            inbox: Arc::new(Mutex::new(Some(inbox))),
        }
    }
}
impl Care {
    pub fn reader(&self) -> watch::Receiver<BTreeMap<String, Trouble>> {
        self.troubles.subscribe()
    }
    pub fn trouble(&self, program: &str) -> Option<Trouble> {
        self.troubles.borrow().get(program).cloned()
    }
    fn tell(&self, news: News) {
        let _ = self.news.send(news);
    }
    /// The owner wrote something that has to wait.
    pub fn waiting(&self) {
        self.tell(News::Waiting)
    }
    /// `asked` when the owner waits for the answer.
    pub fn failed(&self, program: &str, trouble: Trouble, asked: bool) {
        self.set(program, Some(trouble.clone()));
        self.tell(News::Failed(program.into(), trouble, asked));
    }
    pub fn well(&self, program: &str) {
        self.tell(News::Well(program.into()));
    }
    fn set(&self, program: &str, trouble: Option<Trouble>) {
        self.troubles.send_if_modified(|all| {
            let old = match trouble.clone() {
                Some(new) => all.insert(program.into(), new),
                None => all.remove(program),
            };
            old != trouble
        });
    }
}
/// What the words of a failure say, if waiting or signing in helps.
pub fn trouble(why: &str) -> Option<Trouble> {
    let text = why.to_lowercase();
    let says = |words: &[&str]| words.iter().any(|w| text.contains(w));
    if says(&[
        "usage limit",
        "rate limit",
        "rate_limit",
        "limit reached",
        "hit your limit",
        "quota",
        "429",
        "too many requests",
    ]) {
        return Some(Trouble::Full(why.trim().chars().take(200).collect()));
    }
    says(&[
        "authentication required",
        "authentication failed",
        "authentication_error",
        "unauthorized",
        "401",
        "not logged in",
        "no api key",
        "invalid api key",
        "invalid bearer",
        "oauth token",
        "invalid_grant",
        "refresh token",
        "please log in",
        "please login",
        "/login",
    ])
    .then_some(Trouble::SignedOut)
}
/// Whether the hub looks after the assistant at all.
pub fn on(c: &Config) -> bool {
    foreman::on(c) && c.engine().is_some_and(|e| e != "external" && e != "off")
}
/// The answers that are for the hub. False for every other event.
pub async fn takes(h: &Hub, event: &V) -> bool {
    if !on(&h.c) || !engine::acknowledged(event) {
        return false;
    }
    let key = s(&event["key"]);
    match key {
        LOGIN => h.care.tell(News::Pressed(LOGIN)),
        AGAIN => h.care.tell(News::Pressed(AGAIN)),
        _ if key.starts_with(CODE) => {
            let key = key.to_owned();
            let read = h.run(move |st| {
                let file = st.secrets_dir().join(format!("{key}.json"));
                let values = read_json(&file);
                fs::remove_file(file)?;
                Ok(s(&values?["code"]).trim().to_owned())
            });
            match read.await {
                Ok(code) => h.care.tell(News::Code(code)),
                Err(_) => h.care.tell(News::Pressed(LOGIN)),
            }
        }
        _ => {
            let Some(seq) = key.strip_prefix(RETRY).and_then(|x| x.parse::<i64>().ok()) else {
                return false;
            };
            let again = h.run(move |st| {
                st.execute("INSERT INTO deliveries(audience,data) SELECT audience,data FROM deliveries WHERE seq=? AND audience='engine'", [seq])?;
                Ok(())
            });
            if again.await.is_err() {
                eprintln!("cannot try a request again");
            }
        }
    }
    engine::received(h, event).await;
    h.notify();
    true
}
/// A request that ended badly, with a button to have it done after all.
pub async fn failed(h: &Hub, event: &V, text: String) {
    let key = format!("{RETRY}{}", n(&event["seq"]));
    let body =
        json!({"key":key,"question":text,"options":["다시 시도"],"multi":false,"other":false});
    let room = s(&event["channelId"]).to_owned();
    let posted = h
        .run(move |st| st.command(true, &room, "ask", &body, vec![]))
        .await;
    if posted.is_err() {
        eprintln!("cannot say that a request failed");
    }
    h.notify();
}

struct Nurse {
    h: Hub,
    /// The message with the button, what it was posted with and its command.
    card: Option<(String, &'static str, V)>,
    /// The program that is being signed in, and where its code goes.
    login: Option<(String, mpsc::UnboundedSender<String>)>,
    /// When what failed is tried again without a word.
    next: Option<Instant>,
}
pub fn start(h: &Hub) {
    if !on(&h.c) {
        return;
    }
    let Some(mut inbox) = h.care.inbox.lock().ok().and_then(|mut i| i.take()) else {
        return;
    };
    let mut nurse = Nurse {
        h: h.clone(),
        card: None,
        login: None,
        next: None,
    };
    // Before a channel can start a program that is not there.
    nurse.all(Trouble::Preparing);
    let missing = !cfg!(test) && provide::commands().is_none();
    tokio::spawn(async move {
        nurse.close_left().await;
        if missing {
            nurse.fetch();
        } else {
            nurse.look().await;
        }
        loop {
            match timeout(Duration::from_secs(20), inbox.recv()).await {
                Ok(Some(news)) => nurse.hear(news).await,
                Ok(None) => return,
                Err(_) => nurse.tick().await,
            }
        }
    });
}
/// The one that talks and the one that works.
fn programs(c: &Config) -> Vec<String> {
    let mut list: Vec<_> = c.engine().into_iter().chain(foreman::program(c)).collect();
    list.dedup();
    list
}
async fn signed_in(program: &str) -> bool {
    #[cfg(test)]
    if Path::new(program).is_absolute() {
        return !Path::new(program).with_file_name("signed-out").exists();
    }
    engine::signed_in(program).await != Some(false)
}
fn name(program: &str) -> &str {
    engine::ENGINES
        .iter()
        .find(|(id, _)| *id == program)
        .map_or("AI", |(_, name)| name)
}
/// Signs in without a terminal. Nothing for an AI that needs one.
fn helper(c: &Config, program: &str) -> Result<Option<tokio::process::Command>> {
    #[cfg(test)]
    if Path::new(program).is_absolute() {
        let mut command = tokio::process::Command::new(program);
        command.arg("login");
        return Ok(Some(command));
    }
    let target = match program {
        "pi" => provide::pi_module(),
        "omo" => engine::executable("omo"),
        _ => return Ok(None),
    };
    let target = target.ok_or_else(|| anyhow!("{program} is missing"))?;
    let file = c.dir.join("bin/login.mjs");
    atomic(&file, include_bytes!("login.mjs"))?;
    let node = engine::executable("node").ok_or_else(|| anyhow!("node is missing"))?;
    let mut command = tokio::process::Command::new(node);
    command.arg(file).arg(program).arg(target);
    Ok(Some(command))
}
async fn sign_in(
    mut command: tokio::process::Command,
    care: Care,
    mut codes: mpsc::UnboundedReceiver<String>,
) -> Result<()> {
    let mut child = command
        .env("PATH", engine::search_path())
        .stdin(std::process::Stdio::piped())
        .stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::null())
        .kill_on_drop(true)
        .spawn()?;
    let (Some(mut input), Some(output)) = (child.stdin.take(), child.stdout.take()) else {
        anyhow::bail!("no pipes")
    };
    let mut lines = BufReader::new(output).lines();
    let end = Instant::now() + LOGIN_TIME;
    loop {
        tokio::select! {
            code = codes.recv() => {
                // Nobody waits for this login any more.
                let code = code.ok_or_else(|| anyhow!("replaced"))?;
                input.write_all(format!("{code}\n").as_bytes()).await?;
                input.flush().await?;
            }
            line = lines.next_line() => {
                let v: V = serde_json::from_str(&line?.ok_or_else(|| anyhow!("it ended"))?)?;
                match s(&v["type"]) {
                    "url" => care.tell(News::Link(s(&v["url"]).into())),
                    "end" if flag(&v["ok"]) => return Ok(()),
                    "end" => anyhow::bail!("{}", s(&v["error"])),
                    _ => (),
                }
            }
            _ = tokio::time::sleep_until(end) => anyhow::bail!("nobody signed in"),
        }
    }
}
impl Nurse {
    fn all(&self, trouble: Trouble) {
        for program in programs(&self.h.c) {
            self.h.care.set(&program, Some(trouble.clone()));
        }
    }
    fn fetch(&mut self) {
        self.next = None;
        self.all(Trouble::Preparing);
        let care = self.h.care.clone();
        tokio::spawn(async move {
            let done = if provide::runnable() {
                provide::install().await.map_err(|e| {
                    eprintln!("cannot fetch the assistant's programs: {e:#}");
                    "프로그램을 내려받지 못했어요. 허브를 설치한 컴퓨터의 인터넷 연결과 남은 공간(1GB)을 확인해 주세요.".to_owned()
                })
            } else {
                Err("Node.js 24 이상이 필요해요. 허브를 설치한 컴퓨터에 [Node.js](https://nodejs.org/ko/download)를 설치한 뒤 다시 시도해 주세요.".into())
            };
            care.tell(News::Fetched(done));
        });
    }
    /// Who has to sign in.
    async fn look(&mut self) {
        let mut out = false;
        for program in programs(&self.h.c) {
            let trouble = (!signed_in(&program).await).then_some(Trouble::SignedOut);
            out |= trouble.is_some();
            self.h.care.set(&program, trouble);
        }
        if out {
            self.ask_login("").await;
        }
    }
    fn signed_out(&self) -> Option<String> {
        programs(&self.h.c)
            .into_iter()
            .find(|p| self.h.care.trouble(p) == Some(Trouble::SignedOut))
    }
    async fn ask_login(&mut self, before: &str) {
        let Some(program) = self.signed_out() else {
            return;
        };
        let (key, text, option) = if matches!(helper(&self.h.c, &program), Ok(None)) {
            let name = name(&program);
            let text = format!(
                "{name} 로그인이 끝났어요. 허브를 설치한 컴퓨터에서 {name}에 다시 로그인한 뒤 눌러 주세요."
            );
            (AGAIN, text, "다시 시도")
        } else {
            let text = "Claude 구독에 로그인하면 바로 대화할 수 있어요.";
            (LOGIN, text.to_owned(), "로그인")
        };
        let text = [before, &text].join(" ").trim().to_owned();
        self.ask(key, text, option).await;
    }
    async fn ask(&mut self, key: &str, text: String, option: &str) {
        let body =
            json!({"key":key,"question":text,"options":[option],"multi":false,"other":false});
        self.post("ask", body).await;
    }
    /// There is one card at a time, and it is never posted twice.
    async fn post(&mut self, cmd: &'static str, body: V) {
        if self.card.as_ref().is_some_and(|(_, _, old)| *old == body) {
            return;
        }
        self.close("").await;
        let sent = body.clone();
        let posted = self
            .h
            .run(move |st| st.command(true, room::MAIN, cmd, &sent, vec![]))
            .await;
        match posted {
            Ok(v) => {
                let id = s(&v["id"]).to_owned();
                let _ = atomic(
                    &self.h.c.dir.join(CARD),
                    json!({"id":id}).to_string().as_bytes(),
                );
                self.card = Some((id, cmd, body));
            }
            Err(e) => eprintln!("cannot show what keeps the assistant: {e}"),
        }
        self.h.notify();
    }
    async fn close(&mut self, why: &str) {
        let _ = fs::remove_file(self.h.c.dir.join(CARD));
        if let Some((id, ..)) = self.card.take() {
            shut(&self.h, id, why).await;
        }
    }
    /// The card of the hub before this one leads nowhere.
    async fn close_left(&mut self) {
        let file = self.h.c.dir.join(CARD);
        if let Ok(v) = read_json(&file) {
            shut(&self.h, s(&v["id"]).into(), "").await;
        }
        let _ = fs::remove_file(file);
    }
    async fn say(&self, text: &str) {
        let _ = engine::post(&self.h, room::MAIN, text.into()).await;
    }
    fn begin_login(&mut self) -> Result<()> {
        let Some(program) = self.signed_out() else {
            return Ok(());
        };
        let command =
            helper(&self.h.c, &program)?.ok_or_else(|| anyhow!("no login for {program}"))?;
        let (send, codes) = mpsc::unbounded_channel();
        // Whatever ran before ends, because nobody can send it a code any more.
        self.login = Some((program, send.clone()));
        let care = self.h.care.clone();
        tokio::spawn(async move {
            let done = sign_in(command, care.clone(), codes).await;
            if done.as_ref().is_err_and(|e| e.to_string() == "replaced") {
                return;
            }
            care.tell(News::SignedIn(done.map_err(|e| e.to_string())));
        });
        Ok(())
    }
    async fn hear(&mut self, news: News) {
        match news {
            News::Fetched(Ok(())) => {
                self.close("").await;
                self.look().await;
                if self.h.care.troubles.borrow().is_empty() {
                    self.say("준비됐어요. 이제 대화할 수 있어요.").await;
                }
            }
            News::Fetched(Err(why)) => {
                self.all(Trouble::Broken(why.clone()));
                self.next = Some(Instant::now() + REST);
                self.ask(AGAIN, why, "다시 시도").await;
            }
            News::Waiting => {
                let troubles = self.h.care.troubles.borrow().clone();
                if troubles.values().any(|t| *t == Trouble::Preparing) {
                    self.say("처음 쓸 준비를 하고 있어요. 몇 분 걸리고, 끝나면 이어서 답할게요.")
                        .await;
                } else if let Some((_, cmd, body)) = self.card.take_if(|_| !troubles.is_empty()) {
                    // Below what was just written, where it is seen.
                    self.close_left().await;
                    self.post(cmd, body).await;
                }
            }
            News::Failed(program, trouble, asked) => {
                if asked {
                    self.close("").await;
                }
                match trouble {
                    Trouble::Full(why) => {
                        self.next = Some(Instant::now() + REST);
                        // The reason may name the time that is left, which is no news.
                        let shown = self.card.as_ref().is_some_and(|c| c.2["key"] == AGAIN);
                        if shown && !asked {
                            return;
                        }
                        let name = name(&program);
                        let text = format!(
                            "{name}에 연결된 구독의 사용 한도가 찼어요. 풀리면 이어서 할게요.\n\n이유: {why}"
                        );
                        self.ask(AGAIN, text, "지금 다시 시도").await;
                    }
                    _ => self.ask_login("로그인이 끝났어요.").await,
                }
            }
            News::Well(program) => {
                if matches!(self.h.care.trouble(&program), Some(Trouble::Full(_))) {
                    self.h.care.set(&program, None);
                }
                let limit = |(_, _, body): &(String, _, V)| body["key"] == AGAIN;
                if self.h.care.troubles.borrow().is_empty() && self.card.as_ref().is_some_and(limit)
                {
                    self.close("다시 할 수 있게 됐어요").await;
                }
            }
            News::Pressed(key) => {
                // The answer has closed it.
                self.card = None;
                if key == AGAIN {
                    return self.again().await;
                }
                if self.signed_out().is_none() {
                    return self.say("이미 로그인돼 있어요.").await;
                }
                if let Err(e) = self.begin_login() {
                    eprintln!("cannot start a login: {e}");
                    self.ask_login("로그인을 시작하지 못했어요.").await;
                }
            }
            News::Link(url) => {
                let body = json!({
                    "key":format!("{CODE}{}", uid()),
                    "title":format!("[로그인 페이지 열기]({url})\n\n로그인하면 코드가 나와요. 그 코드를 여기에 붙여 넣어 주세요."),
                    "fields":[{"name":"code","label":"인증 코드","secret":false}],
                });
                self.post("login", body).await;
            }
            News::Code(code) => {
                self.card = None;
                let sent = self
                    .login
                    .as_ref()
                    .is_some_and(|(_, to)| to.send(code).is_ok());
                if !sent {
                    self.ask_login("로그인 시간이 지났어요.").await;
                }
            }
            News::SignedIn(done) => {
                let Some((program, _)) = self.login.take() else {
                    return;
                };
                self.close("").await;
                if let Err(e) = done {
                    eprintln!("a login failed: {e}");
                    return self.ask_login("로그인이 되지 않았어요.").await;
                }
                self.h.care.set(&program, None);
                if self.signed_out().is_none() {
                    return self.say("로그인됐어요. 이제 대화할 수 있어요.").await;
                }
                self.say("하나 됐어요. 일하는 쪽도 같은 계정으로 한 번 더 로그인해 주세요.")
                    .await;
                if self.begin_login().is_err() {
                    self.ask_login("").await;
                }
            }
        }
    }
    /// The owner pressed the button, or it is time to try once more.
    async fn again(&mut self) {
        self.next = None;
        let troubles = self.h.care.troubles.borrow().clone();
        if troubles.values().any(|t| matches!(t, Trouble::Broken(_))) {
            return self.fetch();
        }
        for (program, trouble) in troubles {
            if matches!(trouble, Trouble::Full(_)) {
                self.h.care.set(&program, None);
            }
        }
        if self.signed_out().is_some() {
            self.look().await;
        }
    }
    async fn tick(&mut self) {
        if self.next.is_some_and(|at| Instant::now() >= at) {
            self.again().await;
        }
    }
}
async fn shut(h: &Hub, id: String, why: &str) {
    let why = why.to_owned();
    let done = h.run(move |st| {
        let row = st.one(
            "SELECT data FROM messages WHERE id=? AND room=?",
            [&id, room::MAIN],
        )?;
        let m: V = serde_json::from_str(s(&row["data"]))?;
        if flag(&m["closed"]) {
            return Ok(());
        }
        // The page to sign in at is of no more use.
        let old = match m["login"].is_null() {
            true => s(&m["text"]),
            false => "로그인",
        };
        let text = match why.is_empty() {
            true => old.to_owned(),
            false => format!("{old}\n\n_{why}_"),
        };
        let body = json!({"messageId":id,"text":text,"clear":true});
        st.command(true, room::MAIN, "edit", &body, vec![])?;
        Ok(())
    });
    let _ = done.await;
    h.notify();
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn the_words_of_a_failure_say_what_helps() {
        for (why, helps) in [
            (
                "Authentication required: Configure an API key or log in with an OAuth provider.",
                "SignedOut",
            ),
            ("401: Invalid bearer token", "SignedOut"),
            (
                "429: This request would exceed your account's rate limit.",
                "Full",
            ),
            ("You've hit your limit · resets 3am", "Full"),
            ("실행하던 프로그램이 도중에 꺼졌어요", "None"),
            ("overloaded_error", "None"),
        ] {
            let found = format!("{:?}", trouble(why)).replace("Some(", "");
            assert!(found.starts_with(helps), "{why}: {found}");
        }
    }
}
