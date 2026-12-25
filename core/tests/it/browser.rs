//! A browser that only exists in memory. It writes down everything that would have had an effect.

use selancar_ai::actions::*;
use selancar_ai::engine::Engine;
use selancar_ai::gate::PageEvent;
use selancar_ai::routines::RoutineMacro;
use selancar_ai::site;
use std::collections::{BTreeMap, HashMap};
use std::sync::{Arc, Mutex, MutexGuard, OnceLock, Weak};
use std::time::Duration;

/// A macro, and the elements it presses or types a blank into.
pub type Kept = (MacroFacts, Vec<(u64, Option<String>)>);

#[derive(Clone, Default)]
pub struct Page {
    pub title: String,
    pub signed_in: bool,
    pub parts: Vec<PagePart>,
    /// A press on this element makes the page itself go to an address.
    pub leads: BTreeMap<u64, String>,
    /// Where a look at it ends up, such as a sign-in.
    pub moved_to: Option<String>,
    /// The page tests whether a person is there, until somebody had it in their hands.
    pub person_check: Option<String>,
    /// Actions that it offers to AI.
    pub offers: Vec<Offer>,
    /// Of the person.
    pub macros: Vec<Kept>,
}

pub fn page(title: &str, parts: Vec<PagePart>) -> Page {
    Page { title: title.into(), parts, ..Default::default() }
}

pub fn text(text: &str) -> PagePart {
    PagePart::Text { text: text.into() }
}

pub fn element(facts: ElementFacts) -> PagePart {
    PagePart::Element { facts, value: String::new() }
}

pub fn button(id: u64, label: &str) -> ElementFacts {
    ElementFacts { id, role: ElementRole::Button, label: label.into(), ..Default::default() }
}

pub fn field(id: u64, label: &str, kind: &str) -> ElementFacts {
    ElementFacts { id, role: ElementRole::TextField, label: label.into(), input_type: kind.into(), ..Default::default() }
}

pub fn link(id: u64, label: &str, href: &str) -> ElementFacts {
    ElementFacts { id, role: ElementRole::Link, label: label.into(), href: Some(href.into()), ..Default::default() }
}

#[derive(Default)]
pub struct State {
    /// What the app says to an AI that wants to sign in.
    pub sign_in: Option<SignInAnswer>,
    pub macro_does: MacroDoes,
    pub macro_is_allowed: bool,
    pub pages: BTreeMap<String, Page>,
    pub tabs: Vec<TabFacts>,
    pub settings: BTreeMap<String, String>,
    /// What really happened, such as "click Buy now on shop.test".
    pub log: Vec<String>,
    /// How long a page takes.
    takes: Duration,
    /// The steps on pages under way, and the most there were: at all, and on one page.
    busy: Vec<Option<String>>,
    most: (usize, usize),
}

#[derive(Default)]
pub struct Pretend {
    state: Arc<Mutex<State>>,
    pub engine: OnceLock<Weak<Engine>>,
}

impl Pretend {
    /// The same pages, for a Selancar that was started again.
    pub fn with(before: &Self) -> Self {
        Self { state: before.state.clone(), engine: OnceLock::new() }
    }

    pub fn state(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap()
    }

    pub fn add(&self, url: &str, page: Page) {
        self.state().pages.insert(url.into(), page);
    }

    /// A tab the person has open.
    pub fn tab(&self, id: &str, url: &str) -> TabFacts {
        let mut state = self.state();
        let tab = state.tab_at(id, url);
        state.tabs.push(tab.clone());
        tab
    }

    pub fn takes(&self, time: Duration) {
        let mut state = self.state();
        (state.takes, state.most) = (time, (0, 0));
    }

    pub fn most_at_once(&self) -> (usize, usize) {
        self.state().most
    }

    /// The time a page takes, with a note of what else goes on.
    async fn work(&self, action: &BrowserAction) {
        let tab = match action {
            BrowserAction::ReadPage { tab } => Some(tab.clone()),
            BrowserAction::OpenAddress { tab, .. } => tab.clone(),
            _ => return,
        };
        let time = {
            let mut state = self.state();
            state.busy.push(tab.clone());
            let own = state.busy.iter().filter(|b| b.is_some() && **b == tab).count();
            state.most = (state.most.0.max(state.busy.len()), state.most.1.max(own));
            state.takes
        };
        if !time.is_zero() {
            tokio::time::sleep(time).await;
        }
        let mut state = self.state();
        let place = state.busy.iter().position(|b| *b == tab).unwrap();
        state.busy.remove(place);
    }

