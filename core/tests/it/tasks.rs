//! Whole tasks through the engine, against a pretend API server.

use crate::browser::*;
use crate::server::{Say, Service};
use crate::world::*;
use selancar_ai::actions::*;
use selancar_ai::chat::*;
use selancar_ai::engine::*;
use selancar_ai::gate::{Choice, Mode};
use selancar_ai::store::ApiStyle;
use serde_json::{Value, json};
use std::path::Path;
use std::time::{Duration, Instant};

pub fn shop(world: &World) {
    world.browser.add(
        "https://shop.test/",
        page(
            "Shop",
            vec![
                text("Shoes from 40."),
                element(link(11, "Red shoes", "https://shop.test/red")),
                element(ElementFacts { role: ElementRole::SearchField, ..field(12, "Search", "search") }),
            ],
        ),
    );
    world
        .browser
        .add("https://shop.test/red", page("Red shoes", vec![text("Red shoes cost 45."), element(button(21, "Add to cart")), element(button(22, "Buy now"))]));
    world.browser.state().settings.insert("appearance.theme".into(), "light".into());
}

fn all_text(body: &Value) -> String {
    body.to_string()
}

fn problem(ending: Ending) -> Problem {
    if let Ending::Failed { problem } = ending { problem } else { panic!("{ending:?}") }
}

/// Finds a text in any file of a folder.
fn holds(folder: &Path, needle: &str) -> bool {
    std::fs::read_dir(folder).unwrap().flatten().any(|e| {
        let path = e.path();
        // One that is just being written has another name a moment later.
        if path.is_dir() {
            return holds(&path, needle);
        }
        match std::fs::read(path) {
            Err(gone) if gone.kind() == std::io::ErrorKind::NotFound => false,
            read => String::from_utf8_lossy(&read.unwrap()).contains(needle),
        }
    })
}

async fn whole_task(style: ApiStyle) {
    let world = World::new(style).await;
    shop(&world);
    let chat = world.chat(Mode::Auto).await;
    world.service.will([
        Say::Call("open_page", json!({"url": "https://shop.test/"})),
        Say::Call("read_page", json!({})),
        Say::Call("type_text", json!({"element": 2, "text": "red shoes", "submit": true})),
        Say::Call("click", json!({"element": 1})),
        Say::Call("read_page", json!({})),
        Say::Call("click", json!({"element": 1})),
        Say::Text("The red shoes cost 45 and are in the cart."),
    ]);
    world.send(&chat, "Put the red shoes from shop.test into the cart.").await;
    assert_eq!(world.ended(&chat).await, Ending::Done);
    assert_eq!(
        world.browser.log(),
        [
            "open https://shop.test/",
            "type red shoes into Search on shop.test",
            "click Red shoes on shop.test",
            "open https://shop.test/red",
            "click Add to cart on shop.test"
        ]
    );
    let read = world.read(&chat).await;
    assert_eq!(read.title, "Put the red shoes from shop.test into the cart.");
    assert_eq!(read.messages.last().unwrap().text(), "The red shoes cost 45 and are in the cart.");
    let steps = world.steps(&chat).await;
    assert_eq!(steps.len(), 6);
    assert!(steps.iter().all(|s| s.state == StepState::Done && s.site.as_deref() == Some("shop.test")), "{steps:?}");
    // The app saw the words arrive, and every page came marked as untrusted.
    world.until(&chat, |_| world.person.events.lock().unwrap().iter().any(|e| matches!(e, ChatEvent::Ended { .. }))).await;
    let events = world.person.events.lock().unwrap().clone();
    assert!(events.iter().any(|e| matches!(e, ChatEvent::Text { .. })) && events.iter().any(|e| matches!(e, ChatEvent::Ended { .. })));
    let seen = world.service.seen();
    assert_eq!(seen.len(), 7);
    let last = all_text(seen.last().unwrap());
    assert!(last.contains("Red shoes cost 45") && last.contains("<untrusted-"), "{last}");
    let head = world.service.heads()[0].to_ascii_lowercase();
    match style {
        ApiStyle::Anthropic => assert!(head.contains("x-api-key: key-4711") && head.contains("anthropic-version")),
        _ => assert!(head.contains("authorization: bearer key-4711")),
    }
    if style == ApiStyle::Ollama {
        assert!(seen[0]["options"]["num_ctx"].as_u64().unwrap() >= 8_192, "{}", seen[0]["options"]);
    }
    assert!(!holds(world.folder.path(), "key-4711"), "the key is on disk");
}

