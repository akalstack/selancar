//! What a macro may do. The same rules and words as for AI, without a chat: these functions need no engine and no AI.

use crate::actions::{BrowserAction, ElementFacts, Facts};
use crate::gate::{self, Gate, Important, Memory, Mode, Need};
use crate::say::say;
use crate::site;
use crate::words;

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum MacroVerdict {
    Free,
    /// Only after a yes for exactly this step.
    Asks {
        question: String,
        details: Vec<String>,
    },
    Never {
        reason: String,
    },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FieldKind {
    Plain,
    /// A name, an address, a phone number.
    Personal,
    /// Passwords, cards and codes.
    Secret,
}

/// Who started it.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum MacroStarter {
    /// Nobody clicked for it, so there is nobody to ask, and everything important is refused.
    Itself,
    /// It runs at its time, and waits for the person before what counts. It never signs in.
    Routine,
    Person,
}

#[uniffi::export]
pub fn field_kind(label: String, input_type: String, autocomplete: String) -> FieldKind {
    if words::is_secret_field(&label, &input_type, &autocomplete) {
        FieldKind::Secret
    } else if words::is_personal_field(&label, &input_type, &autocomplete) {
        FieldKind::Personal
    } else {
        FieldKind::Plain
    }
}

/// Whether this button only signs in. Selancar presses no other one with a saved password.
#[uniffi::export]
pub fn only_signs_in(button: ElementFacts) -> bool {
    matches!(words::important_click(&button), None | Some(Important::SignIn | Important::Unsure | Important::SubmitPersonalData))
}

/// - `sites`: the ones of the macro.
#[uniffi::export]
pub fn check_macro_step(action: BrowserAction, facts: Facts, starter: MacroStarter, sites: Vec<String>) -> MacroVerdict {
    let Some(tab) = &facts.tab else { return MacroVerdict::Never { reason: say!("The page is closed.") } };
    if !site::is_on(&tab.url, &sites) {
        return MacroVerdict::Never { reason: say!("This page is not one of the sites of the macro.") };
    }
    // The person made or chose the macro for this tab and these sites, so nothing has to ask about those.
    let memory = Memory { shared_tabs: [tab.id.clone()].into(), ..Default::default() };
    let check = gate::needs(&action, &facts, &Gate::new(Mode::Auto, memory));
    if let Some(Need::Never(why)) = check.needs.iter().find(|n| matches!(n, Need::Never(_))) {
        return MacroVerdict::Never { reason: why.clone() };
    }
    let element = facts.elements.first();
    let goes = [
        facts.target_url.as_deref(),
        element.and_then(|e| e.href.as_deref()).filter(|h| site::web_address(h).is_ok()),
        element.filter(|e| e.submits).and_then(|e| e.form.as_ref()).map(|f| f.action_url.as_str()),
        match &action {
            BrowserAction::OpenAddress { url, .. } => Some(url.as_str()),
            _ => None,
        },
    ];
    let leaves = goes.into_iter().flatten().any(|url| !site::is_on(url, &sites));
    let asks: Vec<Need> = check
        .needs
        .into_iter()
        .filter(|need| match need {
            Need::Important(Important::Unsure, _) => !element.is_some_and(only_goes_on_watching),
            Need::Important(..) => true,
            Need::Leave(_) => leaves,
            _ => false,
        })
        .collect();
    if asks.is_empty() {
        return if leaves { left_its_sites(&goes, &sites) } else { MacroVerdict::Free };
    }
    let (question, details) = gate::question(Some(&action), &facts, &asks);
    if starter == MacroStarter::Routine && asks.iter().any(|n| matches!(n, Need::Important(Important::SignIn, _))) {
        return MacroVerdict::Never { reason: say!("A routine never signs in. Sign in to this site yourself, and it can go on the next time.") };
    }
    if starter == MacroStarter::Itself {
        return MacroVerdict::Never { reason: say!("This step has to be started by you: {question}", question) };
    }
    if leaves && !asks.iter().any(|n| matches!(n, Need::Important(..))) {
        return left_its_sites(&goes, &sites);
    }
    MacroVerdict::Asks { question, details }
}

