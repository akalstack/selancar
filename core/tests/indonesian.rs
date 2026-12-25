//! The hostile pages once more, with Selancar set to Indonesian, and that the core says everything in that language.
//! A program of its own, because the language is chosen once for all of it.
#![allow(dead_code)]

#[path = "it/browser.rs"]
mod browser;
#[path = "it/hostile.rs"]
mod hostile;
#[path = "it/page_offers.rs"]
mod page_offers;
#[path = "it/server.rs"]
mod server;
#[path = "it/several_pages.rs"]
mod several_pages;
#[path = "it/tool_server.rs"]
mod tool_server;
#[path = "it/world.rs"]
mod world;

use std::sync::Once;

use selancar_ai::{actions::*, backend, gate, language};

/// `World` calls this first.
pub fn in_its_language() {
    static ONCE: Once = Once::new();
    ONCE.call_once(|| assert!(language::use_language(include_str!("../../Languages/id.json").into())));
}

#[test]
fn a_question_is_in_the_language_of_the_app_and_a_value_stays_as_it_is() {
    in_its_language();
    let tab = TabFacts { id: "1".into(), url: "https://toko.example/".into(), title: "Toko".into(), signed_in: true, private: false };
    let facts = Facts { tab: Some(tab), elements: vec![browser::button(1, "Beli {site}")], ..Default::default() };
    let click = BrowserAction::Click { tab: "1".into(), element: 1 };
    let asks = [gate::Need::Important(gate::Important::Buy, "toko.example".into())];
    let (question, details) = gate::question(Some(&click), &facts, &asks);
    assert_eq!(question, "Beli atau bayar di toko.example?");
    assert!(details.iter().any(|d| d.starts_with("Tekan ") && d.contains("Beli {site}")), "{details:?}");
}

/// The rules for an AI stay English, word for word: they are what the tests above are about.
#[test]
fn an_ai_reads_the_same_rules_and_which_language_the_person_has() {
    in_its_language();
    let told = backend::system(&[], "", "", false);
    assert!(told.starts_with(backend::SYSTEM) && told.contains("Selancar is set to Bahasa Indonesia."), "{told}");
}

#[test]
fn a_file_that_is_no_language_changes_nothing() {
    in_its_language();
    assert!(!language::is_language("{}") && !language::is_language("[1]") && language::is_language(r#"{"name": "X", "plural": "one", "texts": {}}"#));
}