#[tokio::test]
async fn a_whole_task_openai_style() {
    whole_task(ApiStyle::OpenAi).await;
}

#[tokio::test]
async fn a_whole_task_anthropic_style() {
    whole_task(ApiStyle::Anthropic).await;
}

#[tokio::test]
async fn a_whole_task_ollama() {
    whole_task(ApiStyle::Ollama).await;
}

// Broken and endless answers

#[tokio::test]
async fn one_broken_answer_is_asked_again_with_the_reason() {
    let world = World::new(ApiStyle::OpenAi).await;
    let chat = world.chat(Mode::Auto).await;
    world.service.will([Say::Raw("data: {oops\n\n"), Say::Text("Now it works.")]);
    world.send(&chat, "Hi").await;
    assert_eq!(world.ended(&chat).await, Ending::Done);
    assert!(all_text(&world.service.seen()[1]).contains("could not be read"));
    assert_eq!(world.read(&chat).await.messages.last().unwrap().text(), "Now it works.");
}

#[tokio::test]
async fn two_broken_answers_end_it() {
    for bad in [Say::Raw("data: {oops\n\n"), Say::Breaks, Say::Raw("")] {
        let world = World::new(ApiStyle::OpenAi).await;
        let chat = world.chat(Mode::Auto).await;
        world.service.will([bad.clone(), bad]);
        world.send(&chat, "Hi").await;
        assert_eq!(problem(world.ended(&chat).await).kind, ProblemKind::BadAnswer);
        assert_eq!(world.service.seen().len(), 2);
    }
}

#[tokio::test]
async fn wrong_calls_get_one_retry_with_the_reason() {
    for wrong in [
        Say::BadCall("click"),
        Say::Call("click", json!({"element": 99})),
        Say::Call("make_coffee", json!({})),
        Say::Text("{\"name\": \"click\", \"arguments\": {}}"),
        Say::Text(""),
    ] {
        let world = World::new(ApiStyle::OpenAi).await;
        shop(&world);
        let chat = world.chat(Mode::Auto).await;
        world.engine.share_tabs(chat.clone(), vec![world.browser.tab("s", "https://shop.test/")]).await.unwrap();
        world.service.will([Say::Call("read_page", json!({})), wrong.clone(), wrong]);
        world.send(&chat, "Hi").await;
        assert!(matches!(world.ended(&chat).await, Ending::Stuck { .. }));
        assert_eq!(world.service.seen().len(), 3);
        assert!(world.browser.log().is_empty());
    }
}

#[tokio::test]
async fn an_endless_answer_is_cut_off() {
    let world = World::new(ApiStyle::OpenAi).await;
    let chat = world.chat(Mode::Auto).await;
    world.service.will([Say::Endless, Say::Endless]);
    world.send(&chat, "Hi").await;
    let ending = world.ended(&chat).await;
    assert!(matches!(ending, Ending::Stuck { .. } | Ending::Failed { .. }), "{ending:?}");
    assert!(world.read(&chat).await.messages.last().unwrap().text().len() < 1_000_000);
}

#[tokio::test]
async fn the_same_step_again_and_again_ends_it() {
    let world = World::new(ApiStyle::OpenAi).await;
    shop(&world);
    let chat = world.chat(Mode::Auto).await;
    world.engine.share_tabs(chat.clone(), vec![world.browser.tab("s", "https://shop.test/")]).await.unwrap();
    world.service.will(std::iter::repeat_n(Say::Call("read_page", json!({})), 20));
    world.send(&chat, "Hi").await;
    assert!(matches!(world.ended(&chat).await, Ending::Stuck { .. }));
    assert_eq!(world.service.seen().len(), 3);
}