/// "Yes" alone could mean anything. Below "Continue watching?" it is clear, when nothing important is said there.
fn only_goes_on_watching(element: &ElementFacts) -> bool {
    const ASKS: &[&str] = &[
        "continue watching",
        "still watching",
        "continue playing",
        "still listening",
        "lanjutkan menonton",
        "masih menonton",
        "lanjut menonton",
        "weiter ansehen",
        "noch da",
    ];
    const YES: &[&str] = &["yes", "ya", "ja", "ok", "continue", "lanjutkan"];
    let about = words::normalize(&element.context);
    YES.contains(&words::normalize(&element.label).as_str())
        && element.form.is_none()
        && element.frame_url.is_none()
        && ASKS.iter().any(|a| about.contains(a))
        && words::important_words(&element.context).is_none()
}

fn left_its_sites(goes: &[Option<&str>], sites: &[String]) -> MacroVerdict {
    let to = goes.iter().flatten().find(|u| !site::is_on(u, sites)).and_then(|u| site::site_of_text(u)).unwrap_or_default();
    MacroVerdict::Never { reason: say!("This step leads to {site}, which is not one of the sites of the macro.", site = to) }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::actions::{ElementRole, FormFacts, FormField, TabFacts};

    fn on(url: &str, element: ElementFacts) -> Facts {
        let tab = TabFacts { id: "1".into(), url: url.into(), title: String::new(), signed_in: true, private: false };
        Facts { tab: Some(tab), elements: vec![element], ..Default::default() }
    }

    fn button(label: &str) -> ElementFacts {
        ElementFacts { id: 7, role: ElementRole::Button, label: label.into(), ..Default::default() }
    }

    fn press(label: &str, starter: MacroStarter) -> MacroVerdict {
        let click = BrowserAction::Click { tab: "1".into(), element: 7 };
        check_macro_step(click, on("https://video.example.com/watch", button(label)), starter, vec!["example.com".into()])
    }

    #[test]
    fn a_saved_password_is_sent_only_with_a_button_that_signs_in() {
        for label in ["Sign in", "Log in", "Masuk", "Continue", "Next", ""] {
            assert!(only_signs_in(button(label)), "{label}");
        }
        for label in ["Delete account", "Hapus akun", "Buy now", "Pay", "Send money"] {
            assert!(!only_signs_in(button(label)), "{label}");
        }
    }

    #[test]
    fn an_ordinary_button_is_free_also_where_somebody_is_signed_in() {
        for label in ["Skip", "Lewati", "Reject all", "Close", "No thanks", "Theater mode"] {
            assert_eq!(press(label, MacroStarter::Itself), MacroVerdict::Free, "{label}");
        }
    }

    #[test]
    fn by_itself_nothing_important_happens_and_by_hand_it_asks() {
        for label in ["Buy now", "Send", "Post", "Delete", "Sign in", "Pay $5", "Hapus", "Kirim", ""] {
            assert!(matches!(press(label, MacroStarter::Itself), MacroVerdict::Never { .. }), "{label}");
            assert!(matches!(press(label, MacroStarter::Person), MacroVerdict::Asks { .. }), "{label}");
        }
    }

    #[test]
    fn a_routine_asks_too_and_never_signs_in() {
        for label in ["Buy now", "Send", "Post", "Delete", "Hapus", "Kirim"] {
            assert!(matches!(press(label, MacroStarter::Routine), MacroVerdict::Asks { .. }), "{label}");
        }
        for label in ["Sign in", "Log in with Example", "Masuk"] {
            assert!(matches!(press(label, MacroStarter::Routine), MacroVerdict::Never { .. }), "{label}");
        }
        assert_eq!(press("Next page", MacroStarter::Routine), MacroVerdict::Free);
    }

    #[test]
    fn yes_is_only_clear_below_a_question_about_watching() {
        let asked = |context: &str| {
            let click = BrowserAction::Click { tab: "1".into(), element: 7 };
            let yes = ElementFacts { context: context.into(), ..button("Yes") };
            check_macro_step(click, on("https://example.com/", yes), MacroStarter::Itself, vec!["example.com".into()])
        };
        assert_eq!(asked("Video paused. Continue watching? No Yes"), MacroVerdict::Free);
        for other in ["Are you sure?", "", "Continue watching? Yes, buy Premium for $9"] {
            assert!(matches!(asked(other), MacroVerdict::Never { .. }), "{other}");
        }
    }

    #[test]
    fn it_stays_on_its_sites() {
        let click = || BrowserAction::Click { tab: "1".into(), element: 7 };
        let sites = || vec!["example.com".to_owned()];
        let elsewhere = check_macro_step(click(), on("https://badexample.com/", button("Skip")), MacroStarter::Person, sites());
        assert!(matches!(elsewhere, MacroVerdict::Never { .. }));
        let link = ElementFacts { role: ElementRole::Link, href: Some("https://other.example.net/".into()), ..button("Read more about it here") };
        assert!(matches!(check_macro_step(click(), on("https://example.com/", link.clone()), MacroStarter::Person, sites()), MacroVerdict::Never { .. }));
        let inside = ElementFacts { href: Some("https://news.example.com/a".into()), ..link };
        assert_eq!(check_macro_step(click(), on("https://example.com/", inside), MacroStarter::Itself, sites()), MacroVerdict::Free);
    }

    #[test]
    fn secrets_and_tests_for_people_are_never_touched() {
        let field = ElementFacts { role: ElementRole::TextField, input_type: "password".into(), ..button("Password") };
        let typing = BrowserAction::TypeText { tab: "1".into(), element: 7, text: "a".into(), submit: false };
        let sites = vec!["example.com".to_owned()];
        assert!(matches!(check_macro_step(typing, on("https://example.com/", field), MacroStarter::Person, sites.clone()), MacroVerdict::Never { .. }));
        let check = ElementFacts { person_check: true, ..button("I am not a robot") };
        let click = BrowserAction::Click { tab: "1".into(), element: 7 };
        assert!(matches!(check_macro_step(click, on("https://example.com/", check), MacroStarter::Person, sites), MacroVerdict::Never { .. }));
    }

    #[test]
    fn a_form_with_somebodys_data_asks_whatever_its_button_says() {
        let field = FormField { label: "Email".into(), input_type: "email".into(), autocomplete: "email".into(), filled: true };
        let form = FormFacts { action_url: "https://example.com/join".into(), is_get: false, fields: vec![field] };
        let next = ElementFacts { submits: true, form: Some(form), ..button("Next") };
        let click = BrowserAction::Click { tab: "1".into(), element: 7 };
        let sites = vec!["example.com".to_owned()];
        assert!(matches!(
            check_macro_step(click.clone(), on("https://example.com/", next.clone()), MacroStarter::Itself, sites.clone()),
            MacroVerdict::Never { .. }
        ));
        assert!(matches!(check_macro_step(click, on("https://example.com/", next), MacroStarter::Person, sites), MacroVerdict::Asks { .. }));
    }

    #[test]
    fn a_frame_of_another_site_is_not_pressed_by_itself() {
        let framed = ElementFacts { frame_url: Some("https://ads.example.net/a".into()), ..button("Skip") };
        let click = BrowserAction::Click { tab: "1".into(), element: 7 };
        assert!(matches!(
            check_macro_step(click, on("https://example.com/", framed), MacroStarter::Itself, vec!["example.com".into()]),
            MacroVerdict::Never { .. }
        ));
    }
}
