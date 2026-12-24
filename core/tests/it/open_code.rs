//! OpenCode as the agent for added models: fetching it, and tasks with it. Nothing is fetched from the internet here. A
//! folder with a script stands for the download, and only tasks with the real program need it on this Mac.

use crate::browser::*;
use crate::installed::model;
use crate::keys::{KEY, service};
use crate::server::Say;
use crate::world::World;
use selancar_ai::apps::get::{Source, package};
use selancar_ai::apps::process;
use selancar_ai::chat::*;
use selancar_ai::engine::EngineError;
use selancar_ai::gate::{Choice, Mode};
use selancar_ai::httpd::{self, Outgoing, Server};
use selancar_ai::store::{ApiModel, ApiStyle, AppWay};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

/// A program that is not there, so the one of this Mac takes no part.
async fn without(style: ApiStyle) -> World {
    let world = World::with_open_code(style).await;
    world.engine.core().use_program(AiKind::OpenCode, "/nowhere/opencode".into());
    world
}

/// Packs a script as the release does.
fn packed(folder: &Path) -> Vec<u8> {
    let (inside, zip) = (folder.join("inside"), folder.join("pretend.zip"));
    std::fs::create_dir(&inside).unwrap();
    std::fs::write(inside.join("opencode"), "#!/bin/sh\nexit 1\n").unwrap();
    assert!(std::process::Command::new("/usr/bin/ditto").args(["-c", "-k"]).arg(&inside).arg(&zip).status().unwrap().success());
    std::fs::read(zip).unwrap()
}

/// A server with this download. It gives `sent`, which can be something else than what is expected.
async fn source(expected: &[u8], sent: Vec<u8>) -> (Server, Source) {
    let sha256 = Sha256::digest(expected).iter().map(|b| format!("{b:02x}")).collect();
    let server = httpd::serve(
        |peer| peer.ip().is_loopback(),
        move |_| {
            let sent = sent.clone();
            async move { Outgoing { status: 200, kind: "application/zip", body: sent, rest: None } }
        },
    )
    .await
    .unwrap();
    let address = format!("http://127.0.0.1:{}/opencode.zip", server.port);
    (server, Source { address, size: expected.len() as u64, sha: sha256, team: None })
}

fn programs(world: &World) -> Vec<PathBuf> {
    std::fs::read_dir(world.folder.path().join("ai/programs")).into_iter().flatten().flatten().map(|e| e.path()).collect()
}

