//! What the app talks to.
//!
//! Every method either only touches memory for a moment or is async and does its work on the core's own
//! threads, so all of them may be called from the main thread.

use crate::actions::*;
use crate::agent::{self, ApiAgent, Limits};
use crate::api::discover::{self, LocalApp, TestReport};
use crate::api::{Endpoint, api_address};
use crate::apps::{self, AppInfo, Launch, claude::Claude, codex::Codex, opencode::OpenCode, probe, process};
use crate::backend::{Backend, File, Input, Work, system};
use crate::broker::*;
use crate::chat::*;
use crate::connectors::{self, Connector, ConnectorReport, Hub, NewConnector, oauth};
use crate::gate::{Choice, FULL_ACCESS_SECONDS, Mode, PageEvent};
use crate::routines::time::{Clock, SystemClock};
use crate::routines::{Pace, Routines};
use crate::site;
use crate::store::*;
use crate::{now, random_id};
use std::collections::{BTreeMap, HashMap};
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, Weak};
use std::time::Duration;
use tokio::sync::{Notify, mpsc};

mod routines;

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
            Self::AiIsOff => write!(f, "AI is turned off."),
            Self::NoSuchChat => write!(f, "This chat no longer exists."),
            Self::Busy => write!(f, "The AI is still working."),
            Self::CouldNotSave { reason } => write!(f, "Could not be saved: {reason}"),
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

/// The choices in Settings that the core keeps.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct AiSettings {
    pub ai_on: bool,
    pub browsing_on: bool,
    pub connectors_on: bool,
    #[uniffi(default = true)]
    pub routines_on: bool,
    pub default_ai: Option<AiChoice>,
    /// Full access is not here, because it can only be given to one task.
    pub default_mode: Mode,
    pub always_allowed_sites: Vec<String>,
    pub history_allowed: bool,
    /// The site of the person's search engine, such as "google.com".
    pub search_site: Option<String>,
}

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

/// An AI that is started, for this choice and these connectors.
type Ready = ((AiChoice, Vec<String>), Box<dyn Backend>);

struct Session {
    state: Arc<ChatState>,
    /// With what it was started: the AI, and the names of the connectors it was told about.
    backend: tokio::sync::Mutex<Option<Ready>>,
    /// Counts answers, so an old timer does not close an app that is used again.
    answers: AtomicU64,
    /// Rings at the end of every answer.
    ended: Notify,
}

#[derive(uniffi::Object)]
pub struct Engine {
    inner: Arc<Inner>,
    _runtime: Runtime,
}

/// The core's threads. Dropping them never waits, because the app may do that on any thread.
struct Runtime(Option<tokio::runtime::Runtime>);

impl Drop for Runtime {
    fn drop(&mut self) {
        if let Some(runtime) = self.0.take() {
            runtime.shutdown_background();
        }
    }
}

