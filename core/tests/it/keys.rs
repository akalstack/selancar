//! Each AI app with its login, with a key of the person, or off. The services and the programs are pretend ones.

use crate::apps::{proven, script};
use crate::world::World;
use selancar_ai::apps::probe;
use selancar_ai::chat::*;
use selancar_ai::engine::{EngineError, SignInPage, sign_in_command, starts_sign_in, takes_key};
use selancar_ai::httpd::{self, Outgoing, Received, Server};
use selancar_ai::store::{ApiStyle, AppWay};
use serde_json::json;
use std::path::PathBuf;
use std::sync::Arc;

pub const KEY: &str = "pretend-key-of-nobody-4711";

/// Codex opens the browser itself.
struct NoPage;

impl SignInPage for NoPage {
    fn show(&self, _: String) {
        panic!("no page is ours to open");
    }
}

/// Knows one key and says which models it may use.
pub async fn service(models: &'static [&'static str]) -> Server {
    httpd::serve(
        |peer| peer.ip().is_loopback(),
        move |request: Received| async move {
            let sent = request.headers.get("x-api-key").or(request.headers.get("authorization")).and_then(|h| h.to_str().ok()).unwrap_or_default().to_owned();
            if sent.trim_start_matches("Bearer ") != KEY {
                return Outgoing::status(401);
            }
            Outgoing::json(&json!({"data": models.iter().map(|m| json!({"id": m})).collect::<Vec<_>>()}))
        },
    )
    .await
    .unwrap()
}

/// A Claude Code that writes down with what it was started, and answers every message with one word.
async fn pretend_claude() -> (World, PathBuf, Server) {
    let world = World::new(ApiStyle::OpenAi).await;
    let folder = world.folder.path().to_owned();
    let offer = json!({"type": "control_response", "response": {"request_id": "about", "response": {"account": {"apiKeySource": "somewhere"}, "models": [
        {"value": "default", "resolvedModel": "claude-opus-9", "displayName": "Default"},
        {"value": "opus", "resolvedModel": "claude-opus-9", "displayName": "Opus 9"},
        {"value": "sonnet", "resolvedModel": "claude-sonnet-9", "displayName": "Sonnet 9"}]}}});
    let usage = json!({"type": "control_response", "response": {"request_id": "usage", "response": {"rate_limits": {"five_hour": {"utilization": 100.0, "resetsAt": 5}}}}});
    std::fs::write(folder.join("offer.json"), format!("{offer}\n")).unwrap();
    std::fs::write(folder.join("usage.json"), format!("{usage}\n")).unwrap();
    let program = script(
        &folder,
        &format!(
            r#"echo "$1" >> '{0}/started'
[ "$1" = --version ] && {{ echo 9.9.9; exit; }}
echo "$@" >> '{0}/arguments'
while read -r line; do case "$line" in
*'"initialize"'*) cat '{0}/offer.json' ;;
*get_usage*) cat '{0}/usage.json' ;;
*'"type":"user"'*) echo "$ANTHROPIC_API_KEY|$CLAUDE_CONFIG_DIR" >> '{0}/sent'; printf "%s\n" "$line"; echo '{{"type":"result","subtype":"success","is_error":false,"result":"ok"}}' ;;
esac; done"#,
            folder.display()
        ),
    );
    let core = world.engine.core();
    core.use_program(AiKind::ClaudeCode, program.clone());
    let service = service(&["claude-sonnet-9", "claude-opus-8"]).await;
    core.use_service(AiKind::ClaudeCode, format!("http://127.0.0.1:{}", service.port));
    proven(&folder, AiKind::ClaudeCode, &program);
    (world, folder, service)
}

fn lines(file: PathBuf) -> Vec<String> {
    std::fs::read_to_string(file).unwrap_or_default().lines().map(str::to_owned).collect()
}