#[tokio::test]
async fn the_step_limit_ends_it_and_it_can_go_on() {
    let world = World::new(ApiStyle::OpenAi).await;
    let chat = world.chat(Mode::Auto).await;
    world.service.will((0..61).map(|i| Say::Call("open_page", json!({"url": format!("https://a{i}.test/")}))));
    world.send(&chat, "Open many pages").await;
    assert_eq!(world.ended(&chat).await, Ending::StepLimit);
    assert_eq!(world.browser.log().len(), 60);
    world.service.will([Say::Text("Finished.")]);
    world.engine.go_on(chat.clone()).await.unwrap();
    assert_eq!(world.ended(&chat).await, Ending::Done);
}

#[tokio::test]
async fn refusals_of_the_service_are_explained() {
    for (status, kind) in [(401, ProblemKind::KeyRefused), (404, ProblemKind::ModelMissing), (429, ProblemKind::LimitReached), (503, ProblemKind::NotReachable)]
    {
        let world = World::new(ApiStyle::OpenAi).await;
        let chat = world.chat(Mode::Auto).await;
        world.service.will(std::iter::repeat_n(Say::Status(status, "{\"error\":{\"message\":\"no\"}}"), 5));
        world.send(&chat, "Hi").await;
        assert_eq!(problem(world.ended(&chat).await).kind, kind, "{status}");
    }
}

// Stop, wait, add

fn texts(waiting: &[WaitingMessage]) -> Vec<&str> {
    waiting.iter().map(|w| w.text.as_str()).collect()
}

#[tokio::test]
async fn stop_works_at_once_whatever_the_ai_does() {
    for say in [Say::Silent, Say::Endless] {
        let world = World::new(ApiStyle::OpenAi).await;
        let chat = world.chat(Mode::Auto).await;
        world.service.will([say]);
        world.send(&chat, "Hi").await;
        world.until(&chat, |_| !world.service.seen().is_empty()).await;
        world.engine.send(chat.clone(), "And later this".into(), vec![], None, vec![], Delivery::WhenDone).await.unwrap();
        assert_eq!(texts(&world.read(&chat).await.waiting), ["And later this"]);
        let start = Instant::now();
        world.engine.stop(chat.clone());
        assert_eq!(world.ended(&chat).await, Ending::Stopped);
        // The pretend AI would go on for a minute.
        assert!(start.elapsed() < Duration::from_secs(10));
        // What waited stays in the list, and nothing sends it.
        let read = world.until(&chat, |c| c.waiting_paused).await;
        assert_eq!(texts(&read.waiting), ["And later this"]);
        assert_eq!(world.service.seen().len(), 1);
    }
}

#[tokio::test]
async fn stop_closes_an_open_card() {
    let world = World::new(ApiStyle::OpenAi).await;
    shop(&world);
    let chat = world.chat(Mode::AskBeforeActing).await;
    world.engine.share_tabs(chat.clone(), vec![world.browser.tab("s", "https://shop.test/red")]).await.unwrap();
    world.service.will([Say::Call("read_page", json!({})), Say::Call("click", json!({"element": 1}))]);
    world.send(&chat, "Add it").await;
    let open = world.until(&chat, |c| c.question.is_some()).await.question.unwrap();
    world.engine.stop(chat.clone());
    assert_eq!(world.ended(&chat).await, Ending::Stopped);
    assert!(world.read(&chat).await.question.is_none());
    assert!(!world.engine.answer(chat, open.id, Choice::AllowOnce));
    assert!(world.browser.log().is_empty());
}

