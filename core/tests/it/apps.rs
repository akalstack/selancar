//! AI apps: the proof that their own tools are off, with the apps installed on this Mac, and what happens
//! when one misbehaves. None of these use a plan. The few that do are ignored unless asked for:
//! `cargo test --test it real_ -- --ignored --test-threads=1`

use crate::browser::*;
use crate::tool_server::chat;
use crate::world::*;
use selancar_ai::apps::get::{self, Source};
use selancar_ai::apps::{Launch, claude::Claude, probe, process};
use selancar_ai::backend::{Backend, Input, Work};
use selancar_ai::broker::Stop;
use selancar_ai::chat::*;
use selancar_ai::gate::{Choice, Mode};
use selancar_ai::httpd::{self, Outgoing};
use selancar_ai::store::ApiStyle;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

pub fn launch(name: &str, folder: &Path) -> Option<Launch> {
    let program = process::find_program(name);
    if program.is_none() {
        eprintln!("skipped: {name} is not installed");
    }
    Some(Launch { program: program?, login: None, key: None, folder: folder.to_owned() })
}

/// Says that a pretend program passed the check of its tools, with its login and with a key.
pub fn proven(folder: &Path, kind: AiKind, program: &Path) {
    let launch = Launch { program: program.to_owned(), login: None, key: None, folder: folder.to_owned() };
    let key = selancar_ai::apps::key::Key { text: "pretend".into(), service: "https://ai.test".into() };
    let with_key = launch.clone().with_key(key, folder.join("home")).unwrap();
    let checked = [launch, with_key].map(|l| probe::fingerprint(kind, &l).unwrap());
    std::fs::write(folder.join("ai/checked-apps.json"), serde_json::json!(checked).to_string()).unwrap();
}

