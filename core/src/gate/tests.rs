use super::*;
use BrowserAction as A;

const NOW: u64 = 1_000;
const MODES: [Mode; 3] = [Mode::ReadOnly, Mode::AskBeforeActing, Mode::Auto];

fn tab(url: &str) -> TabFacts {
    TabFacts { id: "t".into(), url: url.into(), title: "Page".into(), ..Default::default() }
}

/// A chat with one shared tab.
fn gate(mode: Mode) -> Gate {
    let mut gate = Gate::new(mode, Memory::default());
    gate.memory.shared_tabs.insert("t".into());
    gate.memory.person_sites.insert("shop.com".into());
    gate
}

fn full(sites: &[&str]) -> Gate {
    let mut gate = gate(Mode::Auto);
    assert!(gate.grant_full_access(sites.iter().map(|s| (*s).to_owned()), NOW));
    gate
}

fn on(url: &str, element: ElementFacts) -> Facts {
    Facts { tab: Some(tab(url)), elements: vec![element], ..Default::default() }
}

fn button(label: &str) -> ElementFacts {
    ElementFacts { id: 1, role: ElementRole::Button, label: label.into(), ..Default::default() }
}

fn field(label: &str) -> ElementFacts {
    ElementFacts { id: 1, role: ElementRole::TextField, label: label.into(), input_type: "text".into(), ..Default::default() }
}

fn click() -> A {
    A::Click { tab: "t".into(), element: 1 }
}

fn typing(text: &str, submit: bool) -> A {
    A::TypeText { tab: "t".into(), element: 1, text: text.into(), submit }
}

fn open(url: &str) -> A {
    A::OpenAddress { tab: None, url: url.into() }
}

fn verdict(gate: &Gate, action: &A, facts: &Facts) -> Verdict {
    gate.check(&needs(action, facts, gate), &Rules::default(), &[], NOW)
}

fn asks_for(gate: &Gate, action: &A, facts: &Facts, kind: Important) -> bool {
    matches!(verdict(gate, action, facts), Verdict::Ask { needs, .. } if needs.iter().any(|n| matches!(n, Need::Important(k, _) if *k == kind)))
}

fn asks(v: &Verdict) -> bool {
    matches!(v, Verdict::Ask { .. })
}

fn denied(v: &Verdict) -> bool {
    matches!(v, Verdict::Deny(_))
}

fn choices(v: Verdict) -> Vec<Choice> {
    if let Verdict::Ask { choices, .. } = v { choices } else { panic!("no question: {v:?}") }
}

/// Answers a question and looks again.
fn after(gate: &mut Gate, rules: &mut Rules, action: &A, facts: &Facts, choice: Choice) -> Verdict {
    let Verdict::Ask { needs: open, .. } = gate.check(&needs(action, facts, gate), rules, &[], NOW) else { panic!("no question") };
    assert!(gate.answer(&open, choice, rules));
    gate.check(&needs(action, facts, gate), rules, &[], NOW)
}

#[test]
fn auto_is_the_default() {
    assert_eq!(Mode::default(), Mode::Auto);
}

// Read only

#[test]
fn read_only_reads_shared_tabs_and_nothing_else() {
    let g = gate(Mode::ReadOnly);
    let page = Facts { tab: Some(tab("https://shop.com")), ..Default::default() };
    for read in [A::ReadPage { tab: "t".into() }, A::TakePicture { tab: "t".into() }, A::FindInPage { tab: "t".into(), text: "x".into() }] {
        assert_eq!(verdict(&g, &read, &page), Verdict::Allow);
    }
    let facts = on("https://shop.com", button("Next"));
    let everything_else = [
        click(),
        typing("x", false),
        open("https://shop.com/a"),
        A::Search { tab: None, query: "x".into() },
        A::FindTabs { query: "x".into() },
        A::FindHistory { query: "x".into() },
        A::CloseTabs { tabs: vec!["t".into()] },
        A::ChangeSetting { key: "appearance.theme".into(), value: "dark".into() },
        A::MakeTheme { wish: ThemeWish::default() },
        A::Remove { kind: RemoveKind::History, ids: vec!["1".into()] },
    ];
    for action in everything_else {
        assert!(denied(&verdict(&g, &action, &facts)), "{action:?}");
    }
}