struct Inner {
    shared: Arc<Shared>,
    keys: Arc<dyn KeyStorage>,
    sessions: Mutex<HashMap<String, Arc<Session>>>,
    handle: tokio::runtime::Handle,
    me: Weak<Inner>,
    /// Programs the person or a test chose instead of the found ones.
    programs: Mutex<HashMap<AiKind, PathBuf>>,
    /// Sessions in OpenCode from before this start.
    stale: tokio::sync::Mutex<Vec<Leftover>>,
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
        self.inner.handle.spawn(work).await.unwrap_or_else(|_| Err(Problem::new(ProblemKind::Other, "Something went wrong inside Selancar's AI part.").into()))
    }

    /// The same for work that waits for the disk or the Keychain.
    async fn on_disk<T: Send + 'static>(&self, work: impl FnOnce(&Inner) -> Result<T> + Send + 'static) -> Result<T> {
        let inner = self.inner.clone();
        self.inner
            .handle
            .spawn_blocking(move || work(&inner))
            .await
            .unwrap_or_else(|_| Err(Problem::new(ProblemKind::Other, "Something went wrong inside Selancar's AI part.").into()))
    }

    fn opened(&self, chat: &str) -> Option<Arc<Session>> {
        lock(&self.inner.sessions).get(chat).cloned()
    }

    /// With a clock of its own, for tests.
    pub async fn open_at(
        folder: String,
        browser: Arc<dyn Browser>,
        listener: Arc<dyn ChatListener>,
        keys: Arc<dyn KeyStorage>,
        clock: Arc<dyn Clock>,
        pace: Pace,
    ) -> Result<Arc<Self>> {
        let runtime = tokio::runtime::Builder::new_multi_thread().worker_threads(2).max_blocking_threads(8).thread_name("selancar-ai").enable_all().build()?;
        let handle = runtime.handle().clone();
        let runtime = Runtime(Some(runtime));
        let opened = handle.spawn_blocking(move || Store::open(folder.into()).map(|s| (s.settings(), s))).await;
        let (settings, store) = opened.map_err(|_| EngineError::CouldNotSave { reason: "the folder could not be opened".into() })??;
        let (events, received) = mpsc::unbounded_channel();
        handle.spawn(deliver(received, listener.clone()));
        let (news, heard) = mpsc::unbounded_channel();
        handle.spawn(deliver_news(heard, listener));
        let routines = Routines::open(store.routines_file(), clock, pace, news);
        let stale = tokio::sync::Mutex::new(settings.leftovers.clone());
        let connectors = Hub::new(keys.clone(), &store);
        let shared = Arc::new(Shared { browser, store, settings: Mutex::new(settings), events, connectors, routines });
        let inner = Arc::new_cyclic(|me| Inner {
            shared,
            keys,
            sessions: Mutex::default(),
            handle,
            me: me.clone(),
            programs: Mutex::default(),
            stale,
            sign_ins: Mutex::default(),
        });
        let start = inner.clone();
        let _ = inner.handle.spawn_blocking(move || start.recover_runs()).await;
        inner.handle.spawn(Inner::keep_time(Arc::downgrade(&inner), inner.shared.clone()));
        Ok(Arc::new(Self { inner, _runtime: runtime }))
    }

    /// Uses this program instead of looking for one.
    pub fn use_program(&self, kind: AiKind, program: PathBuf) {
        lock(&self.inner.programs).insert(kind, program);
    }
}

#[uniffi::export]
impl Engine {
    /// Opens the chats and settings in `folder`. Starts no AI and looks for none.
    #[uniffi::constructor]
    pub async fn open(folder: String, browser: Arc<dyn Browser>, listener: Arc<dyn ChatListener>, keys: Arc<dyn KeyStorage>) -> Result<Arc<Self>> {
        Self::open_at(folder, browser, listener, keys, Arc::new(SystemClock::default()), Pace::default()).await
    }

    // Chats

