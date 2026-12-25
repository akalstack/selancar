//! Messages that wait until the AI is done, and those that join its work.

use crate::server::Say;
use crate::tasks::shop;
use crate::world::*;
use selancar_ai::chat::*;
use selancar_ai::engine::NewAttachment;
use selancar_ai::gate::{Choice, Mode};
use selancar_ai::store::ApiStyle;
use serde_json::json;

fn texts(chat: &Chat) -> Vec<&str> {
    chat.waiting.iter().map(|w| w.text.as_str()).collect()
}

fn asked(chat: &Chat) -> Vec<String> {
    chat.messages.iter().filter(|m| m.author == Author::Person).map(|m| m.text()).collect()
}

/// Whether the list went out up to this message. One that goes out has left the list a moment before it is in the chat.
fn went_out(chat: &Chat, last: &str) -> bool {
    chat.waiting.is_empty() && asked(chat).last().is_some_and(|l| l == last)
}

async fn wait_with(world: &World, chat: &str, messages: &[&str]) {
    for text in messages {
        world.engine.send(chat.into(), (*text).into(), vec![], None, vec![], Delivery::WhenDone).await.unwrap();
    }
}

/// A chat whose AI waits for an answer on a card, so it works for as long as a test needs.
async fn at_work(mode: Mode) -> (World, String, Question) {
    let world = World::new(ApiStyle::OpenAi).await;
    shop(&world);
    let chat = world.chat(mode).await;
    world.engine.share_tabs(chat.clone(), vec![world.browser.tab("s", "https://shop.test/red")]).await.unwrap();
    // The button that buys asks in every mode but Read only.
    world.service.will([Say::Call("read_page", json!({})), Say::Call("click", json!({"element": 2})), Say::Text("Done.")]);
    world.send(&chat, "Buy it").await;
    let question = world.until(&chat, |c| c.question.is_some()).await.question.unwrap();
    (world, chat, question)
}

#[tokio::test]
async fn waiting_messages_go_out_once_each_in_their_order() {
    let (world, chat, question) = at_work(Mode::Auto).await;
    wait_with(&world, &chat, &["One", "Two", "Three"]).await;
    world.service.will([Say::Text("1"), Say::Text("2"), Say::Text("3")]);
    // They wait as long as the card is open, and are no answer to it.
    let read = world.read(&chat).await;
    assert_eq!(texts(&read), ["One", "Two", "Three"]);
    assert!(read.question.is_some());
    world.engine.answer(chat.clone(), question.id, Choice::DontAllow);
    let read = world.until(&chat, |c| !c.working && went_out(c, "Three")).await;
    assert_eq!(asked(&read), ["Buy it", "One", "Two", "Three"]);
    assert_eq!(world.service.seen().len(), 6);
}

#[tokio::test]
async fn the_list_can_be_changed() {
    let (world, chat, question) = at_work(Mode::Auto).await;
    wait_with(&world, &chat, &["One", "Two", "Three", "Four"]).await;
    let ids: Vec<_> = world.read(&chat).await.waiting.into_iter().map(|w| w.id).collect();
    let e = &world.engine;
    assert!(e.edit_waiting(chat.clone(), ids[1].clone(), "Second".into()).await.unwrap());
    e.move_waiting(chat.clone(), ids[3].clone(), 0).await.unwrap();
    assert_eq!(texts(&world.read(&chat).await), ["Four", "One", "Second", "Three"]);
    let deleted = e.delete_waiting(chat.clone(), vec![ids[0].clone()]).await.unwrap();
    assert_eq!(texts(&world.read(&chat).await), ["Four", "Second", "Three"]);
    // Twice undone is once back.
    for _ in 0..2 {
        e.put_back_waiting(chat.clone(), deleted.clone(), 1).await.unwrap();
    }
    assert_eq!(texts(&world.read(&chat).await), ["Four", "One", "Second", "Three"]);
    // Without a word there is nothing left to send.
    assert!(e.edit_waiting(chat.clone(), ids[2].clone(), " ".into()).await.unwrap());
    e.send_waiting_now(chat.clone(), ids[1].clone()).await.unwrap();
    let read = world.read(&chat).await;
    assert_eq!(texts(&read), ["Four", "One"]);
    assert_eq!(asked(&read), ["Buy it", "Second"]);
    assert!(read.question.is_some_and(|q| q.id == question.id), "sent now, and still no answer");
}