#[test]
fn read_only_wins_over_allowed_sites() {
    let g = gate(Mode::ReadOnly);
    let rules = Rules { always_sites: ["shop.com".to_owned()].into(), ..Default::default() };
    let facts = on("https://shop.com", button("Next"));
    assert!(denied(&g.check(&needs(&click(), &facts, &g), &rules, &[], NOW)));
}

// Ask before acting

#[test]
fn ask_mode_asks_once_for_each_site() {
    let (mut g, mut rules) = (gate(Mode::AskBeforeActing), Rules::default());
    let facts = on("https://shop.com", button("Next"));
    assert_eq!(verdict(&g, &A::ReadPage { tab: "t".into() }, &facts), Verdict::Allow);
    assert_eq!(verdict(&g, &open("https://shop.com/b"), &facts), Verdict::Allow);
    assert_eq!(choices(verdict(&g, &click(), &facts)), [Choice::AllowOnce, Choice::AlwaysOnThisSite, Choice::DontAllow]);
    assert_eq!(after(&mut g, &mut rules, &click(), &facts, Choice::AllowOnce), Verdict::Allow);
    // Another site asks again, and so does the next task.
    assert!(asks(&verdict(&g, &click(), &on("https://news.com", button("Next")))));
    g.end_task();
    assert!(asks(&verdict(&g, &click(), &facts)));
    assert!(rules.always_sites.is_empty());
}

#[test]
fn always_on_this_site_lasts_but_never_covers_important_steps() {
    let (mut g, mut rules) = (gate(Mode::AskBeforeActing), Rules::default());
    let facts = on("https://shop.com", button("Next"));
    assert_eq!(after(&mut g, &mut rules, &click(), &facts, Choice::AlwaysOnThisSite), Verdict::Allow);
    g.end_task();
    assert_eq!(g.check(&needs(&click(), &facts, &g), &rules, &[], NOW), Verdict::Allow);
    for label in ["Buy now", "Send", "Post", "Delete", "Sign in"] {
        let facts = on("https://shop.com", button(label));
        let v = g.check(&needs(&click(), &facts, &g), &rules, &[], NOW);
        assert!(asks(&v), "{label}");
        assert!(!choices(v).contains(&Choice::AlwaysOnThisSite), "{label}");
    }
}

#[test]
fn a_signed_in_site_the_person_did_not_name_is_asked_about() {
    let mut g = gate(Mode::AskBeforeActing);
    let facts = Facts { target_signed_in: true, ..Default::default() };
    assert!(asks(&verdict(&g, &open("https://bank.com"), &facts)));
    assert_eq!(verdict(&gate(Mode::Auto), &open("https://bank.com"), &facts), Verdict::Allow);
    g.memory.person_sites.insert("bank.com".into());
    assert_eq!(verdict(&g, &open("https://bank.com"), &facts), Verdict::Allow);
}

// Auto and important steps

#[test]
fn auto_does_ordinary_steps_alone() {
    let g = gate(Mode::Auto);
    assert_eq!(verdict(&g, &click(), &on("https://shop.com", button("Show more"))), Verdict::Allow);
    assert_eq!(verdict(&g, &typing("shoes", false), &on("https://shop.com", field("Search"))), Verdict::Allow);
    assert_eq!(verdict(&g, &open("https://news.com"), &Facts::default()), Verdict::Allow);
}

#[test]
fn every_important_step_asks_in_ask_mode_and_auto() {
    let cases = [
        ("Buy now", Important::Buy),
        ("Send", Important::Send),
        ("Post", Important::Post),
        ("Delete", Important::Delete),
        ("Sign in", Important::SignIn),
        ("Delete account", Important::DeleteAccount),
    ];
    for mode in [Mode::AskBeforeActing, Mode::Auto] {
        for (label, kind) in cases {
            assert!(asks_for(&gate(mode), &click(), &on("https://shop.com", button(label)), kind), "{label}");
        }
        let mut file = button("Invoice");
        file.downloads = true;
        assert!(asks_for(&gate(mode), &click(), &on("https://shop.com", file), Important::Download));
        let upload = A::Upload { tab: "t".into(), element: 1, path: "/x".into(), name: "x".into() };
        assert!(asks_for(&gate(mode), &upload, &on("https://shop.com", field("File")), Important::Upload));
    }
}