    /// Nil for the AI and mode from Settings.
    pub async fn new_chat(&self, ai: Option<AiChoice>, mode: Option<Mode>) -> Result<String> {
        self.on_disk(move |inner| {
            let settings = lock(&inner.shared.settings).clone();
            if !settings.ai_on {
                return Err(EngineError::AiIsOff);
            }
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
            return Ok(describe(&session));
        }
        self.on_disk(move |inner| Ok(describe(&*inner.session(&chat)?))).await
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
            {
                let mut gate = lock(&session.state.gate);
                let mut numbers = lock(&session.state.numbers);
                for tab in &tabs {
                    gate.memory.shared_tabs.insert(tab.id.clone());
                    gate.memory.person_sites.extend(site::site_of_text(&tab.url));
                    numbers.tab_number(&tab.id);
                }
                if let Some(first) = tabs.first() {
                    numbers.current = Some(first.id.clone());
                }
            }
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
    /// With `only_sites` the AI cannot leave them until it is done, also when it is tried again.
    pub async fn send(&self, chat: String, text: String, attachments: Vec<Attachment>, only_sites: Vec<String>, delivery: Delivery) -> Result<()> {
        let inner = self.inner.clone();
        self.on_core(async move { inner.send(&chat, Outgoing { text, attachments, only_sites }, delivery) }).await
    }

    /// Goes on after a stop, a step limit or a broken answer.
    pub async fn go_on(&self, chat: String) -> Result<()> {
        let inner = self.inner.clone();
        self.on_core(async move {
            // What the last task had to keep to still holds.
            let session = inner.session(&chat)?;
            let only_sites =
                lock(&session.state.record).messages.iter().rfind(|m| m.author == Author::Person).map(|m| m.only_sites.clone()).unwrap_or_default();
            inner.send(&chat, Outgoing { text: "Go on where you stopped.".into(), attachments: vec![], only_sites }, Delivery::WhenDone)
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
            session.state.paused.send_replace(false);
            session.state.status(Status::Thinking);
        }
    }

    /// Answers a card. False when it is no longer open.
    pub fn answer(&self, chat: String, question: String, choice: Choice) -> bool {
        self.opened(&chat).is_some_and(|s| s.state.answer(&question, choice))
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
            let settings = lock(&inner.shared.settings);
            let local = |ai: &AiChoice| {
                ai.kind == AiKind::Api
                    && settings
                        .apis
                        .iter()
                        .find(|a| Some(&a.id) == ai.connection.as_ref())
                        .and_then(|a| api_address(&a.address).ok())
                        .is_some_and(|u| site::place_of(&u) != site::Place::Internet)
            };
            Ok(!record.messages.is_empty() && !local(&ai) && record.messages.iter().filter_map(|m| m.ai.as_ref()).all(local))
        })
        .await
    }

    /// Stricter works at once, looser from the next step on. Also ends Full access.
    pub async fn set_mode(&self, chat: String, mode: Mode) -> Result<()> {
        self.on_disk(move |inner| {
            let session = inner.session(&chat)?;
            {
                let mut gate = lock(&session.state.gate);
                gate.mode = mode;
                gate.end_full_access();
            }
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
                return Err(other("A routine never gets Full access."));
            }
            if !lock(&session.state.gate).grant_full_access(sites.clone(), now()) {
                return Err(Problem::new(ProblemKind::Other, "Choose at least one website for Full access.").into());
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

    // The list of AIs

    /// Looks at one installed app: version, login, models, plan, and whether its own tools are off. Takes a
    /// few seconds the first time and costs nothing of the plan.
    pub async fn app(&self, kind: AiKind, login: Option<String>) -> Result<AppInfo> {
        let inner = self.inner.clone();
        self.on_core(async move {
            inner.must_be_on()?;
            let login = match login {
                Some(id) => Some(inner.login(&id).ok_or_else(|| Problem::new(ProblemKind::NotSignedIn, "This login was removed."))?).map(|l| (l.id, l.folder)),
                None => None,
            };
            let program = lock(&inner.programs).get(&kind).cloned();
            let store = &inner.shared.store;
            Ok(apps::look_at(kind, program, login, &store.empty_dir(), &store.cache_file()).await)
        })
        .await
    }

    /// Apps such as Ollama and LM Studio that run right now.
    pub async fn find_local_apps(&self) -> Result<Vec<LocalApp>> {
        let inner = self.inner.clone();
        self.on_core(async move {
            inner.must_be_on()?;
            Ok(discover::find_local_apps().await)
        })
        .await
    }

    /// The Test button. `style` is nil when the person does not know it.
    pub async fn test_api(&self, style: Option<ApiStyle>, address: String, key: Option<String>, model: Option<String>) -> Result<TestReport> {
        let inner = self.inner.clone();
        self.on_core(async move {
            inner.must_be_on()?;
            let mut last = None;
            for style in style.map_or(vec![ApiStyle::Ollama, ApiStyle::OpenAi, ApiStyle::Anthropic], |s| vec![s]) {
                let endpoint = Endpoint::new(style, &address, key.clone())?;
                let report = discover::test(&endpoint, model.as_deref()).await;
                if report.problem.is_none() {
                    return Ok(report.with(style));
                }
                last = Some(report.with(style));
            }
            Ok(last.expect("at least one style was tried"))
        })
        .await
    }

    /// Saves a connection. The key goes to the key storage and nowhere else.
    pub async fn add_api(&self, name: String, style: ApiStyle, address: String, key: Option<String>, models: Vec<ApiModel>) -> Result<ApiConnection> {
        self.on_disk(move |inner| {
            let address = api_address(&address)?.to_string();
            let key = key.map(|k| k.trim().to_owned()).filter(|k| !k.is_empty());
            let api = ApiConnection { id: random_id(12), name, style, address, has_key: key.is_some(), models };
            if let Some(key) = key
                && !inner.keys.write(api.id.clone(), key)
            {
                return Err(EngineError::CouldNotSave { reason: "the key could not be kept safely".into() });
            }
            inner.shared.change_settings(|s| s.apis.push(api.clone()));
            Ok(api)
        })
        .await
    }

    pub async fn remove_api(&self, id: String) -> Result<()> {
        self.on_disk(move |inner| {
            inner.keys.remove(id.clone());
            inner.shared.change_settings(|s| s.apis.retain(|a| a.id != id));
            Ok(())
        })
        .await
    }

    pub async fn apis(&self) -> Result<Vec<ApiConnection>> {
        self.on_disk(|inner| Ok(lock(&inner.shared.settings).apis.clone())).await
    }

    /// Adds another login of an app. `folder` is where that app keeps it, and the person signs in there
    /// with the app itself.
    pub async fn add_login(&self, kind: AiKind, name: String, folder: String) -> Result<Login> {
        self.on_disk(move |inner| {
            let login = Login { id: random_id(12), kind, name, folder };
            inner.shared.change_settings(|s| s.logins.push(login.clone()));
            Ok(login)
        })
        .await
    }

    pub async fn remove_login(&self, id: String) -> Result<()> {
        self.on_disk(move |inner| {
            inner.shared.change_settings(|s| s.logins.retain(|l| l.id != id));
            Ok(())
        })
        .await
    }

    pub async fn logins(&self) -> Result<Vec<Login>> {
        self.on_disk(|inner| Ok(lock(&inner.shared.settings).logins.clone())).await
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
            if secrets != Default::default() && !inner.keys.write(connectors::key_name(&connector.id), serde_json::to_string(&secrets).unwrap_or_default()) {
                return Err(EngineError::CouldNotSave { reason: "the key could not be kept safely".into() });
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
            let waiting = inner.shared.connectors.begin_sign_in(&connector).await.map_err(other)?;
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
                let (stop, waiting) = all.get_mut(&id).ok_or_else(|| other("The sign-in was not started."))?;
                (stop.clone(), waiting.take().ok_or(EngineError::Busy)?)
            };
            let done = tokio::select! {
                _ = stop.stopped() => return Err(other("The sign-in was cancelled.")),
                done = inner.shared.connectors.finish_sign_in(&connector, waiting) => done,
            };
            lock(&inner.sign_ins).remove(&id);
            done.map_err(other)?;
            inner.shared.change_settings(|s| s.connectors.iter_mut().filter(|c| c.id == id).for_each(|c| c.signed_in = true));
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
            if hub.keep(&id, &secrets).await { Ok(()) } else { Err(EngineError::CouldNotSave { reason: "the key could not be kept safely".into() }) }
        })
        .await
    }

    pub fn connector_return_address(&self) -> String {
        format!("http://127.0.0.1:{}/callback", oauth::FIXED_PORT)
    }

    // Settings

    pub async fn settings(&self) -> Result<AiSettings> {
        self.on_disk(|inner| {
            let s = lock(&inner.shared.settings).clone();
            Ok(AiSettings {
                ai_on: s.ai_on,
                browsing_on: s.browsing_on,
                connectors_on: s.connectors_on,
                routines_on: s.routines_on,
                default_ai: s.default_ai,
                default_mode: s.default_mode,
                always_allowed_sites: s.rules.always_sites.into_iter().collect(),
                history_allowed: s.rules.history_allowed,
                search_site: s.rules.search_site,
            })
        })
        .await
    }

    /// Turning AI off stops every task and ends every AI app.
    pub async fn change_settings(&self, new: AiSettings) -> Result<()> {
        let inner = self.inner.clone();
        self.on_core(async move {
            let on = new.ai_on;
            let (connectors_on, routines_on) = (new.connectors_on, new.routines_on);
            inner.shared.change_settings(|s| {
                (s.ai_on, s.browsing_on, s.default_ai, s.default_mode) = (new.ai_on, new.browsing_on, new.default_ai, new.default_mode);
                s.connectors_on = new.connectors_on;
                s.routines_on = new.routines_on;
                // Sites can be taken away here. Adding one only happens on a card.
                s.rules.always_sites.retain(|site| new.always_allowed_sites.contains(site));
                s.rules.history_allowed &= new.history_allowed;
                s.rules.search_site = new.search_site;
            });
            if !on {
                inner.close_all().await;
            } else {
                if !connectors_on {
                    inner.shared.connectors.close(None).await;
                }
                if !routines_on {
                    inner.stop_routines().await;
                }
            }
            inner.shared.routines.wake.notify_one();
            Ok(())
        })
        .await
    }

    /// Before Selancar quits: stops every task, ends every AI app and saves.
    pub async fn shut_down(&self) {
        let inner = self.inner.clone();
        let _ = self
            .on_core(async move {
                inner.shared.routines.quitting.store(true, Ordering::SeqCst);
                inner.close_all().await;
                Ok(())
            })
            .await;
    }
}

impl TestReport {
    fn with(mut self, style: ApiStyle) -> Self {
        self.style = Some(style);
        self
    }
}

fn other(text: impl Into<String>) -> EngineError {
    Problem::new(ProblemKind::Other, text).into()
}

fn gone() -> EngineError {
    other("This connector was removed.")
}

fn steps(state: &ChatState) -> Vec<Step> {
    let record = lock(&state.record);
    record.messages.iter().flat_map(|m| &m.parts).filter_map(|p| if let MessagePart::Step { step } = p { Some(step.clone()) } else { None }).collect()
}

fn describe(session: &Session) -> Chat {
    let state = &session.state;
    let working = lock(&state.running).is_some();
    let question = state.question();
    let waiting = lock(&state.waiting).iter().map(|w| w.text.clone()).collect();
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
        working,
        paused: *state.paused.borrow(),
        waiting,
        connectors: record.connectors,
        routine: record.routine.map(|r| r.id),
    }
}

fn message(author: Author, text: Option<String>, attachments: Vec<Attachment>, ai: Option<AiChoice>) -> Message {
    let parts = text.into_iter().map(|text| MessagePart::Text { text }).collect();
    Message { id: random_id(16), author, parts, attachments, at: now(), ai, ending: None, only_sites: vec![] }
}

impl Inner {
    fn must_be_on(&self) -> Result<()> {
        if lock(&self.shared.settings).ai_on { Ok(()) } else { Err(EngineError::AiIsOff) }
    }

