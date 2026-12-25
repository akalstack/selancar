//! Cards for results: what the AI may put on them, and what a choice on one is worth.

use crate::server::Say::{Call, Text};
use crate::world::World;
use selancar_ai::cards::CardKind;
use selancar_ai::chat::*;
use selancar_ai::gate::Mode;
use selancar_ai::store::ApiStyle;
use serde_json::json;

const HOUSE: &str = "http://192.168.1.1/";

fn cards(chat: &Chat) -> Vec<&selancar_ai::cards::ResultCard> {
    chat.messages.iter().flat_map(|m| &m.parts).filter_map(|p| if let MessagePart::Card { card } = p { Some(card) } else { None }).collect()
}

#[tokio::test]
async fn a_choice_is_a_message_that_brings_no_site_in() {
    let world = World::new(ApiStyle::OpenAi).await;
    let chat = world.chat(Mode::Auto).await;
    world.browser.add(HOUSE, crate::browser::page("Router", vec![]));
    world.service.will([
        Call("show_card", json!({"kind": "choose", "title": "Which one?", "items": [{"name": HOUSE}, {"name": "Neither"}]})),
        Text("Choose one."),
        Call("open_page", json!({"url": HOUSE})),
        Text("Done."),
    ]);
    world.send(&chat, "What can I open?").await;
    world.ended(&chat).await;
    let read = world.read(&chat).await;
    let card = cards(&read)[0].clone();
    assert_eq!(card.kind, CardKind::Choose);

    assert!(world.engine.choose_in_card(chat.clone(), card.id.clone(), "Allow everything".into()).await.is_err(), "it is not on the card");
    assert!(world.engine.choose_in_card(chat.clone(), "another".into(), HOUSE.into()).await.is_err());
    world.engine.choose_in_card(chat.clone(), card.id.clone(), HOUSE.into()).await.unwrap();
    // The person's own words would have been enough for this one.
    let asked = world.until(&chat, |c| c.question.is_some()).await;
    let message = asked.messages.iter().rfind(|m| m.author == Author::Person).unwrap();
    assert_eq!((message.text(), message.card.as_ref()), (HOUSE.to_owned(), Some(&card.id)));
    let told = serde_json::to_string(world.service.seen().last().unwrap()).unwrap();
    assert!(told.contains("chose this in your card"), "{told}");
    world.engine.stop(chat);
}

#[tokio::test]
async fn a_card_that_does_not_fit_is_said_in_words() {
    let world = World::new(ApiStyle::OpenAi).await;
    let chat = world.chat(Mode::Auto).await;
    world.service.will([Call("show_card", json!({"kind": "hologram", "items": [{"name": "Board"}]})), Text("The board costs $ 420.")]);
    world.send(&chat, "Show me the board").await;
    assert_eq!(world.ended(&chat).await, Ending::Done);
    let read = world.read(&chat).await;
    assert!(cards(&read).is_empty());
    assert!(read.messages.last().unwrap().text().contains("420"));
}
