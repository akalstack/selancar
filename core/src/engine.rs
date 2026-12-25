//! What the app talks to.
//!
//! Every method either only touches memory for a moment or is async and does its work on the core's own
//! threads, so all of them may be called from the main thread.

use crate::a2ui::MadeInput;
use crate::actions::*;
use crate::agent::{self, ApiAgent, Limits};
use crate::api::api_address;
use crate::api::discover::{self, LocalApp, TestReport};
use crate::apps::{self, AppInfo, Launch, acp::Acp, claude::Claude, codex::Codex, grok::Grok, muse::Muse, opencode::OpenCode, probe, process};
use crate::backend::{Added, Backend, File, Input, Work, system};
use crate::broker::*;
use crate::chat::*;
use crate::connectors::{
    self, Connector, ConnectorReport, Hub, NewConnector,
    glance::{self, GitHubGlance},
    oauth,
};
use crate::gate::{Choice, FULL_ACCESS_SECONDS, Mode, PageEvent};
use crate::routines::time::{Clock, SystemClock};
use crate::routines::{Pace, Routines};
use crate::say::say;
use crate::site;
use crate::skills::{SkillWay, SkillWayKind};
use crate::store::*;
use crate::{now, random_id};
use std::collections::{BTreeMap, HashMap};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, Weak};
use std::time::Duration;
use tokio::sync::{Notify, mpsc};

mod core;
mod memory;
mod outside;
mod routines;
mod skills;
mod waiting;

use core::House;
pub use core::{AiSettings, AiWork, Core, ProfileRules, ProgramState, SignInPage, ai_for, download_size, sign_in_command, starts_sign_in, takes_key};

/// Where API keys live. On the Mac the app answers from the Keychain.
#[uniffi::export(with_foreign)]
pub trait KeyStorage: Send + Sync {
    fn read(&self, id: String) -> Option<String>;
    /// Returns false when it could not be saved.
    fn write(&self, id: String, key: String) -> bool;
    fn remove(&self, id: String);
}

#[derive(Debug, Clone, PartialEq, uniffi::Error)]
pub enum EngineError {
    /// AI chat is off in Settings. Nothing is started and nothing is looked for.
    AiIsOff,
    NoSuchChat,
    /// Wait for the answer to end, or stop it.
    Busy,
    CouldNotSave {
        reason: String,
    },
    Problem {
        problem: Problem,
    },
}

impl std::fmt::Display for EngineError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::AiIsOff => f.write_str(&say!("AI is turned off.")),
            Self::NoSuchChat => f.write_str(&say!("This chat no longer exists.")),
            Self::Busy => f.write_str(&say!("The AI is still working.")),
            Self::CouldNotSave { reason } => f.write_str(&say!("Could not be saved: {reason}", reason)),
            Self::Problem { problem } => write!(f, "{problem}"),
        }
    }
}

impl std::error::Error for EngineError {}

impl From<std::io::Error> for EngineError {
    fn from(error: std::io::Error) -> Self {
        Self::CouldNotSave { reason: error.to_string() }
    }
}

impl From<Problem> for EngineError {
    fn from(problem: Problem) -> Self {
        Self::Problem { problem }
    }
}

type Result<T, E = EngineError> = std::result::Result<T, E>;

/// A file or some text to add to a message.
#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum NewAttachment {
    /// The core makes its own copy.
    FileAt {
        path: String,
        mime: String,
    },
    Data {
        name: String,
        mime: String,
        data: Vec<u8>,
    },
}

/// Larger files are refused before anything is sent.
const MAX_FILE: u64 = 20 * 1024 * 1024;
/// How long an AI app stays ready after an answer, so the next message starts at once.
const KEEP_APP: Duration = Duration::from_secs(300);

/// An AI that is started, for this choice, what it was told, and the way to it at that time.
type Ready = ((AiChoice, String, u64), Box<dyn Backend>);

struct Session {
    state: Arc<ChatState>,
    /// With what it was started: the AI, and its instructions with the connectors and skills it knows of.
    backend: tokio::sync::Mutex<Option<Ready>>,
    /// Counts answers, so an old timer does not close an app that is used again.
    answers: AtomicU64,
    /// Rings at the end of every answer.
    ended: Notify,
}

/// The AI of one profile. It knows no other one.
#[derive(uniffi::Object)]
pub struct Engine {
    inner: Arc<Inner>,
    core: Arc<Core>,
}

struct Inner {
    shared: Arc<Shared>,
    house: Arc<House>,
    sessions: Mutex<HashMap<String, Arc<Session>>>,
    handle: tokio::runtime::Handle,
    me: Weak<Inner>,
    /// Sign-ins of connectors that wait for the person.
    sign_ins: Mutex<HashMap<String, (Stop, Option<oauth::Waiting>)>>,
}

impl Drop for Engine {
    fn drop(&mut self) {
        for session in lock(&self.inner.sessions).values() {
            if let Some(running) = lock(&session.state.running).as_ref() {
                running.stop.stop();
            }
        }
    }
}

impl Engine {
    /// Runs work on the core's threads, whatever thread asks for it.
    async fn on_core<T: Send + 'static>(&self, work: impl Future<Output = Result<T>> + Send + 'static) -> Result<T> {
        self.inner
            .handle
            .spawn(work)
            .await
            .unwrap_or_else(|_| Err(Problem::new(ProblemKind::Other, say!("Something went wrong inside Selancar's AI part.")).into()))
    }

    /// The same for work that waits for the disk or the Keychain.
    async fn on_disk<T: Send + 'static>(&self, work: impl FnOnce(&Inner) -> Result<T> + Send + 'static) -> Result<T> {
        let inner = self.inner.clone();
        self.inner
            .handle
            .spawn_blocking(move || work(&inner))
            .await
            .unwrap_or_else(|_| Err(Problem::new(ProblemKind::Other, say!("Something went wrong inside Selancar's AI part.")).into()))
    }

    fn opened(&self, chat: &str) -> Option<Arc<Session>> {
        lock(&self.inner.sessions).get(chat).cloned()
    }

    pub fn core(&self) -> &Arc<Core> {
        &self.core
    }

    /// The first profile of a folder, for tests.
    pub async fn open(folder: String, browser: Arc<dyn Browser>, listener: Arc<dyn ChatListener>, keys: Arc<dyn KeyStorage>) -> Result<Arc<Self>> {
        Self::open_at(folder, browser, listener, keys, Arc::new(SystemClock::default()), Pace::default()).await
    }

    pub async fn open_at(
        folder: String,
        browser: Arc<dyn Browser>,
        listener: Arc<dyn ChatListener>,
        keys: Arc<dyn KeyStorage>,
        clock: Arc<dyn Clock>,
        pace: Pace,
    ) -> Result<Arc<Self>> {
        Core::open_at(folder, "first".into(), keys, clock, pace).await?.profile("first".into(), browser, listener).await
    }
}

#[uniffi::export]
impl Engine {
    // Chats