#[tokio::test]
async fn a_message_that_is_being_changed_does_not_go_out() {
    let (world, chat, question) = at_work(Mode::Auto).await;
    wait_with(&world, &chat, &["One", "Two"]).await;
    let id = world.read(&chat).await.waiting[0].id.clone();
    world.engine.hold_waiting(chat.clone(), id.clone()).await.unwrap();
    world.engine.answer(chat.clone(), question.id, Choice::DontAllow);
    let read = world.until(&chat, |c| !c.working).await;
    assert_eq!(texts(&read), ["One", "Two"]);
    assert!(!read.waiting_paused);
    // Leaving another one alone changes nothing.
    world.engine.release_waiting(chat.clone(), "other".into()).await.unwrap();
    assert!(!world.read(&chat).await.working);
    world.service.will([Say::Text("1"), Say::Text("2")]);
    assert!(world.engine.edit_waiting(chat.clone(), id.clone(), "Other".into()).await.unwrap());
    let read = world.until(&chat, |c| !c.working && went_out(c, "Two")).await;
    assert_eq!(asked(&read), ["Buy it", "Other", "Two"]);
    assert!(!world.engine.edit_waiting(chat, id, "Too late".into()).await.unwrap());
}

#[tokio::test]
async fn after_stop_the_list_goes_on_only_when_the_person_says_so() {
    let (world, chat, _) = at_work(Mode::Auto).await;
    wait_with(&world, &chat, &["One", "Two", "Three"]).await;
    world.engine.stop(chat.clone());
    let read = world.until(&chat, |c| !c.working && c.waiting_paused).await;
    assert_eq!(texts(&read), ["One", "Two", "Three"]);
    // Another question does not wake the list.
    world.service.will_instead([Say::Text("Hello."), Say::Text("1"), Say::Text("2"), Say::Text("3")]);
    world.send(&chat, "Hi").await;
    let read = world.until(&chat, |c| !c.working && c.messages.last().is_some_and(|m| m.text() == "Hello.")).await;
    assert!(read.waiting_paused && read.waiting.len() == 3);
    world.engine.send_waiting(chat.clone()).await.unwrap();
    let read = world.until(&chat, |c| !c.working && went_out(c, "Three")).await;
    assert_eq!(asked(&read), ["Buy it", "Hi", "One", "Two", "Three"]);
    assert!(!read.waiting_paused);
}

#[tokio::test]
async fn an_error_and_a_plan_limit_pause_the_list() {
    for status in [401, 429] {
        let (world, chat, question) = at_work(Mode::Auto).await;
        wait_with(&world, &chat, &["One"]).await;
        world.service.will_instead(std::iter::repeat_n(Say::Status(status, "{\"error\":{\"message\":\"no\"}}"), 5));
        world.engine.answer(chat.clone(), question.id, Choice::DontAllow);
        let read = world.until(&chat, |c| !c.working).await;
        assert!(matches!(read.messages.last().unwrap().ending, Some(Ending::Failed { .. })), "{status}");
        assert!(read.waiting_paused && texts(&read) == ["One"], "{status}");
    }
}

#[tokio::test]
async fn they_stay_through_a_restart_and_wait_for_the_person() {
    let (mut world, chat, _) = at_work(Mode::Auto).await;
    wait_with(&world, &chat, &["One", "Two"]).await;
    // A chat is written a moment after it changed.
    let file = world.folder.path().join(format!("ai/profiles/first/chats/{chat}/chat.json"));
    eventually("the file with both", async || std::fs::read_to_string(&file).is_ok_and(|text| text.contains("\"Two\""))).await;
    world.reopen(std::sync::Arc::new(selancar_ai::routines::time::SystemClock::default()), Default::default()).await;
    let read = world.read(&chat).await;
    assert!(!read.working && read.waiting_paused);
    assert_eq!(texts(&read), ["One", "Two"]);
}

#[tokio::test]
async fn a_message_sent_now_that_no_ai_read_goes_back_to_the_list() {
    let (world, chat, _) = at_work(Mode::Auto).await;
    wait_with(&world, &chat, &["Later"]).await;
    world.engine.send(chat.clone(), "Size 42".into(), vec![], None, vec![], Delivery::NextStep).await.unwrap();
    assert!(world.read(&chat).await.messages.iter().any(|m| m.unread && m.text() == "Size 42"));
    world.engine.stop(chat.clone());
    let read = world.until(&chat, |c| !c.working).await;
    assert_eq!(asked(&read), ["Buy it"]);
    assert_eq!(texts(&read), ["Size 42", "Later"]);
}