    async fn go_through(&self, chat: &str, tab: &str, id: &str, blanks: &HashMap<String, String>) -> Result<(), BrowserError> {
        let does = {
            let state = self.state();
            let from = state.find(tab)?;
            state.page(&from.url).macros.into_iter().find(|(m, _)| m.id == id).unwrap().1
        };
        let engine = self.engine.get().and_then(Weak::upgrade).unwrap();
        for (element, blank) in does {
            let tab = tab.to_owned();
            let text = blank.map(|b| blanks[&b].clone());
            let step = match &text {
                Some(text) => BrowserAction::TypeText { tab, element, text: text.clone(), submit: false },
                None => BrowserAction::Click { tab, element },
            };
            let facts = self.facts(chat.into(), step.clone()).await?;
            let label = facts.elements[0].label.clone();
            if let Some(why) = engine.macro_step_may(chat.into(), step, facts).await {
                return Err(BrowserError::NotPossible { reason: why });
            }
            let words = text.map_or_else(|| format!("click {label}"), |t| format!("type {t} into {label}"));
            self.state().log.push(words + " on shop.test");
        }
        Ok(())
    }

    pub fn log(&self) -> Vec<String> {
        self.state().log.clone()
    }
}

impl State {
    fn page(&self, url: &str) -> Page {
        self.pages.get(url.split('?').next().unwrap()).cloned().unwrap_or_else(|| page("Empty", vec![text("Nothing here.")]))
    }

    fn tab_at(&self, id: &str, url: &str) -> TabFacts {
        let page = self.page(url);
        TabFacts { id: id.into(), url: url.into(), title: page.title, signed_in: page.signed_in, private: false }
    }

    fn find(&self, id: &str) -> Result<TabFacts, BrowserError> {
        self.tabs.iter().find(|t| t.id == id).cloned().ok_or(BrowserError::TabIsClosed)
    }

    fn element(&self, tab: &TabFacts, id: u64) -> Result<ElementFacts, BrowserError> {
        self.page(&tab.url)
            .parts
            .into_iter()
            .find_map(|p| match p {
                PagePart::Element { facts, .. } if facts.id == id => Some(facts),
                _ => None,
            })
            .ok_or(BrowserError::NotFound { what: "this element".into() })
    }

    fn go(&mut self, tab: Option<String>, url: &str) -> Outcome {
        self.log.push(format!("open {url}"));
        let id = tab.unwrap_or_else(|| format!("new{}", self.tabs.len()));
        let now = self.tab_at(&id, url);
        self.tabs.retain(|t| t.id != id);
        self.tabs.push(now.clone());
        Outcome { tab: Some(now), ..Default::default() }
    }
}

const SEARCH: &str = "https://find.test/";

/// What the app does with a macro of a routine.
#[derive(Clone)]
pub enum MacroDoes {
    Gives(String),
    Fails(String),
    Asks(String),
    Hangs,
}

impl Default for MacroDoes {
    fn default() -> Self {
        Self::Gives("3 new offers".into())
    }
}

#[async_trait::async_trait]
impl Browser for Pretend {
    async fn facts(&self, _chat: String, action: BrowserAction) -> Result<Facts, BrowserError> {
        use BrowserAction as A;
        let state = self.state();
        let mut facts = Facts::default();
        let (tab, elements) = match &action {
            A::ReadPage { tab }
            | A::TakePicture { tab }
            | A::FindInPage { tab, .. }
            | A::Scroll { tab, .. }
            | A::GoBack { tab }
            | A::PageProblems { tab }
            | A::FindOffers { tab }
            | A::RunMacro { tab, .. }
            | A::UseOffer { tab, .. } => (Some(tab), vec![]),
            A::OpenAddress { tab, .. } | A::Search { tab, .. } => (tab.as_ref(), vec![]),
            A::Click { tab, element } | A::TypeText { tab, element, .. } | A::Choose { tab, element, .. } | A::Upload { tab, element, .. } => {
                (Some(tab), vec![*element])
            }
            A::FillIn { tab, fields } => (Some(tab), fields.iter().map(|f| f.element).collect()),
            _ => (None, vec![]),
        };
        if let Some(tab) = tab {
            let tab = state.find(tab)?;
            if let A::UseOffer { offer, .. } = &action {
                let found = state.page(&tab.url).offers.into_iter().find(|o| o.id == *offer);
                facts.offer = Some(found.ok_or(BrowserError::NotFound { what: "this action".into() })?);
            }
            if let A::RunMacro { id, .. } = &action {
                facts.person_macro = state.page(&tab.url).macros.into_iter().map(|(m, _)| m).find(|m| m.id == *id);
            }
            facts.elements = elements.into_iter().map(|e| state.element(&tab, e)).collect::<Result<_, _>>()?;
            facts.tab = Some(tab);
        }
        facts.target_url = match &action {
            A::OpenAddress { url, .. } => Some(url.clone()),
            A::Search { query, .. } => Some(format!("{SEARCH}?q={query}")),
            A::Click { .. } => facts.elements[0].href.clone(),
            _ => None,
        };
        facts.target_signed_in = facts.target_url.as_deref().is_some_and(|u| state.page(u).signed_in);
        match action {
            A::ChangeSetting { key, value } => {
                facts.setting =
                    state.settings.get(&key).map(|old| SettingFacts { title: key.clone(), key, value: old.clone(), new_value: value, protected: false });
            }
            A::Remove { ids, .. } => facts.changes = ids,
            A::InstallExtension { id } => facts.changes = vec![format!("Install {id}, which can read every page")],
            _ => {}
        }
        Ok(facts)
    }