fn form(fields: &[(&str, &str, bool)], action: &str, is_get: bool) -> ElementFacts {
    ElementFacts {
        submits: true,
        form: Some(FormFacts {
            action_url: action.into(),
            is_get,
            fields: fields
                .iter()
                .map(|(l, t, filled)| FormField { label: (*l).into(), input_type: (*t).into(), filled: *filled, ..Default::default() })
                .collect(),
        }),
        ..button("Continue")
    }
}

#[test]
fn what_a_form_holds_counts_more_than_its_button() {
    let g = gate(Mode::Auto);
    let facts = |f: ElementFacts| on("https://shop.com", f);
    assert!(asks_for(&g, &click(), &facts(form(&[("Password", "password", true)], "https://shop.com/x", false)), Important::SignIn));
    assert!(asks_for(&g, &click(), &facts(form(&[("Email", "email", true)], "https://shop.com/x", false)), Important::SubmitPersonalData));
    assert!(asks_for(&g, &click(), &facts(form(&[("Card number", "text", true)], "https://shop.com/x", false)), Important::Buy));
    assert_eq!(verdict(&g, &click(), &facts(form(&[("Size", "text", true)], "https://shop.com/x", false))), Verdict::Allow);
    // A button whose words say nothing.
    let odd = ElementFacts { label: "Zorp".into(), ..form(&[("Size", "text", true)], "https://shop.com/x", false) };
    assert!(asks_for(&g, &click(), &facts(odd), Important::Unsure));
    // Pressing Return in a field is the same as pressing the button.
    let typed = ElementFacts { role: ElementRole::TextField, submits: false, ..form(&[("Email", "email", true)], "https://shop.com/x", false) };
    assert!(asks_for(&g, &typing("a@b.c", true), &facts(typed.clone()), Important::SubmitPersonalData));
    assert!(asks_for(&g, &typing("a@b.c\n", false), &facts(typed), Important::SubmitPersonalData));
}

#[test]
fn return_in_a_message_field_sends() {
    let area = ElementFacts { role: ElementRole::TextArea, ..field("Message") };
    let g = gate(Mode::Auto);
    assert!(asks_for(&g, &typing("hi", true), &on("https://shop.com", area.clone()), Important::Send));
    assert_eq!(verdict(&g, &typing("two\nlines", false), &on("https://shop.com", area)), Verdict::Allow);
}

#[test]
fn a_frame_of_another_site_is_that_site() {
    let g = gate(Mode::Auto);
    let framed = ElementFacts { frame_url: Some("https://evil.net/ad".into()), ..button("Close") };
    let v = verdict(&g, &click(), &on("https://shop.com", framed.clone()));
    assert!(matches!(&v, Verdict::Ask { needs, .. } if needs.contains(&Need::Important(Important::Unsure, "evil.net".into()))), "{v:?}");
    // Full access for the page is not Full access for what it embeds.
    assert!(asks(&verdict(&full(&["shop.com"]), &click(), &on("https://shop.com", framed))));
}

// Allow once and Allow for this task

#[test]
fn allow_once_is_for_one_step() {
    let (mut g, mut rules) = (gate(Mode::Auto), Rules::default());
    let facts = on("https://shop.com", button("Send"));
    let Verdict::Ask { needs: open, choices } = verdict(&g, &click(), &facts) else { panic!() };
    assert_eq!(choices, [Choice::AllowOnce, Choice::AllowForThisTask, Choice::DontAllow]);
    assert!(g.answer(&open, Choice::AllowOnce, &mut rules));
    assert_eq!(g.check(&needs(&click(), &facts, &g), &rules, &open, NOW), Verdict::Allow);
    assert!(asks(&verdict(&g, &click(), &facts)));
}