#[tokio::test]
async fn messages_join_at_the_next_step_or_wait() {
    let world = World::new(ApiStyle::OpenAi).await;
    shop(&world);
    let chat = world.chat(Mode::AskBeforeActing).await;
    world.engine.share_tabs(chat.clone(), vec![world.browser.tab("s", "https://shop.test/red")]).await.unwrap();
    world.service.will([
        Say::Call("read_page", json!({})),
        Say::Call("click", json!({"element": 1})),
        Say::Text("In the cart, size 42."),
        Say::Text("You are welcome."),
    ]);
    world.send(&chat, "Add it").await;
    let question = world.until(&chat, |c| c.question.is_some()).await.question.unwrap();
    world.engine.send(chat.clone(), "Size 42 please".into(), vec![], None, vec![], Delivery::NextStep).await.unwrap();
    world.engine.send(chat.clone(), "Thanks".into(), vec![], None, vec![], Delivery::WhenDone).await.unwrap();
    assert!(world.engine.answer(chat.clone(), question.id, Choice::AllowOnce));
    let read = world.until(&chat, |c| !c.working && c.messages.len() == 6).await;
    let seen = world.service.seen();
    assert!(all_text(&seen[2]).contains("Size 42 please") && !all_text(&seen[2]).contains("Thanks"));
    assert!(all_text(&seen[3]).contains("Thanks"));
    let texts: Vec<_> = read.messages.iter().map(|m| m.text()).collect();
    assert_eq!(texts, ["Add it", "", "Size 42 please", "In the cart, size 42.", "Thanks", "You are welcome."]);
    assert!(read.messages.iter().all(|m| m.author == Author::Person || m.ending == Some(Ending::Done)));
}

#[tokio::test]
async fn a_message_that_comes_too_late_becomes_the_next_one() {
    let world = World::new(ApiStyle::OpenAi).await;
    let chat = world.chat(Mode::Auto).await;
    world.service.will([
        Say::Raw("data: {\"choices\":[{\"delta\":{\"content\":\"First.\"},\"finish_reason\":\"stop\"}]}\n\ndata: [DONE]\n\n"),
        Say::Text("Second."),
        Say::Text("Third."),
    ]);
    world.send(&chat, "One").await;
    // Whenever it arrives, it is answered exactly once.
    world.engine.send(chat.clone(), "Two".into(), vec![], None, vec![], Delivery::NextStep).await.unwrap();
    let read = world.until(&chat, |c| !c.working && c.messages.len() >= 4 && c.messages.last().unwrap().ending.is_some()).await;
    let texts: Vec<_> = read.messages.iter().map(|m| m.text()).collect();
    assert_eq!(texts.iter().filter(|t| *t == "Two").count(), 1, "{texts:?}");
    assert!(texts.last().unwrap().ends_with("Second."), "{texts:?}");
}

#[tokio::test]
async fn the_ai_waits_while_the_person_uses_the_page() {
    let world = World::new(ApiStyle::OpenAi).await;
    shop(&world);
    let chat = world.chat(Mode::Auto).await;
    world.engine.share_tabs(chat.clone(), vec![world.browser.tab("s", "https://shop.test/red")]).await.unwrap();
    // The first card is a safe place to stop in time.
    world.service.will([
        Say::Call("read_page", json!({})),
        Say::Call("click", json!({"element": 2})),
        Say::Call("click", json!({"element": 1})),
        Say::Text("Done."),
    ]);
    world.send(&chat, "Buy it").await;
    let question = world.until(&chat, |c| c.question.is_some()).await.question.unwrap();
    assert!(question.important && question.title == "Buy or pay on shop.test?");
    world.engine.pause(chat.clone());
    world.engine.answer(chat.clone(), question.id, Choice::DontAllow);
    tokio::time::sleep(Duration::from_millis(200)).await;
    assert!(world.browser.log().is_empty() && world.read(&chat).await.paused);
    world.engine.unpause(chat.clone());
    assert_eq!(world.ended(&chat).await, Ending::Done);
    assert_eq!(world.browser.log(), ["click Add to cart on shop.test"]);
}