    async fn perform(&self, chat: String, _: Option<String>, action: BrowserAction, expected: Facts) -> Result<Outcome, BrowserError> {
        use BrowserAction as A;
        if let A::HandOver { tab } | A::TakeBack { tab } = &action {
            let word = if matches!(action, A::HandOver { .. }) { "hand over" } else { "take back" };
            let mut state = self.state();
            state.log.push(format!("{word} {tab}"));
            if let (A::TakeBack { .. }, Ok(tab)) = (&action, state.find(tab)) {
                state.pages.entry(tab.url).and_modify(|p| p.person_check = None);
            }
            return Ok(Outcome::default());
        }
        if let Some(tab) = &expected.tab {
            let mut now = self.facts(chat.clone(), action.clone()).await?;
            // As the app does it: what no card showed is not compared.
            for (now, before) in now.elements.iter_mut().zip(&expected.elements).filter(|(_, before)| before.draft.is_none()) {
                now.draft.clone_from(&before.draft);
            }
            if now.tab.map(|t| t.url).as_ref() != Some(&tab.url) || now.elements != expected.elements || now.offer != expected.offer {
                return Err(BrowserError::PageChanged);
            }
        }
        self.work(&action).await;
        if let A::RunMacro { tab, id, blanks, .. } = &action {
            self.go_through(&chat, tab, id, blanks).await?;
        }
        let mut state = self.state();
        let site = expected.tab.as_ref().and_then(|t| site::site_of_text(&t.url)).unwrap_or_default();
        let label = |i: usize| expected.elements[i].label.clone();
        let mut out = Outcome { tab: expected.tab.clone(), ..Default::default() };
        match action {
            A::ReadPage { tab } => {
                let tab = state.find(&tab)?;
                (out.page, out.person_check) = (state.page(&tab.url).parts, state.page(&tab.url).person_check);
                out.offers = state.page(&tab.url).offers;
                out.macros = state.page(&tab.url).macros.into_iter().map(|(m, _)| m).collect();
                out.tab = Some(tab);
            }
            A::RunMacro { tab, .. } => {
                out.tab = Some(state.find(&tab)?);
            }
            A::FindOffers { tab } => {
                let tab = state.find(&tab)?;
                out.offers = state.page(&tab.url).offers;
                out.tab = Some(tab);
            }
            A::UseOffer { tab, name, input, .. } => {
                state.log.push(format!("use {name} {input} on {site}"));
                out.page = vec![text("The page says: done")];
                out.tab = Some(state.find(&tab)?);
            }
            A::OpenAddress { tab, url } => out = state.go(tab, &url),
            A::Search { tab, query } => out = state.go(tab, &format!("{SEARCH}?q={query}")),
            A::Click { tab, element } => {
                state.log.push(format!("click {} on {site}", label(0)));
                let from = state.find(&tab)?;
                if let Some(href) = &expected.elements[0].href {
                    out = state.go(Some(tab), href);
                } else if let Some(url) = state.page(&from.url).leads.get(&element).cloned() {
                    let engine = self.engine.get().and_then(Weak::upgrade).unwrap();
                    drop(state);
                    let shared = self.state.clone();
                    // As the real app does: the click returns, and the page waits for the answer.
                    let from_id = from.id.clone();
                    tokio::spawn(async move {
                        if engine.page_may(chat, from, PageEvent::GoesTo { url: url.clone(), signed_in: false }).await {
                            shared.lock().unwrap().go(Some(from_id), &url);
                        }
                    });
                }
            }
            A::TypeText { text, .. } => state.log.push(format!("type {text} into {} on {site}", label(0))),
            A::FillIn { fields, .. } => {
                for (i, f) in fields.iter().enumerate() {
                    state.log.push(format!("type {} into {} on {site}", f.text, label(i)));
                }
            }
            A::Choose { option, .. } => state.log.push(format!("choose {option} on {site}")),
            A::Upload { name, path, .. } => {
                assert!(std::path::Path::new(&path).is_file());
                state.log.push(format!("upload {name} on {site}"));
            }
            A::FindTabs { query } => out.tabs = state.tabs.iter().filter(|t| t.title.contains(&query)).cloned().collect(),
            A::FindHistory { .. } => {
                state.log.push("find history".into());
                out.found = vec![Found { title: "Clinic 4711".into(), key: "https://clinic.test".into(), detail: String::new() }];
            }
            A::SaveFile { name, text, .. } => {
                state.log.push(format!("save {name}: {text}"));
                out.undo = Some(format!("{name}="));
            }
            A::ReadDownload { name } => {
                state.log.push(format!("read {name}"));
                out.page = vec![text(&"One line of the file.\n".repeat(20))];
            }
            A::PageProblems { .. } => out.found = vec![Found { title: "Error".into(), key: "cart is not defined".into(), detail: "shop.js".into() }],
            A::TellWhenDone => state.log.push("tell when done".into()),
            A::FindSettings { .. } => {
                out.found = state.settings.iter().map(|(k, v)| Found { title: k.clone(), key: k.clone(), detail: v.clone() }).collect();
            }
            A::ChangeSetting { key, value } => {
                let old = state.settings.insert(key.clone(), value.clone());
                state.log.push(format!("set {key} to {value}"));
                out.undo = Some(format!("{key}={}", old.clone().unwrap_or_default()));
                (out.before, out.after) = (old, Some(value));
            }
            A::Remove { ids, .. } => state.log.push(format!("remove {}", ids.join(", "))),
            A::InstallExtension { id } => state.log.push(format!("install {id}")),
            A::SaveQuickLink { link } => state.log.push(format!("quick link {}", link.name)),
            A::SaveBookmark { url, .. } => state.log.push(format!("bookmark {url}")),
            A::CloseTabs { tabs } => state.tabs.retain(|t| !tabs.contains(&t.id)),
            _ => {}
        }
        Ok(out)
    }