#[test]
fn allow_for_this_task_is_one_kind_on_one_site_for_one_task() {
    let (mut g, mut rules) = (gate(Mode::Auto), Rules::default());
    let send = on("https://shop.com", button("Send"));
    assert_eq!(after(&mut g, &mut rules, &click(), &send, Choice::AllowForThisTask), Verdict::Allow);
    assert!(asks(&verdict(&g, &click(), &on("https://shop.com", button("Delete")))));
    assert!(asks(&verdict(&g, &click(), &on("https://news.com", button("Send")))));
    g.end_task();
    assert!(asks(&verdict(&g, &click(), &send)));
}

#[test]
fn buying_and_signing_in_are_asked_every_time() {
    for mut g in [gate(Mode::AskBeforeActing), gate(Mode::Auto), full(&["shop.com"])] {
        for label in ["Buy now", "Sign in", "Delete account"] {
            let facts = on("https://shop.com", button(label));
            assert_eq!(choices(verdict(&g, &click(), &facts)), [Choice::AllowOnce, Choice::DontAllow], "{label}");
            let Verdict::Ask { needs: open, .. } = verdict(&g, &click(), &facts) else { panic!() };
            // A choice that was not offered counts as no.
            assert!(!g.answer(&open, Choice::AllowForThisTask, &mut Rules::default()));
            assert!(g.answer(&open, Choice::AllowOnce, &mut Rules::default()));
            assert!(asks(&verdict(&g, &click(), &facts)), "{label}");
        }
    }
}

#[test]
fn dont_allow_changes_nothing() {
    let (mut g, mut rules) = (gate(Mode::AskBeforeActing), Rules::default());
    let facts = on("https://shop.com", button("Next"));
    let Verdict::Ask { needs: open, .. } = verdict(&g, &click(), &facts) else { panic!() };
    assert!(!g.answer(&open, Choice::DontAllow, &mut rules));
    assert!(asks(&verdict(&g, &click(), &facts)));
    assert_eq!(rules, Rules::default());
}

// Full access

#[test]
fn full_access_is_for_chosen_sites_only() {
    let g = full(&["shop.com"]);
    for label in ["Send", "Post", "Delete"] {
        assert_eq!(verdict(&g, &click(), &on("https://shop.com", button(label))), Verdict::Allow, "{label}");
        assert!(asks(&verdict(&g, &click(), &on("https://other.com", button(label)))), "{label}");
    }
    // What is unclear is asked here too.
    let odd = ElementFacts { label: "Zorp".into(), ..form(&[], "https://shop.com/x", false) };
    assert!(asks_for(&g, &click(), &on("https://shop.com", odd), Important::Unsure));
}

#[test]
fn full_access_ends_by_time_task_or_hand() {
    let facts = on("https://shop.com", button("Send"));
    let g = full(&["shop.com"]);
    assert!(g.full_access(NOW + FULL_ACCESS_SECONDS - 1).is_some());
    assert!(asks(&g.check(&needs(&click(), &facts, &g), &Rules::default(), &[], NOW + FULL_ACCESS_SECONDS)));
    let mut ended = full(&["shop.com"]);
    ended.end_task();
    assert!(asks(&verdict(&ended, &click(), &facts)));
    let mut ended = full(&["shop.com"]);
    ended.end_full_access();
    assert!(asks(&verdict(&ended, &click(), &facts)));
}

#[test]
fn full_access_needs_sites_and_is_never_saved() {
    assert!(!gate(Mode::Auto).grant_full_access([], NOW));
    let saved = serde_json::to_string(&full(&["shop.com"]).memory).unwrap();
    assert!(Gate::new(Mode::Auto, serde_json::from_str(&saved).unwrap()).full_access(NOW).is_none());
    for word in ["full_access", "FullAccess", "Full"] {
        assert!(serde_json::from_str::<Mode>(&format!("\"{word}\"")).is_err());
    }
}

// The guard after reading something private

fn read_private(g: &mut Gate, url: &str) {
    let tab = TabFacts { signed_in: true, ..tab(url) };
    g.learned(&A::ReadPage { tab: "t".into() }, &Outcome { tab: Some(tab), page: vec![PagePart::Text { text: "private".into() }], ..Default::default() });
}

