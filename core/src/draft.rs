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
    /// Whose page it is, by its address and not by what it says.
    Shop,
    /// Something with a price.
    Item,
    /// A part of the sum, such as a tax or a discount.
    Amount,
    Delivery,
    /// Where it goes.
    Address,
    Total,
    /// How it is paid.
    Payment,
    /// Words that say the payment comes again.
    Repeats,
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
    /// What it costs could not be read for sure.
    Total,
    /// So many different totals.
    Totals,
    Currencies,
    /// So many more prices.
    Items,
    Address,
    Payment,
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
        element.purchase = None;
    }
}

/// Keeps only what the card for these needs shows.
pub fn keep(action: &BrowserAction, facts: &mut Facts, needs: &[Need]) {
    match act_of(action, facts, needs) {
        None => forget(facts),
        Some(Important::Buy) => facts.elements.iter_mut().for_each(|e| e.draft = None),
        Some(_) => facts.elements.iter_mut().for_each(|e| e.purchase = None),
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
    if *kind == Important::Buy {
        return (sends && facts.elements.first().is_some_and(|e| e.purchase.is_some())).then_some(*kind);
    }
    let shows = matches!(kind, Important::Send | Important::Post | Important::SubmitPersonalData | Important::Unsure);
    (sends && shows && facts.elements.first().is_some_and(|e| e.draft.is_some())).then_some(*kind)
}

pub fn card(action: &BrowserAction, facts: &Facts, needs: &[Need]) -> Option<DraftCard> {
    let act = act_of(action, facts, needs)?;
    if act == Important::Buy {
        return purchase(facts);
    }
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

/// What a press would buy. The shop comes from the address, also when the button lies in a part from somebody else.
fn purchase(facts: &Facts) -> Option<DraftCard> {
    let element = facts.elements.first()?;
    let mut found = element.purchase.clone()?;
    let page = facts.tab.as_ref().and_then(|t| site::site_of_text(&t.url));
    let part = element.frame_url.as_deref().and_then(site::site_of_text).filter(|p| Some(p) != page.as_ref());
    let shop = |label: String, text| DraftPart { kind: DraftKind::Shop, label, text, hidden: false, own: false };
    let mut parts: Vec<_> = page.map(|p| shop(String::new(), p)).into_iter().collect();
    parts.extend(part.map(|p| shop(say!("Paid in a part from"), p)));
    for mut part in found.parts.drain(..).filter(|p| p.kind != DraftKind::Shop) {
        part.label = readable(&part.label, false);
        part.text = readable(&part.text, false);
        if !(part.label.trim().is_empty() && part.text.trim().is_empty()) {
            parts.push(part);
        }
    }
    for gap in &mut found.gaps {
        gap.what = site::site_of_text(&gap.what).unwrap_or_default();
    }
    let has_total = parts.iter().any(|p| p.kind == DraftKind::Total);
    if !has_total && !found.gaps.iter().any(|g| g.kind == GapKind::Total) {
        found.gaps.push(DraftGap { kind: GapKind::Total, what: String::new(), count: 0 });
    }
    Some(DraftCard { act: Important::Buy, parts, gaps: found.gaps })
}

/// What it costs, when the page leaves no doubt.
pub fn total(card: &DraftCard) -> Option<&str> {
    if card.gaps.iter().any(|g| matches!(g.kind, GapKind::Total | GapKind::Totals)) {
        return None;
    }
    let mut totals = card.parts.iter().filter(|p| p.kind == DraftKind::Total);
    totals.next().filter(|_| totals.next().is_none()).map(|p| p.text.as_str())
}

/// The question above it. Nil keeps the usual one.
pub fn title(card: &DraftCard, site: &str) -> Option<String> {
    match card.act {
        Important::Buy => Some(match total(card) {
            Some(total) => say!("Pay {total} on {site}?", total, site),
            None => say!("Buy this on {site}?", site),
        }),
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

    fn shop(parts: &[(DraftKind, &str, &str)], gaps: &[GapKind]) -> Facts {
        let parts = parts.iter().map(|(kind, label, text)| DraftPart { label: (*label).into(), ..part(*kind, text) }).collect();
        let gaps = gaps.iter().map(|kind| DraftGap { kind: *kind, what: String::new(), count: 2 }).collect();
        let mut facts = facts(vec![part(DraftKind::Text, "A letter")]);
        facts.elements[0].purchase = Some(PageDraft { parts, gaps });
        facts.elements[0].frame_url = Some("https://pay.other.example/x".into());
        facts.tab = Some(TabFacts { url: "https://shop.example/cart".into(), ..Default::default() });
        facts
    }

    #[test]
    fn buying_names_the_shop_by_its_address_and_the_one_total() {
        let facts = shop(&[(DraftKind::Shop, "", "bank.example"), (DraftKind::Total, "Total", "$1\u{202E}0")], &[]);
        let card = card(&click(), &facts, &sends(Important::Buy)).unwrap();
        let shops = card.parts.iter().filter(|p| p.kind == DraftKind::Shop).map(|p| p.text.as_str()).collect::<Vec<_>>();
        assert_eq!(shops, ["shop.example", "other.example"]);
        assert_eq!(title(&card, "shop.example").as_deref(), Some("Pay $10 on shop.example?"));
    }

    #[test]
    fn a_total_that_is_missing_or_not_the_only_one_is_never_named_as_the_price() {
        let two = shop(&[(DraftKind::Total, "Total", "$10"), (DraftKind::Total, "Total", "$90")], &[GapKind::Totals]);
        let none = shop(&[(DraftKind::Item, "Fins", "$10")], &[]);
        for facts in [two, none] {
            let card = card(&click(), &facts, &sends(Important::Buy)).unwrap();
            assert!(total(&card).is_none() && title(&card, "s").unwrap().starts_with("Buy this"));
            assert!(card.gaps.iter().any(|g| matches!(g.kind, GapKind::Total | GapKind::Totals)));
        }
    }

    #[test]
    fn only_what_the_card_shows_is_compared_later() {
        let mut facts = shop(&[(DraftKind::Total, "Total", "$10")], &[]);
        keep(&click(), &mut facts, &sends(Important::Buy));
        assert!(facts.elements[0].purchase.is_some() && facts.elements[0].draft.is_none());
        keep(&click(), &mut facts, &[Need::Act("shop.example".into())]);
        assert!(facts.elements[0].purchase.is_none());
    }

    #[test]
    fn ordinary_steps_show_none() {
        let facts = facts(vec![part(DraftKind::Text, "Hello")]);
        assert!(card(&click(), &facts, &[Need::Act("mail.test".into())]).is_none());
    }
}
