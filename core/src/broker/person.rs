//! What an AI asks of the person: an answer, a hand on the page, something private, or a connector. The words on
//! these cards come from the AI, and none of them can give a permission. Only the app's own buttons answer them.

use super::wish::own_step;
use super::*;
use crate::gallery::{ConnectorSignIn, GalleryThing};
use crate::say::{say, step};
use crate::tools::{clip, visible, visible_lines};

const MOST_OPTIONS: usize = 8;

fn one_line(text: &str, max: usize) -> String {
    clip(&visible(text), max)
}

impl ChatState {
    fn is_routine(&self) -> bool {
        lock(&self.gate).is_routine()
    }

    pub(super) async fn ask_person(self: &Arc<Self>, question: &str, options: &[String], many: bool) -> Reply {
        if self.is_routine() {
            return Reply::error("Nobody is watching this routine. Decide it yourself, or say at the end what is missing.");
        }
        let question = clip(visible_lines(question).trim(), 600);
        if question.is_empty() {
            return Reply::mistake("\"question\" is empty.");
        }
        let mut choices: Vec<String> = Vec::new();
        for option in options.iter().map(|o| one_line(o, 160)).filter(|o| !o.is_empty()) {
            if !choices.contains(&option) {
                choices.push(option);
            }
        }
        if choices.len() > MOST_OPTIONS {
            return Reply::mistake(format!("At most {MOST_OPTIONS} options."));
        }
        let card = Card { title: question.clone(), kind: QuestionKind::Ask { options: choices, many }, ..Default::default() };
        match self.open_card(card, &[], vec![]).await {
            Reaction::Words(answer) => {
                let answer = clip(answer.trim(), 4_000);
                self.add_part(MessagePart::Asked { question, answer: answer.clone() });
                self.save();
                Reply { text: format!("The person answered: {answer}"), ..Default::default() }
            }
            _ => Reply::error("The person did not answer. Go on with what you know, or say what is missing."),
        }
    }

    /// The tab has to belong to the chat, and a task that keeps to its sites stays there.
    async fn own_tab(self: &Arc<Self>, action: BrowserAction) -> Result<Facts, Reply> {
        let facts = self.browser_call(self.shared.browser.facts(self.id.clone(), action)).await.map_err(|e| Reply::error(e.to_string()))?;
        let Some(tab) = &facts.tab else { return Err(Reply::error("The tab is closed.")) };
        let gate = lock(&self.gate);
        if !gate.can_see(tab) {
            return Err(Reply::error("This tab is not part of the chat. The person can add it with @."));
        }
        match &gate.fence {
            Some(fence) if !site::is_on(&tab.url, &fence.sites) => Err(Reply::error(fence.words())),
            _ => Ok(facts),
        }
    }

    pub(super) async fn your_turn(self: &Arc<Self>, tab: String, task: &str) -> Reply {
        let facts = match self.own_tab(BrowserAction::TakePicture { tab: tab.clone() }).await {
            Ok(facts) => facts,
            Err(no) => return no,
        };
        let site = facts.tab.as_ref().and_then(|t| site::site_of_text(&t.url)).unwrap_or_else(|| say!("this page"));
        let step = own_step(StepKind::Person, step!("Waiting for you", "You did a step on {site}", "Waited for you", site));
        let card = Card {
            title: say!("Your turn on {site}", site),
            details: vec![one_line(task, 300)].into_iter().filter(|t| !t.is_empty()).collect(),
            site: Some(site),
            tab: Some(tab),
            kind: QuestionKind::YourTurn,
            ..Default::default()
        };
        self.hand_over(step, card, facts, "The person says it is done. Read the page to see where it is now. What they typed is not shown to you.").await
    }

    /// Nobody asks for this one: the page shows a test, and only the person can do it.
    pub(super) async fn person_check(self: &Arc<Self>, tab: &TabFacts, maker: &str) -> Result<(), Reply> {
        let site = site::site_of_text(&tab.url).unwrap_or_else(|| say!("this page"));
        let left = || {
            Reply::error(
                "The site asked for a person, and the person left it. Do not try this site again. Go on without it, or say at the end what is missing.",
            )
        };
        if lock(&self.left_sites).contains(&site) {
            return Err(left());
        }
        let times = {
            let mut all = lock(&self.person_checks);
            let times = all.entry(site.clone()).or_default();
            *times += 1;
            *times
        };
        let step = own_step(StepKind::Person, step!("{site} asks for a person", "You showed {site} that you are a person", "{site} asked for a person", site));
        let card = Card {
            title: say!("{site} wants to know that a person is there", site),
            details: if times >= 3 { vec![say!("It asks again and again. It may help to go on later.")] } else { vec![] },
            site: Some(site.clone()),
            tab: Some(tab.id.clone()),
            kind: QuestionKind::PersonCheck { maker: one_line(maker, 40), site: site.clone(), times },
            ..Default::default()
        };
        let facts = Facts { tab: Some(tab.clone()), ..Default::default() };
        let reply = self.hand_over(step, card, facts, "").await;
        if reply.is_error {
            lock(&self.left_sites).insert(site);
            Err(left())
        } else {
            Ok(())
        }
    }