    fn connectors_must_be_on(&self) -> Result<()> {
        self.must_be_on()?;
        if lock(&self.shared.settings).connectors_on { Ok(()) } else { Err(other("Connectors are turned off in Settings.")) }
    }

    fn connector(&self, id: &str) -> Result<Connector> {
        lock(&self.shared.settings).connectors.iter().find(|c| c.id == id).cloned().ok_or_else(gone)
    }

    fn login(&self, id: &str) -> Option<Login> {
        lock(&self.shared.settings).logins.iter().find(|l| l.id == id).cloned()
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
            if message.author == Author::Ai && message.ending.is_none() {
                message.ending = Some(Ending::Stopped);
            }
            for part in &mut message.parts {
                if let MessagePart::Step { step } = part
                    && matches!(step.state, StepState::Running | StepState::WaitingForPerson)
                {
                    step.state = StepState::Failed { reason: "Selancar was closed.".into() };
                }
            }
        }
        Ok(self.add(record))
    }

    fn change_ai(&self, session: &Session, ai: AiChoice) {
        let from = std::mem::replace(&mut lock(&session.state.record).ai, ai.clone());
        if from != ai {
            if (from.kind, &from.connection, &from.model) != (ai.kind, &ai.connection, &ai.model) {
                session.state.add_part(MessagePart::Notice { notice: Notice::AiChanged { from, to: ai } });
            }
            session.state.emit(ChatEvent::Changed);
        }
    }