    /// Nil for the AI and mode from Settings.
    pub async fn new_chat(&self, ai: Option<AiChoice>, mode: Option<Mode>) -> Result<String> {
        self.on_disk(move |inner| {
            inner.must_be_on()?;
            let settings = inner.shared.common.settings();
            let record = Record {
                id: random_id(20),
                title: String::new(),
                created_at: now(),
                updated_at: now(),
                ai: ai.or(settings.default_ai).unwrap_or(AiChoice::app(AiKind::ClaudeCode)),
                mode: mode.unwrap_or(settings.default_mode),
                messages: vec![],
                memory: Default::default(),
                summary: None,
                undo: BTreeMap::new(),
                connectors: vec![],
                routine: None,
                outside: None,
                waiting: vec![],
            };
            let id = record.id.clone();
            inner.shared.store.save(&record)?;
            inner.add(record);
            Ok(id)
        })
        .await
    }

    /// All chats, newest first.
    pub async fn chats(&self) -> Result<Vec<ChatSummary>> {
        self.on_disk(|inner| Ok(inner.shared.store.list())).await
    }

    pub async fn chat(&self, chat: String) -> Result<Chat> {
        // One that is open is in memory already.
        if let Some(session) = self.opened(&chat) {
            return Ok(describe(&session, self.inner.is_held(&session)));
        }
        self.on_disk(move |inner| {
            let session = inner.session(&chat)?;
            Ok(describe(&session, inner.is_held(&session)))
        })
        .await
    }

    pub async fn rename_chat(&self, chat: String, title: String) -> Result<()> {
        self.on_disk(move |inner| {
            let session = inner.session(&chat)?;
            lock(&session.state.record).title = crate::tools::clip(&crate::tools::visible(&title), 120);
            session.state.emit(ChatEvent::Changed);
            session.state.save_now();
            Ok(())
        })
        .await
    }

    /// Stops the chat and removes its messages, summary and copies of files, also inside OpenCode.
    pub async fn delete_chat(&self, chat: String) -> Result<()> {
        let inner = self.inner.clone();
        self.on_core(async move {
            inner.delete(&chat).await?;
            inner.remove_leftovers_now().await;
            Ok(())
        })
        .await
    }

    pub async fn delete_all_chats(&self) -> Result<()> {
        let inner = self.inner.clone();
        self.on_core(async move {
            let open: Vec<String> = lock(&inner.sessions).keys().cloned().collect();
            let saved = inner.shared.store.list().into_iter().map(|c| c.id);
            for chat in open.into_iter().chain(saved).collect::<std::collections::BTreeSet<_>>() {
                inner.delete(&chat).await?;
            }
            inner.remove_leftovers_now().await;
            Ok(())
        })
        .await
    }

    /// Makes a copy of a file for a chat. Send it with the returned value.
    pub async fn attach(&self, chat: String, attachment: NewAttachment) -> Result<Attachment> {
        self.on_disk(move |inner| {
            inner.session(&chat)?;
            let too_large = |name: &str| Problem::new(ProblemKind::Other, format!("{name} is larger than 20 MB."));
            let id = random_id(16);
            Ok(match attachment {
                NewAttachment::FileAt { path, mime } => {
                    let path = PathBuf::from(path);
                    let name = path.file_name().and_then(|n| n.to_str()).unwrap_or("file").to_owned();
                    let size = std::fs::metadata(&path)?.len();
                    if size > MAX_FILE {
                        return Err(too_large(&name).into());
                    }
                    inner.shared.store.attach(&chat, &id, &path)?;
                    Attachment { id, name, mime, size }
                }
                NewAttachment::Data { name, mime, data } => {
                    if data.len() as u64 > MAX_FILE {
                        return Err(too_large(&name).into());
                    }
                    inner.shared.store.attach_data(&chat, &id, &data)?;
                    Attachment { id, name, mime, size: data.len() as u64 }
                }
            })
        })
        .await
    }

    /// Where the chat's copy of a file is, for a preview.
    pub fn attachment_path(&self, chat: String, attachment: String) -> Option<String> {
        self.inner.shared.store.attachment(&chat, &attachment).ok()?.to_str().map(str::to_owned)
    }

    /// Lets the chat read these tabs. Their sites become part of the task.
    pub async fn share_tabs(&self, chat: String, tabs: Vec<TabFacts>) -> Result<()> {
        self.on_disk(move |inner| {
            let session = inner.session(&chat)?;
            share(&session.state, &tabs);
            session.state.emit(ChatEvent::Changed);
            session.state.save_now();
            Ok(())
        })
        .await
    }

    /// For a tab the person took out of the chat, and for every tab that was closed.
    pub async fn unshare_tab(&self, chat: String, tab: String) -> Result<()> {
        self.on_disk(move |inner| {
            let session = inner.session(&chat)?;
            {
                let mut gate = lock(&session.state.gate);
                gate.memory.shared_tabs.remove(&tab);
                gate.memory.own_tabs.remove(&tab);
            }
            session.state.emit(ChatEvent::Changed);
            session.state.save_now();
            Ok(())
        })
        .await
    }

    /// Sends a message. While the AI works, `delivery` says whether it joins at the next step or waits.
    /// `tabs` are shared when the AI gets the message, and not before.
    /// With `skill` it follows that skill, and cannot leave its sites until it is done, also when it is tried again.
    pub async fn send(
        &self,
        chat: String,
        text: String,
        attachments: Vec<Attachment>,
        skill: Option<String>,
        tabs: Vec<TabFacts>,
        delivery: Delivery,
    ) -> Result<()> {
        self.send_skill(chat, text, attachments, skill, vec![], tabs, delivery).await
    }

    /// The same for a skill that uses connectors, or tools the person chose. `ways` is all it may use: the chat's other
    /// connectors are out of its reach, and so is every other site.
    #[expect(clippy::too_many_arguments, reason = "the app names each of them")]
    pub async fn send_skill(
        &self,
        chat: String,
        text: String,
        attachments: Vec<Attachment>,
        skill: Option<String>,
        ways: Vec<SkillWay>,
        tabs: Vec<TabFacts>,
        delivery: Delivery,
    ) -> Result<()> {
        let inner = self.inner.clone();
        self.on_core(async move {
            let skill = skill.map(|id| inner.skill(&id)).transpose()?;
            let mut only_sites = skill.as_ref().map(|s| s.skill.sites.clone()).unwrap_or_default();
            if skill.is_some() && !ways.is_empty() {
                only_sites.clear();
                for way in &ways {
                    let known = way.connector.as_ref().map(|id| inner.connector(id)).transpose()?;
                    if known.is_some() != (way.kind == SkillWayKind::Connector) {
                        return Err(other(say!("A way of this skill does not fit.")));
                    }
                    if way.kind != SkillWayKind::Missing {
                        only_sites.extend(way.sites.iter().filter_map(|s| crate::routines::site_name(s)));
                    }
                }
                if ways.iter().all(|w| w.kind == SkillWayKind::Missing) {
                    // Without any, nothing would hold it anywhere.
                    return Err(other(say!("This skill has none of its services here.")));
                }
                // From here on the person sees them in this chat, and in no other.
                let session = inner.session(&chat)?;
                let mut record = lock(&session.state.record);
                for id in ways.iter().filter_map(|w| w.connector.clone()) {
                    if !record.connectors.contains(&id) {
                        record.connectors.push(id);
                    }
                }
            }
            let new = Outgoing {
                text,
                attachments,
                only_sites,
                skill: skill.map(|s| MessageSkill { id: s.id, title: s.skill.title, ways }),
                tabs,
                ..Default::default()
            };
            inner.send(&chat, new, delivery)
        })
        .await
    }