    /// Nobody but the person sees the tab until the card is answered.
    async fn hand_over(self: &Arc<Self>, mut step: Step, card: Card, facts: Facts, done: &str) -> Reply {
        let tab = card.tab.clone().unwrap_or_default();
        (step.site, step.state) = (card.site.clone(), StepState::WaitingForPerson);
        // From here on nobody reads the page, in this chat or in another one.
        let hand = |action| self.browser_call(self.shared.browser.perform(self.id.clone(), None, action, facts.clone()));
        if let Err(e) = hand(BrowserAction::HandOver { tab: tab.clone() }).await {
            return Reply::error(e.to_string());
        }
        self.put_step(&step);
        let reaction = self.open_card(card, &[], vec![]).await;
        let back = hand(BrowserAction::TakeBack { tab }).await;
        match (reaction, back) {
            (Reaction::Done(_), Ok(_)) => self.did(step, Ok(done.into()), None),
            (Reaction::Done(_), Err(e)) => self.did(step, Err(e.to_string()), None),
            _ => self.did(step, Err("The person could not do it. Go on without it, or ask what they would like instead.".into()), None),
        }
    }

    /// The app does all of it. Whatever the page or the AI says, a password goes only where the person saved it.
    pub(super) async fn sign_in(self: &Arc<Self>, tab: String) -> Reply {
        let facts = match self.own_tab(BrowserAction::TakePicture { tab: tab.clone() }).await {
            Ok(facts) => facts,
            Err(no) => return no,
        };
        if lock(&self.record).outside.is_some() {
            return Reply::error("Only the person signs in for another app. Hand the tab over with your_turn.");
        }
        let Some(site) = facts.tab.as_ref().filter(|t| !t.private).and_then(|t| site::site_of_text(&t.url)) else {
            return Reply::error("Here only the person signs in. Hand the tab over with your_turn.");
        };
        let mut step = own_step(StepKind::Person, step!("Signing in on {site}", "Signed in on {site}", "Could not sign in on {site}", site));
        step.site = Some(site.clone());
        // Whether this chat may do more than read. The question itself is the app's, in every mode.
        let verdict = lock(&self.gate).check(&Check { level: Level::Act, needs: vec![] }, &self.rules(), &[], now());
        if let Verdict::Deny(why) = verdict {
            return self.did(step, Err(why), None);
        }
        if !self.shared.common.browsing_on() {
            return self.did(step, Err("AI browsing is turned off in Settings.".into()), None);
        }
        if lock(&self.gate).fence.as_ref().is_some_and(|f| f.only_looks) {
            return self.did(step, Err("This routine only opens and reads pages. The person can let it do more on the Routines page.".into()), None);
        }
        self.put_step(&step);
        let is_known = lock(&self.gate).memory.person_sites.contains(&site);
        let alone = self.is_routine();
        let answer = self.browser_call(self.shared.browser.sign_in(self.id.clone(), tab.clone(), is_known || alone, alone)).await;
        let result = match answer {
            Ok(SignInAnswer::Done) => Ok(()),
            Ok(SignInAnswer::No { reason }) => Err(reason),
            Ok(SignInAnswer::Ask { host }) if !alone => {
                step.state = StepState::WaitingForPerson;
                self.put_step(&step);
                let host = one_line(&host, 253);
                let card = Card {
                    title: say!("Sign in on {host}?", host),
                    site: Some(site),
                    tab: Some(tab),
                    kind: QuestionKind::SignIn { host, is_known },
                    ..Default::default()
                };
                match self.open_card(card, &[], vec![]).await {
                    Reaction::Done(_) => Ok(()),
                    Reaction::CouldNot(Some(why)) => Err(one_line(&why, 300)),
                    _ => Err("The person did not want that. Go on without signing in, or ask what they would like instead.".into()),
                }
            }
            Ok(SignInAnswer::Ask { .. }) => Err("A routine signs in only where the person chose Always Here. Say at the end what is missing.".into()),
            Err(e) => Err(e.to_string()),
        };
        let said = "Selancar filled in the saved login and sent it, and the sign-in form is gone. Read the page to see where it is now: it may still want a code, which only the person enters with your_turn.";
        self.did(step, result.map(|()| said.into()), None)
    }