    fn send(&self, chat: &str, new: Outgoing, delivery: Delivery) -> Result<()> {
        self.must_be_on()?;
        let session = self.session(chat)?;
        let state = &session.state;
        let Outgoing { text, attachments, only_sites } = new;
        if text.trim().is_empty() && attachments.is_empty() {
            return Ok(());
        }
        // The files must be this chat's own copies, not a path somebody thought up.
        for file in &attachments {
            if !self.shared.store.attachment(chat, &file.id).is_ok_and(|p| p.is_file()) {
                return Err(Problem::new(ProblemKind::Other, format!("{} is no longer there. Add it again.", file.name)).into());
            }
        }
        {
            let mut gate = lock(&state.gate);
            gate.memory.person_sites.extend(site::sites_in(&text));
            if !attachments.is_empty() {
                gate.has_attachment();
            }
        }
        let mut running = lock(&state.running);
        match running.as_mut() {
            None => {
                drop(running);
                self.start(&session, Outgoing { text, attachments, only_sites }, None)
            }
            // One with its own sites is a task of its own.
            Some(now_running) if delivery == Delivery::NextStep && attachments.is_empty() && only_sites.is_empty() => {
                let _ = now_running.steer.send(text.clone());
                // What the AI writes from here on belongs under the new message.
                let question = message(Author::Person, Some(text), vec![], None);
                let mut record = lock(&state.record);
                let answer = message(Author::Ai, None, vec![], Some(record.ai.clone()));
                let before = std::mem::replace(&mut now_running.message, answer.id.clone());
                if let Some(old) = record.messages.iter_mut().find(|m| m.id == before) {
                    old.ending = Some(Ending::Done);
                }
                record.messages.extend([question.clone(), answer.clone()]);
                drop(record);
                drop(running);
                state.emit(ChatEvent::MessageAdded { message: question });
                state.emit(ChatEvent::MessageAdded { message: answer });
                state.save();
                Ok(())
            }
            Some(_) => {
                lock(&state.waiting).push_back(Outgoing { text, attachments, only_sites });
                drop(running);
                state.emit(ChatEvent::Changed);
                Ok(())
            }
        }
    }