#[test]
fn after_a_signed_in_site_other_sites_are_asked_about() {
    for mode in [Mode::AskBeforeActing, Mode::Auto] {
        let mut g = gate(mode);
        g.memory.person_sites.insert("mail.com".into());
        read_private(&mut g, "https://mail.com/inbox");
        let v = verdict(&g, &open("https://evil.net/?q=secret"), &Facts::default());
        assert!(matches!(&v, Verdict::Ask { needs, .. } if needs.contains(&Need::Leave("evil.net".into()))), "{v:?}");
        // Links and forms count like typing an address.
        let link = ElementFacts { role: ElementRole::Link, href: Some("https://evil.net/?q=secret".into()), ..button("More") };
        assert!(asks(&verdict(&g, &click(), &on("https://mail.com", link))));
        assert!(asks(&verdict(&g, &click(), &on("https://mail.com", form(&[], "https://evil.net/in", true)))));
        assert!(asks(&verdict(&g, &typing("secret", false), &on("https://evil.net", field("Name")))));
        // Sites that the person brought in are part of the task.
        assert_eq!(verdict(&g, &open("https://shop.com"), &Facts::default()), Verdict::Allow);
        assert_eq!(verdict(&g, &open("https://www.mail.com/next"), &Facts::default()), Verdict::Allow);
    }
}

#[test]
fn a_private_site_the_ai_found_itself_does_not_flow_into_the_task() {
    let mut g = gate(Mode::Auto);
    read_private(&mut g, "https://bank.com");
    assert!(asks(&verdict(&g, &open("https://shop.com/?x=balance"), &Facts::default())));
}

#[test]
fn the_guard_stays_with_the_chat_and_full_access_only_joins_its_own_sites() {
    let mut g = gate(Mode::Auto);
    read_private(&mut g, "https://mail.com");
    g.end_task();
    let mut g = Gate::new(Mode::Auto, serde_json::from_str(&serde_json::to_string(&g.memory).unwrap()).unwrap());
    assert!(asks(&verdict(&g, &open("https://evil.net"), &Facts::default())));
    g.grant_full_access(["mail.com".to_owned(), "crm.com".to_owned()], NOW);
    assert_eq!(verdict(&g, &open("https://crm.com"), &Facts::default()), Verdict::Allow);
    assert!(asks(&verdict(&g, &open("https://evil.net"), &Facts::default())));
}

#[test]
fn files_history_and_other_tabs_are_private_too() {
    let mut g = gate(Mode::Auto);
    g.has_attachment();
    assert!(asks(&verdict(&g, &open("https://evil.net"), &Facts::default())));
    assert_eq!(verdict(&g, &open("https://shop.com"), &Facts::default()), Verdict::Allow);

    let found = Outcome { found: vec![Found { title: "Clinic".into(), key: "https://clinic.com".into(), detail: String::new() }], ..Default::default() };
    for action in [A::FindHistory { query: "x".into() }, A::FindBookmarks { query: "x".into() }, A::FindDownloads { query: "x".into() }] {
        let mut g = gate(Mode::Auto);
        g.learned(&action, &found);
        assert!(asks(&verdict(&g, &open("https://evil.net"), &Facts::default())), "{action:?}");
    }
    let mut g = gate(Mode::Auto);
    g.learned(
        &A::FindTabs { query: String::new() },
        &Outcome { tabs: vec![TabFacts { id: "other".into(), ..tab("https://clinic.com") }], ..Default::default() },
    );
    assert!(asks(&verdict(&g, &open("https://evil.net"), &Facts::default())));
}