    async fn check_page(&self, _routine: String, url: String) -> Result<PageLook, BrowserError> {
        let mut state = self.state();
        state.log.push(format!("look {url}"));
        let page = state.pages.get(&url).cloned().ok_or(BrowserError::CouldNotLoad { reason: "it is gone".into() })?;
        let lines: Vec<String> = page.parts.iter().filter_map(|p| if let PagePart::Text { text } = p { Some(text.clone()) } else { None }).collect();
        Ok(PageLook { url: page.moved_to.unwrap_or(url), text: lines.join("\n") })
    }

    async fn run_macro(&self, run: String, plan: RoutineMacro, sites: Vec<String>) -> Result<String, BrowserError> {
        let does = {
            let mut state = self.state();
            state.log.push(format!("macro {} on {} only on {}", plan.name, plan.address, sites.join(", ")));
            state.macro_does.clone()
        };
        let engine = self.engine.get().and_then(Weak::upgrade).unwrap();
        match does {
            MacroDoes::Gives(text) => Ok(text),
            MacroDoes::Fails(reason) => Err(BrowserError::NotPossible { reason }),
            MacroDoes::Hangs => std::future::pending().await,
            MacroDoes::Asks(question) => {
                engine.macro_asks(run.clone(), Some(question));
                while !self.state().macro_is_allowed {
                    tokio::time::sleep(Duration::from_millis(5)).await;
                }
                engine.macro_asks(run, None);
                Ok("Ordered".into())
            }
        }
    }

    async fn sign_in(&self, _chat: String, tab: String, known: bool, alone: bool) -> Result<SignInAnswer, BrowserError> {
        let mut state = self.state();
        state.log.push(format!("sign in {tab}{}{}", if known { ", known" } else { "" }, if alone { ", alone" } else { "" }));
        Ok(state.sign_in.clone().unwrap_or(SignInAnswer::No { reason: "Nothing is saved for shop.test.".into() }))
    }
    async fn undo(&self, token: String) -> Result<(), BrowserError> {
        let (key, value) = token.split_once('=').ok_or(BrowserError::NotPossible { reason: "unknown".into() })?;
        self.state().settings.insert(key.into(), value.into());
        Ok(())
    }
}