    /// The person chose something in a card of this chat. It is a message like any other, but it opens nothing: what the
    /// last task had to keep to still holds, and a site named in it is not one the person brought in.
    pub async fn choose_in_card(&self, chat: String, card: String, answer: String) -> Result<()> {
        let inner = self.inner.clone();
        self.on_core(async move {
            let session = inner.session(&chat)?;
            let is_offered = {
                let record = lock(&session.state.record);
                let mut parts = record.messages.iter().flat_map(|m| &m.parts);
                parts.any(|p| matches!(p, MessagePart::Card { card: c } if c.id == card && c.offers(&answer)))
            };
            if !is_offered {
                return Err(other(say!("This card does not offer that.")));
            }
            inner.answer_card(&chat, &session, card, answer)
        })
        .await
    }

    /// The person pressed a button of a card that was put together. `changes` is what they saw of it.
    /// Returns the words of the message.
    pub async fn press_in_card(&self, chat: String, card: String, button: u32, changes: u32, inputs: Vec<MadeInput>) -> Result<String> {
        let inner = self.inner.clone();
        self.on_core(async move {
            inner.must_be_on()?;
            let session = inner.session(&chat)?;
            // Nothing changes it between the look and the answer.
            let mut surfaces = lock(&session.state.surfaces);
            let (words, now) = {
                let mut record = lock(&session.state.record);
                let mut parts = record.messages.iter_mut().flat_map(|m| &mut m.parts);
                let made = parts.find_map(|p| {
                    if let MessagePart::Made { card: c } = p
                        && c.id == card
                    {
                        Some(c)
                    } else {
                        None
                    }
                });
                let made = made.ok_or_else(|| other(say!("This card is over.")))?;
                let (words, event) = made.press(button, changes, &inputs).map_err(other)?;
                made.answer = Some(event);
                (words, made.clone())
            };
            surfaces.close(&card);
            drop(surfaces);
            session.state.emit(ChatEvent::CardChanged { card: now });
            inner.answer_card(&chat, &session, card, words.clone())?;
            Ok(words)
        })
        .await
    }

    /// Goes on after a stop, a step limit or a broken answer.
    pub async fn go_on(&self, chat: String) -> Result<()> {
        let inner = self.inner.clone();
        self.on_core(async move {
            // What the last task had to keep to still holds.
            let session = inner.session(&chat)?;
            if inner.is_outside(&session) {
                inner.let_go_on(&session);
                return Ok(());
            }
            let last = lock(&session.state.record).messages.iter().rfind(|m| m.author == Author::Person).map(|m| (m.only_sites.clone(), m.skill.clone()));
            let (only_sites, skill) = last.unwrap_or_default();
            inner.send(&chat, Outgoing { text: say!("Go on where you stopped."), only_sites, skill, ..Default::default() }, Delivery::WhenDone)
        })
        .await
    }

    /// Replaces the last message of the person and answers it anew.
    pub async fn edit_last(&self, chat: String, text: String) -> Result<()> {
        let inner = self.inner.clone();
        self.on_core(async move { inner.again(&chat, Some(text), None).await }).await
    }

    /// Answers the last message again, with another AI if one is given.
    pub async fn try_again(&self, chat: String, ai: Option<AiChoice>) -> Result<()> {
        let inner = self.inner.clone();
        self.on_core(async move { inner.again(&chat, None, ai).await }).await
    }

    /// Stops the task. It always works, because an AI app is ended when it does not listen.
    pub fn stop(&self, chat: String) {
        if let Some(session) = self.opened(&chat) {
            self.inner.hold(&session);
            self.inner.stop(&session);
        }
    }

    /// The person clicked or typed in the AI's page.
    pub fn pause(&self, chat: String) {
        if let Some(session) = self.opened(&chat) {
            session.state.paused.send_replace(true);
            session.state.status(Status::Paused);
        }
    }

    /// "Let AI continue"
    pub fn unpause(&self, chat: String) {
        if let Some(session) = self.opened(&chat) {
            session.state.unpause();
            session.state.status(Status::Thinking);
        }
    }

    /// The person clicked or typed in one of several pages. AI goes on with the others.
    pub fn pause_page(&self, chat: String, tab: String) {
        if let Some(session) = self.opened(&chat) {
            session.state.hold_page(&tab, true);
        }
    }

    pub fn unpause_page(&self, chat: String, tab: String) {
        if let Some(session) = self.opened(&chat) {
            session.state.hold_page(&tab, false);
        }
    }

    /// Answers a card. False when it is no longer open.
    pub fn answer(&self, chat: String, question: String, choice: Choice) -> bool {
        self.answered(&chat, |state| state.answer(&question, choice))
    }

    /// The person's own words for a question of the AI.
    pub fn answer_in_words(&self, chat: String, question: String, words: String) -> bool {
        self.answered(&chat, |state| state.answer_in_words(&question, words))
    }

    /// Ends a card on which the person had something to do. `note` says how it went and may go to the AI, so nothing
    /// private belongs in it.
    pub fn turn_done(&self, chat: String, question: String, done: bool, note: Option<String>) -> bool {
        self.answered(&chat, |state| state.turn_done(&question, done, note))
    }

    // The AI and the permission of a chat

    /// Changes the AI from the next answer on.
    pub async fn set_ai(&self, chat: String, ai: AiChoice) -> Result<()> {
        self.on_disk(move |inner| {
            let session = inner.session(&chat)?;
            inner.change_ai(&session, ai);
            session.state.save_now();
            Ok(())
        })
        .await
    }

    /// True when the earlier messages stayed on this computer or network and would now go online. The app
    /// says so before it changes the AI.
    pub async fn sends_chat_online(&self, chat: String, ai: AiChoice) -> Result<bool> {
        self.on_disk(move |inner| {
            let session = inner.session(&chat)?;
            let record = lock(&session.state.record);
            let local = |ai: &AiChoice| inner.shared.common.is_local(ai);
            Ok(!record.messages.is_empty() && !local(&ai) && record.messages.iter().filter_map(|m| m.ai.as_ref()).all(local))
        })
        .await
    }

    /// Stricter works at once, looser from the next step on. Also ends Full access.
    pub async fn set_mode(&self, chat: String, mode: Mode) -> Result<()> {
        self.on_disk(move |inner| {
            let session = inner.session(&chat)?;
            lock(&session.state.gate).choose(mode);
            lock(&session.state.record).mode = mode;
            session.state.emit(ChatEvent::Changed);
            session.state.save_now();
            Ok(())
        })
        .await
    }