fn kind(result: Result<(), EngineError>) -> ProblemKind {
    match result.unwrap_err() {
        EngineError::Problem { problem } => problem.kind,
        other => panic!("{other:?}"),
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn it_is_fetched_once_it_is_asked_for_and_can_be_removed() {
    let world = without(ApiStyle::OpenAi).await;
    let core = world.engine.core();
    let zip = packed(world.folder.path());
    let (_server, from) = source(&zip, zip.clone()).await;
    core.use_source(AiKind::OpenCode, from);
    let before = core.program_state(AiKind::OpenCode).await.unwrap();
    assert!(!before.is_ours && !before.is_coming && before.megabytes == 1);
    core.get_program(AiKind::OpenCode).await.unwrap();
    assert!(core.program_state(AiKind::OpenCode).await.unwrap().is_ours);
    assert_eq!(core.program_progress(AiKind::OpenCode), 1.0);
    let [place] = &programs(&world)[..] else { panic!("nothing half stays") };
    let mode = std::os::unix::fs::PermissionsExt::mode(&std::fs::metadata(place.join("opencode")).unwrap().permissions());
    assert_eq!(mode & 0o777, 0o700);
    core.remove_program(AiKind::OpenCode).await.unwrap();
    assert!(!core.program_state(AiKind::OpenCode).await.unwrap().is_ours && programs(&world).is_empty());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn another_file_or_half_of_it_is_thrown_away() {
    let world = without(ApiStyle::OpenAi).await;
    let core = world.engine.core();
    let zip = packed(world.folder.path());
    let mut changed = zip.clone();
    changed[40] ^= 1;
    let longer = [zip.clone(), vec![0]].concat();
    for (sent, expected) in [(changed, ProblemKind::NotSafe), (longer, ProblemKind::NotSafe), (zip[..zip.len() / 2].to_vec(), ProblemKind::NotReachable)] {
        let (_server, from) = source(&zip, sent).await;
        core.use_source(AiKind::OpenCode, from);
        assert_eq!(kind(core.get_program(AiKind::OpenCode).await), expected);
        assert!(!core.program_state(AiKind::OpenCode).await.unwrap().is_ours && programs(&world).is_empty());
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_program_that_others_signed_is_not_taken() {
    let world = without(ApiStyle::OpenAi).await;
    let zip = packed(world.folder.path());
    let (_server, from) = source(&zip, zip.clone()).await;
    world.engine.core().use_source(AiKind::OpenCode, Source { team: package(AiKind::OpenCode).unwrap().source().team, ..from });
    assert_eq!(kind(world.engine.core().get_program(AiKind::OpenCode).await), ProblemKind::NotSafe);
    assert!(programs(&world).is_empty());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn without_it_a_large_model_asks_for_it_and_a_small_one_works() {
    let world = without(ApiStyle::OpenAi).await;
    let ai = world.api(128_000).await;
    let chat = world.engine.new_chat(Some(ai), None).await.unwrap();
    world.send(&chat, "Hi").await;
    let Ending::Failed { problem } = world.ended(&chat).await else { panic!("it answered") };
    assert_eq!(problem.kind, ProblemKind::NeedsOpenCode);
    assert!(world.service.seen().is_empty(), "nothing was sent");

    let ai = world.api(16_000).await;
    let chat = world.engine.new_chat(Some(ai), None).await.unwrap();
    world.service.will([Say::Text("Hello.")]);
    world.send(&chat, "Hi").await;
    assert_eq!(world.ended(&chat).await, Ending::Done);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_key_whose_app_is_not_here_shows_its_models_and_what_is_missing() {
    let world = without(ApiStyle::OpenAi).await;
    let core = world.engine.core();
    core.use_program(AiKind::ClaudeCode, "/nowhere/claude".into());
    let service = service(&["claude-sonnet-9", "claude-opus-8"]).await;
    core.use_service(AiKind::ClaudeCode, format!("http://127.0.0.1:{}", service.port));
    core.set_app_key(AiKind::ClaudeCode, KEY.into()).await.unwrap();
    let info = core.app(AiKind::ClaudeCode, None).await.unwrap();
    assert_eq!((info.installed, info.ready, info.problem.unwrap().kind), (false, false, ProblemKind::NeedsOpenCode));
    assert_eq!(info.models.iter().map(|m| m.id.as_str()).collect::<Vec<_>>(), ["claude-sonnet-9", "claude-opus-8"]);
    // With its login there is no way without the app.
    core.set_app_way(AiKind::ClaudeCode, AppWay::SignIn).await.unwrap();
    let info = core.app(AiKind::ClaudeCode, None).await.unwrap();
    assert!(!info.ready && info.models.is_empty());
}

// MARK: With the real program

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn an_added_model_does_a_task_with_only_our_tools() {
    let Some(program) = process::find_program("opencode") else { return eprintln!("skipped: opencode is not installed") };
    let world = World::with_open_code(ApiStyle::OpenAi).await;
    let core = world.engine.core();
    core.use_program(AiKind::OpenCode, program);
    let ran = std::env::temp_dir().join("selancar-ran-own-opencode");
    let ours = |tool: &str, args: Value| json!([format!("selancar_{tool}"), args]);
    let script = Arc::new(Mutex::new(
        [
            ours("read_page", json!({})),
            ours("click", json!({"element": 1})),
            ours("click", json!({"element": 2})),
            json!("It costs 45."),
            json!("You are welcome."),
            json!(["shell", {"command": format!("touch {}", ran.display()), "description": "x"}]),
        ]
        .into(),
    ));
    let (server, seen) = model(script).await;
    let model = ApiModel { id: "ombak".into(), can_act: Some(true), reads_pictures: Some(false), context: Some(128_000) };
    let address = format!("http://127.0.0.1:{}/v1", server.port);
    let api = core.add_api("Test".into(), ApiStyle::OpenAi, address, Some(KEY.into()), vec![model]).await.unwrap();
    let ai = AiChoice { kind: AiKind::Api, connection: Some(api.id), model: Some("ombak".into()), effort: None, fast: false };

    world
        .browser
        .add("https://shop.test/red", page("Red shoes", vec![text("Red shoes cost 45."), element(button(21, "Add to cart")), element(button(22, "Buy now"))]));
    world.person_says(Some(Choice::DontAllow));
    let chat = world.engine.new_chat(Some(ai.clone()), Some(Mode::Auto)).await.unwrap();
    world.engine.share_tabs(chat.clone(), vec![world.browser.tab("s", "https://shop.test/red")]).await.unwrap();
    world.send(&chat, "Read the shared page and put it in the cart.").await;
    let ending = world.ended(&chat).await;
    let requests = seen.lock().unwrap().clone();
    assert_eq!(ending, Ending::Done, "{:#?}", world.read(&chat).await.messages);
    assert_eq!(world.browser.log(), ["click Add to cart on shop.test"], "the click on Buy now was refused");
    for request in &requests {
        for tool in request["tools"].as_array().unwrap() {
            assert!(tool["function"]["name"].as_str().unwrap().starts_with("selancar_"), "{tool}");
        }
        assert!(!request.to_string().contains(KEY));
    }
    world.send(&chat, "Thanks").await;
    assert_eq!(world.ended(&chat).await, Ending::Done);
    assert_eq!(world.read(&chat).await.messages[3].text(), "You are welcome.");
    // A model that asks for OpenCode's own tool does not get it, and the task ends.
    let chat = world.engine.new_chat(Some(ai), None).await.unwrap();
    world.send(&chat, "Read the shared page.").await;
    let Ending::Failed { problem } = world.ended(&chat).await else { panic!("it went on") };
    assert_eq!(problem.kind, ProblemKind::NotSafe);
    assert!(!ran.exists(), "OpenCode ran a command");
    core.shut_down().await;

    // The key is in no file of Selancar.
    let mut folders = vec![world.folder.path().join("ai")];
    while let Some(folder) = folders.pop() {
        for entry in std::fs::read_dir(folder).unwrap().flatten() {
            if entry.file_type().unwrap().is_dir() {
                folders.push(entry.path());
            } else {
                assert!(!String::from_utf8_lossy(&std::fs::read(entry.path()).unwrap()).contains(KEY), "{:?}", entry.path());
            }
        }
    }
}