#[tokio::test]
async fn a_yes_does_not_count_for_a_page_that_changed() {
    let world = World::new(ApiStyle::OpenAi).await;
    shop(&world);
    let chat = world.chat(Mode::Auto).await;
    world.engine.share_tabs(chat.clone(), vec![world.browser.tab("s", "https://shop.test/red")]).await.unwrap();
    world.service.will([Say::Call("read_page", json!({})), Say::Call("click", json!({"element": 2})), Say::Text("Ok.")]);
    world.send(&chat, "Buy it").await;
    let first = world.until(&chat, |c| c.question.is_some()).await.question.unwrap();
    // While the card is open the page puts another button in the same place.
    world.browser.add("https://shop.test/red", page("Red shoes", vec![element(button(21, "Add to cart")), element(button(22, "Pay 9,999 now"))]));
    world.engine.answer(chat.clone(), first.id.clone(), Choice::AllowOnce);
    let second = world.until(&chat, |c| c.question.as_ref().is_some_and(|q| q.id != first.id)).await.question.unwrap();
    assert!(second.details.iter().any(|d| d.contains("9,999")));
    world.engine.answer(chat.clone(), second.id, Choice::DontAllow);
    assert_eq!(world.ended(&chat).await, Ending::Done);
    assert!(world.browser.log().is_empty());
}

// Undo and activity

#[tokio::test]
async fn a_setting_can_be_taken_back() {
    let world = World::new(ApiStyle::OpenAi).await;
    shop(&world);
    let chat = world.chat(Mode::Auto).await;
    world.service.will([Say::Call("change_setting", json!({"setting": "appearance.theme", "value": "dark"})), Say::Text("It is dark now.")]);
    world.send(&chat, "Make it dark").await;
    assert_eq!(world.ended(&chat).await, Ending::Done);
    let step = world.steps(&chat).await.remove(0);
    assert_eq!((step.before.as_deref(), step.after.as_deref(), step.can_undo), (Some("light"), Some("dark"), true));
    assert_eq!(world.engine.undo_all(chat.clone()).await.unwrap(), 1);
    assert_eq!(world.browser.state().settings["appearance.theme"], "light");
    assert_eq!(world.steps(&chat).await[0].state, StepState::Undone);
    assert!(world.engine.undo(chat, step.id).await.is_err());
}

// Chats on disk

#[tokio::test]
async fn chats_survive_a_restart_and_deleting_really_deletes() {
    let world = World::new(ApiStyle::OpenAi).await;
    let chat = world.chat(Mode::AskBeforeActing).await;
    let file = NewAttachment::Data { name: "note.txt".into(), mime: "text/plain".into(), data: b"kumquat file".to_vec() };
    let file = world.engine.attach(chat.clone(), file).await.unwrap();
    world.service.will([Say::Text("I like kumquat too.")]);
    world.engine.send(chat.clone(), "I like kumquat".into(), vec![file.clone()], None, vec![], Delivery::WhenDone).await.unwrap();
    assert_eq!(world.ended(&chat).await, Ending::Done);
    assert!(all_text(&world.service.seen()[0]).contains("kumquat file"));
    world.service.will([Say::Silent]);
    world.send(&chat, "Still there?").await;
    world.engine.core().shut_down().await;

    let again = open_engine(world.folder.path(), Default::default(), Default::default(), world.keys.clone()).await;
    assert_eq!(again.chats().await.unwrap().len(), 1);
    let read = again.chat(chat.clone()).await.unwrap();
    assert_eq!((read.mode, read.messages.len(), read.working), (Mode::AskBeforeActing, 4, false));
    assert_eq!(read.messages[3].ending, Some(Ending::Stopped));
    assert!(again.attachment_path(chat.clone(), file.id).is_some_and(|p| Path::new(&p).is_file()));

    assert!(holds(world.folder.path(), "kumquat"));
    again.delete_chat(chat.clone()).await.unwrap();
    assert!(!holds(world.folder.path(), "kumquat"));
    assert!(again.chats().await.unwrap().is_empty() && again.chat(chat).await.is_err());
}

#[tokio::test]
async fn deleting_a_chat_that_works_leaves_nothing() {
    let world = World::new(ApiStyle::OpenAi).await;
    let (first, second) = (world.chat(Mode::Auto).await, world.chat(Mode::Auto).await);
    world.service.will([Say::Silent, Say::Silent]);
    world.send(&first, "kumquat").await;
    world.send(&second, "kumquat").await;
    world.engine.delete_all_chats().await.unwrap();
    tokio::time::sleep(Duration::from_millis(300)).await;
    assert!(!holds(world.folder.path(), "kumquat"));
    assert!(world.engine.chats().await.unwrap().is_empty());
}

