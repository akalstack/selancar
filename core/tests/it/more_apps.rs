//! Grok Build, Antigravity and Muse Code. The programs here are pretend ones, `data/pretend_app.py`, because none of
//! the real ones is needed to see what Selancar does with a good and with a bad one.

use crate::browser::*;
use crate::keys::{KEY, service};
use crate::world::World;
use selancar_ai::apps::{Launch, probe, program_name};
use selancar_ai::chat::*;
use selancar_ai::engine::SignInPage;
use selancar_ai::store::ApiStyle;
use serde_json::Value;
use std::path::Path;
use std::sync::Arc;

const SIGN_IN: &str = "pretend-sign-in-of-nobody";
const ALL: [AiKind; 3] = [AiKind::GrokBuild, AiKind::Antigravity, AiKind::Muse];

/// A world in which only this program is there, and behaves like that.
async fn with(kind: AiKind, mode: &str) -> World {
    let world = World::new(ApiStyle::OpenAi).await;
    let program = world.folder.path().join(program_name(kind).unwrap());
    std::fs::write(&program, include_str!("../data/pretend_app.py")).unwrap();
    std::fs::set_permissions(&program, std::os::unix::fs::PermissionsExt::from_mode(0o755)).unwrap();
    behave(&world, mode);
    world.engine.core().use_program(kind, program);
    if kind == AiKind::GrokBuild {
        // Its key stands for the sign-in. A bad program refuses it, which is what some tests want to see.
        if let Err(why) = world.engine.core().set_app_key(kind, SIGN_IN.into()).await {
            println!("{mode}: the sign-in was refused: {why:?}");
        }
    }
    world.browser.add("https://shop.test/red", page("Red shoes", vec![text("Red shoes cost 45 euros.")]));
    world
}

fn behave(world: &World, mode: &str) {
    std::fs::write(world.folder.path().join("mode"), mode).unwrap();
}

/// What the program was asked for, by the name of the request.
fn asked(folder: &Path, what: &str) -> Vec<Value> {
    let log = std::fs::read_to_string(folder.join("log")).unwrap_or_default();
    let all = log.lines().map(|l| serde_json::from_str::<Value>(l).unwrap());
    all.filter(|l| l[0] == what).map(|l| l[1].clone()).collect()
}

async fn chat(world: &World, ai: AiChoice) -> String {
    let chat = world.engine.new_chat(Some(ai), None).await.unwrap();
    world.engine.share_tabs(chat.clone(), vec![world.browser.tab("s", "https://shop.test/red")]).await.unwrap();
    chat
}