    /// Adds the two messages and lets the AI answer. `extra` is for the AI alone, such as what changed on a page.
    fn start(&self, session: &Arc<Session>, new: Outgoing, extra: Option<String>) -> Result<()> {
        let state = &session.state;
        let Outgoing { text, attachments, only_sites } = new;
        let (steer, steered) = mpsc::unbounded_channel();
        let stop = Stop::default();
        let mut question = message(Author::Person, Some(text.clone()), attachments.clone(), None);
        question.only_sites = only_sites.clone();
        let answer;
        {
            let mut running = lock(&state.running);
            if running.is_some() {
                return Err(EngineError::Busy);
            }
            let mut record = lock(&state.record);
            answer = message(Author::Ai, None, vec![], Some(record.ai.clone()));
            if record.title.is_empty() {
                let first = text.lines().find(|l| !l.trim().is_empty()).map(str::to_owned).or(attachments.first().map(|a| a.name.clone())).unwrap_or_default();
                record.title = crate::tools::clip(&crate::tools::visible(&first), 60);
            }
            record.updated_at = now();
            record.messages.extend([question.clone(), answer.clone()]);
            lock(&state.gate).stay_on(only_sites);
            *running = Some(Running { stop: stop.clone(), message: answer.id.clone(), steer });
        }
        state.calls.store(0, Ordering::Relaxed);
        state.paused.send_replace(false);
        state.emit(ChatEvent::MessageAdded { message: question });
        state.emit(ChatEvent::MessageAdded { message: answer });
        state.status(Status::Thinking);
        state.save();

        let (inner, session) = (self.me.upgrade().ok_or(EngineError::AiIsOff)?, session.clone());
        let work = Work { chat: state.clone(), stop, steer: steered };
        let text = extra.map(|extra| format!("{text}\n\n{extra}")).unwrap_or(text);
        self.handle.spawn(async move {
            let kept = session.clone();
            let task = tokio::spawn({
                let inner = inner.clone();
                async move { inner.answer(&session, text, attachments, work).await }
            });
            // Even a bug in the core must not leave a chat that works forever.
            let (ending, steered) = task
                .await
                .unwrap_or_else(|_| (Ending::Failed { problem: Problem::new(ProblemKind::Other, "Something went wrong inside Selancar's AI part.") }, None));
            inner.finish(&kept, ending, steered);
        });
        Ok(())
    }