    /// Full access for the task under way or the next one, after the person confirmed these sites. It ends
    /// with the task, with Stop, or after an hour.
    pub async fn give_full_access(&self, chat: String, sites: Vec<String>) -> Result<()> {
        self.on_disk(move |inner| {
            let session = inner.session(&chat)?;
            let sites: Vec<String> = sites.iter().filter_map(|s| site::web_address(s).ok().map(|u| site::site_of(&u))).collect();
            let until = now() + FULL_ACCESS_SECONDS;
            if lock(&session.state.gate).is_routine() {
                return Err(other(say!("A routine never gets Full access.")));
            }
            if !lock(&session.state.gate).grant_full_access(sites.clone(), now()) {
                return Err(Problem::new(ProblemKind::Other, say!("Choose at least one website for Full access.")).into());
            }
            session.state.add_part(MessagePart::Notice { notice: Notice::FullAccess { sites, until } });
            session.state.emit(ChatEvent::Changed);
            let state = Arc::downgrade(&session.state);
            inner.handle.spawn(async move {
                tokio::time::sleep(Duration::from_secs(FULL_ACCESS_SECONDS)).await;
                if let Some(state) = state.upgrade() {
                    state.emit(ChatEvent::Changed);
                }
            });
            Ok(())
        })
        .await
    }

    pub async fn end_full_access(&self, chat: String) -> Result<()> {
        self.on_disk(move |inner| {
            let session = inner.session(&chat)?;
            lock(&session.state.gate).end_full_access();
            session.state.emit(ChatEvent::Changed);
            Ok(())
        })
        .await
    }

    /// The app asks this before a page that the AI works in goes to another address, saves a file or wants
    /// something else, and holds the page until the answer. It may show a card.
    pub async fn page_may(&self, chat: String, tab: TabFacts, event: PageEvent) -> bool {
        let Some(session) = self.opened(&chat) else { return false };
        self.on_core(async move { Ok(session.state.page_event(tab, event).await) }).await.unwrap_or(false)
    }

    /// The app asks this before each step of a macro that a chat runs. It may show a card.
    /// - Returns: Why the step may not be done, or none when it may.
    pub async fn macro_step_may(&self, chat: String, action: BrowserAction, facts: Facts) -> Option<String> {
        let Some(session) = self.opened(&chat) else { return Some("The chat is closed.".into()) };
        self.on_core(async move { Ok(session.state.macro_step(action, facts).await) }).await.unwrap_or_else(|_| Some("The chat is closed.".into()))
    }

    // What the AI did

    /// Every action of a chat, oldest first.
    pub async fn activity(&self, chat: String) -> Result<Vec<Step>> {
        self.on_disk(move |inner| Ok(steps(&inner.session(&chat)?.state))).await
    }

    pub async fn undo(&self, chat: String, step: String) -> Result<()> {
        let inner = self.inner.clone();
        self.on_core(async move {
            let session = inner.session(&chat)?;
            session.state.undo(&step).await.map_err(|e| Problem::new(ProblemKind::Other, e.to_string()).into())
        })
        .await
    }

    /// Takes back everything that can be, newest first. Returns how many steps were undone.
    pub async fn undo_all(&self, chat: String) -> Result<u32> {
        let inner = self.inner.clone();
        self.on_core(async move {
            let session = inner.session(&chat)?;
            let mut count = 0;
            for step in steps(&session.state).iter().rev().filter(|s| s.can_undo) {
                count += u32::from(session.state.undo(&step.id).await.is_ok());
            }
            Ok(count)
        })
        .await
    }

    // Connectors

    /// Understands what the person typed or pasted: an address, a command, or the text guides give for other
    /// apps. Starts nothing.
    pub fn read_connector(&self, text: String) -> Result<Vec<NewConnector>> {
        connectors::read(&text).map_err(other)
    }

    /// Saves a connector. Nothing is started yet, and no chat uses it.
    pub async fn add_connector(&self, new: NewConnector) -> Result<Connector> {
        self.on_disk(move |inner| {
            let taken: Vec<String> = lock(&inner.shared.settings).connectors.iter().map(|c| c.name.clone()).collect();
            let (connector, secrets) = connectors::split(new, random_id(12), &taken).map_err(other)?;
            if secrets != Default::default()
                && !inner.house.keys.write(connectors::key_name(&connector.id), serde_json::to_string(&secrets).unwrap_or_default())
            {
                return Err(EngineError::CouldNotSave { reason: say!("The key could not be kept safely.") });
            }
            inner.shared.change_settings(|s| s.connectors.push(connector.clone()));
            Ok(connector)
        })
        .await
    }

    pub async fn connectors(&self) -> Result<Vec<Connector>> {
        self.on_disk(|inner| Ok(lock(&inner.shared.settings).connectors.clone())).await
    }

    /// The Test button: connects anew and shows the tools. From then on these are the tools the person knows.
    pub async fn look_at_connector(&self, id: String) -> Result<ConnectorReport> {
        let inner = self.inner.clone();
        self.on_core(async move {
            inner.connectors_must_be_on()?;
            let connector = inner.connector(&id)?;
            let looked = inner.shared.connectors.tools(&connector, true).await;
            let trouble = looked.as_ref().err().cloned();
            let changed = inner.shared.change_settings(|s| {
                let saved = s.connectors.iter_mut().find(|c| c.id == id)?;
                if let Ok(tools) = looked {
                    (saved.tools, saved.looked_at) = (tools, Some(now()));
                }
                Some(saved.clone())
            });
            let needs_sign_in = trouble.as_ref().is_some_and(|t| t.needs_sign_in);
            Ok(ConnectorReport { connector: changed.ok_or_else(gone)?, problem: trouble.map(|t| t.text), needs_sign_in })
        })
        .await
    }

    /// What waits for the person at GitHub. Nil when it is not connected. Not for an AI: the card beside the pinned site
    /// asks, and nobody else.
    pub async fn glance_at_git_hub(&self) -> Result<Option<GitHubGlance>> {
        let inner = self.inner.clone();
        self.on_core(async move {
            inner.connectors_must_be_on()?;
            let found = lock(&inner.shared.settings).connectors.iter().find(|c| glance::is_github(c)).cloned();
            let Some(connector) = found else { return Ok(None) };
            glance::look(&inner.shared.connectors, &connector).await.map(Some).map_err(|trouble| other(trouble.text))
        })
        .await
    }

    /// The picture a connector that was just looked at names for itself, as it came. Nil when it has none.
    pub async fn connector_icon(&self, id: String) -> Result<Option<Vec<u8>>> {
        let inner = self.inner.clone();
        self.on_core(async move {
            inner.connectors_must_be_on()?;
            Ok(inner.shared.connectors.icon(&inner.connector(&id)?.id).await)
        })
        .await
    }

    /// Forgets the sign-in on this Mac. The connector stays, and the person can sign in again.
    pub async fn sign_out_of_connector(&self, id: String) -> Result<()> {
        let inner = self.inner.clone();
        self.on_core(async move {
            let connector = inner.connector(&id)?;
            inner.shared.connectors.sign_out(&connector.id).await;
            inner.shared.change_settings(|s| {
                s.connectors.iter_mut().filter(|c| c.id == id).for_each(|c| (c.signed_in, c.looked_at, c.account) = (false, None, String::new()));
            });
            Ok(())
        })
        .await
    }

    /// Whether a new chat may use it from the beginning.
    pub async fn set_connector_in_new_chats(&self, id: String, on: bool) -> Result<()> {
        self.on_disk(move |inner| {
            inner.shared.change_settings(|s| s.connectors.iter_mut().filter(|c| c.id == id).for_each(|c| c.in_new_chats = on));
            Ok(())
        })
        .await
    }