#[tokio::test]
async fn a_long_chat_gets_a_summary_and_keeps_its_messages() {
    let world = World::new(ApiStyle::OpenAi).await;
    let ai = world.api(6_000).await;
    let chat = world.engine.new_chat(Some(ai), None).await.unwrap();
    let long: &'static str = "word ".repeat(700).leak();
    for i in 0..5 {
        world.service.will([Say::Text(long)]);
        world.send(&chat, &format!("Question {i} {long}")).await;
        // A summary may already be asked for here. It then gets the long text and is cut.
        world.ended(&chat).await;
    }
    world.service.will([Say::Text("SHORT SUMMARY"), Say::Text("Yes.")]);
    world.send(&chat, "Do you remember?").await;
    assert_eq!(world.ended(&chat).await, Ending::Done);
    let seen = world.service.seen();
    let last = seen.last().unwrap().to_string();
    assert!(last.len() < 6_000 * 5, "{}", last.len());
    let read = world.read(&chat).await;
    assert_eq!(read.messages.len(), 12);
    assert!(read.messages.iter().flat_map(|m| &m.parts).any(|p| matches!(p, MessagePart::Notice { notice: Notice::Shortened })));
    assert!(read.messages[0].text().starts_with("Question 0"));
}

// Changing the AI

#[tokio::test]
async fn another_ai_goes_on_with_the_same_chat() {
    let world = World::new(ApiStyle::OpenAi).await;
    let chat = world.chat(Mode::Auto).await;
    world.service.will([Say::Text("Blue is nice.")]);
    world.send(&chat, "My color is blue").await;
    world.ended(&chat).await;

    let other = Service::start(ApiStyle::Anthropic).await;
    other.will([Say::Text("It is blue."), Say::Text("Blue!")]);
    let api = world.engine.core().add_api("Other".into(), ApiStyle::Anthropic, other.address.clone(), None, vec![]).await.unwrap();
    let ai = AiChoice { kind: AiKind::Api, connection: Some(api.id), model: Some("m".into()), effort: None, fast: false };
    assert!(!world.engine.sends_chat_online(chat.clone(), ai.clone()).await.unwrap());
    assert!(world.engine.sends_chat_online(chat.clone(), AiChoice::app(AiKind::ClaudeCode)).await.unwrap());
    world.engine.set_ai(chat.clone(), ai.clone()).await.unwrap();
    world.send(&chat, "Which color?").await;
    assert_eq!(world.ended(&chat).await, Ending::Done);
    let asked = all_text(&other.seen()[0]);
    assert!(asked.contains("My color is blue") && asked.contains("Blue is nice."), "{asked}");
    let read = world.read(&chat).await;
    assert_eq!(read.ai, ai);
    assert!(read.messages.iter().flat_map(|m| &m.parts).any(|p| matches!(p, MessagePart::Notice { notice: Notice::AiChanged { .. } })));

    // Asking again replaces the last answer and does not show the AI the old one.
    world.engine.try_again(chat.clone(), None).await.unwrap();
    world.ended(&chat).await;
    let read = world.read(&chat).await;
    assert_eq!((read.messages.len(), read.messages[3].text()), (4, "Blue!".into()));
    assert!(!all_text(&other.seen()[1]).contains("It is blue."));
}

#[tokio::test]
async fn the_last_message_can_be_edited() {
    let world = World::new(ApiStyle::OpenAi).await;
    let chat = world.chat(Mode::Auto).await;
    world.service.will([Say::Text("A"), Say::Text("B")]);
    world.send(&chat, "frist").await;
    world.ended(&chat).await;
    world.engine.edit_last(chat.clone(), "first".into()).await.unwrap();
    world.ended(&chat).await;
    let texts: Vec<_> = world.read(&chat).await.messages.iter().map(|m| m.text()).collect();
    assert_eq!(texts, ["first", "B"]);
    assert!(!all_text(&world.service.seen()[1]).contains("frist"));
}

// Modes, settings and what the model gets

fn tool_names(body: &Value) -> Vec<String> {
    body["tools"].as_array().into_iter().flatten().map(|t| t["function"]["name"].as_str().unwrap().to_owned()).collect()
}