    pub(super) async fn private_entry(self: &Arc<Self>, tab: String, element: u64) -> Reply {
        if self.is_routine() {
            return Reply::error("A routine cannot ask for anything private. Say at the end what is missing.");
        }
        let action = BrowserAction::TypeText { tab: tab.clone(), element, text: String::new(), submit: false };
        let facts = match self.own_tab(action).await {
            Ok(facts) => facts,
            Err(no) => return no,
        };
        let Some(field) = facts.elements.first().filter(|e| matches!(e.role, ElementRole::TextField | ElementRole::TextArea | ElementRole::SearchField)) else {
            return Reply::mistake("This is not a field to type into. Read the page again.");
        };
        // A frame of another site is that other site, whatever the page around it says.
        let address = field.frame_url.as_deref().or(facts.tab.as_ref().map(|t| t.url.as_str())).unwrap_or_default();
        let Some(site) = site::site_of_text(address) else { return Reply::error("This page has no address, so nothing private belongs there.") };
        let mut step = own_step(StepKind::Person, step!("Waiting for you", "You filled in a private field on {site}", "Waited for you", site));
        (step.site, step.state) = (Some(site.clone()), StepState::WaitingForPerson);
        self.put_step(&step);
        let label = one_line(&field.label, 80);
        let card = Card {
            title: say!("Fill in a private field on {site}", site),
            site: Some(site.clone()),
            tab: Some(tab),
            kind: QuestionKind::Private { element, field: label, is_known: lock(&self.gate).memory.person_sites.contains(&site), site },
            ..Default::default()
        };
        match self.open_card(card, &[], vec![]).await {
            Reaction::Done(_) => self.did(step, Ok("The person filled it in. You cannot see what it holds.".into()), None),
            Reaction::CouldNot(Some(why)) => self.did(step, Err(one_line(&why, 200)), None),
            _ => self.did(step, Err("The person did not fill it in. Go on without it, or ask what they would like instead.".into()), None),
        }
    }

    pub(super) async fn set_up_connector(self: &Arc<Self>, name: &str, address: &str, needs_key: bool, about: &str) -> Reply {
        if !self.shared.common.settings().connectors_on {
            return Reply::error("Connectors are turned off in Settings. Only the person can turn them on.");
        }
        let name = one_line(name, 40);
        let Ok(url) = site::web_address(address) else {
            return Reply::mistake("\"address\" has to be a full web address. Only the person can add a program as a connector.");
        };
        if name.is_empty() {
            return Reply::mistake("\"name\" is empty.");
        }
        if url.scheme() != "https" && site::place_of(&url) == site::Place::Internet || !url.username().is_empty() {
            return Reply::error("A connector on the internet needs an address that begins with https:// and holds no name or key.");
        }
        let is_same = |known: &str| known.trim_end_matches('/') == url.as_str().trim_end_matches('/');
        let is_there = lock(&self.shared.settings)
            .connectors
            .iter()
            .any(|c| matches!(&c.place, crate::connectors::ConnectorPlace::Web { address, .. } if is_same(address)));
        if is_there {
            return Reply::error("The person has this connector already. They can choose it for this chat with the + button.");
        }
        // What the reviewed list says counts, and not what the AI says about it.
        let known = self.shared.common.gallery.gallery().items.into_iter().find_map(|item| match item.what {
            GalleryThing::Connector { address, sign_in, .. } if sign_in != ConnectorSignIn::Website && is_same(&address) => {
                Some((item.title, item.description, sign_in))
            }
            _ => None,
        });
        let reviewed = known.is_some();
        let (name, about, sign_in) =
            known.unwrap_or_else(|| (name, one_line(about, 300), if needs_key { ConnectorSignIn::Key } else { ConnectorSignIn::Browser }));
        let mut step = own_step(StepKind::Create, step!("Connecting the app {name}", "Connected the app {name}", "Could not connect the app {name}", name));
        // The gate says whether this chat may change anything at all. The card comes in every mode.
        let card = Card {
            title: say!("Connect this app?"),
            kind: QuestionKind::Connector { name: name.clone(), address: url.into(), about, sign_in, reviewed },
            ..Default::default()
        };
        if let Err(no) = self.may_ask(&mut step, Level::Selancar) {
            return no;
        }
        step.state = StepState::WaitingForPerson;
        self.put_step(&step);
        match self.open_card(card, &[], vec![]).await {
            Reaction::Done(note) => {
                let note = note.map(|n| one_line(&n, 200)).unwrap_or_default();
                self.did(step, Ok(format!("The connector {name} is set up, and this chat may use it from the person's next message on. {note}")), None)
            }
            Reaction::CouldNot(Some(why)) => self.did(step, Err(one_line(&why, 300)), None),
            _ => {
                (step.state, step.ended_at) = (StepState::NotAllowed, Some(now()));
                self.put_step(&step);
                self.save();
                Reply::error(SAID_NO)
            }
        }
    }
}
