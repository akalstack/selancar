//! AI runs macros of the person. One call does several steps, and each of them is judged as if AI did it itself.

use crate::browser::{Kept, Page, button, element, field, page, text};
use crate::server::Say::{Call, Text};
use crate::world::World;
use selancar_ai::actions::*;
use selancar_ai::gate::{Choice, Mode};
use selancar_ai::store::ApiStyle;
use serde_json::{Value, json};

const PLACE: &str = "https://shop.test/list";

fn kept(name: &str, blanks: &[&str], does: Vec<(u64, Option<&str>)>) -> Kept {
    let facts = MacroFacts {
        id: format!("id-{name}"),
        name: name.into(),
        steps: does.iter().map(|(id, _)| format!("Step {id}")).collect(),
        blanks: blanks.iter().map(|b| b.to_string()).collect(),
    };
    (facts, does.into_iter().map(|(id, blank)| (id, blank.map(str::to_owned))).collect())
}

fn shop() -> Page {
    let parts = vec![
        text("Orders"),
        element(button(1, "Show filters")),
        element(button(2, "Buy now")),
        element(field(3, "Password", "password")),
        element(field(4, "Search", "search")),
        element(button(5, "Next page")),
    ];
    let macros = vec![
        kept("Filter", &[], vec![(1, None), (5, None)]),
        kept("Order again", &[], vec![(1, None), (2, None)]),
        kept("Fill in", &["Word"], vec![(3, Some("Word"))]),
        kept("Look for", &["Word"], vec![(4, Some("Word")), (5, None)]),
    ];
    Page { macros, ..page("Shop", parts) }
}

async fn asked(mode: Mode, calls: Vec<Value>) -> (World, String) {
    let world = World::new(ApiStyle::OpenAi).await;
    world.browser.add(PLACE, shop());
    let chat = world.chat(mode).await;
    world.engine.share_tabs(chat.clone(), vec![world.browser.tab("s", PLACE)]).await.unwrap();
    let calls = calls.into_iter().map(|args| Call("run_macro", args));
    world.service.will([Call("read_page", json!({}))].into_iter().chain(calls).chain([Text("Done.")]));
    world.send(&chat, "Go on").await;
    (world, chat)
}

fn sent(world: &World) -> String {
    world.service.seen().last().unwrap().to_string()
}

#[tokio::test]
async fn ai_hears_the_names_and_runs_all_steps_with_one_call() {
    let (world, chat) = asked(Mode::Auto, vec![json!({"macro": "Filter"})]).await;
    world.ended(&chat).await;
    assert_eq!(world.browser.log(), ["click Show filters on shop.test", "click Next page on shop.test"]);
    let sent = sent(&world);
    assert!(sent.contains("Look for (blanks: Word)") && sent.contains("The macro Filter is done"));
    assert!(!sent.contains("Step 1"), "AI gets the names, not the steps");
}

#[tokio::test]
async fn a_step_that_counts_asks_in_every_mode_and_a_no_ends_it() {
    for mode in [Mode::AskBeforeActing, Mode::Auto] {
        let (world, chat) = asked(mode, vec![json!({"macro": "Order again"})]).await;
        loop {
            let open = world.until(&chat, |c| c.question.is_some()).await.question.unwrap();
            let is_buying = open.title.contains("Buy");
            world.engine.answer(chat.clone(), open.id, if is_buying { Choice::DontAllow } else { Choice::AllowOnce });
            if is_buying {
                break;
            }
        }
        world.ended(&chat).await;
        assert_eq!(world.browser.log(), ["click Show filters on shop.test"]);
    }
}

#[tokio::test]
async fn full_access_does_not_open_what_always_asks() {
    let (world, chat) = asked(Mode::Auto, vec![]).await;
    world.ended(&chat).await;
    assert!(world.engine.give_full_access(chat.clone(), vec!["shop.test".into()]).await.is_ok());
    world.service.will([Call("run_macro", json!({"macro": "Order again"})), Text("Done.")]);
    world.send(&chat, "Again").await;
    let open = world.until(&chat, |c| c.question.is_some()).await.question.unwrap();
    assert!(open.important && open.title.contains("Buy"));
    world.engine.answer(chat.clone(), open.id, Choice::DontAllow);
    world.ended(&chat).await;
}

#[tokio::test]
async fn a_chat_that_only_reads_runs_none_and_hears_of_none() {
    let (world, chat) = asked(Mode::ReadOnly, vec![json!({"macro": "Filter"})]).await;
    world.ended(&chat).await;
    assert!(world.browser.log().is_empty());
    assert!(!sent(&world).contains("macros for this site"));
}

#[tokio::test]
async fn a_macro_never_types_a_password_for_ai() {
    let (world, chat) = asked(Mode::Auto, vec![json!({"macro": "Fill in", "blanks": {"Word": "made-up"}})]).await;
    world.ended(&chat).await;
    assert!(world.browser.log().is_empty());
}

#[tokio::test]
async fn a_blank_that_is_missing_is_named_and_nothing_runs() {
    let (world, chat) = asked(Mode::Auto, vec![json!({"macro": "Look for"}), json!({"macro": "Look for", "blanks": {"Word": "ombak"}})]).await;
    world.ended(&chat).await;
    assert_eq!(world.browser.log(), ["type ombak into Search on shop.test", "click Next page on shop.test"]);
    assert!(sent(&world).contains("Fill in the blank Word"));
}

#[tokio::test]
async fn a_name_nobody_gave_runs_nothing() {
    let (world, chat) = asked(Mode::Auto, vec![json!({"macro": "id-Filter"}), json!({"macro": "Empty the shop"})]).await;
    world.ended(&chat).await;
    assert!(world.browser.log().is_empty());
}

#[tokio::test]
async fn steps_are_only_allowed_while_a_macro_runs() {
    let (world, chat) = asked(Mode::Auto, vec![]).await;
    world.ended(&chat).await;
    let step = BrowserAction::Click { tab: "s".into(), element: 1 };
    let tab = world.browser.state().tabs[0].clone();
    let facts = Facts { tab: Some(tab), elements: vec![button(1, "Show filters")], ..Default::default() };
    assert!(world.engine.macro_step_may(chat, step, facts).await.is_some());
}