async fn say(world: &World, chat: &str) -> Ending {
    world.send(chat, "Hi").await;
    world.ended(chat).await
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_key_is_used_from_the_next_message_on_and_the_login_stays_out() {
    let (world, folder, _service) = pretend_claude().await;
    let core = world.engine.core();
    let sent = || lines(folder.join("sent")).pop().unwrap();
    let chat = world.engine.new_chat(Some(AiChoice::app(AiKind::ClaudeCode)), None).await.unwrap();
    assert_eq!(say(&world, &chat).await, Ending::Done);
    assert!(sent().starts_with('|'), "without a choice it is the login: {}", sent());
    assert_eq!(core.app(AiKind::ClaudeCode, None).await.unwrap().models[0].id, "opus");

    core.set_app_key(AiKind::ClaudeCode, format!("  {KEY}\n")).await.unwrap();
    assert_eq!(say(&world, &chat).await, Ending::Done);
    let home = folder.join("ai/with-key/claude");
    assert_eq!(sent(), format!("{KEY}|{}", home.display()));

    let info = core.app(AiKind::ClaudeCode, None).await.unwrap();
    assert!(info.ready, "{:?}", info.problem);
    assert_eq!(info.models.iter().map(|m| m.id.as_str()).collect::<Vec<_>>(), ["sonnet"], "only what the key may use");
    assert_eq!(info.usage, None, "a key has no plan");

    core.set_app_way(AiKind::ClaudeCode, AppWay::SignIn).await.unwrap();
    assert_eq!(say(&world, &chat).await, Ending::Done);
    assert!(sent().starts_with('|'));
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_key_is_only_in_the_key_storage() {
    let (world, folder, _service) = pretend_claude().await;
    let core = world.engine.core();
    core.set_app_key(AiKind::ClaudeCode, KEY.into()).await.unwrap();
    let chat = world.engine.new_chat(Some(AiChoice::app(AiKind::ClaudeCode)), None).await.unwrap();
    say(&world, &chat).await;
    let of = |kind| async move { core.app_uses().await.unwrap().into_iter().find(|a| a.kind == kind).unwrap() };
    assert_eq!(of(AiKind::ClaudeCode).await.key_end.as_deref(), Some("4711"));
    assert!(!lines(folder.join("arguments")).concat().contains(KEY), "everybody can read the arguments of a program");
    let found = std::process::Command::new("/usr/bin/grep").args(["-rl", KEY]).arg(folder.join("ai")).output().unwrap();
    assert_eq!(String::from_utf8_lossy(&found.stdout), "");

    core.remove_app_key(AiKind::ClaudeCode).await.unwrap();
    let after = of(AiKind::ClaudeCode).await;
    assert_eq!((after.way, after.key_end), (AppWay::SignIn, None));
    assert!(!world.keys.0.lock().unwrap().values().any(|k| k == KEY));
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_wrong_key_is_not_kept_and_changes_nothing() {
    let (world, _folder, _service) = pretend_claude().await;
    let core = world.engine.core();
    for wrong in ["pretend-key-that-is-wrong", "", "two words"] {
        let Err(EngineError::Problem { problem }) = core.set_app_key(AiKind::ClaudeCode, wrong.into()).await else { panic!("“{wrong}” was taken") };
        assert_eq!(problem.kind, ProblemKind::KeyRefused);
    }
    assert!(core.set_app_way(AiKind::ClaudeCode, AppWay::Key).await.is_err(), "there is no key");
    assert_eq!(core.app_uses().await.unwrap()[0].way, AppWay::SignIn);
    assert!(world.keys.0.lock().unwrap().is_empty());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_key_that_was_taken_back_says_so() {
    let (world, _folder, first) = pretend_claude().await;
    let core = world.engine.core();
    core.set_app_key(AiKind::ClaudeCode, KEY.into()).await.unwrap();
    drop(first);
    let nobody = httpd::serve(|_| true, |_: Received| async { Outgoing::status(401) }).await.unwrap();
    core.use_service(AiKind::ClaudeCode, format!("http://127.0.0.1:{}", nobody.port));
    let info = core.app(AiKind::ClaudeCode, None).await.unwrap();
    assert!(!info.ready);
    assert_eq!(info.problem.unwrap().kind, ProblemKind::KeyRefused);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn an_app_that_is_off_is_neither_started_nor_replaced() {
    let (world, folder, _service) = pretend_claude().await;
    let core = world.engine.core();
    core.set_app_key(AiKind::ClaudeCode, KEY.into()).await.unwrap();
    core.set_app_way(AiKind::ClaudeCode, AppWay::Off).await.unwrap();
    let started = lines(folder.join("started")).len();

    let info = core.app(AiKind::ClaudeCode, None).await.unwrap();
    assert_eq!((info.ready, info.installed, info.problem.unwrap().kind), (false, false, ProblemKind::TurnedOff));
    let chat = world.engine.new_chat(Some(AiChoice::app(AiKind::ClaudeCode)), None).await.unwrap();
    let Ending::Failed { problem } = say(&world, &chat).await else { panic!("it answered") };
    assert_eq!((problem.kind, problem.text.as_str()), (ProblemKind::TurnedOff, "Claude is off."));
    assert_eq!(world.read(&chat).await.ai.kind, AiKind::ClaudeCode);
    assert_eq!(lines(folder.join("started")).len(), started);

    // On again it is as it was.
    let was = core.app_uses().await.unwrap()[0].clone();
    assert_eq!((was.before_off, was.key_end.as_deref()), (AppWay::Key, Some("4711")));
    core.set_app_way(AiKind::ClaudeCode, was.before_off).await.unwrap();
    assert_eq!(say(&world, &chat).await, Ending::Done);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn an_added_ai_can_be_off_and_keeps_its_key() {
    let world = World::new(ApiStyle::OpenAi).await;
    let core = world.engine.core();
    let ai = world.api(128_000).await;
    let id = ai.connection.clone().unwrap();
    let chat = world.engine.new_chat(Some(ai), None).await.unwrap();
    core.set_api_on(id.clone(), false).await.unwrap();
    let Ending::Failed { problem } = say(&world, &chat).await else { panic!("it answered") };
    assert_eq!(problem.kind, ProblemKind::TurnedOff);
    assert!(world.service.seen().is_empty());
    core.set_api_on(id, true).await.unwrap();
    world.service.will([crate::server::Say::Text("Hello.")]);
    assert_eq!(say(&world, &chat).await, Ending::Done);
}

#[test]
fn opencode_keeps_its_sign_ins_itself() {
    assert_eq!([AiKind::ClaudeCode, AiKind::Codex, AiKind::OpenCode].map(takes_key), [true, true, false]);
}

/// The installed apps, started with a pretend key against a pretend service.
async fn proof(kind: AiKind, name: &str) {
    let folder = tempfile::tempdir().unwrap();
    let Some(launch) = crate::apps::launch(name, folder.path()) else { return };
    let key = selancar_ai::apps::key::Key { text: KEY.into(), service: "https://ai.test".into() };
    let with_key = launch.clone().with_key(key, folder.path().join("home")).unwrap();
    assert_ne!(probe::fingerprint(kind, &launch), probe::fingerprint(kind, &with_key), "each way is checked by itself");
    let offered = probe::offered_tools(kind, &with_key).await.unwrap();
    probe::judge(kind, &offered).unwrap();
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn claude_code_with_a_key_offers_only_our_tools() {
    proof(AiKind::ClaudeCode, "claude").await;
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn codex_with_a_key_offers_only_our_tools() {
    proof(AiKind::Codex, "codex").await;
}

/// What makers do not offer to other products, the person does in Terminal.
#[test]
fn selancar_only_starts_the_sign_ins_it_may() {
    let started: Vec<_> = [AiKind::ClaudeCode, AiKind::Codex, AiKind::OpenCode, AiKind::GrokBuild, AiKind::Antigravity, AiKind::Muse]
        .into_iter()
        .filter(|k| starts_sign_in(*k))
        .collect();
    assert_eq!(started, [AiKind::Codex, AiKind::GrokBuild, AiKind::Antigravity]);
    assert_eq!(sign_in_command(AiKind::ClaudeCode).as_deref(), Some("claude"));
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_sign_in_runs_in_the_app_itself_and_can_be_stopped() {
    let world = World::new(ApiStyle::OpenAi).await;
    let core = world.engine.core();
    let folder = world.folder.path().to_owned();
    let run = |text: &str| core.use_program(AiKind::Codex, script(&folder, text));
    run(&format!("echo \"$@\" > '{}/asked'; echo Opening the browser", folder.display()));
    core.sign_in(AiKind::Codex, Arc::new(NoPage)).await.unwrap();
    assert_eq!(std::fs::read_to_string(folder.join("asked")).unwrap().trim(), "login");

    run("exit 1");
    assert!(core.sign_in(AiKind::Codex, Arc::new(NoPage)).await.is_err(), "it was refused");

    run(&format!("touch '{}/waits'; sleep 300", folder.display()));
    let waiting = {
        let core = core.clone();
        tokio::spawn(async move { core.sign_in(AiKind::Codex, Arc::new(NoPage)).await })
    };
    while !folder.join("waits").exists() {
        tokio::time::sleep(std::time::Duration::from_millis(10)).await;
    }
    assert!(core.sign_in(AiKind::Codex, Arc::new(NoPage)).await.is_err(), "one at a time");
    core.stop_signing_in(AiKind::Codex);
    assert!(waiting.await.unwrap().is_err());
    assert!(core.sign_in(AiKind::ClaudeCode, Arc::new(NoPage)).await.is_err(), "its maker does not allow that");
}