    /// Also ends its connection and removes its keys. Chats that used it go on without it.
    pub async fn remove_connector(&self, id: String) -> Result<()> {
        let inner = self.inner.clone();
        self.on_core(async move {
            inner.shared.change_settings(|s| s.connectors.retain(|c| c.id != id));
            if let Some((stop, _)) = lock(&inner.sign_ins).remove(&id) {
                stop.stop();
            }
            inner.shared.connectors.close(Some(&id)).await;
            let _ = inner
                .handle
                .spawn_blocking({
                    let inner = inner.clone();
                    move || inner.shared.connectors.forget(&id)
                })
                .await;
            Ok(())
        })
        .await
    }

    /// The connectors a chat may use, from its next message on. None is chosen by itself.
    pub async fn set_connectors(&self, chat: String, ids: Vec<String>) -> Result<()> {
        self.on_disk(move |inner| {
            let session = inner.session(&chat)?;
            let known: Vec<String> = lock(&inner.shared.settings).connectors.iter().map(|c| c.id.clone()).collect();
            lock(&session.state.record).connectors = ids.into_iter().filter(|id| known.contains(id)).collect();
            session.state.emit(ChatEvent::Changed);
            session.state.save_now();
            Ok(())
        })
        .await
    }

    /// Starts signing in. The app opens the returned address in a tab, and then waits with
    /// `finish_connector_sign_in`.
    pub async fn begin_connector_sign_in(&self, id: String) -> Result<String> {
        let inner = self.inner.clone();
        self.on_core(async move {
            inner.connectors_must_be_on()?;
            let connector = inner.connector(&id)?;
            // One that was left open gives its place free.
            if let Some((stop, _)) = lock(&inner.sign_ins).remove(&id) {
                stop.stop();
            }
            let waiting = inner.shared.connectors.begin_sign_in(&connector).await.map_err(sign_in_problem)?;
            let url = waiting.url.clone();
            lock(&inner.sign_ins).insert(id, (Stop::default(), Some(waiting)));
            Ok(url)
        })
        .await
    }

    pub async fn finish_connector_sign_in(&self, id: String) -> Result<()> {
        let inner = self.inner.clone();
        self.on_core(async move {
            let connector = inner.connector(&id)?;
            let (stop, waiting) = {
                let mut all = lock(&inner.sign_ins);
                let (stop, waiting) = all.get_mut(&id).ok_or_else(|| other(say!("The sign-in was not started.")))?;
                (stop.clone(), waiting.take().ok_or(EngineError::Busy)?)
            };
            let done = tokio::select! {
                _ = stop.stopped() => return Err(other(say!("The sign-in was cancelled."))),
                done = inner.shared.connectors.finish_sign_in(&connector, waiting) => done,
            };
            lock(&inner.sign_ins).remove(&id);
            let account = done.map_err(sign_in_problem)?;
            inner.shared.change_settings(|s| {
                s.connectors.iter_mut().filter(|c| c.id == id).for_each(|c| (c.signed_in, c.account) = (true, account.clone()));
            });
            Ok(())
        })
        .await
    }

    pub fn cancel_connector_sign_in(&self, id: String) {
        if let Some((stop, _)) = lock(&self.inner.sign_ins).remove(&id) {
            stop.stop();
        }
    }

    /// For services that do not give out a name by themselves. They ask for the address to come back to.
    pub async fn set_connector_app(&self, id: String, client_id: String, secret: Option<String>) -> Result<()> {
        let inner = self.inner.clone();
        self.on_core(async move {
            inner.connector(&id)?;
            let hub = &inner.shared.connectors;
            let mut secrets = hub.secrets(&id).await;
            let secret = secret.map(|s| s.trim().to_owned()).filter(|s| !s.is_empty());
            secrets.app = Some(client_id.trim().to_owned()).filter(|i| !i.is_empty()).map(|id| oauth::App { id, secret });
            if hub.keep(&id, &secrets).await { Ok(()) } else { Err(EngineError::CouldNotSave { reason: say!("The key could not be kept safely.") }) }
        })
        .await
    }

    pub fn connector_return_address(&self) -> String {
        format!("http://127.0.0.1:{}/callback", oauth::FIXED_PORT)
    }

    /// Ends this profile alone: stops every task, ends every AI app and saves. `Core::shut_down` ends all.
    pub async fn shut_down(&self) {
        let inner = self.inner.clone();
        let _ = self
            .on_core(async move {
                inner.end().await;
                Ok(())
            })
            .await;
    }

    // What the person allowed for good

    pub async fn rules(&self) -> Result<ProfileRules> {
        let rules = lock(&self.inner.shared.settings).rules.clone();
        Ok(ProfileRules { always_allowed_sites: rules.always_sites.into_iter().collect(), history_allowed: rules.history_allowed })
    }

    /// Something can only be taken away here. Adding it happens on a card.
    pub async fn change_rules(&self, new: ProfileRules) -> Result<()> {
        self.on_disk(move |inner| {
            inner.shared.change_settings(|s| {
                s.rules.always_sites.retain(|site| new.always_allowed_sites.contains(site));
                s.rules.history_allowed &= new.history_allowed;
            });
            Ok(())
        })
        .await
    }
}

fn sign_in_problem(text: String) -> EngineError {
    let kind = if text == crate::connectors::oauth::needs_app() { ProblemKind::NeedsClientId } else { ProblemKind::Other };
    Problem::new(kind, text).into()
}

fn other(text: impl Into<String>) -> EngineError {
    Problem::new(ProblemKind::Other, text).into()
}

fn gone() -> EngineError {
    other(say!("This app was removed."))
}

fn steps(state: &ChatState) -> Vec<Step> {
    let record = lock(&state.record);
    record.messages.iter().flat_map(|m| &m.parts).filter_map(|p| if let MessagePart::Step { step } = p { Some(step.clone()) } else { None }).collect()
}

fn describe(session: &Session, is_held: bool) -> Chat {
    let state = &session.state;
    let working = lock(&state.running).is_some();
    let question = state.question();
    let gate = lock(&state.gate).clone();
    let record = lock(&state.record).clone();
    Chat {
        id: record.id,
        title: record.title,
        created_at: record.created_at,
        updated_at: record.updated_at,
        ai: record.ai,
        mode: gate.mode,
        full_access: gate.full_access(now()).map(|f| FullAccessInfo { sites: f.sites.iter().cloned().collect(), until: f.until }),
        shared_tabs: gate.memory.shared_tabs.iter().cloned().collect(),
        ai_tabs: gate.memory.own_tabs.iter().cloned().collect(),
        messages: record.messages,
        question,
        questions_waiting: state.questions_waiting(),
        working,
        paused: *state.paused.borrow(),
        waiting: record.waiting,
        waiting_paused: state.waiting_paused.load(Ordering::SeqCst),
        waiting_problem: lock(&state.waiting_problem).clone(),
        connectors: record.connectors,
        routine: record.routine.map(|r| r.id),
        outside: record.outside,
        is_held,
    }
}

fn share(state: &ChatState, tabs: &[TabFacts]) {
    let mut gate = lock(&state.gate);
    let mut numbers = lock(&state.numbers);
    for tab in tabs {
        gate.memory.shared_tabs.insert(tab.id.clone());
        gate.memory.person_sites.extend(site::site_of_text(&tab.url));
        numbers.tab_number(&tab.id);
    }
    if let Some(first) = tabs.first() {
        numbers.current = Some(first.id.clone());
    }
}

