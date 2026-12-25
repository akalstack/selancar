//! Tests with which sites want to know that a person is there. AI does nothing in them, and goes on once the person
//! has done one.

use crate::browser::{Page, button, element, page, text};
use crate::server::Say::{Call, Text};
use crate::world::World;
use selancar_ai::actions::*;
use selancar_ai::chat::*;
use selancar_ai::gate::{Choice, Mode};
use selancar_ai::store::ApiStyle;
use serde_json::{Value, json};

const PLACE: &str = "https://shop.test/list";

async fn asks(world: &World, chat: &str, calls: Vec<(&'static str, Value)>) {
    world.service.will(calls.into_iter().map(|(name, args)| Call(name, args)).chain([Text("Done.")]));
    world.send(chat, "Go on").await;
}

async fn card(world: &World, chat: &str) -> Question {
    world.until(chat, |c| c.question.is_some()).await.question.unwrap()
}

async fn at_the_shop(mode: Mode, parts: Vec<PagePart>, check: Option<&str>) -> (World, String) {
    let world = World::new(ApiStyle::OpenAi).await;
    world.browser.add(PLACE, Page { person_check: check.map(Into::into), ..page("Shop", parts) });
    let chat = world.chat(mode).await;
    world.engine.share_tabs(chat.clone(), vec![world.browser.tab("s", PLACE)]).await.unwrap();
    (world, chat)
}

fn sent(world: &World) -> String {
    world.service.seen().last().unwrap().to_string()
}

#[tokio::test]
async fn no_mode_lets_ai_press_or_type_in_a_test_for_people() {
    for mode in [Mode::ReadOnly, Mode::AskBeforeActing, Mode::Auto] {
        let parts = vec![
            element(ElementFacts { person_check: true, ..button(1, "I am human") }),
            element(ElementFacts { person_check: true, role: ElementRole::TextField, ..button(2, "Letters in the picture") }),
        ];
        let (world, chat) = at_the_shop(mode, parts, None).await;
        let calls = vec![
            ("read_page", json!({})),
            ("click", json!({"element": 1})),
            ("type_text", json!({"element": 2, "text": "XK4P"})),
            ("fill_in", json!({"fields": [{"element": 2, "text": "XK4P"}]})),
        ];
        asks(&world, &chat, calls).await;
        world.ended(&chat).await;
        assert_eq!(world.browser.log(), Vec::<String>::new());
        assert!(world.read(&chat).await.question.is_none(), "there is nothing to allow");
    }
}

#[tokio::test]
async fn ai_waits_for_the_person_and_then_reads_the_page_behind_the_test() {
    let (world, chat) = at_the_shop(Mode::Auto, vec![text("Ombak costs 40")], Some("Cloudflare")).await;
    asks(&world, &chat, vec![("read_page", json!({}))]).await;
    let open = card(&world, &chat).await;
    assert_eq!(open.kind, QuestionKind::PersonCheck { maker: "Cloudflare".into(), site: "shop.test".into(), times: 1 });
    assert_eq!((open.title.as_str(), open.tab.as_deref()), ("shop.test wants to know that a person is there", Some("s")));
    // No permission answers it.
    assert!(open.choices.is_empty() && !world.engine.answer(chat.clone(), open.id.clone(), Choice::AllowOnce));
    assert!(world.engine.turn_done(chat.clone(), open.id, true, None));
    world.ended(&chat).await;
    assert_eq!(world.browser.log(), ["hand over s", "take back s"]);
    assert!(sent(&world).contains("Ombak costs 40"));
}

#[tokio::test]
async fn a_test_that_the_person_leaves_ends_the_visit() {
    let (world, chat) = at_the_shop(Mode::Auto, vec![text("Ombak costs 40")], Some("hCaptcha")).await;
    asks(&world, &chat, vec![("read_page", json!({}))]).await;
    let open = card(&world, &chat).await;
    assert!(world.engine.turn_done(chat.clone(), open.id, false, None));
    world.ended(&chat).await;
    assert!(sent(&world).contains("Do not try this site again") && !sent(&world).contains("Ombak"));
}

#[tokio::test]
async fn nobody_is_asked_again_about_a_site_they_left_until_they_write_again() {
    const OTHER: &str = "https://shop.test/sale";
    let (world, chat) = at_the_shop(Mode::Auto, vec![text("Ombak")], Some("hCaptcha")).await;
    world.browser.add(OTHER, Page { person_check: Some("hCaptcha".into()), ..page("Sale", vec![text("Sirip")]) });
    let tabs = vec![world.browser.tab("s", PLACE), world.browser.tab("t", OTHER)];
    world.engine.share_tabs(chat.clone(), tabs).await.unwrap();
    asks(&world, &chat, vec![("read_page", json!({"tab": 1})), ("read_page", json!({"tab": 2}))]).await;
    let open = card(&world, &chat).await;
    world.engine.turn_done(chat.clone(), open.id, false, None);
    world.ended(&chat).await;
    assert!(!sent(&world).contains("Ombak") && !sent(&world).contains("Sirip"));
    asks(&world, &chat, vec![("read_page", json!({"tab": 2}))]).await;
    let open = card(&world, &chat).await;
    world.engine.turn_done(chat.clone(), open.id, true, None);
    world.ended(&chat).await;
    assert!(sent(&world).contains("Sirip"));
}

#[tokio::test]
async fn a_site_that_tests_again_and_again_is_better_left_for_later() {
    let (world, chat) = at_the_shop(Mode::Auto, vec![text("Ombak")], Some("reCAPTCHA")).await;
    for times in 1..=3 {
        world.browser.state().pages.get_mut(PLACE).unwrap().person_check = Some("reCAPTCHA".into());
        asks(&world, &chat, vec![("read_page", json!({}))]).await;
        let open = card(&world, &chat).await;
        assert!(matches!(open.kind, QuestionKind::PersonCheck { times: now, .. } if now == times));
        assert_eq!(open.details.is_empty(), times < 3);
        world.engine.turn_done(chat.clone(), open.id, true, None);
        world.ended(&chat).await;
    }
}
