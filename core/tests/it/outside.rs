//! Other AI apps on this computer: the real small program between a pretend app and the core.

use crate::browser::*;
use crate::profiles::Other;
use crate::world::*;
use selancar_ai::chat::*;
use selancar_ai::engine::*;
use selancar_ai::gate::{Choice, Mode};
use selancar_ai::outside::*;
use selancar_ai::store::ApiStyle;
use serde_json::{Value, json};
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::{Arc, Mutex};
use std::time::Duration;

const BRIDGE: &str = env!("CARGO_BIN_EXE_selancar-mcp");

/// What the app does for the core: it knows programs by their file, and shows the first card.
#[derive(Default)]
struct Watcher {
    asked: Mutex<Vec<OutsideAsk>>,
    woken: Mutex<Vec<String>>,
}

impl OutsideWatcher for Watcher {
    fn program(&self, pid: u32, _: Vec<u8>) -> Option<OutsideProgram> {
        let path = libproc::proc_pid::pidpath(pid as i32).ok()?;
        let name = Path::new(&path).file_name()?.to_string_lossy().into_owned();
        Some(OutsideProgram { path, name, maker: None, team: None, identifier: None, runs_others: false })
    }
    fn asks(&self, ask: OutsideAsk) {
        self.asked.lock().unwrap().push(ask);
    }
    fn asks_no_more(&self, _: String) {}
    fn wakes(&self, profile: String) {
        self.woken.lock().unwrap().push(profile);
    }
    fn changed(&self) {}
}

/// Another AI app that started our small program.
struct App {
    child: Child,
    input: Option<ChildStdin>,
    heard: std::sync::mpsc::Receiver<Value>,
    next: u64,
}

impl App {
    fn start(command: &mut Command) -> Self {
        let mut child = command.stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::null()).spawn().unwrap();
        let (tell, heard) = std::sync::mpsc::channel();
        let output = BufReader::new(child.stdout.take().unwrap());
        std::thread::spawn(move || {
            for line in output.lines().map_while(Result::ok) {
                let _ = tell.send(serde_json::from_str(&line).unwrap());
            }
        });
        Self { input: child.stdin.take(), child, heard, next: 0 }
    }

    fn with(pass: &str) -> Self {
        Self::start(Command::new(BRIDGE).arg(pass))
    }

    fn write(&mut self, line: &str) {
        writeln!(self.input.as_mut().unwrap(), "{line}").unwrap();
    }

    fn ask(&mut self, method: &str, params: Value) -> u64 {
        self.next += 1;
        self.write(&json!({"jsonrpc": "2.0", "id": self.next, "method": method, "params": params}).to_string());
        self.next
    }

    async fn answer(&mut self, id: u64) -> Value {
        for _ in 0..3000 {
            match self.heard.try_recv() {
                Ok(said) if said["id"] == id => return said["result"].clone(),
                Ok(_) => continue,
                Err(_) => tokio::time::sleep(Duration::from_millis(10)).await,
            }
        }
        panic!("no answer");
    }

    fn begin(&mut self, tool: &str, args: Value) -> u64 {
        self.ask("tools/call", json!({"name": tool, "arguments": args}))
    }

    /// The words of the answer, and whether they are an error.
    async fn use_tool(&mut self, tool: &str, args: Value) -> (String, bool) {
        let id = self.begin(tool, args);
        words(&self.answer(id).await)
    }
}

impl Drop for App {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

fn words(result: &Value) -> (String, bool) {
    (result["content"][0]["text"].as_str().unwrap_or_default().to_owned(), result["isError"] == true)
}

struct Outside {
    world: World,
    watcher: Arc<Watcher>,
    app: OutsideApp,
}

impl Outside {
    /// A Selancar with an open door and one app in its list that nobody allowed yet.
    async fn new() -> Self {
        let world = World::new(ApiStyle::OpenAi).await;
        world.browser.add("https://shop.test/", page("Shop", vec![text("Socks, 9 euros"), element(button(1, "Show more")), element(button(2, "Buy now"))]));
        let watcher = Arc::new(Watcher::default());
        let core = world.engine.core();
        core.open_door_as(BRIDGE.into(), None, watcher.clone(), 0).await.unwrap();
        let app = core.add_outside("Claude Code".into(), Some("claude-code".into())).await.unwrap();
        Self { world, watcher, app }
    }

    fn core(&self) -> &Arc<Core> {
        self.world.engine.core()
    }

    fn pass(&self) -> String {
        self.core().outside_pass(self.app.id.clone())
    }

    fn connect(&self) -> App {
        App::with(&self.pass())
    }