/// What the AI may know and use from this message on.
fn comes_with(state: &ChatState, text: &str, attachments: &[Attachment], tabs: &[TabFacts]) {
    {
        let mut gate = lock(&state.gate);
        gate.memory.person_sites.extend(site::sites_in(text));
        if !attachments.is_empty() {
            gate.has_attachment();
        }
    }
    share(state, tabs);
}

fn read_files(store: &Store, chat: &str, attachments: &[Attachment]) -> std::result::Result<Vec<File>, Problem> {
    let read = |file: &Attachment| {
        let path = store.attachment(chat, &file.id).map_err(|_| Problem::new(ProblemKind::Other, say!("The file is gone.")))?;
        let data = std::fs::read(path).map_err(|_| Problem::new(ProblemKind::Other, format!("{} could not be read.", file.name)))?;
        Ok(File { name: file.name.clone(), mime: file.mime.clone(), data })
    };
    attachments.iter().map(read).collect()
}

fn message(author: Author, text: Option<String>, attachments: Vec<Attachment>, ai: Option<AiChoice>) -> Message {
    let parts = text.into_iter().map(|text| MessagePart::Text { text }).collect();
    Message { id: random_id(16), author, parts, attachments, at: now(), ai, ending: None, only_sites: vec![], skill: None, unread: false, card: None }
}

impl Inner {
    /// An engine that has ended starts nothing either.
    fn must_be_on(&self) -> Result<()> {
        let has_ended = self.shared.routines.quitting.load(Ordering::SeqCst);
        if self.shared.common.settings().ai_on && !has_ended { Ok(()) } else { Err(EngineError::AiIsOff) }
    }

    fn connectors_must_be_on(&self) -> Result<()> {
        self.must_be_on()?;
        if self.shared.common.settings().connectors_on { Ok(()) } else { Err(other(say!("Apps are turned off in Settings."))) }
    }

    fn connector(&self, id: &str) -> Result<Connector> {
        lock(&self.shared.settings).connectors.iter().find(|c| c.id == id).cloned().ok_or_else(gone)
    }

    fn add(&self, record: Record) -> Arc<Session> {
        let mut sessions = lock(&self.sessions);
        sessions
            .entry(record.id.clone())
            .or_insert_with(|| {
                Arc::new(Session {
                    state: ChatState::new(self.shared.clone(), record),
                    backend: Default::default(),
                    answers: AtomicU64::new(0),
                    ended: Notify::new(),
                })
            })
            .clone()
    }

    fn session(&self, chat: &str) -> Result<Arc<Session>> {
        if let Some(session) = lock(&self.sessions).get(chat) {
            return Ok(session.clone());
        }
        let mut record = self.shared.store.load(chat).map_err(|_| EngineError::NoSuchChat)?;
        // An answer that was cut off when Selancar ended.
        for message in &mut record.messages {
            message.unread = false;
            if message.author == Author::Ai && message.ending.is_none() {
                message.ending = Some(Ending::Stopped);
            }
            for part in &mut message.parts {
                if let MessagePart::Step { step } = part
                    && matches!(step.state, StepState::Running | StepState::WaitingForPerson)
                {
                    step.state = StepState::Failed { reason: say!("Selancar was closed.") };
                }
            }
        }
        Ok(self.add(record))
    }

    fn change_ai(&self, session: &Session, ai: AiChoice) {
        let from = std::mem::replace(&mut lock(&session.state.record).ai, ai.clone());
        if from != ai {
            // Picking the model that answered already changes nothing.
            let (from, to) = (self.house.known(&from).0, self.house.known(&ai).0);
            if (from.kind, &from.connection, &from.model) != (to.kind, &to.connection, &to.model) {
                session.state.add_part(MessagePart::Notice { notice: Notice::AiChanged { from, to } });
            }
            session.state.emit(ChatEvent::Changed);
        }
    }

    /// The answer keeps the name of the model that gives it. A choice nobody made stays one, so it follows the default.
    fn answers_with(&self, session: &Session, chosen: &AiChoice, real: &AiChoice, is_gone: bool) {
        let mut record = lock(&session.state.record);
        if let Some(answer) = record.messages.iter_mut().rev().find(|m| m.author == Author::Ai) {
            answer.ai = Some(real.clone());
        }
        if !is_gone {
            return;
        }
        if record.ai == *chosen {
            record.ai = AiChoice { model: None, effort: real.effort.clone(), ..chosen.clone() };
        }
        drop(record);
        session.state.add_part(MessagePart::Notice { notice: Notice::ModelGone { ai: chosen.clone(), now: real.clone() } });
        session.state.emit(ChatEvent::Changed);
    }

    fn send(&self, chat: &str, new: Outgoing, delivery: Delivery) -> Result<()> {
        self.must_be_on()?;
        let session = self.session(chat)?;
        self.must_be_ours(&session)?;
        if new.text.trim().is_empty() && new.attachments.is_empty() && new.skill.is_none() {
            return Ok(());
        }
        // The files must be this chat's own copies, not a path somebody thought up.
        for file in &new.attachments {
            if !self.shared.store.attachment(chat, &file.id).is_ok_and(|p| p.is_file()) {
                return Err(Problem::new(ProblemKind::Other, format!("{} is no longer there. Add it again.", file.name)).into());
            }
        }
        let Err(new) = self.give(&session, new, delivery)? else { return Ok(()) };
        self.start(&session, new, None)
    }