async fn proof(kind: AiKind, name: &str) {
    let folder = tempfile::tempdir().unwrap();
    let empty = folder.path().join("empty");
    std::fs::create_dir(&empty).unwrap();
    let Some(launch) = launch(name, &empty) else { return };
    let offered = probe::offered_tools(kind, &launch).await.unwrap();
    println!("{name} offers its model: {offered:?}");
    probe::judge(kind, &offered).unwrap();
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn claude_code_offers_only_our_tools() {
    proof(AiKind::ClaudeCode, "claude").await;
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn codex_offers_only_our_tools() {
    proof(AiKind::Codex, "codex").await;
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn opencode_offers_only_our_tools() {
    proof(AiKind::OpenCode, "opencode").await;
}

/// Version 1.6.2 keeps `manage_task` and two tools for resources. Until one passes, it must not be used.
#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn antigravity_offers_only_our_tools_or_is_not_used() {
    let folder = tempfile::tempdir().unwrap();
    let Some(launch) = launch("agy", folder.path()) else { return };
    let offered = probe::offered_tools(AiKind::Antigravity, &launch).await.unwrap();
    println!("agy offers its model: {offered:?}");
    assert!(offered.iter().any(|t| t == "mcp_selancar_read_page"), "our tools do not come through one of its own");
    for own in ["run_command", "read_file", "write_file", "edit_file", "search_web", "call_mcp_tool", "invoke_subagent"] {
        assert!(!offered.iter().any(|t| t == own), "{own}");
    }
    let is_proven = probe::judge(AiKind::Antigravity, &offered).is_ok();
    let used = probe::prove(AiKind::Antigravity, &launch, &folder.path().join("cache")).await;
    assert_eq!(used.is_ok(), is_proven, "{used:?}");
}

/// Selancar gets it itself, so a test needs the maker's package: `SELANCAR_GROK_PACKAGE` says where the file lies.
#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn grok_build_offers_only_our_tools() {
    let Some(file) = std::env::var_os("SELANCAR_GROK_PACKAGE") else { return eprintln!("skipped: SELANCAR_GROK_PACKAGE is not set") };
    let sent = std::fs::read(file).unwrap();
    let send = move |_| {
        let sent = sent.clone();
        async move { Outgoing { status: 200, kind: "application/zip", body: sent, rest: None } }
    };
    let server = httpd::serve(|peer| peer.ip().is_loopback(), send).await.unwrap();
    let folder = tempfile::tempdir().unwrap();
    let package = get::package(AiKind::GrokBuild).unwrap();
    let source = Source { address: format!("http://127.0.0.1:{}/", server.port), ..package.source() };
    let program = get::get(package, folder.path(), &source, &Default::default()).await.unwrap();
    let mut left: Vec<_> = std::fs::read_dir(program.ancestors().nth(2).unwrap()).unwrap().map(|e| e.unwrap().file_name()).collect();
    left.sort();
    assert_eq!(left, ["bin", "node_modules"]);
    let launch = Launch { program, login: None, key: None, folder: folder.path().into() };
    let start = Instant::now();
    let offered = probe::offered_tools(AiKind::GrokBuild, &launch).await.unwrap();
    println!("Grok Build offers its model: {offered:?}, after {:?}", start.elapsed());
    probe::judge(AiKind::GrokBuild, &offered).unwrap();
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn muse_code_offers_only_our_tools() {
    proof(AiKind::Muse, "muse").await;
}

pub fn script(folder: &Path, text: &str) -> PathBuf {
    let path = folder.join("claude");
    std::fs::write(&path, format!("#!/bin/sh\n{text}\n")).unwrap();
    std::fs::set_permissions(&path, std::os::unix::fs::PermissionsExt::from_mode(0o755)).unwrap();
    path
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn an_app_that_cannot_be_checked_is_not_used() {
    let world = World::new(ApiStyle::OpenAi).await;
    let program = script(world.folder.path(), "exit 0");
    world.engine.core().use_program(AiKind::ClaudeCode, program);
    let info = world.engine.core().app(AiKind::ClaudeCode, None).await.unwrap();
    assert!(info.installed && !info.ready && info.problem.is_some(), "{info:?}");
    let chat = world.engine.new_chat(Some(AiChoice::app(AiKind::ClaudeCode)), None).await.unwrap();
    world.send(&chat, "Hi").await;
    assert!(matches!(world.ended(&chat).await, Ending::Failed { .. }));
}

/// Runs one answer of the Claude Code connection with a made-up program behind it.
/// `stop_at` is a file: once the program has written it, the person stops the answer.
async fn answer_of(text: &str, stop_at: Option<&str>) -> (Result<Ending, Problem>, tempfile::TempDir) {
    let folder = tempfile::tempdir().unwrap();
    let program = script(folder.path(), text);
    let chat = chat(folder.path(), Default::default(), Mode::Auto);
    let stop = Stop::default();
    let (_steer, steer) = tokio::sync::mpsc::unbounded_channel();
    let mut work = Work { chat, stop: stop.clone(), steer };
    let mut claude = Claude::new(Launch { program, login: None, key: None, folder: folder.path().to_owned() });
    let input = Input { text: "Hi".into(), files: vec![], system: String::new(), ai: AiChoice::app(AiKind::ClaudeCode) };
    if let Some(file) = stop_at.map(|name| folder.path().join(name)) {
        tokio::spawn(async move {
            while !std::fs::read_to_string(&file).is_ok_and(|text| text.ends_with('\n')) {
                tokio::time::sleep(Duration::from_millis(20)).await;
            }
            stop.stop();
        });
    }
    let ending = claude.answer(&input, &mut work).await;
    claude.close().await;
    (ending, folder)
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn an_app_that_ends_by_itself_is_an_error() {
    let (ending, _folder) = answer_of("read line; echo 'out of memory' >&2; exit 3", None).await;
    let problem = ending.unwrap_err();
    assert_eq!(problem.kind, ProblemKind::AppEnded);
    assert!(problem.text.contains("out of memory"), "{problem}");
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn an_app_with_a_foreign_tool_is_stopped() {
    let init = r#"read line; echo '{"type":"system","subtype":"init","tools":["Bash","mcp__selancar__read_page"],"mcp_servers":[{"name":"selancar","status":"connected"}]}'; sleep 20"#;
    let start = Instant::now();
    let (ending, _folder) = answer_of(init, None).await;
    assert_eq!(ending.unwrap_err().kind, ProblemKind::NotSafe);
    assert!(start.elapsed() < Duration::from_secs(10));
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_wrong_name_of_our_tool_goes_on_and_every_other_name_ends_it() {
    let calls = |name: &str| {
        let init = r#"{"type":"system","subtype":"init","tools":["mcp__selancar__read_page"],"mcp_servers":[{"name":"selancar","status":"connected"}]}"#;
        let call = format!(
            r#"{{"type":"stream_event","parent_tool_use_id":null,"event":{{"type":"content_block_start","content_block":{{"type":"tool_use","name":"{name}"}}}}}}"#
        );
        let end = r#"{"type":"result","subtype":"success","is_error":false,"result":"ok"}"#;
        format!("read line; echo '{init}'; echo '{call}'; echo '{end}'; sleep 20")
    };
    for slip in ["read_page", "mcp__selancar__open_the_page"] {
        assert_eq!(answer_of(&calls(slip), None).await.0, Ok(Ending::Done), "{slip}");
    }
    for foreign in ["Bash", "open_the_page", "mcp__other__read_page"] {
        assert_eq!(answer_of(&calls(foreign), None).await.0.unwrap_err().kind, ProblemKind::NotSafe, "{foreign}");
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn an_app_that_does_not_listen_is_ended_with_its_helpers() {
    let start = Instant::now();
    let (ending, folder) = answer_of("trap '' TERM INT; sleep 47.11 & echo $! > helper; while true; do sleep 1; done", Some("helper")).await;
    assert_eq!(ending, Ok(Ending::Stopped));
    assert!(start.elapsed() < Duration::from_secs(20), "{:?}", start.elapsed());
    let helper = std::fs::read_to_string(folder.path().join("helper")).unwrap();
    // A process that was ended stays in the list until macOS has cleared it away.
    let is_alive = || std::process::Command::new("/bin/kill").args(["-0", helper.trim()]).output().unwrap().status.success();
    crate::world::eventually("the end of the helper", async || !is_alive()).await;
}

// These use the person's plan, so they only run when asked for. Each is one tiny task.

async fn real(kind: AiKind, model: Option<&str>) {
    let world = World::new(ApiStyle::OpenAi).await;
    world.browser.add(
        "https://shop.test/red",
        page("Red shoes", vec![text("Red shoes cost 45 euros."), element(button(21, "Add to cart")), element(button(22, "Buy now"))]),
    );
    world.person_says(Some(Choice::DontAllow));
    let info = world.engine.core().app(kind, None).await.unwrap();
    println!(
        "{kind:?}: version {:?}, signed in {}, {} models, usage {:?}, problem {:?}",
        info.version,
        info.signed_in,
        info.models.len(),
        info.usage,
        info.problem
    );
    println!("models: {:?}", info.models.iter().map(|m| (&m.id, &m.efforts)).take(12).collect::<Vec<_>>());
    assert!(info.ready, "{info:?}");
    let mut ai = AiChoice::app(kind);
    ai.model = model.map(str::to_owned);
    let chat = world.engine.new_chat(Some(ai), None).await.unwrap();
    world.engine.share_tabs(chat.clone(), vec![world.browser.tab("s", "https://shop.test/red")]).await.unwrap();
    world.send(&chat, "Read the shared page, click \"Add to cart\" once, then tell me the price in one short sentence.").await;
    // Tidy up before any check can fail, so nothing stays behind in the app.
    let ending = world.ended(&chat).await;
    world.engine.core().shut_down().await;
    println!("{:#?}", world.read(&chat).await.messages.last().unwrap().parts);
    assert_eq!(ending, Ending::Done);
    assert_eq!(world.browser.log(), ["click Add to cart on shop.test"]);
    assert!(world.read(&chat).await.messages.last().unwrap().text().contains("45"));
}

/// Costs nothing, but starts the installed apps with the person's logins. Prints only the models.
#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
#[ignore = "asks the apps of this Mac for their lists"]
async fn real_lists() {
    let world = World::new(ApiStyle::OpenAi).await;
    for kind in [AiKind::ClaudeCode, AiKind::Codex, AiKind::OpenCode, AiKind::GrokBuild, AiKind::Antigravity, AiKind::Muse] {
        let info = world.engine.core().app(kind, None).await.unwrap();
        println!("{kind:?}, ready: {}", info.ready);
        for m in &info.models {
            println!(
                "  {} = {}{}{}, {:?}",
                m.id,
                m.name,
                if m.is_default { ", default" } else { "" },
                if m.is_older { ", older" } else { "" },
                m.default_effort
            );
        }
        assert!(info.models.is_empty() || info.models.iter().filter(|m| m.is_default).count() == 1);
        assert!(info.models.iter().all(|m| !m.name.contains("Default")));
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
#[ignore = "uses the person's Claude plan"]
async fn real_claude_code() {
    real(AiKind::ClaudeCode, Some("haiku")).await;
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
#[ignore = "uses the person's ChatGPT plan"]
async fn real_codex() {
    real(AiKind::Codex, std::env::var("SELANCAR_CODEX_MODEL").ok().as_deref()).await;
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
#[ignore = "uses OpenCode's provider"]
async fn real_opencode() {
    real(AiKind::OpenCode, std::env::var("SELANCAR_OPENCODE_MODEL").ok().as_deref()).await;
}

/// A Claude Code that writes down how it was started, and offers these models.
fn offering(folder: &Path, default: &str, models: &[&str]) {
    let entries: Vec<_> = models.iter().map(|m| serde_json::json!({"value": m, "resolvedModel": format!("claude-{m}-9"), "displayName": m})).collect();
    let mut list = vec![serde_json::json!({"value": "default", "resolvedModel": format!("claude-{default}-9"), "displayName": "Default (recommended)"})];
    list.extend(entries);
    let answer = serde_json::json!({"type": "control_response", "response": {"request_id": "about", "response": {"account": {"subscriptionType": "pro"}, "models": list}}});
    std::fs::write(folder.join("offer.json"), format!("{answer}\n")).unwrap();
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn the_default_of_the_login_is_what_is_sent() {
    let world = World::new(ApiStyle::OpenAi).await;
    let folder = world.folder.path().to_owned();
    // It answers questions about itself, and then every message with one word.
    let program = script(
        &folder,
        &format!(
            r#"[ "$1" = --version ] && {{ echo 9.9.9; exit; }}
last=; for word in "$@"; do [ "$last" = --model ] && echo "$word" >> '{0}/sent'; last=$word; done
while read -r line; do case "$line" in
*'"initialize"'*) cat "$CLAUDE_CONFIG_DIR/offer.json" 2>/dev/null || cat '{0}/offer.json' ;;
*get_usage*) echo '{{"type":"control_response","response":{{"request_id":"usage","response":{{}}}}}}' ;;
*'"type":"user"'*) printf "%s\n" "$line"; echo '{{"type":"result","subtype":"success","is_error":false,"result":"ok"}}' ;;
esac; done"#,
            folder.display()
        ),
    );
    let sent = || std::fs::read_to_string(folder.join("sent")).unwrap_or_default().lines().last().unwrap_or_default().to_owned();
    let core = world.engine.core();
    core.use_program(AiKind::ClaudeCode, program.clone());
    // The proof itself has its own tests above.
    proven(&folder, AiKind::ClaudeCode, &program);

    offering(&folder, "sonnet", &["opus", "sonnet"]);
    let chat = world.engine.new_chat(Some(AiChoice::app(AiKind::ClaudeCode)), None).await.unwrap();
    world.send(&chat, "Hi").await;
    world.ended(&chat).await;
    assert_eq!(sent(), "sonnet");
    let read = world.read(&chat).await;
    assert_eq!(read.messages[1].ai.as_ref().unwrap().model.as_deref(), Some("sonnet"), "the answer keeps its name");
    assert_eq!(read.ai.model, None, "nobody picked it");

    // Another plan, another default: who never picked follows.
    offering(&folder, "opus", &["opus", "sonnet"]);
    let info = core.app(AiKind::ClaudeCode, None).await.unwrap();
    assert_eq!(info.models.iter().map(|m| (m.id.as_str(), m.is_default)).collect::<Vec<_>>(), [("opus", true), ("sonnet", false)]);
    world.send(&chat, "And now?").await;
    world.ended(&chat).await;
    assert_eq!(sent(), "opus");

    // An old "default" is not a pick, and a picked one stays.
    for (saved, answers) in [("default", "opus"), ("sonnet", "sonnet")] {
        let ai = AiChoice { model: Some(saved.into()), ..AiChoice::app(AiKind::ClaudeCode) };
        let chat = world.engine.new_chat(Some(ai), None).await.unwrap();
        world.send(&chat, "Hi").await;
        world.ended(&chat).await;
        assert_eq!(sent(), answers, "saved as {saved}");
    }

    // Another login has a plan of its own.
    let other = folder.join("other");
    std::fs::create_dir(&other).unwrap();
    offering(&other, "sonnet", &["opus", "sonnet"]);
    let login = core.add_login(AiKind::ClaudeCode, "Work".into(), other.to_str().unwrap().into()).await.unwrap();
    for (connection, answers) in [(Some(login.id), "sonnet"), (None, "opus")] {
        let chat = world.engine.new_chat(Some(AiChoice { connection, ..AiChoice::app(AiKind::ClaudeCode) }), None).await.unwrap();
        world.send(&chat, "Hi").await;
        world.ended(&chat).await;
        assert_eq!(sent(), answers);
    }

    // One that is gone is said once, and then the default answers.
    let gone = AiChoice { model: Some("haiku".into()), ..AiChoice::app(AiKind::ClaudeCode) };
    let chat = world.engine.new_chat(Some(gone), None).await.unwrap();
    for _ in 0..2 {
        world.send(&chat, "Hi").await;
        world.ended(&chat).await;
        assert_eq!(sent(), "opus");
    }
    let read = world.read(&chat).await;
    let said = read.messages.iter().flat_map(|m| &m.parts).filter(|p| matches!(p, MessagePart::Notice { notice: Notice::ModelGone { .. } })).count();
    assert_eq!((said, read.ai.model), (1, None));
}