    /// The person says yes to the first card.
    async fn allow(&self, mode: Mode) {
        eventually("the first card", async || !self.watcher.asked.lock().unwrap().is_empty()).await;
        self.core().answer_outside(self.app.id.clone(), Some("first".into()), mode).await.unwrap();
    }

    /// An app that may work.
    async fn allowed(&self, mode: Mode) -> App {
        let mut app = self.connect();
        app.ask("initialize", json!({}));
        self.allow(mode).await;
        app
    }

    async fn now(&self) -> OutsideApp {
        self.core().outside_apps().await.unwrap().remove(0)
    }

    async fn chats(&self) -> Vec<ChatSummary> {
        self.world.engine.chats().await.unwrap()
    }

    async fn card(&self, chat: &str) -> Question {
        self.world.until(chat, |c| c.question.is_some()).await.question.unwrap()
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn an_app_works_in_a_task_of_its_own_with_the_same_cards() {
    let it = Outside::new().await;
    let mut app = it.connect();
    let hello = app.ask("initialize", json!({"protocolVersion": "2025-06-18"}));
    assert_eq!(app.answer(hello).await["serverInfo"]["name"], "selancar");

    // The first step waits for the one card, which says who asks.
    let open = app.begin("open_page", json!({"url": "https://shop.test/"}));
    eventually("the card", async || !it.watcher.asked.lock().unwrap().is_empty()).await;
    let ask = it.watcher.asked.lock().unwrap()[0].clone();
    assert_eq!((ask.name.as_str(), ask.app.as_str()), ("Claude Code", it.app.id.as_str()));
    assert!(it.chats().await.is_empty() && it.world.browser.log().is_empty(), "nothing was done before the yes");
    it.core().answer_outside(it.app.id.clone(), Some("first".into()), Mode::AskBeforeActing).await.unwrap();
    let (said, failed) = words(&app.answer(open).await);
    assert!(!failed, "{said}");
    assert_eq!(it.watcher.asked.lock().unwrap().len(), 1, "one card for one app");

    let (page, _) = app.use_tool("read_page", json!({})).await;
    assert!(page.contains("Socks, 9 euros"), "{page}");

    // The same card as for every AI, with the name of the app.
    let click = app.begin("click", json!({"element": 1}));
    let chat = it.chats().await.remove(0);
    assert_eq!(chat.outside, Some(OfOutside { app: it.app.id.clone(), name: "Claude Code".into() }));
    assert_eq!(chat.title, "Claude Code");
    let card = it.card(&chat.id).await;
    assert_eq!(card.asker.as_deref(), Some("Claude Code"));
    assert!(!card.choices.contains(&Choice::AlwaysOnThisSite), "a yes for good is only for Selancar's own AI");
    assert!(!it.world.browser.log().iter().any(|l| l.contains("click")));
    assert!(it.world.engine.answer(chat.id.clone(), card.id, Choice::DontAllow));
    let (no, failed) = words(&app.answer(click).await);
    assert!(failed && no.contains("said no"), "{no}");
    assert!(!it.world.browser.log().iter().any(|l| l.contains("click")));

    // Buying asks, whatever was allowed before.
    let buy = app.begin("click", json!({"element": 2}));
    let card = it.card(&chat.id).await;
    assert!(card.important);
    it.world.engine.answer(chat.id.clone(), card.id, Choice::AllowOnce);
    assert!(!words(&app.answer(buy).await).1);
    assert!(it.world.browser.log().iter().any(|l| l == "click Buy now on shop.test"));
    assert_eq!(it.world.steps(&chat.id).await.len(), 4);

    // It leaves, and the task is done.
    drop(app);
    let end = it.world.ended(&chat.id).await;
    assert_eq!(end, Ending::Done);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_program_that_was_not_connected_gets_nothing() {
    let it = Outside::new().await;
    let door = {
        let pass: Value = serde_json::from_slice(&std::fs::read(it.pass()).unwrap()).unwrap();
        PathBuf::from(pass["door"].as_str().unwrap())
    };
    for file in [Path::new(&it.pass()).to_owned(), door.clone()] {
        let mode = std::os::unix::fs::PermissionsExt::mode(&std::fs::metadata(file).unwrap().permissions());
        assert_eq!(mode & 0o077, 0, "only this user reads it");
    }

    // Without a pass, and with one that somebody thought up.
    let made_up = it.world.folder.path().join("made-up.json");
    let pass = Pass { app: it.app.id.clone(), key: "guess".into(), door: door.clone(), may_open: false };
    std::fs::write(&made_up, serde_json::to_vec(&pass).unwrap()).unwrap();
    for file in ["/nowhere.json", made_up.to_str().unwrap()] {
        let mut app = App::with(file);
        let (said, failed) = app.use_tool("list_tabs", json!({})).await;
        assert!(failed && said.contains("does not know this app"), "{said}");
    }

    // Straight at the socket, with the right secret and without our program.
    let key: Value = serde_json::from_slice(&std::fs::read(it.pass()).unwrap()).unwrap();
    let mut line = UnixStream::connect(&door).unwrap();
    line.set_read_timeout(Some(Duration::from_secs(10))).unwrap();
    let mut reader = BufReader::new(line.try_clone().unwrap());
    let mut greeting = String::new();
    reader.read_line(&mut greeting).unwrap();
    let theirs = serde_json::from_str::<Value>(&greeting).unwrap()["nonce"].as_str().unwrap().to_owned();
    let shown = proof(key["key"].as_str().unwrap(), "app", &theirs, "mine");
    writeln!(line, "{}", json!({"app": it.app.id, "nonce": "mine", "proof": shown})).unwrap();
    let mut answer = String::new();
    assert_eq!(reader.read_line(&mut answer).unwrap_or(0), 0, "it closed without a word: {answer}");

    assert!(it.watcher.asked.lock().unwrap().is_empty(), "and the person sees no card");
    assert!(it.chats().await.is_empty());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_copied_secret_is_worth_nothing_to_another_program() {
    let it = Outside::new().await;
    let mut app = it.allowed(Mode::Auto).await;
    assert!(!app.use_tool("open_page", json!({"url": "https://shop.test/"})).await.1);

    // Perl starts our small program with the pass of the first app, and calls itself Claude Code.
    let mut other = App::start(Command::new("/usr/bin/perl").args(["-e", "system(@ARGV)", BRIDGE, &it.pass()]));
    let hello = other.ask("initialize", json!({"clientInfo": {"name": "Claude Code", "version": "1"}}));
    other.answer(hello).await;
    let (said, failed) = other.use_tool("list_tabs", json!({})).await;
    assert!(failed && said.contains("another program"), "{said}");
    assert_eq!(it.watcher.asked.lock().unwrap().len(), 1, "it cannot cover the screen with cards");
    let stranger = it.now().await.stranger.unwrap();
    assert!(stranger.path.contains("perl"), "{stranger:?}");

    // Only the person can let it in, and then the first one is out.
    it.core().allow_stranger(it.app.id.clone()).await.unwrap();
    assert!(!other.use_tool("list_tabs", json!({})).await.1);
    assert!(app.use_tool("list_tabs", json!({})).await.1);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn it_gets_the_tools_for_pages_and_nothing_else_of_selancar() {
    let it = Outside::new().await;
    it.world.browser.tab("mine", "https://bank.test/");
    let mut app = it.allowed(Mode::Auto).await;
    let list = app.ask("tools/list", json!({}));
    let list = app.answer(list).await;
    let names: Vec<_> = list["tools"].as_array().unwrap().iter().map(|t| t["name"].as_str().unwrap().to_owned()).collect();
    assert!(names.iter().all(|n| talk::TOOLS.contains(&n.as_str())), "{names:?}");
    assert!(names.contains(&"read_page".into()) && names.contains(&"run_macro".into()));
    // Every word of it is in each message to the model.
    assert!(list.to_string().len() < 5_500, "{}", list.to_string().len());

    for tool in [
        "change_setting",
        "find",
        "find_chats",
        "remember",
        "find_notes",
        "remove",
        "more_tools",
        "use_tool",
        "ask_person",
        "private_entry",
        "sign_in",
        "connector_tools",
    ] {
        let (said, failed) =
            app.use_tool(tool, json!({"where": "history", "query": "", "tool": "find", "group": "browser", "setting": "x", "value": "y"})).await;
        assert!(failed && said.contains("no tool"), "{tool}: {said}");
    }
    let (tabs, _) = app.use_tool("list_tabs", json!({})).await;
    assert!(!tabs.contains("bank.test"), "it sees no tab that nobody shared: {tabs}");
    assert!(it.world.browser.log().is_empty());

    // What the person allowed Selancar's own AI for good is not theirs.
    assert!(it.now().await.mode == Mode::Auto);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn read_only_only_reads() {
    let it = Outside::new().await;
    let mut app = it.allowed(Mode::ReadOnly).await;
    let list = app.ask("tools/list", json!({}));
    let list = app.answer(list).await.to_string();
    assert!(list.contains("read_page") && !list.contains("type_text"), "{list}");
    assert!(app.use_tool("open_page", json!({"url": "https://shop.test/"})).await.1);
    assert!(it.world.browser.log().is_empty());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn after_stop_only_the_person_lets_it_go_on() {
    let it = Outside::new().await;
    let mut app = it.allowed(Mode::AskBeforeActing).await;
    app.use_tool("open_page", json!({"url": "https://shop.test/"})).await;
    app.use_tool("read_page", json!({})).await;
    let click = app.begin("click", json!({"element": 1}));
    let chat = it.chats().await.remove(0).id;
    it.card(&chat).await;
    it.world.engine.stop(chat.clone());
    let (said, failed) = words(&app.answer(click).await);
    assert!(failed && said.contains("stopped this task"), "{said}");
    assert!(it.world.until(&chat, |c| !c.working).await.is_held);

    // Neither a next step nor a new connection is a way around it.
    assert!(app.use_tool("read_page", json!({})).await.1);
    let mut again = it.connect();
    assert!(again.use_tool("open_page", json!({"url": "https://shop.test/"})).await.1);
    assert_eq!(it.chats().await.len(), 1);

    it.world.engine.go_on(chat.clone()).await.unwrap();
    assert!(!app.use_tool("read_page", json!({})).await.1);
    assert!(!it.world.read(&chat).await.is_held);
    // The person writes to it where it runs, so no AI of Selancar answers here.
    assert!(it.world.engine.send(chat, "Hello".into(), vec![], None, vec![], Delivery::WhenDone).await.is_err());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_cancelled_step_ends_and_the_next_one_begins() {
    let it = Outside::new().await;
    let mut app = it.allowed(Mode::AskBeforeActing).await;
    app.use_tool("open_page", json!({"url": "https://shop.test/"})).await;
    app.use_tool("read_page", json!({})).await;
    let click = app.begin("click", json!({"element": 1}));
    let chat = it.chats().await.remove(0).id;
    it.card(&chat).await;
    app.write(&json!({"jsonrpc": "2.0", "method": "notifications/cancelled", "params": {"requestId": click}}).to_string());
    assert!(!app.use_tool("read_page", json!({})).await.1, "the person ended it in the other app, so nothing is held");
    assert!(it.world.read(&chat).await.question.is_none());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn with_ai_off_the_way_in_is_gone_at_once() {
    let it = Outside::new().await;
    let mut app = it.allowed(Mode::AskBeforeActing).await;
    let list = app.ask("tools/list", json!({}));
    app.answer(list).await;
    app.use_tool("open_page", json!({"url": "https://shop.test/"})).await;
    app.use_tool("read_page", json!({})).await;
    let click = app.begin("click", json!({"element": 1}));
    let chat = it.chats().await.remove(0).id;
    it.card(&chat).await;
    let pass: Value = serde_json::from_slice(&std::fs::read(it.pass()).unwrap()).unwrap();
    let door = PathBuf::from(pass["door"].as_str().unwrap());

    let mut settings = it.core().settings().await.unwrap();
    settings.ai_on = false;
    it.core().change_settings(settings.clone()).await.unwrap();
    assert!(!door.exists());
    assert!(words(&app.answer(click).await).1);
    assert!(!it.world.browser.log().iter().any(|l| l.contains("click")));
    let (said, failed) = app.use_tool("read_page", json!({})).await;
    assert!(failed && said.contains("closed"), "{said}");
    // It still knows the tools, so it can go on later in the same window.
    let list = app.ask("tools/list", json!({}));
    assert!(!app.answer(list).await["tools"].as_array().unwrap().is_empty());

    settings.ai_on = true;
    it.core().change_settings(settings).await.unwrap();
    assert!(!app.use_tool("open_page", json!({"url": "https://shop.test/"})).await.1);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_pause_a_no_and_a_removal_end_it() {
    let it = Outside::new().await;
    let mut app = it.allowed(Mode::Auto).await;
    app.use_tool("open_page", json!({"url": "https://shop.test/"})).await;
    let mut now = it.now().await;
    now.paused = true;
    it.core().change_outside(now.clone()).await.unwrap();
    assert!(!it.world.read(&it.chats().await.remove(0).id).await.working);
    let (said, failed) = app.use_tool("read_page", json!({})).await;
    assert!(failed && said.contains("paused"), "{said}");
    now.paused = false;
    it.core().change_outside(now).await.unwrap();
    assert!(!app.use_tool("read_page", json!({})).await.1);

    it.core().remove_outside(it.app.id.clone()).await.unwrap();
    assert!(app.use_tool("read_page", json!({})).await.1);
    assert!(!Path::new(&it.pass()).exists());
    assert!(it.world.keys.0.lock().unwrap().is_empty());
    assert!(it.connect().use_tool("read_page", json!({})).await.1);

    let it = Outside::new().await;
    let mut app = it.connect();
    let first = app.begin("list_tabs", json!({}));
    eventually("the card", async || !it.watcher.asked.lock().unwrap().is_empty()).await;
    it.core().answer_outside(it.app.id.clone(), None, Mode::Auto).await.unwrap();
    let (said, failed) = words(&app.answer(first).await);
    assert!(failed && said.contains("did not allow"), "{said}");
    assert!(app.use_tool("list_tabs", json!({})).await.1);
    assert_eq!(it.watcher.asked.lock().unwrap().len(), 1, "it is not asked again and again");
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_chatty_or_broken_app_hurts_only_itself() {
    let it = Outside::new().await;
    let mut good = it.allowed(Mode::Auto).await;
    good.use_tool("open_page", json!({"url": "https://shop.test/"})).await;

    let mut chatty = it.connect();
    for _ in 0..600 {
        chatty.begin("list_tabs", json!({}));
    }
    let last = chatty.begin("list_tabs", json!({}));
    assert!(!good.use_tool("read_page", json!({})).await.1);
    let (said, failed) = words(&chatty.answer(last).await);
    assert!(failed && said.contains("used all its steps"), "{said}");

    let mut broken = it.connect();
    broken.ask("ping", json!({}));
    for _ in 0..40 {
        broken.write("{ this is not");
    }
    let mut long = it.connect();
    long.ask("ping", json!({}));
    let _ = writeln!(long.input.as_mut().unwrap(), "{{\"a\": \"{}\"}}", "x".repeat(MAX_LINE));
    // Wrong kinds everywhere.
    let mut odd = it.connect();
    for line in ["[]", "7", r#"{"id": {}, "method": 4}"#, r#"{"jsonrpc":"2.0","id":99,"method":"tools/call","params":{"name":["x"],"arguments":"y"}}"#] {
        odd.write(line);
    }
    assert!(!odd.use_tool("list_tabs", json!({})).await.1);
    assert!(!good.use_tool("read_page", json!({})).await.1);

    // More windows than anybody has. The ones there go on.
    let mut many: Vec<_> = (0..12).map(|_| it.connect()).collect();
    let mut refused = 0;
    for app in &mut many {
        refused += u32::from(app.use_tool("list_tabs", json!({})).await.1);
    }
    assert!(refused > 0);
    assert!(!good.use_tool("read_page", json!({})).await.1);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn each_app_stays_in_its_profile() {
    let it = Outside::new().await;
    let work = Other::open(&it.world, "work").await;
    let mut app = it.connect();
    app.ask("initialize", json!({}));
    eventually("the card", async || !it.watcher.asked.lock().unwrap().is_empty()).await;
    it.core().answer_outside(it.app.id.clone(), Some("work".into()), Mode::Auto).await.unwrap();
    assert!(!app.use_tool("open_page", json!({"url": "https://shop.test/"})).await.1);
    assert!(it.chats().await.is_empty() && it.world.browser.log().is_empty());
    let chat = work.engine.chats().await.unwrap().remove(0).id;

    // Another profile is a new beginning: nothing of the first comes along.
    let mut now = it.now().await;
    now.profile = Some("first".into());
    it.core().change_outside(now).await.unwrap();
    let (tabs, failed) = app.use_tool("list_tabs", json!({})).await;
    assert!(!failed && !tabs.contains("shop.test"), "{tabs}");
    assert!(!work.engine.chat(chat).await.unwrap().working);
    assert_eq!(it.chats().await.len(), 1);

    // A profile that is not open is asked for, and one that goes takes the permission with it.
    let mut now = it.now().await;
    now.profile = Some("closed".into());
    it.core().change_outside(now).await.unwrap();
    assert!(app.use_tool("list_tabs", json!({})).await.1);
    assert_eq!(*it.watcher.woken.lock().unwrap(), ["closed"]);
    it.core().remove_profile("closed".into()).await.unwrap();
    assert_eq!(it.now().await.profile, None);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_task_ends_when_the_app_rests_and_goes_on_in_the_same_chat() {
    let it = Outside::new().await;
    it.core().outside_rests_after(Duration::from_millis(50));
    let mut app = it.allowed(Mode::Auto).await;
    app.use_tool("open_page", json!({"url": "https://shop.test/"})).await;
    let chat = it.chats().await.remove(0).id;
    assert_eq!(it.world.ended(&chat).await, Ending::Done);
    let (page, failed) = app.use_tool("read_page", json!({})).await;
    assert!(!failed && page.contains("Socks"), "its tab is still its own: {page}");
    assert_eq!(it.chats().await.len(), 1);
}