    /// Adds the two messages and lets the AI answer. `extra` is for the AI alone, such as what changed on a page.
    fn start(&self, session: &Arc<Session>, new: Outgoing, extra: Option<String>) -> Result<()> {
        let state = &session.state;
        // Read now and not when it was sent, so it is what the person sees on the Skills page.
        let words = new.skill.as_ref().map(|s| self.skill(&s.id)).transpose()?.map(|s| crate::skills::for_ai(&s, new.skill.as_ref().map_or(&[], |m| &m.ways)));
        let extra = [words, extra].into_iter().flatten().reduce(|all, more| format!("{all}\n\n{more}"));
        let (steer, steered) = mpsc::unbounded_channel();
        let stop = Stop::default();
        let Outgoing { text, attachments, only_sites, skill, tabs, ai, mode, card } = new;
        let mut question = message(Author::Person, Some(text.clone()), attachments.clone(), None);
        (question.only_sites, question.skill, question.card) = (only_sites.clone(), skill.clone(), card.clone());
        let (answer, chosen);
        {
            let mut running = lock(&state.running);
            if running.is_some() {
                return Err(EngineError::Busy);
            }
            // Words of a card are not the person's, so a site named there is not one the person brought in.
            comes_with(state, if card.is_none() { &text } else { "" }, &attachments, &tabs);
            let mut record = lock(&state.record);
            chosen = ai.unwrap_or_else(|| record.ai.clone());
            state.takes_files.store(chosen.kind != AiKind::Api, Ordering::SeqCst);
            answer = message(Author::Ai, None, vec![], Some(chosen.clone()));
            if record.title.is_empty() {
                let first = text.lines().find(|l| !l.trim().is_empty()).map(str::to_owned);
                let first = first.or(skill.as_ref().map(|s| s.title.clone())).or(attachments.first().map(|a| a.name.clone())).unwrap_or_default();
                record.title = crate::tools::clip(&crate::tools::visible(&first), 60);
            }
            record.updated_at = now();
            record.messages.extend([question.clone(), answer.clone()]);
            {
                let mut gate = lock(&state.gate);
                gate.stay_on(only_sites, skill.as_ref().map(MessageSkill::connectors).unwrap_or_default());
                gate.memory.used_skill |= skill.is_some();
                if let Some(mode) = mode {
                    gate.keep_to(mode);
                }
            }
            *running = Some(Running { stop: stop.clone(), message: answer.id.clone(), steer, open: vec![] });
        }
        state.count_anew();
        state.unpause();
        state.emit(ChatEvent::MessageAdded { message: question });
        state.emit(ChatEvent::MessageAdded { message: answer });
        state.status(Status::Thinking);
        state.save();

        let (inner, session) = (self.me.upgrade().ok_or(EngineError::AiIsOff)?, session.clone());
        let work = Work { chat: state.clone(), stop, steer: steered };
        let text = match &card {
            Some(id) => {
                let record = lock(&state.record);
                let made = crate::a2ui::find(record.messages.iter().flat_map(|m| &m.parts), id);
                made.map_or_else(|| crate::cards::told(&text), |c| crate::a2ui::told(c, &text))
            }
            None => text,
        };
        let text = extra.map(|extra| format!("{text}\n\n{extra}")).unwrap_or(text);
        self.handle.spawn(async move {
            let kept = session.clone();
            let task = tokio::spawn({
                let inner = inner.clone();
                async move { inner.answer(&session, text, attachments, chosen, work).await }
            });
            // Even a bug in the core must not leave a chat that works forever.
            let ending = task
                .await
                .unwrap_or_else(|_| Ending::Failed { problem: Problem::new(ProblemKind::Other, say!("Something went wrong inside Selancar's AI part.")) });
            inner.finish(&kept, ending);
        });
        Ok(())
    }

    async fn answer(&self, session: &Session, text: String, attachments: Vec<Attachment>, chosen: AiChoice, mut work: Work) -> Ending {
        match self.try_answer(session, text, attachments, chosen, &mut work).await {
            _ if work.stop.is_stopped() => Ending::Stopped,
            Ok(ending) => ending,
            Err(problem) => Ending::Failed { problem },
        }
    }

    async fn try_answer(
        &self,
        session: &Session,
        text: String,
        attachments: Vec<Attachment>,
        chosen: AiChoice,
        work: &mut Work,
    ) -> std::result::Result<Ending, Problem> {
        let stop = work.stop.clone();
        let (ai, is_gone) = tokio::select! {
            _ = stop.stopped() => return Ok(Ending::Stopped),
            real = self.house.real(&chosen) => real,
        };
        self.answers_with(session, &chosen, &ai, is_gone);
        let connectors: Vec<String> = session.state.connectors().into_iter().map(|c| c.name).collect();
        let (memory, has_notes) = (session.state.memory_for_ai(), session.state.has_notes());
        let system = {
            let record = lock(&session.state.record);
            routines::system_of(&connectors, &self.shared.common.skills.offered(&self.shared.profile), &memory, has_notes, &record)
        };
        let with = (ai.clone(), system.clone(), self.house.changes(ai.kind));
        let (shared, id) = (self.shared.clone(), session.state.id.clone());
        let files = tokio::task::spawn_blocking(move || read_files(&shared.store, &id, &attachments)).await.expect("reading does not panic")?;
        session.answers.fetch_add(1, Ordering::SeqCst);
        let mut slot = session.backend.lock().await;
        let usable = match slot.as_mut() {
            Some((before, backend)) => *before == with && backend.is_alive(),
            None => false,
        };
        if !usable {
            if let Some((_, mut old)) = slot.take() {
                old.close().await;
            }
            let stop = work.stop.clone();
            let made = tokio::select! {
                _ = stop.stopped() => return Ok(Ending::Stopped),
                made = self.backend(&ai) => made?,
            };
            *slot = Some((with.clone(), made));
        }
        let input = Input { text, files, system, ai };
        let backend = &mut slot.as_mut().expect("just made").1;
        session.state.takes_files.store(backend.takes_files_meanwhile(), Ordering::SeqCst);
        backend.answer(&input, work).await
    }

    /// Makes the connection to an AI. An app is only used after the check of its tools.
    async fn backend(&self, ai: &AiChoice) -> std::result::Result<Box<dyn Backend>, Problem> {
        if ai.kind == AiKind::Api {
            let api = self.shared.common.settings().apis.iter().find(|a| Some(&a.id) == ai.connection.as_ref()).cloned();
            let api = api.ok_or_else(|| Problem::new(ProblemKind::ModelMissing, say!("This connection was removed. Choose another AI.")))?;
            let endpoint = self.house.endpoint(&api).await?;
            let model = agent::known_model(&endpoint, &api.models, ai.model.as_deref()).await?;
            let agent = ApiAgent { endpoint, model, limits: Limits::default() };
            if agent.is_needed() || self.house.only_loop.load(Ordering::Relaxed) {
                return Ok(Box::new(agent));
            }
            let context = agent.context();
            return self.house.own(&agent.endpoint, agent.model, context).await;
        }
        if let Some((endpoint, model)) = self.house.without_its_app(ai).await? {
            return self.house.own(&endpoint, model, 200_000).await;
        }
        let launch = self.house.launch(ai.kind, ai.connection.as_deref()).await?;
        probe::prove(ai.kind, &launch, &self.shared.common.cache_file()).await?;
        Ok(match ai.kind {
            AiKind::ClaudeCode => Box::new(Claude::new(launch)),
            AiKind::Codex => Box::new(Codex::new(launch)),
            AiKind::GrokBuild => Box::new(Grok::new(launch)),
            AiKind::Antigravity => Box::new(Acp::new(launch)),
            AiKind::Muse => Box::new(Muse::new(launch)),
            _ => {
                self.remove_leftovers(&launch).await;
                Box::new(OpenCode::new(launch))
            }
        })
    }

    /// Chats that stayed inside OpenCode because Selancar ended suddenly.
    async fn remove_leftovers(&self, launch: &Launch) {
        let mut stale = self.house.stale.lock().await;
        if stale.is_empty() {
            return;
        }
        let left = apps::opencode::clean_up(&launch.program, &launch.folder, &stale).await;
        let gone: Vec<_> = stale.drain(..).filter(|l| !left.contains(l)).collect();
        self.shared.common.change(|s| s.leftovers.retain(|l| !gone.contains(l)));
        *stale = left;
    }

    /// The same when a chat is deleted, since it may be one of them. OpenCode is only started if there are any.
    async fn remove_leftovers_now(&self) {
        let is_off = self.shared.common.settings().app(AiKind::OpenCode).way == AppWay::Off;
        if is_off || self.must_be_on().is_err() || self.house.stale.lock().await.is_empty() {
            return;
        }
        if let Some(program) = self.house.program(AiKind::OpenCode) {
            self.remove_leftovers(&Launch { program, login: None, key: None, folder: self.shared.common.empty_dir() }).await;
        }
    }