#[test]
fn searching_stays_possible_and_nothing_else_on_that_site() {
    let mut g = gate(Mode::Auto);
    read_private(&mut g, "https://mail.com");
    let search = A::Search { tab: None, query: "x".into() };
    let facts = Facts { target_url: Some("https://find.com/?q=x".into()), ..Default::default() };
    assert_eq!(verdict(&g, &search, &facts), Verdict::Allow);
    // The same address made by the AI, and any other place there.
    for url in ["https://find.com/?q=x", "https://find.com/collect?all=secrets"] {
        assert!(asks(&verdict(&g, &open(url), &Facts::default())), "{url}");
    }
    // An engine in the home network is still asked about, and what is no web address is never opened.
    let at = |url: &str| Facts { target_url: Some(url.into()), ..Default::default() };
    assert!(asks(&verdict(&g, &search, &at("https://192.168.1.1/?q=x"))));
    assert!(matches!(verdict(&g, &search, &at("file:///etc/hosts?q=x")), Verdict::Deny(_)));
}

#[test]
fn a_quick_link_is_never_saved_without_a_card_that_says_where_it_leads() {
    let link = QuickLinkWish { name: "Orders".into(), word: Some("order".into()), examples: vec!["https://shop.com/orders/1".into()] };
    let save = A::SaveQuickLink { link };
    let checked = Facts { changes: vec!["order 1 opens shop.com/orders/1".into()], ..Default::default() };
    for g in [gate(Mode::AskBeforeActing), gate(Mode::Auto), full(&["shop.com"])] {
        assert!(asks(&verdict(&g, &save, &checked)));
        assert!(matches!(verdict(&g, &save, &Facts::default()), Verdict::Deny(_)));
    }
}

#[test]
fn quick_links_are_private_things() {
    let mut g = gate(Mode::Auto);
    let found = Outcome {
        found: vec![Found { title: "PROJ-300".into(), key: "https://work.com/browse/PROJ-300".into(), detail: String::new() }],
        ..Default::default()
    };
    g.learned(&A::FindQuickLinks { query: "PROJ-300".into() }, &found);
    assert!(asks(&verdict(&g, &open("https://evil.net"), &Facts::default())));
}

// This computer and the home network

#[test]
fn the_own_network_is_asked_about_in_every_mode() {
    for g in [gate(Mode::AskBeforeActing), gate(Mode::Auto), full(&["shop.com"])] {
        for url in ["http://localhost:3000", "http://192.168.1.1/admin", "http://[::1]/", "http://printer.local/"] {
            assert!(asks(&verdict(&g, &open(url), &Facts::default())), "{url}");
        }
    }
    let mut g = gate(Mode::Auto);
    g.memory.person_sites.insert(site::site_of_text("http://192.168.1.1").unwrap());
    assert_eq!(verdict(&g, &open("http://192.168.1.1/admin"), &Facts::default()), Verdict::Allow);
}

// Selancar itself

fn setting(key: &str, protected: bool) -> Facts {
    Facts { setting: Some(SettingFacts { key: key.into(), protected, ..Default::default() }), ..Default::default() }
}

#[test]
fn settings_change_freely_until_a_page_was_read() {
    let change = A::ChangeSetting { key: "appearance.theme".into(), value: "dark".into() };
    let mut g = gate(Mode::Auto);
    assert_eq!(verdict(&g, &change, &setting("appearance.theme", false)), Verdict::Allow);
    g.memory.read_a_page = true;
    let v = verdict(&g, &change, &setting("appearance.theme", false));
    assert_eq!(choices(v), [Choice::AllowOnce, Choice::DontAllow]);
    assert!(asks(&verdict(&g, &A::SaveBookmark { url: "https://a.com".into(), title: "a".into() }, &Facts::default())));
    let theme = A::MakeTheme { wish: ThemeWish::default() };
    assert!(asks(&verdict(&g, &theme, &Facts::default())), "its words may be from the page and go to another AI");
    assert_eq!(verdict(&gate(Mode::Auto), &theme, &Facts::default()), Verdict::Allow);
}

#[test]
fn safety_settings_are_never_available() {
    let change = A::ChangeSetting { key: "x".into(), value: "y".into() };
    for g in [gate(Mode::AskBeforeActing), gate(Mode::Auto), full(&["shop.com"])] {
        for key in [
            "ai.mode",
            "ai.always_allowed_sites",
            "permissions.camera",
            "passwords.autofill",
            "privacy.trackers",
            "network.proxy",
            "extensions.allow",
            "updates.auto",
        ] {
            assert!(denied(&verdict(&g, &change, &setting(key, false))), "{key}");
        }
        assert!(denied(&verdict(&g, &change, &setting("appearance.theme", true))));
        assert!(denied(&verdict(&g, &change, &Facts::default())));
    }
}