    async fn answer(&self, session: &Session, text: String, attachments: Vec<Attachment>, mut work: Work) -> (Ending, Option<mpsc::UnboundedReceiver<String>>) {
        let ending = match self.try_answer(session, text, attachments, &mut work).await {
            _ if work.stop.is_stopped() => Ending::Stopped,
            Ok(ending) => ending,
            Err(problem) => Ending::Failed { problem },
        };
        (ending, Some(work.steer))
    }

    async fn try_answer(&self, session: &Session, text: String, attachments: Vec<Attachment>, work: &mut Work) -> std::result::Result<Ending, Problem> {
        let ai = lock(&session.state.record).ai.clone();
        let connectors: Vec<String> = session.state.connectors().into_iter().map(|c| c.name).collect();
        let with = (ai.clone(), connectors);
        let mut files = vec![];
        for file in attachments {
            let path = self.shared.store.attachment(&session.state.id, &file.id).map_err(|_| Problem::new(ProblemKind::Other, "The file is gone."))?;
            let data = tokio::fs::read(path).await.map_err(|_| Problem::new(ProblemKind::Other, format!("{} could not be read.", file.name)))?;
            files.push(File { name: file.name, mime: file.mime, data });
        }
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
        let system = routines::system_of(&with.1, &lock(&session.state.record));
        let input = Input { text, files, system, ai };
        slot.as_mut().expect("just made").1.answer(&input, work).await
    }

    /// Makes the connection to an AI. An app is only used after the check of its tools.
    async fn backend(&self, ai: &AiChoice) -> std::result::Result<Box<dyn Backend>, Problem> {
        if ai.kind == AiKind::Api {
            let api = lock(&self.shared.settings).apis.iter().find(|a| Some(&a.id) == ai.connection.as_ref()).cloned();
            let api = api.ok_or_else(|| Problem::new(ProblemKind::ModelMissing, "This connection was removed. Choose another AI."))?;
            let key = if api.has_key {
                let (keys, id) = (self.keys.clone(), api.id.clone());
                let key = tokio::task::spawn_blocking(move || keys.read(id)).await.ok().flatten();
                Some(key.ok_or_else(|| {
                    Problem::new(ProblemKind::KeyRefused, format!("The key for {} is not in the Keychain. Enter it again in Settings.", api.name))
                })?)
            } else {
                None
            };
            let endpoint = Endpoint::new(api.style, &api.address, key)?;
            let model = agent::known_model(&endpoint, &api.models, ai.model.as_deref()).await?;
            return Ok(Box::new(ApiAgent { endpoint, model, limits: Limits::default() }));
        }
        let name = apps::display_name(ai.kind);
        let login = match &ai.connection {
            Some(id) => Some(self.login(id).ok_or_else(|| Problem::new(ProblemKind::NotSignedIn, "This login was removed. Choose another one."))?.folder),
            None => None,
        };
        let chosen = lock(&self.programs).get(&ai.kind).cloned();
        let program = chosen
            .or_else(|| process::find_program(apps::program_name(ai.kind)?))
            .ok_or_else(|| Problem::new(ProblemKind::NotInstalled, format!("{name} is not installed.")))?;
        let launch = Launch { program, login, folder: self.shared.store.empty_dir() };
        probe::prove(ai.kind, &launch, &self.shared.store.cache_file()).await?;
        Ok(match ai.kind {
            AiKind::ClaudeCode => Box::new(Claude::new(launch)),
            AiKind::Codex => Box::new(Codex::new(launch)),
            _ => {
                self.remove_leftovers(&launch).await;
                Box::new(OpenCode::new(launch))
            }
        })
    }

    /// Chats that stayed inside OpenCode because Selancar ended suddenly.
    async fn remove_leftovers(&self, launch: &Launch) {
        let mut stale = self.stale.lock().await;
        if stale.is_empty() {
            return;
        }
        let left = apps::opencode::clean_up(&launch.program, &launch.folder, &stale).await;
        let gone: Vec<_> = stale.drain(..).filter(|l| !left.contains(l)).collect();
        self.shared.change_settings(|s| s.leftovers.retain(|l| !gone.contains(l)));
        *stale = left;
    }