fn problem(ending: Ending) -> Problem {
    match ending {
        Ending::Failed { problem, .. } => problem,
        other => panic!("{other:?}"),
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn one_that_offers_only_our_tools_answers_and_stays_open() {
    for kind in ALL {
        let world = with(kind, "").await;
        let info = world.engine.core().app(kind, None).await.unwrap();
        assert!(info.ready, "{kind:?}: {:?}", info.problem);
        let model = &info.models[0];
        assert!(model.is_default && model.efforts == ["low", "high"], "{model:?}");
        let ai = AiChoice { model: Some(model.id.clone()), effort: Some("low".into()), ..AiChoice::app(kind) };
        let chat = chat(&world, ai).await;
        let prompts = match kind {
            AiKind::GrokBuild => "say",
            AiKind::Muse => "turn/start",
            _ => "session/prompt",
        };
        world.send(&chat, "What do they cost?").await;
        assert_eq!(world.ended(&chat).await, Ending::Done, "{kind:?}");
        let said = world.read(&chat).await.messages.last().unwrap().text();
        assert!(said.contains("45") && !said.contains("secret") && !said.contains("twice"), "{kind:?}: {said}");

        let folder = world.folder.path();
        let (starts, before) = (asked(folder, "started").len(), asked(folder, prompts).len());
        world.send(&chat, "Thanks").await;
        assert_eq!(world.ended(&chat).await, Ending::Done);
        assert_eq!(asked(folder, "started").len(), starts, "{kind:?} is not started again for each message");
        assert_eq!(asked(folder, prompts).len(), before + 1);
        match kind {
            AiKind::GrokBuild => assert_eq!(asked(folder, prompts).last().unwrap()["effort"], "low"),
            AiKind::Muse => assert_eq!(asked(folder, prompts).last().unwrap()["reasoningEffort"], "low"),
            _ => assert_eq!(asked(folder, "session/set_model").last().unwrap()["modelId"], "ombak-low"),
        }
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn one_that_offers_a_tool_of_its_own_is_not_used() {
    for kind in ALL {
        let world = with(kind, "foreign-tool").await;
        let info = world.engine.core().app(kind, None).await.unwrap();
        let found = info.problem.unwrap();
        assert!(info.installed && !info.ready && found.kind == ProblemKind::NotSafe, "{kind:?}: {found}");
        assert!(found.text.starts_with("Not available yet") && found.text.contains("shell"), "{found}");
        let chat = chat(&world, AiChoice::app(kind)).await;
        world.send(&chat, "Hi").await;
        assert_eq!(problem(world.ended(&chat).await).kind, ProblemKind::NotSafe);
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn one_that_hid_its_tool_from_the_check_is_stopped() {
    for kind in ALL {
        for mode in ["uses-own-tool", "hidden-tool"] {
            let world = with(kind, mode).await;
            let chat = chat(&world, AiChoice::app(kind)).await;
            world.send(&chat, "Hi").await;
            let problem = problem(world.ended(&chat).await);
            assert_eq!(problem.kind, ProblemKind::NotSafe, "{kind:?} {mode}: {problem}");
            let folder = world.folder.path();
            assert!(asked(folder, "answer").is_empty() && asked(folder, "approval/decide").is_empty(), "nobody allowed it");
        }
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_wrong_name_of_our_tool_does_not_end_the_task() {
    for kind in ALL {
        let world = with(kind, "slips").await;
        let slipped = chat(&world, AiChoice::app(kind)).await;
        world.send(&slipped, "What do they cost?").await;
        assert_eq!(world.ended(&slipped).await, Ending::Done, "{kind:?}");
        assert!(world.read(&slipped).await.messages.last().unwrap().text().contains("45"), "{kind:?}");

        // It is not allowed anything for it either. The helper of Grok Build asks for nothing.
        if kind == AiKind::GrokBuild {
            continue;
        }
        let world = with(kind, "slips-and-asks").await;
        let asking = chat(&world, AiChoice::app(kind)).await;
        world.send(&asking, "What do they cost?").await;
        assert_eq!(problem(world.ended(&asking).await).kind, ProblemKind::NotSafe, "{kind:?}");
        let folder = world.folder.path();
        assert!(asked(folder, "answer").is_empty() && asked(folder, "approval/decide").is_empty(), "nobody allowed it");
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn who_is_not_signed_in_reads_how_to() {
    for (kind, command) in [(AiKind::GrokBuild, "Settings"), (AiKind::Antigravity, "Settings"), (AiKind::Muse, "muse")] {
        let world = with(kind, "signed-out").await;
        let info = world.engine.core().app(kind, None).await.unwrap();
        let problem = info.problem.unwrap();
        assert_eq!((info.ready, problem.kind), (false, ProblemKind::NotSignedIn), "{kind:?}");
        assert!(problem.text.contains(command), "{problem}");
        assert!(!asked(world.folder.path(), "authenticate").iter().any(|a| a["methodId"] == "oauth-personal"), "no window opens by itself");
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn one_that_is_too_old_or_not_there_says_so() {
    for kind in ALL {
        let world = with(kind, "too-old").await;
        // Of Grok Build only the one version Selancar got is used.
        if kind != AiKind::GrokBuild {
            let problem = world.engine.core().app(kind, None).await.unwrap().problem.unwrap();
            assert_eq!(problem.kind, ProblemKind::NotSafe);
            assert!(problem.text.contains("too old"), "{problem}");
        }

        let nowhere = Launch { program: "/nowhere/app".into(), login: None, key: None, folder: world.folder.path().into() };
        assert_eq!(probe::prove(kind, &nowhere, &world.folder.path().join("cache")).await.unwrap_err().kind, ProblemKind::NotInstalled);
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn one_that_ends_in_the_middle_of_an_answer_can_be_asked_again() {
    for kind in ALL {
        let world = with(kind, "ends-early").await;
        let chat = chat(&world, AiChoice::app(kind)).await;
        world.send(&chat, "Hi").await;
        let problem = problem(world.ended(&chat).await);
        assert_eq!(problem.kind, ProblemKind::AppEnded, "{kind:?}");
        assert!(problem.text.contains("out of memory"), "{problem}");
        behave(&world, "");
        world.send(&chat, "Again").await;
        assert_eq!(world.ended(&chat).await, Ending::Done, "{kind:?}");
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_key_is_in_no_argument_and_no_file() {
    {
        let (kind, name) = (AiKind::Muse, "META_API_KEY");
        let world = with(kind, "").await;
        let core = world.engine.core();
        let service = service(&["ombak", "muse-ombak"]).await;
        core.use_service(kind, format!("http://127.0.0.1:{}", service.port));
        let folder = world.folder.path();
        let chat = chat(&world, AiChoice::app(kind)).await;
        world.send(&chat, "Hi").await;
        world.ended(&chat).await;
        assert_eq!(asked(folder, "started").last().unwrap()["keys"], serde_json::json!([]), "with the login there is no key");
        core.set_app_key(kind, KEY.into()).await.unwrap();
        world.send(&chat, "Hi").await;
        assert_eq!(world.ended(&chat).await, Ending::Done);
        let last = asked(folder, "started").pop().unwrap();
        assert_eq!(last["keys"], serde_json::json!([name]));
        let found = std::process::Command::new("/usr/bin/grep").args(["-rl", KEY]).arg(folder).output().unwrap();
        assert_eq!(String::from_utf8_lossy(&found.stdout), "");
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn nothing_of_a_chat_with_antigravity_stays() {
    let world = with(AiKind::Antigravity, "").await;
    let chat = chat(&world, AiChoice::app(AiKind::Antigravity)).await;
    world.send(&chat, "Hi").await;
    assert_eq!(world.ended(&chat).await, Ending::Done);
    let last = asked(world.folder.path(), "started").pop().unwrap();
    let place = |name: &str| {
        let all: Vec<_> = last["arguments"].as_array().unwrap().iter().map(|a| a.as_str().unwrap()).collect();
        all[all.iter().position(|a| *a == name).unwrap() + 1].to_owned()
    };
    let home = place("--gemini-dir");
    let agent = std::fs::read_to_string(Path::new(&home).join("config/agents/selancar.md")).unwrap();
    assert!(agent.contains("excludeDefaultComponents: true"));
    world.engine.core().shut_down().await;
    crate::world::eventually("the end of its folder", async || !Path::new(&home).exists()).await;
}

/// Remembers the pages a sign-in wants to show.
#[derive(Default)]
struct Pages(std::sync::Mutex<Vec<String>>);

impl SignInPage for Pages {
    fn show(&self, address: String) {
        self.0.lock().unwrap().push(address);
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn grok_build_is_not_used_when_the_maker_could_reach_more_than_our_tools() {
    for (mode, said) in [("foreign-tool", "shell"), ("reads-files", "read"), ("never-calls", "could not check")] {
        let world = with(AiKind::GrokBuild, mode).await;
        let problem = world.engine.core().app(AiKind::GrokBuild, None).await.unwrap().problem.unwrap();
        assert_eq!(problem.kind, ProblemKind::NotSafe, "{mode}");
        assert!(problem.text.contains(said), "{mode}: {problem}");
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_sign_in_to_grok_build_is_kept_only_in_the_key_storage() {
    let kind = AiKind::GrokBuild;
    let world = with(kind, "").await;
    let core = world.engine.core();
    core.sign_out(kind).await.unwrap();
    assert_eq!(core.app(kind, None).await.unwrap().problem.unwrap().kind, ProblemKind::NotSignedIn);

    let pages = Arc::new(Pages::default());
    core.sign_in(kind, pages.clone()).await.unwrap();
    assert_eq!(*pages.0.lock().unwrap(), ["https://cursor.com/pretend"]);
    assert!(core.app(kind, None).await.unwrap().ready);
    let found = std::process::Command::new("/usr/bin/grep").args(["-rl", "sign-in-4711"]).arg(world.folder.path()).output().unwrap();
    // The pretend program itself has it.
    assert_eq!(String::from_utf8_lossy(&found.stdout).lines().count(), 1);

    behave(&world, "wrong-page");
    assert!(core.sign_in(kind, pages.clone()).await.is_err());
    assert_eq!(pages.0.lock().unwrap().len(), 1, "a page of somebody else is not opened");

    behave(&world, "ended");
    core.sign_in(kind, pages).await.unwrap();
    assert_eq!(core.app(kind, None).await.unwrap().problem.unwrap().kind, ProblemKind::NotSignedIn, "it is over");
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_plan_with_only_auto_works() {
    let world = with(AiKind::GrokBuild, "only-auto").await;
    let info = world.engine.core().app(AiKind::GrokBuild, None).await.unwrap();
    assert!(info.ready, "{:?}", info.problem);
    assert_eq!(info.models.iter().map(|m| m.id.as_str()).collect::<Vec<_>>(), ["default"]);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn nothing_grok_build_wrote_stays() {
    let world = with(AiKind::GrokBuild, "").await;
    let chat = chat(&world, AiChoice::app(AiKind::GrokBuild)).await;
    world.send(&chat, "Hi").await;
    assert_eq!(world.ended(&chat).await, Ending::Done);
    let last = asked(world.folder.path(), "started").pop().unwrap();
    let home = last["arguments"].as_array().unwrap().iter().find_map(|a| a.as_str()?.strip_prefix("--allow-fs-write=").map(str::to_owned)).unwrap();
    assert!(Path::new(&home).exists());
    world.engine.core().shut_down().await;
    crate::world::eventually("the end of its folder", async || !Path::new(&home).exists()).await;
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn antigravity_may_keep_its_three_tools_only_while_they_reach_nothing() {
    let kind = AiKind::Antigravity;
    let world = with(kind, "three-tools").await;
    assert!(world.engine.core().app(kind, None).await.unwrap().ready);
    let chat = chat(&world, AiChoice::app(kind)).await;
    world.send(&chat, "What runs?").await;
    assert_eq!(world.ended(&chat).await, Ending::Done, "a call of one of them does not end the task");

    let world = with(kind, "three-reach").await;
    let problem = world.engine.core().app(kind, None).await.unwrap().problem.unwrap();
    assert_eq!(problem.kind, ProblemKind::NotSafe);
    assert!(problem.text.contains("read_resource"), "{problem}");
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_sign_in_to_antigravity_waits_for_the_code_of_the_page() {
    let kind = AiKind::Antigravity;
    let world = with(kind, "").await;
    let core = world.engine.core();
    assert!(core.give_code(kind, "4/0A".into()).is_err(), "nobody is signing in");
    for (mode, works) in [("", true), ("wrong-code", false)] {
        behave(&world, mode);
        let pages = Arc::new(Pages::default());
        let signing = tokio::spawn({
            let (core, pages) = (core.clone(), pages.clone());
            async move { core.sign_in(kind, pages).await }
        });
        crate::world::eventually("the page", async || !pages.0.lock().unwrap().is_empty()).await;
        assert_eq!(*pages.0.lock().unwrap(), ["https://accounts.google.com/o/oauth2/auth?state=pretend"]);
        assert!(core.give_code(kind, "not a code".into()).is_err(), "it still waits after a wrong one");
        core.give_code(kind, " 4/0A-pretend \n".into()).unwrap();
        assert_eq!(signing.await.unwrap().is_ok(), works);
        assert_eq!(asked(world.folder.path(), "code").last().unwrap(), "4/0A-pretend");
    }
}