    fn finish(&self, session: &Arc<Session>, ending: Ending) {
        let state = &session.state;
        let id;
        {
            // Held until all is written down, so nobody sees a chat that neither works nor has ended.
            let mut running = lock(&state.running);
            // Sent in the last moment, when the AI had already ended, or never taken because of a stop or an error.
            let unsent = running.as_mut().map(|r| std::mem::take(&mut r.open)).unwrap_or_default();
            state.close_question_of_step();
            state.unpause();
            let had_full_access = {
                let mut gate = lock(&state.gate);
                let had = gate.full_access(now()).is_some();
                gate.end_task();
                had
            };
            let mut record = lock(&state.record);
            let mut last = running.as_ref().map(|r| r.message.clone()).unwrap_or_default();
            if !unsent.is_empty() {
                let messages = unsent.iter().map(|(id, _)| id.clone()).collect();
                last = waiting::take_back(&mut record, unsent, lock(&state.gate).mode);
                state.emit(ChatEvent::TakenBack { messages });
            }
            for message in &mut record.messages {
                message.unread = false;
            }
            record.updated_at = now();
            if let Some(message) = record.messages.iter_mut().find(|m| m.id == last) {
                for part in &mut message.parts {
                    if let MessagePart::Step { step } = part
                        && matches!(step.state, StepState::Running | StepState::WaitingForPerson)
                    {
                        step.state = StepState::Failed { reason: say!("The task ended before this was done.") };
                        step.ended_at = Some(now());
                    }
                }
                if had_full_access {
                    message.parts.push(MessagePart::Notice { notice: Notice::FullAccessEnded });
                    state.emit(ChatEvent::PartAdded { message: last.clone(), part: MessagePart::Notice { notice: Notice::FullAccessEnded } });
                    state.emit(ChatEvent::Changed);
                }
                message.ending = Some(ending.clone());
            }
            id = last;
            *running = None;
        }
        state.emit(ChatEvent::Ended { message: id, ending: ending.clone() });
        state.save();
        session.ended.notify_waiters();

        if ending != Ending::Done {
            self.pause_waiting(session);
        }
        if self.next_waiting(session) {
            return;
        }

        let answers = session.answers.load(Ordering::SeqCst);
        let session = Arc::downgrade(session);
        self.handle.spawn(async move {
            tokio::time::sleep(KEEP_APP).await;
            let Some(session) = session.upgrade() else { return };
            if session.answers.load(Ordering::SeqCst) == answers
                && let Some((_, mut backend)) = session.backend.lock().await.take()
            {
                backend.close().await;
            }
        });
    }

    fn stop(&self, session: &Session) {
        if let Some(running) = lock(&session.state.running).as_ref() {
            running.stop.stop();
        }
        // Whatever waited for the person or for the page goes on, and sees the stop.
        session.state.close_question();
        session.state.unpause();
        if lock(&session.state.running).is_none() {
            self.pause_waiting(session);
        }
    }

    /// Stops the answer and waits until it has ended.
    async fn halt(&self, session: &Session) {
        self.stop(session);
        for _ in 0..500 {
            if lock(&session.state.running).is_none() {
                return;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
    }

    async fn close(&self, session: &Session) {
        self.halt(session).await;
        if let Some((_, mut backend)) = session.backend.lock().await.take() {
            backend.close().await;
        }
    }

    /// Nothing starts any more, and what runs ends. The next start finds out what became of it.
    async fn end(&self) {
        self.shared.routines.quitting.store(true, Ordering::SeqCst);
        for work in lock(&self.shared.routines.macros).values() {
            work.stop.stop();
        }
        self.close_all().await;
        self.shared.routines.wake.notify_one();
    }

    /// Ends an AI that waits for a next message. One that is answering ends as it began.
    async fn end_waiting(&self, kind: AiKind) {
        let sessions: Vec<_> = lock(&self.sessions).values().cloned().collect();
        for session in sessions {
            // Held while it answers.
            let Ok(mut slot) = session.backend.try_lock() else { continue };
            if let Some((_, mut backend)) = slot.take_if(|(with, _)| with.0.kind == kind) {
                backend.close().await;
            }
        }
    }

    async fn close_all(&self) {
        let sessions: Vec<_> = lock(&self.sessions).values().cloned().collect();
        for session in &sessions {
            if let Some(running) = lock(&session.state.running).as_ref() {
                running.stop.stop();
            }
        }
        for session in sessions {
            self.close(&session).await;
            session.state.save_now();
        }
        for (stop, _) in lock(&self.sign_ins).values() {
            stop.stop();
        }
        self.shared.connectors.close(None).await;
    }

    async fn delete(&self, chat: &str) -> Result<()> {
        self.shared.routines.forget_chat(chat);
        let session = lock(&self.sessions).get(chat).cloned();
        let Some(session) = session else { return Ok(self.shared.store.delete(chat)?) };
        lock(&session.state.record).waiting.clear();
        self.close(&session).await;
        session.state.delete_files()?;
        lock(&self.sessions).remove(chat);
        Ok(())
    }

    /// What the last task had to keep to still holds.
    fn answer_card(&self, chat: &str, session: &Session, card: String, text: String) -> Result<()> {
        let last = lock(&session.state.record).messages.iter().rfind(|m| m.author == Author::Person).map(|m| (m.only_sites.clone(), m.skill.clone()));
        let (only_sites, skill) = last.unwrap_or_default();
        self.send(chat, Outgoing { text, card: Some(card), only_sites, skill, ..Default::default() }, Delivery::WhenDone)
    }

    async fn again(&self, chat: &str, text: Option<String>, ai: Option<AiChoice>) -> Result<()> {
        self.must_be_on()?;
        let session = self.session(chat)?;
        self.must_be_ours(&session)?;
        // Before anything leaves the chat.
        let skill = lock(&session.state.record).messages.iter().rfind(|m| m.author == Author::Person).and_then(|m| m.skill.clone());
        if let Some(skill) = &skill {
            self.skill(&skill.id)?;
        }
        // The AI app remembers the old answer, so it starts fresh and reads the chat without it.
        self.close(&session).await;
        let (old_text, attachments, only_sites, card) = {
            let mut record = lock(&session.state.record);
            let at = record.messages.iter().rposition(|m| m.author == Author::Person).ok_or(EngineError::NoSuchChat)?;
            let old = record.messages.split_off(at);
            if record.summary.as_ref().is_some_and(|s| s.covers > at) {
                record.summary = None;
            }
            (old[0].text(), old[0].attachments.clone(), old[0].only_sites.clone(), old[0].card.clone())
        };
        if let Some(ai) = ai {
            self.change_ai(&session, ai);
        }
        session.state.emit(ChatEvent::Changed);
        let text = text.unwrap_or_else(|| old_text.clone());
        // Words the person wrote anew are their own.
        let card = card.filter(|_| text == old_text);
        self.start(&session, Outgoing { text, attachments, only_sites, skill, card, ..Default::default() }, None)
    }

    fn skill(&self, id: &str) -> Result<crate::skills::Skill> {
        self.shared.common.skills.get(id).ok_or_else(|| other(say!("This skill was removed.")))
    }
}