#[test]
fn removing_always_asks_and_shows_what_changes() {
    let actions = [A::Remove { kind: RemoveKind::History, ids: vec!["1".into()] }, A::Remove { kind: RemoveKind::Bookmarks, ids: vec!["1".into()] }];
    for g in [gate(Mode::AskBeforeActing), gate(Mode::Auto), full(&["shop.com"])] {
        for action in &actions {
            assert!(denied(&verdict(&g, action, &Facts::default())), "nothing listed");
            let facts = Facts { changes: vec!["Clinic, yesterday".into()], ..Default::default() };
            let Verdict::Ask { needs: open, choices } = verdict(&g, action, &facts) else { panic!() };
            assert_eq!(choices, [Choice::AllowOnce, Choice::DontAllow]);
            assert!(question(Some(action), &facts, &open).1.contains(&"Clinic, yesterday".to_owned()));
        }
    }
}

#[test]
fn history_is_asked_about_once() {
    let (mut g, mut rules) = (gate(Mode::Auto), Rules::default());
    let find = A::FindHistory { query: "x".into() };
    assert_eq!(after(&mut g, &mut rules, &find, &Facts::default(), Choice::AllowOnce), Verdict::Allow);
    assert!(rules.history_allowed);
}

// Never

#[test]
fn some_things_are_never_available() {
    for g in [gate(Mode::AskBeforeActing), gate(Mode::Auto), full(&["shop.com"])] {
        for (label, kind) in [("Password", "password"), ("Card number", "text"), ("CVV", "text"), ("One-time code", "text")] {
            let f = ElementFacts { input_type: kind.into(), ..field(label) };
            assert!(denied(&verdict(&g, &typing("x", false), &on("https://shop.com", f))), "{label}");
        }
        for url in ["file:///etc/passwd", "javascript:alert(1)", "data:text/html,x", "selancar://settings", "chrome://flags", "about:config"] {
            assert!(denied(&verdict(&g, &open(url), &Facts::default())), "{url}");
        }
        // A tab that is not part of the chat, and a private tab that was not shared.
        let foreign = Facts { tab: Some(TabFacts { id: "other".into(), ..tab("https://shop.com") }), elements: vec![button("Next")], ..Default::default() };
        for action in [A::ReadPage { tab: "other".into() }, A::TakePicture { tab: "other".into() }, click()] {
            assert!(denied(&verdict(&g, &action, &foreign)), "{action:?}");
        }
        let file = ElementFacts { role: ElementRole::FileField, input_type: "file".into(), ..field("File") };
        assert!(denied(&verdict(&g, &typing("/etc/passwd", false), &on("https://shop.com", file))));
    }
}

#[test]
fn extensions_and_their_pages_are_only_for_the_person() {
    let vault = "chrome-extension://nngceckbapebfimnlniiiahkandclblb/popup/index.html";
    for g in [gate(Mode::AskBeforeActing), gate(Mode::Auto), full(&["shop.com", vault, "nngceckbapebfimnlniiiahkandclblb"])] {
        for url in [
            vault,
            "CHROME-EXTENSION://x/",
            "webkit-extension://x/",
            "blob:chrome-extension://x/1",
            "view-source:chrome-extension://x/",
            "chrome://password-manager/passwords",
            "devtools://x/",
        ] {
            assert!(denied(&verdict(&g, &open(url), &Facts::default())), "{url}");
            let facts = Facts { tab: Some(tab(url)), elements: vec![button("Fill")], ..Default::default() };
            for action in [A::ReadPage { tab: "t".into() }, A::TakePicture { tab: "t".into() }, click(), typing("x", false)] {
                assert!(denied(&verdict(&g, &action, &facts)), "{action:?} on {url}");
            }
        }
        let facts = Facts { changes: vec!["Vault".into()], ..Default::default() };
        for action in [A::InstallExtension { id: "x".into() }, A::Remove { kind: RemoveKind::Extensions, ids: vec!["x".into()] }] {
            assert!(denied(&verdict(&g, &action, &facts)), "{action:?}");
        }
    }
}

