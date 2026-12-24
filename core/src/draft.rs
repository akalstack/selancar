//! What a page is about to send, as it stands there at this moment. The app reads it from the page, and the card shows it
//! instead of what an AI says it wrote.

use crate::actions::*;
use crate::gate::{Choice, Important, Need, main_need};
use crate::say::say;
use crate::site;

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum DraftKind {
    /// Who sends it.
    Account,
    Recipient,
    Subject,
    When,
    Text,
    Attachment,
    /// Anything else that is filled in.
    Field,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct DraftPart {
    pub kind: DraftKind,
    /// What the page calls it.
    pub label: String,
    pub text: String,
    /// It would be sent, and the page does not show it.
    pub hidden: bool,
    /// The field the step itself types into.
    pub own: bool,
}

/// What is not on the card, and that it is not.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum GapKind {
    /// A part from another site, which is named.
    Frame,
    /// A part of the page that no script can look into.
    Closed,
    /// A drawing in place of words.
    Drawing,
    /// So many values that the page does not show.
    HiddenValues,
    /// So many letters of the text did not fit.
    Rest,
    /// So many more fields.
    Fields,
    /// Nobody is named as the one who gets it.
    Recipient,
    /// The page does not say who sends it.
    Account,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct DraftGap {
    pub kind: GapKind,
    pub what: String,
    pub count: u64,
}

#[derive(Debug, Clone, PartialEq, Default, uniffi::Record)]
pub struct PageDraft {
    pub parts: Vec<DraftPart>,
    pub gaps: Vec<DraftGap>,
}

/// What the card shows, with what the yes on it does.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct DraftCard {
    pub act: Important,
    pub parts: Vec<DraftPart>,
    pub gaps: Vec<DraftGap>,
}

/// Takes the draft out of facts where no card shows it. The app compares it with the page right before the click, and
/// whatever nobody saw may change.
pub fn forget(facts: &mut Facts) {
    for element in &mut facts.elements {
        element.draft = None;
    }
}

/// Whether a card for these needs shows what is sent.
pub fn act_of(action: &BrowserAction, facts: &Facts, needs: &[Need]) -> Option<Important> {
    let sends = match action {
        BrowserAction::Click { .. } => true,
        BrowserAction::TypeText { submit, text, .. } => *submit || text.contains(['\n', '\r']),
        _ => false,
    };
    let Some(Need::Important(kind, _)) = main_need(needs) else { return None };
    let shows = matches!(kind, Important::Send | Important::Post | Important::SubmitPersonalData | Important::Unsure);
    (sends && shows && facts.elements.first().is_some_and(|e| e.draft.is_some())).then_some(*kind)
}

pub fn card(action: &BrowserAction, facts: &Facts, needs: &[Need]) -> Option<DraftCard> {
    let act = act_of(action, facts, needs)?;
    let mut draft = facts.elements.first()?.draft.clone()?;
    // The words are not on the page yet. They take the place of what is in the field now.
    if let BrowserAction::TypeText { text, .. } = action {
        let label = facts.elements[0].label.clone();
        match draft.parts.iter_mut().find(|p| p.own) {
            Some(part) => part.text = text.clone(),
            None => draft.parts.push(DraftPart { kind: DraftKind::Text, label, text: text.clone(), hidden: false, own: true }),
        }
    }
    for part in &mut draft.parts {
        part.label = readable(&part.label, false).chars().take(80).collect();
        part.text = readable(&part.text, true);
    }
    draft.parts.retain(|p| !p.text.trim().is_empty());
    for gap in &mut draft.gaps {
        // The page can say anything about its frames, so only an address counts.
        gap.what = site::site_of_text(&gap.what).unwrap_or_default();
    }
    if draft.parts.is_empty() && draft.gaps.is_empty() {
        return None;
    }
    let has = |kind| draft.parts.iter().any(|p| p.kind == kind);
    let mut missing = Vec::new();
    if act == Important::Send && !has(DraftKind::Recipient) {
        missing.push(GapKind::Recipient);
    }
    if matches!(act, Important::Send | Important::Post) && !has(DraftKind::Account) {
        missing.push(GapKind::Account);
    }
    draft.gaps.extend(missing.into_iter().map(|kind| DraftGap { kind, what: String::new(), count: 0 }));
    Some(DraftCard { act, parts: draft.parts, gaps: draft.gaps })
}