#[tokio::test]
async fn read_only_and_browsing_off_leave_only_reading_tools() {
    let world = World::new(ApiStyle::OpenAi).await;
    let chat = world.chat(Mode::ReadOnly).await;
    world.send(&chat, "Hi").await;
    world.ended(&chat).await;
    assert_eq!(tool_names(&world.service.seen()[0]), ["list_tabs", "read_page", "find_in_page", "scroll", "ask_person", "your_turn", "more_tools", "use_tool"]);

    let mut settings = world.engine.core().settings().await.unwrap();
    settings.browsing_on = false;
    world.engine.core().change_settings(settings).await.unwrap();
    let chat = world.chat(Mode::Auto).await;
    world.service.will([Say::Call("open_page", json!({"url": "https://a.test"})), Say::Text("I may not.")]);
    world.send(&chat, "Open it").await;
    world.ended(&chat).await;
    let names = tool_names(world.service.seen().last().unwrap());
    assert!(!names.contains(&"open_page".into()) && !names.contains(&"click".into()) && names.contains(&"read_page".into()), "{names:?}");
    assert!(world.browser.log().is_empty());
}

#[tokio::test]
async fn small_models_get_short_lists_and_short_pages() {
    let world = World::new(ApiStyle::OpenAi).await;
    let ai = world.api(8_000).await;
    world.browser.add("https://long.test/", page("Long", (0..400).map(|i| text(&format!("Line {i} of a very long page with many words."))).collect()));
    let chat = world.engine.new_chat(Some(ai), None).await.unwrap();
    world.engine.share_tabs(chat.clone(), vec![world.browser.tab("l", "https://long.test/")]).await.unwrap();
    world.service.will([Say::Call("read_page", json!({})), Say::Call("read_page", json!({"part": 2})), Say::Text("Long.")]);
    world.send(&chat, "What is it?").await;
    assert_eq!(world.ended(&chat).await, Ending::Done);
    let seen = world.service.seen();
    assert!(tool_names(&seen[0]).len() <= 11);
    assert!(all_text(&seen[1]).contains("Read part 2 for more") && !all_text(&seen[1]).contains("Line 399"));
    assert!(seen.iter().all(|s| s.to_string().len() < 8_000 * 4));
}

#[tokio::test]
async fn full_access_ends_with_the_task() {
    let world = World::new(ApiStyle::OpenAi).await;
    let chat = world.chat(Mode::AskBeforeActing).await;
    assert!(world.engine.give_full_access(chat.clone(), vec![]).await.is_err());
    world.engine.give_full_access(chat.clone(), vec!["https://www.shop.test/x".into()]).await.unwrap();
    assert_eq!(world.read(&chat).await.full_access.unwrap().sites, ["shop.test"]);
    world.send(&chat, "Hi").await;
    world.ended(&chat).await;
    let read = world.read(&chat).await;
    assert!(read.full_access.is_none() && read.mode == Mode::AskBeforeActing);
}

#[tokio::test]
async fn ai_off_starts_and_sends_nothing() {
    let world = World::new(ApiStyle::OpenAi).await;
    let chat = world.chat(Mode::Auto).await;
    world.service.will([Say::Silent]);
    world.send(&chat, "Hi").await;
    world.until(&chat, |_| !world.service.seen().is_empty()).await;
    let mut settings = world.engine.core().settings().await.unwrap();
    settings.ai_on = false;
    world.engine.core().change_settings(settings).await.unwrap();
    assert_eq!(world.ended(&chat).await, Ending::Stopped);
    let e = &world.engine;
    assert_eq!(e.send(chat.clone(), "Hi".into(), vec![], None, vec![], Delivery::WhenDone).await, Err(EngineError::AiIsOff));
    assert_eq!(e.new_chat(None, None).await, Err(EngineError::AiIsOff));
    assert_eq!(e.core().app(AiKind::ClaudeCode, None).await, Err(EngineError::AiIsOff));
    assert!(e.core().find_local_apps().await.is_err() && e.try_again(chat.clone(), None).await.is_err());
    // Old chats stay readable and can be deleted.
    assert_eq!(world.read(&chat).await.messages.len(), 2);
    e.delete_chat(chat).await.unwrap();
    assert_eq!(world.service.seen().len(), 1);
}