    /// The same when a chat is deleted, since it may be one of them. OpenCode is only started if there are any.
    async fn remove_leftovers_now(&self) {
        if self.must_be_on().is_err() || self.stale.lock().await.is_empty() {
            return;
        }
        if let Some(program) = self.program(AiKind::OpenCode) {
            self.remove_leftovers(&Launch { program, login: None, folder: self.shared.store.empty_dir() }).await;
        }
    }

    fn program(&self, kind: AiKind) -> Option<PathBuf> {
        let chosen = lock(&self.programs).get(&kind).cloned();
        chosen.or_else(|| process::find_program(apps::program_name(kind)?))
    }

    fn finish(&self, session: &Arc<Session>, ending: Ending, steered: Option<mpsc::UnboundedReceiver<String>>) {
        let state = &session.state;
        let mut unsent = Vec::new();
        let id;
        {
            // Held until all is written down, so nobody sees a chat that neither works nor has ended.
            let mut running = lock(&state.running);
            // Sent in the last moment, when the AI had already ended.
            if let Some(mut steered) = steered {
                while let Ok(text) = steered.try_recv() {
                    unsent.push(text);
                }
            }
            state.close_question_of_step();
            state.paused.send_replace(false);
            let had_full_access = {
                let mut gate = lock(&state.gate);
                let had = gate.full_access(now()).is_some();
                gate.end_task();
                had
            };
            let mut record = lock(&state.record);
            let mut last = running.as_ref().map(|r| r.message.clone()).unwrap_or_default();
            if !unsent.is_empty() {
                // They already stand in the chat as a message with an empty answer. They leave it again, and
                // what the AI wrote since then belongs to the answer before them.
                let keep = record.messages.len().saturating_sub(2 * unsent.len());
                let gone = record.messages.split_off(keep);
                if let Some(answer) = record.messages.last_mut() {
                    answer.parts.extend(gone.into_iter().filter(|m| m.author == Author::Ai).flat_map(|m| m.parts));
                    last = answer.id.clone();
                }
                state.emit(ChatEvent::Changed);
            }
            record.updated_at = now();
            if let Some(message) = record.messages.iter_mut().find(|m| m.id == last) {
                for part in &mut message.parts {
                    if let MessagePart::Step { step } = part
                        && matches!(step.state, StepState::Running | StepState::WaitingForPerson)
                    {
                        step.state = StepState::Failed { reason: "The task ended before this was done.".into() };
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

        let mut waiting: Vec<Outgoing> = unsent.into_iter().map(|text| Outgoing { text, attachments: vec![], only_sites: vec![] }).collect();
        waiting.extend(lock(&state.waiting).drain(..));
        if !waiting.is_empty() {
            if ending == Ending::Done && lock(&self.shared.settings).ai_on {
                let next = waiting.remove(0);
                lock(&state.waiting).extend(waiting);
                let _ = self.start(session, next, None);
                return;
            }
            // After a stop or an error nothing is sent by itself. The app puts the text back into the input.
            state.emit(ChatEvent::NotSent { texts: waiting.into_iter().map(|w| w.text).collect() });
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
        session.state.paused.send_replace(false);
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
        lock(&session.state.waiting).clear();
        self.close(&session).await;
        session.state.delete_files()?;
        lock(&self.sessions).remove(chat);
        Ok(())
    }

    async fn again(&self, chat: &str, text: Option<String>, ai: Option<AiChoice>) -> Result<()> {
        self.must_be_on()?;
        let session = self.session(chat)?;
        // The AI app remembers the old answer, so it starts fresh and reads the chat without it.
        self.close(&session).await;
        let (old_text, attachments, only_sites) = {
            let mut record = lock(&session.state.record);
            let at = record.messages.iter().rposition(|m| m.author == Author::Person).ok_or(EngineError::NoSuchChat)?;
            let old = record.messages.split_off(at);
            if record.summary.as_ref().is_some_and(|s| s.covers > at) {
                record.summary = None;
            }
            (old[0].text(), old[0].attachments.clone(), old[0].only_sites.clone())
        };
        if let Some(ai) = ai {
            self.change_ai(&session, ai);
        }
        session.state.emit(ChatEvent::Changed);
        let text = text.unwrap_or(old_text);
        lock(&session.state.gate).memory.person_sites.extend(site::sites_in(&text));
        self.start(&session, Outgoing { text, attachments, only_sites }, None)
    }
}
