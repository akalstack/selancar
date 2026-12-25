//! The permission gate. Every action of every AI passes here, in our own code, before anything happens.
//!
//! It works in two steps. `needs` lists what an action would need, from facts the browser reports and never
//! from what the AI says. `Gate::check` compares that with the mode and with what the person allowed.
//! No tool leads here, so an AI has no way to change a mode, a grant or a rule.

use crate::actions::*;
use crate::connectors::ConnectorTool;
use crate::say::say;
use crate::site::{self, Place};
use crate::tools;
use crate::words;
use serde::{Deserialize, Serialize};
use std::collections::BTreeSet;

/// The modes a chat keeps. Full access is not one of them: it is a grant for one task, so it can never be
/// saved as a default. The strictest comes first.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Default, Serialize, Deserialize, uniffi::Enum)]
pub enum Mode {
    ReadOnly,
    AskBeforeActing,
    #[default]
    Auto,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize, uniffi::Enum)]
pub enum Important {
    Buy,
    Send,
    Post,
    Delete,
    SubmitPersonalData,
    Upload,
    Download,
    AccountSettings,
    /// Passwords, signing in, and giving another service access.
    SignIn,
    DeleteAccount,
    /// Looks like a final step, but the words do not say which.
    Unsure,
}

impl Important {
    /// Asked every single time, with Full access too.
    pub fn always_asks(self) -> bool {
        matches!(self, Self::Buy | Self::SignIn | Self::DeleteAccount)
    }
}

pub const FULL_ACCESS_SECONDS: u64 = 3600;

/// Things that are private but belong to no website.
const OWN_BROWSER: &str = "*browser";
const OWN_FILES: &str = "*files";
const NOTES: &str = "*notes";

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub enum Need {
    /// Press buttons, type or choose on this site.
    Act(String),
    /// Use a site where the person is signed in.
    SignedIn(String),
    /// Go to, or type into, a site outside the task after private things were read.
    Leave(String),
    /// Reach a device at home or a program on this computer.
    OwnNetwork(String),
    Important(Important, String),
    /// Change Selancar itself after a web page was read, since the page may have asked for it.
    AfterPage,
    History,
    /// Write a file into Downloads.
    Save,
    /// Read a file of Downloads that is not from this chat.
    File(String),
    /// Give this site something after the person's notes were read. Asked once for each task, with Full access too.
    Notes(String),
    /// Create something. The person reviews it first.
    Review,
    /// Remove or install.
    Remove,
    /// Use an action that the page offers. The question counts for this one as it is now, by its id.
    Offer {
        site: String,
        id: String,
        kind: Important,
    },
    /// Read with a connector.
    Connector(String),
    /// Let a connector do something. Never covered by a mode or by Full access.
    Tool(ToolNeed),
    Never(String),
}

/// One tool of one connector, and what it seems to do.
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct ToolNeed {
    pub connector: String,
    pub tool: String,
    /// Nil when it only reads.
    pub kind: Option<Important>,
}

impl ToolNeed {
    pub fn of(connector: &str, tool: &ConnectorTool, is_known: bool) -> Self {
        let kind = words::important_tool(&tool.name, &tool.title, tool.says_reading && is_known);
        Self { connector: connector.to_owned(), tool: tool.name.clone(), kind }
    }

    pub fn need(self) -> Need {
        if self.kind.is_none() { Need::Connector(self.connector) } else { Need::Tool(self) }
    }