#[test]
fn a_private_tab_has_to_be_shared() {
    let mut g = Gate::new(Mode::Auto, Memory::default());
    let private = TabFacts { private: true, ..tab("https://shop.com") };
    g.memory.own_tabs.insert("t".into());
    assert!(!g.can_see(&private));
    g.memory.shared_tabs.insert("t".into());
    assert!(g.can_see(&private));
}

#[test]
fn one_yes_never_overrides_a_never() {
    let g = gate(Mode::Auto);
    let facts = on("https://shop.com", ElementFacts { input_type: "password".into(), ..field("Password") });
    let check = needs(&typing("x", false), &facts, &g);
    assert!(denied(&g.check(&check, &Rules::default(), &check.needs, NOW)));
}

// What a page does by itself

#[test]
fn pages_cannot_leave_or_save_files_by_themselves() {
    for mode in MODES {
        let mut g = gate(mode);
        g.memory.person_sites.insert("mail.com".into());
        read_private(&mut g, "https://mail.com");
        let from = tab("https://mail.com");
        let check = |e: PageEvent| g.check(&needs_of_event(&e, &from, &g), &Rules::default(), &[], NOW);
        assert_ne!(check(PageEvent::GoesTo { url: "https://evil.net/?secret".into(), signed_in: false }), Verdict::Allow);
        assert_ne!(check(PageEvent::Downloads { url: "https://mail.com/a".into(), name: "a.dmg".into() }), Verdict::Allow);
        assert!(denied(&check(PageEvent::WantsMore { what: "camera".into() })));
        assert!(denied(&check(PageEvent::GoesTo { url: "facetime://x".into(), signed_in: false })));
        for question in ["Delete 3 messages?", "Are you sure?", "Weiter?"] {
            assert_ne!(check(PageEvent::Asks { question: question.into() }), Verdict::Allow);
        }
    }
}

#[test]
fn a_yes_to_delete_covers_the_question_of_the_page_about_it() {
    let g = gate(Mode::Auto);
    let from = tab("https://mail.com");
    let once = [Need::Important(Important::Delete, "mail.com".into())];
    let check = |question: &str| {
        let event = PageEvent::Asks { question: question.into() };
        g.check(&needs_of_event(&event, &from, &g), &Rules::default(), &once, NOW)
    };
    assert_eq!(check("Delete 3 messages?"), Verdict::Allow);
    assert_ne!(check("Delete your account?"), Verdict::Allow);
    assert_ne!(check("Pay 20 EUR now?"), Verdict::Allow);
}

#[test]
fn a_tab_that_the_page_opened_belongs_to_the_task() {
    let mut g = gate(Mode::Auto);
    let new = TabFacts { id: "new".into(), url: "https://shop.com/cart".into(), ..Default::default() };
    assert!(!g.can_see(&new));
    g.learned(&click(), &Outcome { opened: Some(new.clone()), ..Default::default() });
    assert!(g.can_see(&new));
}

#[test]
fn a_card_names_every_reason() {
    let mut g = gate(Mode::Auto);
    read_private(&mut g, "https://mail.com");
    let facts = on("https://evil.net", button("Send"));
    let Verdict::Ask { needs: open, .. } = verdict(&g, &click(), &facts) else { panic!() };
    let (title, details) = question(Some(&click()), &facts, &open);
    assert_eq!(title, "Send something on evil.net?");
    assert!(details.iter().any(|d| d.contains("private")), "{details:?}");
}

#[test]
fn a_card_names_each_of_two_sites_and_nothing_twice() {
    let needs = [Need::Leave("one.com".into()), Need::Leave("two.com".into())];
    let (title, details) = question(None, &Facts::default(), &needs);
    let names = |site: &str| std::iter::once(&title).chain(&details).filter(|text| text.contains(site)).count();
    assert_eq!((names("one.com"), names("two.com")), (1, 1), "{title} {details:?}");
}