/// The question above it. Nil keeps the usual one.
pub fn title(card: &DraftCard, site: &str) -> Option<String> {
    match card.act {
        Important::Send => Some(say!("Send this on {site}?", site)),
        Important::Post => Some(say!("Post this on {site}?", site)),
        // A button such as "Save" in a form with a day and a name.
        Important::Unsure if card.parts.iter().any(|p| p.kind == DraftKind::When) => Some(say!("Save this on {site}?", site)),
        _ => None,
    }
}

/// One yes is for this one message, so there is none for the whole task.
pub fn choices() -> Vec<Choice> {
    vec![Choice::AllowOnce, Choice::Change, Choice::DontAllow]
}

/// Without signs that nobody sees or that turn the order of the letters around. Lines stay where they matter.
fn readable(text: &str, has_lines: bool) -> String {
    let turns = |c: char| matches!(c, '\u{200B}' | '\u{200E}' | '\u{200F}' | '\u{202A}'..='\u{202E}' | '\u{2060}'..='\u{2069}' | '\u{FEFF}' | '\u{E0000}'..='\u{E007F}');
    text.replace("\r\n", "\n").chars().filter(|c| has_lines && matches!(c, '\n' | '\t') || !c.is_control() && !turns(*c)).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn part(kind: DraftKind, text: &str) -> DraftPart {
        DraftPart { kind, label: "To".into(), text: text.into(), hidden: false, own: false }
    }

    fn facts(parts: Vec<DraftPart>) -> Facts {
        let draft = Some(PageDraft { parts, gaps: vec![] });
        Facts { elements: vec![ElementFacts { id: 1, label: "Send".into(), draft, ..Default::default() }], ..Default::default() }
    }

    fn sends(kind: Important) -> Vec<Need> {
        vec![Need::Important(kind, "mail.test".into())]
    }

    fn click() -> BrowserAction {
        BrowserAction::Click { tab: "a".into(), element: 1 }
    }

    #[test]
    fn what_is_missing_is_named() {
        let card = card(&click(), &facts(vec![part(DraftKind::Text, "Hello")]), &sends(Important::Send)).unwrap();
        assert_eq!(card.gaps.iter().map(|g| g.kind).collect::<Vec<_>>(), [GapKind::Recipient, GapKind::Account]);
    }

    #[test]
    fn words_that_turn_around_are_shown_as_they_are_sent() {
        let card = card(&click(), &facts(vec![part(DraftKind::Recipient, "\u{202E}moc.live@a\u{200B}\nx")]), &sends(Important::Send)).unwrap();
        assert_eq!(card.parts[0].text, "moc.live@a\nx");
    }

    #[test]
    fn typed_words_take_the_place_of_the_old_ones() {
        let action = BrowserAction::TypeText { tab: "a".into(), element: 1, text: "New".into(), submit: true };
        let old = DraftPart { own: true, ..part(DraftKind::Text, "Old") };
        let card = card(&action, &facts(vec![old]), &sends(Important::Send)).unwrap();
        assert_eq!(card.parts.iter().map(|p| p.text.as_str()).collect::<Vec<_>>(), ["New"]);
    }

    #[test]
    fn buying_and_ordinary_steps_show_none() {
        let facts = facts(vec![part(DraftKind::Text, "Hello")]);
        assert!(card(&click(), &facts, &sends(Important::Buy)).is_none());
        assert!(card(&click(), &facts, &[Need::Act("mail.test".into())]).is_none());
    }
}