#[tokio::test]
async fn a_message_counts_as_read_once_the_ai_has_it() {
    let (world, chat, question) = at_work(Mode::Auto).await;
    world.engine.send(chat.clone(), "Size 42".into(), vec![], None, vec![], Delivery::NextStep).await.unwrap();
    world.engine.answer(chat.clone(), question.id, Choice::DontAllow);
    let read = world.until(&chat, |c| !c.working).await;
    assert!(read.messages.iter().all(|m| !m.unread));
    let id = read.messages.iter().find(|m| m.text() == "Size 42").unwrap().id.clone();
    let count = || world.person.events.lock().unwrap().iter().filter(|e| matches!(e, ChatEvent::Read { message } if *message == id)).count();
    eventually("the news of it", async || count() > 0).await;
    assert_eq!(count(), 1);
}

#[tokio::test]
async fn what_an_ai_cannot_take_meanwhile_waits_and_says_why() {
    let (world, chat, _) = at_work(Mode::Auto).await;
    let file =
        world.engine.attach(chat.clone(), NewAttachment::Data { name: "note.txt".into(), mime: "text/plain".into(), data: b"Hi".to_vec() }).await.unwrap();
    wait_with(&world, &chat, &["Later"]).await;
    world.engine.send(chat.clone(), "Look".into(), vec![file.clone()], None, vec![], Delivery::NextStep).await.unwrap();
    let read = world.read(&chat).await;
    assert_eq!(texts(&read), ["Look", "Later"], "it was to be sent now, so it is the first");
    assert_eq!(read.waiting[0].why, WaitReason::Files);
    assert_eq!(read.waiting[0].attachments, [file]);
}

#[tokio::test]
async fn tabs_of_a_waiting_message_are_shared_when_it_goes_out() {
    let (world, chat, question) = at_work(Mode::Auto).await;
    let tab = world.browser.tab("other", "https://other.test/");
    world.engine.send(chat.clone(), "And this one".into(), vec![], None, vec![tab], Delivery::WhenDone).await.unwrap();
    assert!(!world.read(&chat).await.shared_tabs.contains(&"other".to_owned()));
    world.service.will([Say::Text("Seen.")]);
    world.engine.answer(chat.clone(), question.id, Choice::DontAllow);
    let read = world.until(&chat, |c| !c.working && went_out(c, "And this one")).await;
    assert!(read.shared_tabs.contains(&"other".to_owned()));
}

/// What a click on the "Add" button of the shop does, asked by a message that waited.
async fn click_of_a_waiting_message(written: Mode, chosen_later: Option<Mode>, full_access: bool) -> bool {
    let (world, chat, question) = at_work(written).await;
    wait_with(&world, &chat, &["Add it"]).await;
    if let Some(mode) = chosen_later {
        world.engine.set_mode(chat.clone(), mode).await.unwrap();
    }
    if full_access {
        world.engine.give_full_access(chat.clone(), vec!["https://shop.test".into()]).await.unwrap();
    }
    world.service.will([Say::Call("read_page", json!({})), Say::Call("click", json!({"element": 1})), Say::Text("Done.")]);
    let before = world.browser.log().len();
    world.engine.answer(chat.clone(), question.id, Choice::DontAllow);
    world.until(&chat, |c| went_out(c, "Add it") && (!c.working || c.question.is_some())).await;
    world.browser.log()[before..].iter().any(|l| l.to_lowercase().contains("click"))
}

#[tokio::test]
async fn the_stricter_mode_counts_for_a_waiting_message() {
    assert!(click_of_a_waiting_message(Mode::Auto, None, false).await);
    assert!(!click_of_a_waiting_message(Mode::Auto, Some(Mode::ReadOnly), false).await, "stricter later");
    assert!(!click_of_a_waiting_message(Mode::AskBeforeActing, Some(Mode::Auto), false).await, "looser later");
    assert!(!click_of_a_waiting_message(Mode::AskBeforeActing, None, true).await, "Full access is for one task");
}

#[tokio::test]
async fn a_waiting_message_keeps_the_ai_it_was_written_for() {
    let (world, chat, question) = at_work(Mode::Auto).await;
    wait_with(&world, &chat, &["One"]).await;
    let first = world.read(&chat).await.ai;
    let other = AiChoice { model: Some("other-model".into()), ..first.clone() };
    world.engine.set_ai(chat.clone(), other.clone()).await.unwrap();
    wait_with(&world, &chat, &["Two"]).await;
    world.service.will([Say::Text("1"), Say::Text("2")]);
    world.engine.answer(chat.clone(), question.id, Choice::DontAllow);
    let read = world.until(&chat, |c| !c.working && went_out(c, "Two")).await;
    let models: Vec<_> = read.messages.iter().filter(|m| m.author == Author::Ai).map(|m| m.ai.clone().unwrap().model).collect();
    assert_eq!(models[models.len() - 2..], [first.model, other.model.clone()]);
    assert_eq!(read.ai, other, "the choice for the chat stays");
}