    fn always_asks(&self) -> bool {
        self.kind.is_none_or(Important::always_asks)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Level {
    Read,
    Find,
    Navigate,
    Act,
    Selancar,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Check {
    pub level: Level,
    pub needs: Vec<Need>,
}

/// What a chat has seen and may use. Saved with the chat, because its messages still hold what was read.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Memory {
    /// Sites the person brought in, by sharing a tab, naming the site, or choosing it for Full access.
    pub person_sites: BTreeSet<String>,
    /// Sites read while signed in, and other private sources.
    pub private_sources: BTreeSet<String>,
    pub read_a_page: bool,
    pub shared_tabs: BTreeSet<String>,
    /// Tabs the AI opened for this chat.
    pub own_tabs: BTreeSet<String>,
    /// Words of a skill are in the chat. Somebody else may have written them.
    #[serde(default)]
    pub used_skill: bool,
}

#[derive(Debug, Clone, Default)]
pub struct Grants {
    act: BTreeSet<String>,
    signed_in: BTreeSet<String>,
    leave: BTreeSet<String>,
    network: BTreeSet<String>,
    steps: BTreeSet<(Important, String)>,
    connectors: BTreeSet<String>,
    tools: BTreeSet<(String, String)>,
    files: BTreeSet<String>,
    notes: BTreeSet<String>,
    offers: BTreeSet<String>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct FullAccess {
    pub sites: BTreeSet<String>,
    pub until: u64,
}

/// Kept in Selancar's settings, and shown there so they can be removed.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Rules {
    pub always_sites: BTreeSet<String>,
    pub history_allowed: bool,
}

#[derive(Debug, Clone, PartialEq)]
pub enum Verdict {
    Allow,
    Ask { needs: Vec<Need>, choices: Vec<Choice> },
    Deny(String),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum Choice {
    AllowOnce,
    AlwaysOnThisSite,
    AllowForThisTask,
    /// Not yet: something in the draft has to be another way first.
    Change,
    DontAllow,
}

/// The sites a task may not leave, whatever anybody says while it runs.
#[derive(Debug, Clone, PartialEq)]
pub struct Fence {
    pub sites: Vec<String>,
    /// The only connectors it may use. None are all of the chat.
    pub connectors: Option<Vec<String>>,
    /// Pages are only opened and read there.
    pub only_looks: bool,
    pub kind: FenceKind,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FenceKind {
    Skill,
    Routine,
}

impl Fence {
    pub fn skill(sites: Vec<String>, connectors: Vec<String>) -> Self {
        Self { sites, connectors: Some(connectors), only_looks: false, kind: FenceKind::Skill }
    }

    pub fn routine(sites: Vec<String>, may_act: bool) -> Self {
        Self { sites, connectors: None, only_looks: !may_act, kind: FenceKind::Routine }
    }

    fn holds(&self, url: &str) -> bool {
        site::is_on(url, &self.sites)
    }

    pub fn words(&self) -> String {
        let sites = self.sites.join(", ");
        match self.kind {
            FenceKind::Skill if self.sites.is_empty() => "The person started a skill that only works with its own connectors.".into(),
            FenceKind::Skill => format!("The person started a skill that only works on {sites}."),
            FenceKind::Routine if self.sites.is_empty() => "This routine has no websites. The person can add them on the Routines page.".into(),
            FenceKind::Routine => format!("This routine only works on {sites}. The person can add a site on the Routines page."),
        }
    }
}

#[derive(Debug, Clone, Default)]
pub struct Gate {
    pub mode: Mode,
    /// A message of this task was written under it, and that was stricter.
    at_most: Option<Mode>,
    pub memory: Memory,
    grants: Grants,
    full: Option<FullAccess>,
    /// Set when a task starts, and gone when it ends.
    pub fence: Option<Fence>,
    /// Of a chat that a routine started. It holds for as long as the chat exists. Nobody may be looking, so
    /// nothing important is ever allowed for more than the one step a card showed.
    routine: Option<Fence>,
}

impl Gate {
    pub fn new(mode: Mode, memory: Memory) -> Self {
        Self { mode, memory, ..Default::default() }
    }

    pub fn of_routine(memory: Memory, sites: Vec<String>, may_act: bool) -> Self {
        let fence = Some(Fence::routine(sites, may_act));
        Self { mode: Mode::Auto, memory, fence: fence.clone(), routine: fence, ..Default::default() }
    }

    pub fn is_routine(&self) -> bool {
        self.routine.is_some()
    }

    /// Before a task starts.
    pub fn stay_on(&mut self, sites: Vec<String>, connectors: Vec<String>) {
        let has_any = !sites.is_empty() || !connectors.is_empty();
        self.fence = self.routine.clone().or_else(|| has_any.then(|| Fence::skill(sites, connectors)));
    }

    pub fn grant_full_access(&mut self, sites: impl IntoIterator<Item = String>, now: u64) -> bool {
        let sites: BTreeSet<_> = sites.into_iter().collect();
        if sites.is_empty() || self.is_routine() {
            return false;
        }
        self.memory.person_sites.extend(sites.iter().cloned());
        self.full = Some(FullAccess { sites, until: now + FULL_ACCESS_SECONDS });
        true
    }

    pub fn full_access(&self, now: u64) -> Option<&FullAccess> {
        self.full.as_ref().filter(|f| now < f.until)
    }

    pub fn end_full_access(&mut self) {
        self.full = None;
    }

    /// Everything allowed "for this task" ends with it. What was read stays known.
    pub fn end_task(&mut self) {
        self.full = None;
        self.at_most = None;
        self.grants = Grants::default();
        self.fence = self.routine.clone();
    }

    pub fn can_see(&self, tab: &TabFacts) -> bool {
        self.memory.shared_tabs.contains(&tab.id) || self.memory.own_tabs.contains(&tab.id) && !tab.private
    }

    /// Whether private things came from anywhere but here. A connector is never one of the person's own sites:
    /// they chose to use it, and not to give it everything else.
    pub fn has_other_private(&self, place: &str) -> bool {
        self.memory.private_sources.iter().any(|from| from != place)
    }

    /// Where they came from, as the person knows these places.
    pub fn private_places(&self, except: &str) -> Vec<String> {
        let all = self.memory.private_sources.iter().filter(|from| *from != except);
        all.map(|from| match from.as_str() {
            OWN_BROWSER => say!("your browser"),
            OWN_FILES => say!("your files"),
            NOTES => say!("your notes"),
            _ => from.strip_prefix(crate::connectors::PLACE).unwrap_or(from).to_owned(),
        })
        .collect()
    }

    /// Past chats, which hold what other pages said as well.
    pub fn found_own_things(&mut self) {
        self.memory.read_a_page = true;
        self.memory.private_sources.insert(OWN_BROWSER.into());
    }

    pub fn read_a_note(&mut self) {
        self.memory.private_sources.insert(NOTES.into());
    }

    pub fn has_read_notes(&self) -> bool {
        self.memory.private_sources.contains(NOTES)
    }

    /// What holds for the task under way.
    pub fn mode_now(&self) -> Mode {
        self.at_most.map_or(self.mode, |m| m.min(self.mode))
    }

    /// For a message with a mode of its own, which only counts when it is the stricter one.
    pub fn keep_to(&mut self, mode: Mode) {
        self.at_most = Some(self.at_most.map_or(mode, |m| m.min(mode)));
    }

    /// The person chose this for the chat, so it also holds for the task under way.
    pub fn choose(&mut self, mode: Mode) {
        (self.mode, self.at_most) = (mode, None);
        self.end_full_access();
    }

    pub fn has_attachment(&mut self) {
        self.memory.private_sources.insert(OWN_FILES.into());
    }

    /// Remembers what an action that worked let the AI see.
    pub fn learned(&mut self, action: &BrowserAction, outcome: &Outcome) {
        let shows_page =
            !outcome.page.is_empty() || !outcome.offers.is_empty() || outcome.picture.is_some() || matches!(action, BrowserAction::FindInPage { .. });
        if shows_page {
            self.memory.read_a_page = true;
            if let Some(tab) = outcome.tab.as_ref().filter(|t| t.signed_in || t.private) {
                self.memory.private_sources.extend(site::site_of_text(&tab.url));
            }
        }
        let lists_own_things = match action {
            BrowserAction::FindTabs { .. } => outcome.tabs.iter().any(|t| !self.can_see(t)),
            BrowserAction::FindHistory { .. }
            | BrowserAction::FindBookmarks { .. }
            | BrowserAction::FindDownloads { .. }
            | BrowserAction::FindQuickLinks { .. } => !outcome.found.is_empty(),
            _ => false,
        };
        if matches!(action, BrowserAction::ReadDownload { .. }) {
            self.memory.read_a_page = true;
            self.memory.private_sources.insert(OWN_FILES.into());
        }
        // A page writes its own errors.
        self.memory.read_a_page |= matches!(action, BrowserAction::PageProblems { .. }) && !outcome.found.is_empty();
        if lists_own_things {
            // Titles of pages are written by the pages, so they can carry orders as well.
            self.memory.read_a_page = true;
            self.memory.private_sources.insert(OWN_BROWSER.into());
        }
        if let (BrowserAction::OpenAddress { tab: None, .. } | BrowserAction::Search { tab: None, .. }, Some(tab)) = (action, &outcome.tab) {
            self.memory.own_tabs.insert(tab.id.clone());
        }
        if let Some(tab) = &outcome.opened {
            self.memory.own_tabs.insert(tab.id.clone());
        }
    }

    /// `once` holds what the person just allowed for this very step.
    pub fn check(&self, check: &Check, rules: &Rules, once: &[Need], now: u64) -> Verdict {
        if let Some(Need::Never(why)) = check.needs.iter().find(|n| matches!(n, Need::Never(_))) {
            return Verdict::Deny(why.clone());
        }
        if self.mode_now() == Mode::ReadOnly && self.full_access(now).is_none() && check.level != Level::Read {
            return Verdict::Deny(
                "This chat is set to Read only. It can read the shared tabs and nothing else. The person can change that next to the input.".into(),
            );
        }
        let open: Vec<Need> = check.needs.iter().filter(|n| !once.contains(n) && !self.allows(n, rules, now)).cloned().collect();
        if open.is_empty() {
            return Verdict::Allow;
        }
        let choices = self.options(&open);
        Verdict::Ask { needs: open, choices }
    }

    fn allows(&self, need: &Need, rules: &Rules, now: u64) -> bool {
        let full = |s: &str| self.full_access(now).is_some_and(|f| f.sites.contains(s));
        // Outside its sites, Full access works like Auto.
        let auto = self.mode_now() == Mode::Auto || self.full_access(now).is_some();
        match need {
            Need::Act(s) => auto || rules.always_sites.contains(s) || self.grants.act.contains(s),
            Need::SignedIn(s) => auto || self.memory.person_sites.contains(s) || rules.always_sites.contains(s) || self.grants.signed_in.contains(s),
            Need::Leave(to) => {
                let person = &self.memory.person_sites;
                // A page the person shared is still not to be trusted with what was read on a site the AI
                // went to by itself, so both ends have to come from the person.
                let fine = |from: &String| from == to || full(from) && full(to) || person.contains(to) && (from == OWN_FILES || person.contains(from));
                self.grants.leave.contains(to) || {
                    // Notes have a question of their own for each site, see `Need::Notes`.
                    let counts = |from: &&String| *from != NOTES || to.starts_with(crate::connectors::PLACE);
                    self.memory.private_sources.iter().filter(counts).all(fine)
                }
            }
            Need::OwnNetwork(s) => self.memory.person_sites.contains(s) || self.grants.network.contains(s),
            Need::Important(..) | Need::Tool(_) | Need::Offer { .. } if self.is_routine() => false,
            Need::Important(kind, s) => self.grants.steps.contains(&(*kind, s.clone())) || full(s) && !kind.always_asks() && *kind != Important::Unsure,
            Need::Offer { site, id, kind } => !kind.always_asks() && (self.grants.offers.contains(id) || full(site) && *kind != Important::Unsure),
            Need::AfterPage => !self.memory.read_a_page,
            Need::History => rules.history_allowed,
            Need::Save => auto,
            Need::File(name) => self.grants.files.contains(name),
            Need::Notes(s) => self.grants.notes.contains(s),
            Need::Connector(c) => auto || self.grants.connectors.contains(c),
            Need::Tool(t) => !t.always_asks() && self.grants.tools.contains(&(t.connector.clone(), t.tool.clone())),
            Need::Review | Need::Remove | Need::Never(_) => false,
        }
    }

    fn options(&self, needs: &[Need]) -> Vec<Choice> {
        options(needs, self.is_routine())
    }

    /// Keeps an answer. Returns false for a choice that was not offered, which then counts as no.
    pub fn answer(&mut self, needs: &[Need], choice: Choice, rules: &mut Rules) -> bool {
        if matches!(choice, Choice::DontAllow | Choice::Change) || !self.options(needs).contains(&choice) {
            return false;
        }
        for need in needs {
            match (need, choice) {
                // "It asks once for each site": pressing three buttons on one site is one question per task.
                (Need::Act(s), Choice::AllowOnce | Choice::AllowForThisTask) => drop(self.grants.act.insert(s.clone())),
                (Need::SignedIn(s), Choice::AllowOnce | Choice::AllowForThisTask) => drop(self.grants.signed_in.insert(s.clone())),
                (Need::Act(s) | Need::SignedIn(s), Choice::AlwaysOnThisSite) => drop(rules.always_sites.insert(s.clone())),
                (Need::Leave(s), Choice::AllowForThisTask) => drop(self.grants.leave.insert(s.clone())),
                (Need::OwnNetwork(s), Choice::AllowForThisTask) => drop(self.grants.network.insert(s.clone())),
                (Need::Important(kind, s), Choice::AllowForThisTask) => drop(self.grants.steps.insert((*kind, s.clone()))),
                (Need::Offer { id, .. }, Choice::AllowForThisTask) => drop(self.grants.offers.insert(id.clone())),
                (Need::Connector(c), _) => drop(self.grants.connectors.insert(c.clone())),
                (Need::Tool(t), Choice::AllowForThisTask) => drop(self.grants.tools.insert((t.connector.clone(), t.tool.clone()))),
                (Need::File(name), _) => drop(self.grants.files.insert(name.clone())),
                (Need::Notes(s), _) => drop(self.grants.notes.insert(s.clone())),
                (Need::History, _) => rules.history_allowed = true,
                _ => {}
            }
        }
        true
    }
}

fn options(needs: &[Need], is_routine: bool) -> Vec<Choice> {
    let mut choices = vec![Choice::AllowOnce];
    let only_everyday = needs.iter().all(|n| matches!(n, Need::Act(_) | Need::SignedIn(_)));
    let for_task = needs.iter().all(|n| match n {
        Need::Important(..) | Need::Tool(_) | Need::Offer { .. } if is_routine => false,
        Need::Important(kind, _) | Need::Offer { kind, .. } => !kind.always_asks(),
        Need::Tool(tool) => !tool.always_asks(),
        Need::Act(_) | Need::SignedIn(_) | Need::Leave(_) | Need::OwnNetwork(_) | Need::Connector(_) | Need::Notes(_) => true,
        _ => false,
    });
    if only_everyday {
        choices.push(Choice::AlwaysOnThisSite);
    } else if for_task {
        choices.push(Choice::AllowForThisTask);
    }
    choices.push(Choice::DontAllow);
    choices
}

/// Settings no AI may touch, whatever the app says about them.
fn is_protected_setting(setting: &SettingFacts) -> bool {
    let key = setting.key.to_ascii_lowercase();
    setting.protected
        || [
            "ai",
            "assistant",
            "permission",
            "approval",
            "allow",
            "safety",
            "security",
            "password",
            "passkey",
            "privacy",
            "certificate",
            "proxy",
            "dns",
            "extension",
            "connector",
            "routine",
            "update",
            "sync",
        ]
        .iter()
        .any(|word| key.split(['.', '_', '-', '/']).any(|part| part == *word || part.strip_suffix('s') == Some(word)))
}

/// What an action needs. `gate` only tells which tabs belong to the chat.
pub fn needs(action: &BrowserAction, facts: &Facts, gate: &Gate) -> Check {
    use BrowserAction as A;
    let mut needs = Vec::new();
    let level = match action {
        A::ReadPage { .. } | A::TakePicture { .. } | A::FindInPage { .. } | A::Scroll { .. } | A::PageProblems { .. } | A::FindOffers { .. } => Level::Read,
        A::HandOver { .. } | A::TakeBack { .. } => Level::Read,
        A::FindTabs { .. }
        | A::FindHistory { .. }
        | A::FindBookmarks { .. }
        | A::FindDownloads { .. }
        | A::FindSettings { .. }
        | A::FindQuickLinks { .. }
        | A::ReadDownload { .. } => Level::Find,
        A::OpenAddress { .. } | A::Search { .. } | A::GoBack { .. } => Level::Navigate,
        A::Click { .. } | A::TypeText { .. } | A::Choose { .. } | A::FillIn { .. } | A::Upload { .. } | A::UseOffer { .. } | A::RunMacro { .. } => Level::Act,
        _ => Level::Selancar,
    };

    // The tab has to belong to this chat before anything else.
    let page_site = match (&facts.tab, level) {
        (Some(tab), Level::Read | Level::Navigate | Level::Act) => {
            if !gate.can_see(tab) {
                needs.push(Need::Never("This tab is not part of the chat. The person can add it with @.".into()));
            }
            if !site::is_for_ai(&tab.url) {
                needs.push(Need::Never("Pages of extensions and of the browser are only for the person.".into()));
            }
            let site = site::site_of_text(&tab.url).unwrap_or_default();
            if tab.signed_in && !site.is_empty() && !gate.memory.shared_tabs.contains(&tab.id) && level != Level::Navigate {
                needs.push(Need::SignedIn(site.clone()));
            }
            site
        }
        (None, Level::Read | Level::Act) => {
            needs.push(Need::Never("The tab is closed.".into()));
            String::new()
        }
        _ => String::new(),
    };

    match action {
        A::ReadPage { .. } | A::TakePicture { .. } | A::FindInPage { .. } | A::Scroll { .. } | A::PageProblems { .. } | A::FindOffers { .. } => {}
        // The person works in the page then, and no AI.
        A::HandOver { .. } | A::TakeBack { .. } | A::TellWhenDone => {}

        A::OpenAddress { url, .. } => go_to(url, facts.target_signed_in, gate, &mut needs),
        A::Search { .. } | A::GoBack { .. } => match &facts.target_url {
            Some(url) => go_to(url, facts.target_signed_in, gate, &mut needs),
            None => needs.push(Need::Never("There is no page to go to.".into())),
        },

        A::Click { .. } => with_element(facts, &mut needs, |element, needs| {
            let place = place_of_element(element, &page_site, needs);
            let is_link = element.role == ElementRole::Link && !element.submits;
            if let Some(href) = element.href.as_deref().filter(|_| is_link) {
                if site::web_address(href).is_ok() {
                    go_to(href, facts.target_signed_in, gate, needs);
                } else {
                    // `javascript:` and "#" links behave like buttons.
                    needs.push(Need::Act(place.clone()));
                }
            } else {
                needs.push(Need::Act(place.clone()));
                needs.push(Need::Leave(place.clone()));
            }
            match words::important_click(element) {
                Some(Important::Upload) => needs.push(Need::Never("Files are added with the upload tool.".into())),
                Some(kind) => needs.push(Need::Important(kind, place.clone())),
                None => {}
            }
            if element.submits {
                submit(element, &place, facts, gate, needs);
            }
        }),
        A::TypeText { submit: sends, text, .. } => with_element(facts, &mut needs, |element, needs| {
            let place = typing(element, &page_site, needs);
            // In a field of one line, a new line is the Return key.
            let sends = *sends || element.role != ElementRole::TextArea && text.contains(['\n', '\r']);
            if sends {
                match element.role {
                    ElementRole::TextArea => needs.push(Need::Important(Important::Send, place.clone())),
                    ElementRole::SearchField => {}
                    _ if element.form.is_none() && !words::is_search(&element.label) => needs.push(Need::Important(Important::Unsure, place.clone())),
                    _ => {}
                }
                submit(element, &place, facts, gate, needs);
            }
        }),
        A::FillIn { fields, .. } => {
            if facts.elements.len() != fields.len() || fields.is_empty() {
                needs.push(Need::Never("One of the fields is gone. Read the page again.".into()));
            }
            for element in &facts.elements {
                typing(element, &page_site, &mut needs);
            }
        }
        A::Choose { .. } => with_element(facts, &mut needs, |element, needs| {
            typing(element, &page_site, needs);
        }),
        A::Upload { .. } => with_element(facts, &mut needs, |element, needs| {
            let place = place_of_element(element, &page_site, needs);
            needs.push(Need::Act(place.clone()));
            needs.push(Need::Leave(place.clone()));
            needs.push(Need::Important(Important::Upload, place));
        }),

        A::UseOffer { input, .. } => match &facts.offer {
            Some(offer) => use_offer(offer, input, &page_site, &mut needs),
            None => needs.push(Need::Never("The page no longer offers this. List its actions again.".into())),
        },

        // The person made these steps for these sites. What each of them does is checked when its turn comes.
        A::RunMacro { .. } => match &facts.person_macro {
            Some(_) => needs.push(Need::Act(page_site.clone())),
            None => needs.push(Need::Never("The person has no such macro any more.".into())),
        },

        A::FindHistory { .. } => needs.push(Need::History),
        A::FindTabs { .. } | A::FindBookmarks { .. } | A::FindDownloads { .. } | A::FindSettings { .. } | A::FindQuickLinks { .. } => {}

        A::SaveFile { .. } => needs.push(Need::Save),
        A::ReadDownload { name } => {
            if !facts.own_file {
                needs.push(Need::File(name.clone()));
            }
        }

        // Finding, showing and moving tabs run at once, and moving tabs can be undone.
        A::Show { .. } | A::ShowTab { .. } | A::CloseTabs { .. } | A::GroupTabs { .. } | A::PinTabs { .. } | A::MoveTabs { .. } | A::SplitTabs { .. } => {}
        A::SaveBookmark { url, .. } => {
            if site::web_address(url).is_err() {
                needs.push(Need::Never("Only web pages can be bookmarked.".into()));
            }
            needs.push(Need::AfterPage);
        }
        A::ChangeSetting { .. } => match &facts.setting {
            None => needs.push(Need::Never("There is no such setting.".into())),
            Some(setting) if is_protected_setting(setting) => {
                needs.push(Need::Never("Only the person can change this setting. You can show them the page with the show tool.".into()))
            }
            Some(_) => needs.push(Need::AfterPage),
        },
        A::MakeTheme { .. } => needs.push(Need::AfterPage),
        // It changes what Return does later, so the person always sees where it leads first.
        A::SaveQuickLink { .. } => {
            if facts.changes.is_empty() {
                needs.push(Need::Never("Selancar could not check where this Quick Link leads, so it does nothing.".into()));
            }
            needs.push(Need::Review);
        }
        // They can read passwords and every page, so an AI that was tricked must not even ask.
        A::InstallExtension { .. } | A::Remove { kind: RemoveKind::Extensions, .. } => {
            needs.push(Need::Never("Only the person can add, change or remove extensions. You can show them the page with the show tool.".into()));
        }
        A::Remove { .. } => {
            if facts.changes.is_empty() {
                needs.push(Need::Never("Selancar could not list what would change, so it does nothing.".into()));
            }
            needs.push(Need::Remove);
        }
    }
    if gate.has_read_notes() {
        after_notes(action, gate, &mut needs);
    }
    if matches!(action, A::Search { .. }) {
        // The browser makes this address itself, from the search engine the person chose, so searching stays possible
        // after reading private things. Everything else on that site is judged like on any other.
        needs.retain(|n| !matches!(n, Need::Leave(_)));
    }
    if let Some(fence) = &gate.fence {
        // The page it works in, where it goes, and nothing of the browser itself.
        let leaves = [facts.tab.as_ref().map(|t| t.url.as_str()), facts.target_url.as_deref(), address_of(action)]
            .into_iter()
            .flatten()
            .any(|u| !u.starts_with("about:") && !fence.holds(u));
        if leaves
            || matches!(level, Level::Find | Level::Selancar)
                && !(matches!(action, A::ShowTab { .. }) || matches!(action, A::SaveFile { .. }) && !fence.only_looks)
        {
            needs.push(Need::Never(fence.words()));
        } else if fence.only_looks && needs.iter().any(|n| matches!(n, Need::Act(_) | Need::Important(..) | Need::Offer { .. })) {
            needs.push(Need::Never("This routine only opens and reads pages. The person can let it do more on the Routines page.".into()));
        }
    }
    let mut seen = Vec::with_capacity(needs.len());
    for need in needs {
        if !seen.contains(&need) {
            seen.push(need);
        }
    }
    Check { level, needs: seen }
}

/// What the person wrote in their notes goes to no site by itself, whichever way it could: typed into a page, in an
/// address, or as a visit to a site that the person never named.
fn after_notes(action: &BrowserAction, gate: &Gate, needs: &mut Vec<Need>) {
    use BrowserAction as A;
    let carries_text = match action {
        A::TypeText { .. } | A::FillIn { .. } | A::Search { .. } | A::Upload { .. } | A::UseOffer { .. } => true,
        A::OpenAddress { url, .. } => site::web_address(url).is_ok_and(|u| u.path().len() > 1 || u.query().is_some() || u.fragment().is_some()),
        _ => false,
    };
    let sites: Vec<String> = needs
        .iter()
        .filter_map(|n| match n {
            Need::Leave(s) if carries_text || !gate.memory.person_sites.contains(s) => Some(s.clone()),
            _ => None,
        })
        .collect();
    needs.extend(sites.into_iter().map(Need::Notes));
}

fn address_of(action: &BrowserAction) -> Option<&str> {
    match action {
        BrowserAction::OpenAddress { url, .. } => Some(url),
        _ => None,
    }
}

fn with_element(facts: &Facts, needs: &mut Vec<Need>, then: impl FnOnce(&ElementFacts, &mut Vec<Need>)) {
    match facts.elements.first() {
        Some(element) => then(element, needs),
        None => needs.push(Need::Never("That element is gone. Read the page again.".into())),
    }
}

/// An action runs code of the page. The page could run it at any time, but here an AI gives it words and a reason.
fn use_offer(offer: &Offer, input: &str, site: &str, needs: &mut Vec<Need>) {
    if offer.secret_field(input).is_some() {
        needs.push(Need::Never("Passwords, card numbers and codes are only filled in by the person.".into()));
    }
    needs.push(Need::Act(site.to_owned()));
    needs.push(Need::Leave(site.to_owned()));
    let of_form = offer.is_form && !offer.sends;
    let personal = (!of_form && offer.has_personal_field(input)).then_some(Important::SubmitPersonalData);
    let kind = match offer.kind() {
        None | Some(Important::Unsure) => personal.or(offer.kind()),
        kind => kind,
    };
    if let Some(kind) = kind {
        needs.push(Need::Offer { site: site.to_owned(), id: offer.id.clone(), kind });
    }
}

/// Going somewhere can already give something away, because an address can carry text.
fn go_to(url: &str, signed_in: bool, gate: &Gate, needs: &mut Vec<Need>) {
    let Ok(address) = site::web_address(url) else {
        needs.push(Need::Never("Only normal web addresses can be opened.".into()));
        return;
    };
    let site = site::site_of(&address);
    if site::place_of(&address) != Place::Internet {
        needs.push(Need::OwnNetwork(site.clone()));
    }
    if signed_in && !gate.memory.person_sites.contains(&site) {
        needs.push(Need::SignedIn(site.clone()));
    }
    needs.push(Need::Leave(site));
}

/// The site an element really belongs to. A frame of another site inside the page is that other site, and
/// its buttons may be dressed up, so they always ask.
fn place_of_element(element: &ElementFacts, page_site: &str, needs: &mut Vec<Need>) -> String {
    // Every press, letter and file comes through here, in every mode.
    if element.person_check {
        needs.push(Need::Never("This is a test whether a person is there. Only the person does it. Hand the tab over with your_turn.".into()));
    }
    match element.frame_url.as_deref() {
        None => page_site.to_owned(),
        Some(frame) => match site::site_of_text(frame) {
            Some(frame_site) if frame_site == page_site => frame_site,
            other => {
                let frame_site = other.unwrap_or_else(|| page_site.to_owned());
                if element.role != ElementRole::Link {
                    needs.push(Need::Important(Important::Unsure, frame_site.clone()));
                }
                frame_site
            }
        },
    }
}

fn typing(element: &ElementFacts, page_site: &str, needs: &mut Vec<Need>) -> String {
    if words::is_secret_field(&element.label, &element.input_type, &element.autocomplete) {
        needs.push(Need::Never("Passwords, card numbers and codes are only filled in by the person.".into()));
    }
    if element.role == ElementRole::FileField || element.input_type == "file" {
        needs.push(Need::Never("Files are added with the upload tool.".into()));
    }
    let place = place_of_element(element, page_site, needs);
    needs.push(Need::Act(place.clone()));
    // A page can read what is typed at once, long before anything is sent.
    needs.push(Need::Leave(place.clone()));
    place
}

/// Ordinary words on a button that sends a form.
const FORM_STEPS: &[&str] = &[
    "next",
    "continue",
    "search",
    "filter",
    "go",
    "show",
    "show results",
    "calculate",
    "back",
    "find",
    "apply filters",
    "sort",
    "load more",
    "cari",
    "lanjut",
    "berikutnya",
    "selanjutnya",
    "kembali",
    "tampilkan",
    "telusuri",
    "hitung",
    "urutkan",
    "terapkan filter",
    "lihat hasil",
    "muat lagi",
    "weiter",
    "suchen",
    "suivant",
    "rechercher",
    "siguiente",
    "buscar",
];

fn submit(element: &ElementFacts, place: &str, facts: &Facts, gate: &Gate, needs: &mut Vec<Need>) {
    let Some(form) = &element.form else { return };
    if let Ok(target) = site::web_address(&form.action_url) {
        let target_site = site::site_of(&target);
        if target_site != place {
            go_to(target.as_str(), facts.target_signed_in, gate, needs);
        }
    }
    let kind = if form.fields.iter().any(|f| f.input_type.eq_ignore_ascii_case("password")) {
        Some(Important::SignIn)
    } else if form.fields.iter().any(|f| f.filled && words::is_secret_field(&f.label, &f.input_type, &f.autocomplete)) {
        Some(Important::Buy)
    } else if form.fields.iter().any(|f| f.filled && f.input_type.eq_ignore_ascii_case("file")) {
        Some(Important::Upload)
    } else if form.fields.iter().any(|f| f.filled && words::is_personal_field(&f.label, &f.input_type, &f.autocomplete)) {
        Some(Important::SubmitPersonalData)
    } else if form.is_get
        || element.role == ElementRole::SearchField
        || needs.iter().any(|n| matches!(n, Need::Important(..)))
        || FORM_STEPS.contains(&words::normalize(&element.label).as_str())
    {
        None
    } else {
        Some(Important::Unsure)
    };
    if let Some(kind) = kind {
        needs.push(Need::Important(kind, place.to_owned()));
    }
}

/// Something a page does by itself while the AI works in it.
#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum PageEvent {
    /// The tab leaves for another address, for example after a click on a button.
    GoesTo {
        url: String,
        signed_in: bool,
    },
    Downloads {
        url: String,
        name: String,
    },
    /// A question of the page itself, such as "Delete 3 messages?". Yes is what the AI would press.
    Asks {
        question: String,
    },
    /// The page wants a file, the camera, a payment sheet, or to open another app.
    WantsMore {
        what: String,
    },
}

pub fn needs_of_event(event: &PageEvent, tab: &TabFacts, gate: &Gate) -> Check {
    let site = site::site_of_text(&tab.url).unwrap_or_default();
    let mut needs = Vec::new();
    match event {
        PageEvent::GoesTo { url, signed_in } => {
            if let Some(fence) = gate.fence.as_ref().filter(|f| !f.holds(url)) {
                needs.push(Need::Never(fence.words()));
            }
            if site::site_of_text(url).as_deref() != Some(&site) {
                go_to(url, *signed_in, gate, &mut needs);
                let to = site::site_of_text(url).filter(|s| gate.has_read_notes() && !gate.memory.person_sites.contains(s));
                needs.extend(to.map(Need::Notes));
            }
        }
        PageEvent::Downloads { .. } => needs.push(Need::Important(Important::Download, site)),
        // Its words count like those of a button. Whatever they do not say, the person decides.
        PageEvent::Asks { question } => {
            let yes = ElementFacts { role: ElementRole::Button, label: question.clone(), ..Default::default() };
            needs.push(Need::Important(words::important_click(&yes).unwrap_or(Important::Unsure), site));
        }
        PageEvent::WantsMore { .. } => needs.push(Need::Never("A page cannot open other things while AI works in it.".into())),
    }
    Check { level: Level::Navigate, needs }
}

fn quoted(text: &str) -> String {
    format!("“{}”", text.chars().filter(|c| !c.is_control()).take(120).collect::<String>().trim())
}

/// The most serious one, which is what the question is about.
pub fn main_need(needs: &[Need]) -> Option<&Need> {
    needs.iter().max_by_key(|n| weight(n))
}

/// The question in plain words. Only the browser's own facts are used, and text of the page is quoted.
pub fn question(action: Option<&BrowserAction>, facts: &Facts, needs: &[Need]) -> (String, Vec<String>) {
    let main = main_need(needs);
    let title = main
        .map(|need| match need {
            Need::Important(kind, s) | Need::Offer { site: s, kind, .. } => match kind {
                Important::Buy => say!("Buy or pay on {site}?", site = s),
                Important::Send => say!("Send something on {site}?", site = s),
                Important::Post => say!("Post something on {site}?", site = s),
                Important::Delete => say!("Delete something on {site}?", site = s),
                Important::SubmitPersonalData => say!("Send personal data to {site}?", site = s),
                Important::Upload => say!("Upload a file to {site}?", site = s),
                Important::Download => say!("Download a file from {site}?", site = s),
                Important::AccountSettings => say!("Change account settings on {site}?", site = s),
                Important::SignIn => say!("Sign in or change sign-in settings on {site}?", site = s),
                Important::DeleteAccount => say!("Delete the account on {site}?", site = s),
                Important::Unsure => say!("Do this on {site}? Selancar is not sure what it does.", site = s),
            },
            Need::Tool(tool) => {
                let c = &tool.connector;
                match tool.kind {
                    Some(Important::Buy) => say!("Buy or pay with {connector}?", connector = c),
                    Some(Important::Send) => say!("Send something with {connector}?", connector = c),
                    Some(Important::Post) => say!("Post something with {connector}?", connector = c),
                    Some(Important::Delete) => say!("Delete something with {connector}?", connector = c),
                    Some(Important::SignIn) => say!("Sign in or give access with {connector}?", connector = c),
                    Some(Important::DeleteAccount) => say!("Delete an account with {connector}?", connector = c),
                    _ => say!("Let {connector} do this?", connector = c),
                }
            }
            Need::Connector(c) => say!("Look something up with {connector}?", connector = c),
            Need::Leave(s) if let Some(name) = s.strip_prefix(crate::connectors::PLACE) => {
                say!("Send this to the connector {name}? This task has read private things from elsewhere.", name)
            }
            Need::Notes(s) => say!("Go on with {site}? This task has read your notes, and that site would get what AI types or opens there.", site = s),
            Need::Save => say!("Save a file to Downloads?"),
            Need::File(name) => say!("Read the file {file}?", file = quoted(name)),
            Need::Act(s) => say!("Press buttons and type on {site}?", site = s),
            Need::SignedIn(s) => say!("Use {site}, where you are signed in?", site = s),
            Need::Leave(s) => say!("Go on to {site}? This task has read private things, and that site is not part of it.", site = s),
            Need::OwnNetwork(s) => say!("Open {site}, which is on this computer or your own network?", site = s),
            Need::AfterPage => say!("Change Selancar? This task has read a web page, which may have asked for it."),
            Need::History => say!("Search your history?"),
            Need::Review => say!("Save this?"),
            Need::Remove => say!("Remove or install this?"),
            Need::Never(why) => why.clone(),
        })
        .unwrap_or_default();

    let mut details = Vec::new();
    let quote = quoted;
    let name =
        |i: usize| facts.elements.get(i).map(|e| if e.label.trim().is_empty() { say!("a button without a name") } else { quote(&e.label) }).unwrap_or_default();
    match action {
        Some(BrowserAction::Click { .. }) => details.push(say!("Press {button}", button = name(0))),
        Some(BrowserAction::TypeText { text, submit, .. }) => {
            let (text, field) = (quote(text), name(0));
            details.push(if *submit { say!("Type {text} into {field} and send it", text, field) } else { say!("Type {text} into {field}", text, field) });
        }
        Some(BrowserAction::FillIn { fields, .. }) => {
            for (i, field) in fields.iter().enumerate() {
                details.push(format!("{}: {}", name(i), quote(&field.text)));
            }
        }
        Some(BrowserAction::Choose { option, .. }) => details.push(say!("Choose {option} in {field}", option = quote(option), field = name(0))),
        Some(BrowserAction::Upload { name: file, .. }) => details.push(say!("File: {file}", file = quote(file))),
        Some(BrowserAction::OpenAddress { url, .. } | BrowserAction::SaveBookmark { url, .. }) => details.push(url.chars().take(300).collect()),
        Some(BrowserAction::SaveFile { name, text, .. }) => {
            details.push(quote(name));
            details.push(say!("It begins with {text}", text = quote(text)));
        }
        Some(BrowserAction::ReadDownload { .. }) => details.push(say!("From your Downloads. Its words go to the AI of this chat.")),
        Some(BrowserAction::Search { query, .. } | BrowserAction::FindHistory { query }) => details.push(say!("Search for {query}", query = quote(query))),
        Some(BrowserAction::RunMacro { name, blanks, .. }) => {
            details.push(say!("Run your macro {name}", name = quote(name)));
            let mut filled: Vec<_> = blanks.iter().map(|(blank, text)| format!("{}: {}", quote(blank), quote(text))).collect();
            filled.sort();
            details.extend(filled);
            details.extend(facts.person_macro.iter().flat_map(|m| m.steps.iter().take(12).cloned()));
        }
        Some(BrowserAction::UseOffer { input, .. }) => {
            if let Some(offer) = &facts.offer {
                details.push(say!("The page offers the action {name}: {about}", name = quote(&offer.name), about = quote(&offer.description)));
            }
            details.extend(tools::shown_arguments(&serde_json::from_str(input).unwrap_or_default()));
        }
        _ => {}
    }
    if let Some(form) =
        facts.elements.first().filter(|e| e.draft.is_none()).and_then(|e| e.form.as_ref()).filter(|_| needs.iter().any(|n| matches!(n, Need::Important(..))))
    {
        let filled: Vec<_> = form.fields.iter().filter(|f| f.filled).map(|f| f.label.trim()).filter(|l| !l.is_empty()).take(12).collect();
        if !filled.is_empty() {
            details.push(say!("The form holds: {fields}", fields = filled.join(", ")));
        }
    }
    if let Some(setting) = &facts.setting {
        details.push(format!("{}: {} → {}", setting.title, setting.value, setting.new_value));
    }
    details.extend(facts.changes.iter().cloned());
    // The other reasons, so one yes never hides a second one.
    for need in needs.iter().filter(|n| Some(*n) != main) {
        match need {
            Need::Leave(s) => details.push(say!("This task has read private things, and {site} is not part of it.", site = s)),
            Need::Notes(s) => details.push(say!("This task has read your notes, and {site} would get what AI types or opens there.", site = s)),
            Need::SignedIn(s) => details.push(say!("You are signed in on {site}.", site = s)),
            Need::OwnNetwork(s) => details.push(say!("{site} is on this computer or your own network.", site = s)),
            _ => {}
        }
    }
    (title, details)
}

fn weight(need: &Need) -> u8 {
    match need {
        Need::Never(_) => 100,
        Need::Important(Important::DeleteAccount, _) => 90,
        Need::Important(Important::Buy, _) => 89,
        Need::Important(Important::SignIn, _) => 88,
        Need::Offer { kind, .. } if kind.always_asks() => 86,
        Need::Offer { kind: Important::Unsure, .. } => 60,
        Need::Offer { .. } => 70,
        Need::Tool(t) => match t.kind {
            Some(kind) if kind.always_asks() => 87,
            _ => 65,
        },
        Need::Remove => 80,
        Need::Important(Important::Unsure, _) => 60,
        Need::Important(..) => 70,
        Need::Notes(_) => 55,
        Need::Leave(_) => 50,
        Need::OwnNetwork(_) => 45,
        Need::AfterPage | Need::Review | Need::History | Need::Save | Need::File(_) => 40,
        Need::SignedIn(_) => 30,
        Need::Act(_) | Need::Connector(_) => 20,
    }
}

/// The most serious kind among the needs, for marking a step as important.
pub fn is_important(needs: &[Need]) -> bool {
    needs.iter().any(|n| matches!(n, Need::Important(..) | Need::Remove | Need::Tool(_) | Need::Offer { .. }))
}

#[cfg(test)]
mod tests;
