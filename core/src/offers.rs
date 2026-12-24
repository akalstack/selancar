//! Actions that a page offers to AI (WebMCP). Everything here was written by the page, so it is read like the words on
//! a button: its hints can make us more careful, and never less.

use crate::actions::Offer;
use crate::gate::Important;
use crate::tools::{clip, visible};
use crate::words;
use serde_json::Value;

/// More are not listed. An honest page has a handful.
const MOST: usize = 40;
const MOST_FIELDS: usize = 30;
const LONGEST_NAME: usize = 128;
pub const LONGEST_INPUT: usize = 20_000;
/// How deep the values may be nested, so that nothing hides below what a card can show.
const DEEPEST: usize = 6;

impl Offer {
    fn schema(&self) -> Value {
        serde_json::from_str(&self.schema).unwrap_or_default()
    }

    /// What it would finish, or nil when it seems to look something up, or only fills in a form that nobody sends yet.
    pub fn kind(&self) -> Option<Important> {
        let by_name = words::important_tool(&self.name, "", self.says_reading && !self.is_consequential);
        let by_words = words::important_words(&self.description);
        if self.is_form && !self.sends && !self.is_consequential {
            return None;
        }
        match by_name {
            // The name says nothing, and the description may.
            Some(Important::Unsure) => Some(by_words.unwrap_or(Important::Unsure)),
            Some(kind) if by_words.is_some_and(|w| w.always_asks()) && !kind.always_asks() => by_words,
            Some(kind) => Some(kind),
            None => by_words,
        }
    }

    /// A field for a password, card or code. With its name, its title and what the page says about it.
    pub fn secret_field(&self, input: &str) -> Option<String> {
        let schema = self.schema();
        let given: Value = serde_json::from_str(input).unwrap_or_default();
        let about = |name: &str| {
            let field = &schema["properties"][name];
            let text = |key: &str| field[key].as_str().unwrap_or_default().to_owned();
            [spaced(name), text("title"), text("description")].into_iter().any(|t| words::is_secret_field(&t, &text("format"), ""))
        };
        let top = given.as_object().into_iter().flatten().map(|(name, _)| name.clone()).find(|name| about(name));
        top.or_else(|| names(&given, 0).into_iter().find(|name| words::is_secret_field(&spaced(name), "", "")))
    }

    pub fn has_personal_field(&self, input: &str) -> bool {
        let schema = self.schema();
        let given: Value = serde_json::from_str(input).unwrap_or_default();
        names(&given, 0).iter().any(|name| {
            let title = schema["properties"][name]["title"].as_str().unwrap_or_default();
            words::is_personal_field(&spaced(name), "", "") || words::is_personal_field(title, "", "")
        })
    }

    /// A line for the AI, and one for each field.
    fn describe(&self) -> String {
        let schema = self.schema();
        let needed: Vec<&str> = schema["required"].as_array().into_iter().flatten().filter_map(Value::as_str).collect();
        let mut lines = vec![format!("{}: {}", self.name, line(&self.description, 500))];
        for (name, field) in schema["properties"].as_object().into_iter().flatten().take(MOST_FIELDS) {
            let kind = field["type"].as_str().unwrap_or("any");
            let must = if needed.contains(&name.as_str()) { ", needed" } else { "" };
            let mut text = format!("  {} ({}{must})", line(name, 60), line(kind, 20));
            if let Some(about) = field["description"].as_str().or(field["title"].as_str()) {
                text.push_str(&format!(": {}", line(about, 200)));
            }
            if let Some(choices) = field["enum"].as_array() {
                let choices: Vec<_> = choices.iter().take(30).map(|c| line(&c.as_str().map_or_else(|| c.to_string(), str::to_owned), 40)).collect();
                text.push_str(&format!(" One of: {}", choices.join(", ")));
            }
            // An inner object or list, as the page wrote it.
            if field["properties"].is_object() || field["items"].is_object() {
                text.push_str(&format!(" {}", line(&field.to_string(), 600)));
            }
            lines.push(text);
        }
        if self.is_form && !self.sends {
            lines.push("  It fills in a form on the page and does not send it.".into());
        }
        lines.join("\n")
    }
}

fn line(text: &str, max: usize) -> String {
    clip(&visible(text), max)
}

/// "cardNumber" and "card_number" are both two words.
fn spaced(name: &str) -> String {
    let mut out = String::new();
    let mut before = ' ';
    for c in name.chars() {
        if c.is_uppercase() && before.is_lowercase() {
            out.push(' ');
        }
        out.push(if matches!(c, '_' | '-' | '.') { ' ' } else { c });
        before = c;
    }
    out
}

/// All names in the values, also of inner objects.
fn names(value: &Value, depth: usize) -> Vec<String> {
    if depth > DEEPEST {
        return vec![];
    }
    match value {
        Value::Object(all) => all.iter().flat_map(|(k, v)| std::iter::once(k.clone()).chain(names(v, depth + 1))).collect(),
        Value::Array(all) => all.iter().flat_map(|v| names(v, depth + 1)).collect(),
        _ => vec![],
    }
}

fn is_too_deep(value: &Value, depth: usize) -> bool {
    match value {
        Value::Object(all) => depth >= DEEPEST || all.values().any(|v| is_too_deep(v, depth + 1)),
        Value::Array(all) => depth >= DEEPEST || all.iter().any(|v| is_too_deep(v, depth + 1)),
        _ => false,
    }
}

/// Those that can be used at all. Two with one name are both left out, since nobody could say which one is meant.
pub fn usable(all: Vec<Offer>) -> Vec<Offer> {
    let is_fine = |o: &Offer| {
        let alone = all.iter().filter(|other| other.name == o.name).count() == 1;
        // A name that shows differently than it is could look like another one on the card.
        let plain = !o.name.is_empty() && o.name.len() <= LONGEST_NAME && o.name.chars().all(|c| c.is_ascii_graphic());
        alone && plain && !o.is_debugging
    };
    all.iter().filter(|o| is_fine(o)).take(MOST).cloned().collect()
}

pub fn list(offers: &[Offer]) -> String {
    offers.iter().map(Offer::describe).collect::<Vec<_>>().join("\n")
}

/// The values as text, or what is wrong with them.
pub fn checked_input(input: &Value) -> Result<String, String> {
    let text = input.to_string();
    if text.len() > LONGEST_INPUT {
        return Err(format!("The arguments are too long. At most {LONGEST_INPUT} characters."));
    }
    if is_too_deep(input, 0) { Err("The arguments are nested too deep.".into()) } else { Ok(text) }
}
