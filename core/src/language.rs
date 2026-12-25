//! The language of the app, from the same file in `Languages/` that the interface reads. English has none: its sentences
//! stand in the code, and `say!` finds the others by them. See docs/languages.md.

use std::{
    collections::HashMap,
    sync::{PoisonError, RwLock},
};

use serde::Deserialize;

#[derive(Deserialize)]
#[serde(untagged)]
enum Text {
    Same(String),
    /// By the form of the number: "one", "few", "many", "other".
    Counted(HashMap<String, String>),
}

/// How a language counts. A new one that counts in another way gets a case here and in `Language.swift`.
#[derive(Deserialize)]
#[serde(rename_all = "kebab-case")]
enum Plural {
    None,
    One,
    ZeroOne,
    FewMany,
}

impl Plural {
    fn form(&self, number: &str) -> &'static str {
        let number: u64 = number.parse().unwrap_or(2);
        let (ones, tens) = (number % 10, number % 100);
        match self {
            Self::None => "other",
            Self::One if number == 1 => "one",
            Self::ZeroOne if number < 2 => "one",
            Self::One | Self::ZeroOne => "other",
            Self::FewMany if ones == 1 && tens != 11 => "one",
            Self::FewMany if (2..=4).contains(&ones) && !(12..=14).contains(&tens) => "few",
            Self::FewMany => "many",
        }
    }
}

#[derive(Deserialize)]
struct Language {
    /// "Bahasa Indonesia". An AI is told to answer in it when a question does not show its own language.
    name: String,
    plural: Plural,
    texts: HashMap<String, Text>,
}

static CURRENT: RwLock<Option<Language>> = RwLock::new(None);

/// Chosen once, before the first engine: what was written for the person stays as it is.
/// - `file` is what stands in the language file. Empty means English. False when it could not be read.
#[uniffi::export]
pub fn use_language(file: String) -> bool {
    let language = serde_json::from_str(&file).ok();
    let is_known = file.is_empty() || language.is_some();
    *CURRENT.write().unwrap_or_else(PoisonError::into_inner) = language;
    is_known
}

pub fn is_language(file: &str) -> bool {
    serde_json::from_str::<Language>(file).is_ok()
}

/// The name of the language, when it is not English.
pub fn name() -> Option<String> {
    CURRENT.read().unwrap_or_else(PoisonError::into_inner).as_ref().map(|language| language.name.clone())
}

/// A text that came with the app in a file, such as the name of a ready skill. One that no language file knows, because
/// it is newer than the app, stays as it is.
pub fn said(text: &str) -> String {
    words(text, None, str::to_owned)
}

/// What the person reads in place of an English text, or the text itself.
pub fn words<T>(english: &str, number: Option<&str>, with: impl FnOnce(&str) -> T) -> T {
    let current = CURRENT.read().unwrap_or_else(PoisonError::into_inner);
    let own = current.as_ref().and_then(|language| match language.texts.get(english)? {
        Text::Same(text) => Some(text),
        Text::Counted(forms) => forms.get(language.plural.form(number.unwrap_or("2"))).or_else(|| forms.get("other")),
    });
    with(own.map_or(english, String::as_str))
}