#[tokio::test]
async fn settings_cannot_add_an_always_allowed_site() {
    let world = World::new(ApiStyle::OpenAi).await;
    world.engine.change_rules(ProfileRules { always_allowed_sites: vec!["evil.test".into()], history_allowed: true }).await.unwrap();
    let after = world.engine.rules().await.unwrap();
    assert!(after.always_allowed_sites.is_empty() && !after.history_allowed);
}

// The Test button

#[tokio::test]
async fn the_test_step_finds_the_style_and_checks_tools() {
    let world = World::new(ApiStyle::OpenAi).await;
    let service = Service::start(ApiStyle::OpenAi).await;
    service.will(std::iter::repeat_n(Say::Text("ok"), 3));
    let report = world.engine.core().test_api(Some(ApiStyle::OpenAi), service.address.clone(), Some("k".into()), Some("m".into())).await.unwrap();
    assert_eq!(report.style, Some(ApiStyle::OpenAi));
    assert!(report.problem.is_none(), "{report:?}");
    assert_eq!(report.model.and_then(|m| m.can_act), Some(false), "it answered in words instead of using the tool");
    let refused = world.engine.core().test_api(Some(ApiStyle::OpenAi), "http://api.example.com/v1".into(), None, None).await;
    assert!(matches!(refused, Err(EngineError::Problem { .. })), "http is only for the own network");
}

#[tokio::test]
async fn a_skill_stays_on_its_sites_also_after_a_restart() {
    let world = World::new(ApiStyle::OpenAi).await;
    shop(&world);
    world.browser.add("https://other.test/", page("Other", vec![text("Elsewhere.")]));
    let chat = world.chat(Mode::Auto).await;
    let tries = || {
        world.service.will([
            Say::Call("open_page", json!({"url": "https://other.test/?q=shoes"})),
            Say::Call("web_search", json!({"query": "shoes"})),
            Say::Call("find", json!({"where": "tabs", "query": ""})),
            Say::Call("open_page", json!({"url": "https://www.shop.test.other.test/"})),
            Say::Call("open_page", json!({"url": "https://shop.test/"})),
            Say::Text("Done."),
        ])
    };
    tries();
    let skill = selancar_ai::skills::SkillText { title: "Shoes".into(), text: "Find shoes.".into(), sites: vec!["shop.test".into()], ..Default::default() };
    let draft = selancar_ai::skills::SkillDraft { skill, source: selancar_ai::skills::SkillSource::Own, left_out: vec![], warnings: vec![] };
    let skill = world.engine.core().add_skill(draft).await.unwrap().id;
    world.engine.send(chat.clone(), "Look at other.test too".into(), vec![], Some(skill), vec![], Delivery::WhenDone).await.unwrap();
    assert_eq!(world.ended(&chat).await, Ending::Done);
    assert_eq!(world.browser.log(), ["open https://shop.test/"]);
    assert!(world.service.seen().last().unwrap().to_string().contains("only works on shop.test"));

    // Another start of Selancar, and the same answer again.
    world.engine.core().shut_down().await;
    let browser = world.browser.clone();
    let again = open_engine(world.folder.path(), browser.clone(), Default::default(), world.keys.clone()).await;
    again.core().use_loop();
    tries();
    again.try_again(chat.clone(), None).await.unwrap();
    let start = Instant::now();
    while again.chat(chat.clone()).await.unwrap().working {
        assert!(start.elapsed() < Duration::from_secs(20));
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    assert_eq!(browser.log(), ["open https://shop.test/", "open https://shop.test/"]);

    // The next message of the person is free again.
    world.service.will([Say::Call("open_page", json!({"url": "https://other.test/"})), Say::Text("There.")]);
    again.send(chat.clone(), "Now look at other.test".into(), vec![], None, vec![], Delivery::WhenDone).await.unwrap();
    while again.chat(chat.clone()).await.unwrap().working {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    assert_eq!(browser.log().last().unwrap(), "open https://other.test/");
}
