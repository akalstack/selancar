//! Carries out what an AI asks for: read the call, ask the browser for facts, pass the gate, ask the person
//! when needed, do it, and remember it. All AIs use this one way, whether they come by MCP, by Codex's own
//! pipe or from our loop.

use crate::actions::*;
use crate::backend::Added;
use crate::chat::*;
use crate::common::Common;
use crate::connectors::Hub;
use crate::draft::{self, DraftCard};
use crate::gate::{self, Check, Choice, Gate, Level, Mode, Need, PageEvent, Rules, Verdict};
use crate::lanes::{Lane, Lanes, Rest};
use crate::offers;
use crate::routines::{RoutineNews, Routines};
use crate::say::{count, say, step};
use crate::store::{Record, Settings, Store};
use crate::tools::{self, Numbers, Request};
use crate::{now, random_id, site};
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::{Duration, Instant};
use tokio::sync::{mpsc, oneshot, watch};

mod connect;
mod keep;
mod notes;
mod person;
mod routine;
mod skill;
mod wish;

pub use keep::Remind;
pub use skill::SkillChange;

/// A lock that goes on after a panic elsewhere, because one broken chat must not stop the others.
pub fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(|e| e.into_inner())
}

/// Tells everything in an answer to end, at once and for good.
#[derive(Clone)]
pub struct Stop(Arc<watch::Sender<bool>>);

impl Default for Stop {
    fn default() -> Self {
        Self(Arc::new(watch::channel(false).0))
    }
}

impl Stop {
    pub fn stop(&self) {
        self.0.send_replace(true);
    }
    pub fn is_stopped(&self) -> bool {
        *self.0.borrow()
    }
    pub async fn stopped(&self) {
        let _ = self.0.subscribe().wait_for(|s| *s).await;
    }
}

/// Shared by all chats of a profile.
pub struct Shared {
    /// Whose AI it is.
    pub profile: String,
    pub common: Arc<Common>,
    pub browser: Arc<dyn Browser>,
    pub store: Store,
    pub settings: Mutex<Settings>,
    pub events: mpsc::UnboundedSender<(String, ChatEvent)>,
    pub connectors: Hub,
    pub routines: Routines,
    pub notes: crate::notes::Notes,
}

impl Shared {
    pub fn change_settings<R>(&self, change: impl FnOnce(&mut Settings) -> R) -> R {
        let mut settings = lock(&self.settings);
        let result = change(&mut settings);
        // Failing to save must not stop the chat. The choice holds until Selancar quits.
        let _ = self.store.save_settings(&settings);
        result
    }

    pub fn rules(&self) -> Rules {
        lock(&self.settings).rules.clone()
    }
}

/// What is running now.
pub struct Running {
    pub stop: Stop,
    pub message: String,
    pub steer: mpsc::UnboundedSender<Added>,
    /// What was sent meanwhile and no AI has yet, with the id of its message in the chat.
    pub open: Vec<(String, Outgoing)>,
}

/// How a card was answered. Which of them a card takes depends on its kind, see `answer`.
#[derive(Debug)]
enum Reaction {
    Choice(Choice),
    Words(String),
    /// The person, or the app after what they did, says how it went.
    Done(Option<String>),
    CouldNot(Option<String>),
}

struct OpenQuestion {
    question: Question,
    answer: oneshot::Sender<Reaction>,
    /// Asked for a page and not for a step, so it may outlive the answer.
    by_page: bool,
}

/// It belongs to one page. What one page may do says nothing about another.
struct JustAllowed {
    /// Nil for a tab that was still to be made.
    tab: Option<String>,
    at: Instant,
    needs: Vec<Need>,
}

/// One chat in memory.
pub struct ChatState {
    pub id: String,
    pub shared: Arc<Shared>,
    pub record: Mutex<Record>,
    pub gate: Mutex<Gate>,
    pub numbers: Mutex<Numbers>,
    pub running: Mutex<Option<Running>>,
    /// Messages that wait go out only when the person says so.
    pub waiting_paused: AtomicBool,
    pub waiting_problem: Mutex<Option<String>>,
    /// The one the person is changing. It and those after it stay until that is over.
    pub held: Mutex<Option<String>>,
    /// Whether the AI at work takes files with a message sent now.
    pub takes_files: AtomicBool,
    pub paused: watch::Sender<bool>,
    question: Mutex<Option<OpenQuestion>>,
    /// Cards come one at a time, in the order they were asked for.
    asking: tokio::sync::Mutex<()>,
    /// The pages, or none, of those that wait behind the open card.
    asking_next: Mutex<Vec<Option<String>>>,
    /// What the steps under way were allowed, for things their pages do because of it.
    just_allowed: Mutex<Vec<JustAllowed>>,
    /// Skills for a site that the AI heard about already.
    told_skills: Mutex<std::collections::HashSet<String>>,
    /// The memories the AI of this chat was given.
    told_memory: Mutex<Option<String>>,
    /// Which steps may run beside each other.
    lanes: Lanes,
    saving: Mutex<()>,
    save_waits: AtomicBool,
    pub deleted: AtomicBool,
    pub part_chars: AtomicU64,
    pub calls: AtomicU64,
    /// Whether the model of this answer reads pictures. False only when that is known.
    pub no_pictures: AtomicBool,
    /// How often each site tested in this chat whether a person is there.
    person_checks: Mutex<HashMap<String, u32>>,
    /// Sites whose test the person left. Until they write again, nobody asks them a second time.
    left_sites: Mutex<HashSet<String>>,
    /// What each tab offered when the AI last looked.
    offers: Mutex<HashMap<String, Vec<Offer>>>,
    /// Macros of the person, by the tab they fit.
    macros: Mutex<HashMap<String, Vec<MacroFacts>>>,
    /// Tabs where one runs right now.
    in_macro: Mutex<HashSet<String>>,
    /// Cards that were put together and can still change.
    pub surfaces: Mutex<crate::a2ui::Surfaces>,
    /// How often each step gave the same result in this answer.
    same: Mutex<HashMap<String, u32>>,
}

#[derive(Debug, Clone, Default)]
pub struct Outgoing {
    pub text: String,
    pub attachments: Vec<Attachment>,
    pub only_sites: Vec<String>,
    pub skill: Option<MessageSkill>,
    pub tabs: Vec<crate::actions::TabFacts>,
    /// From when it was written. Nil for what the chat has now.
    pub ai: Option<AiChoice>,
    pub mode: Option<Mode>,
    /// The card it was chosen in.
    pub card: Option<String>,
}

/// What goes back to the AI.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct Reply {
    pub text: String,
    pub picture: Option<Vec<u8>>,
    pub is_error: bool,
    /// The call itself was wrong, such as a number that does not exist.
    pub is_mistake: bool,
}

impl Reply {
    fn error(text: impl Into<String>) -> Self {
        Self { text: text.into(), is_error: true, ..Default::default() }
    }
    fn mistake(text: impl Into<String>) -> Self {
        Self { text: text.into(), is_error: true, is_mistake: true, ..Default::default() }
    }
}

const ACTION_TIME: Duration = Duration::from_secs(90);
/// How long a page may still react to a click that was allowed.
const REACTION_TIME: Duration = Duration::from_secs(10);
/// Far above any normal task. It ends an AI app that runs in circles.
const MAX_CALLS: u64 = 400;
const SAID_NO: &str = "The person said no. Do not try this another way. Go on without it, or ask what they would like instead.";

const WANTS_TO_CHANGE: &str = "Nothing was sent. The person wants to change it first, maybe on the page themselves. Ask them what should be different, and do not send it before they say so.";

/// What the person decided on a card.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Decision {
    Yes,
    No,
    Change,
}

/// What a card shows.
#[derive(Default)]
struct Card {
    title: String,
    details: Vec<String>,
    site: Option<String>,
    tab: Option<String>,
    /// Asked for a page and not for a step.
    by_page: bool,
    kind: QuestionKind,
    connector: Option<String>,
    draft: Option<DraftCard>,
    /// Whoever asks has waited for the other cards already.
    has_turn: bool,
}

/// One that waits behind the open card, until it goes.
struct WaitsToAsk<'a> {
    chat: &'a ChatState,
    tab: Option<String>,
}

impl Drop for WaitsToAsk<'_> {
    fn drop(&mut self) {
        let mut next = lock(&self.chat.asking_next);
        if let Some(i) = next.iter().position(|t| *t == self.tab) {
            next.remove(i);
        }
        self.chat.emit(ChatEvent::QuestionsWait { count: next.len() as u32 });
    }
}

impl ChatState {
    pub fn new(shared: Arc<Shared>, record: Record) -> Arc<Self> {
        let lanes = Lanes::new(shared.common.pages_at_once.clone());
        Arc::new(Self {
            id: record.id.clone(),
            gate: Mutex::new(match &record.routine {
                Some(of) => Gate::of_routine(record.memory.clone(), of.sites.clone(), of.may_act),
                None => Gate::new(record.mode, record.memory.clone()),
            }),
            shared,
            waiting_paused: AtomicBool::new(!record.waiting.is_empty()),
            waiting_problem: Mutex::default(),
            held: Mutex::default(),
            takes_files: AtomicBool::new(true),
            record: Mutex::new(record),
            numbers: Mutex::default(),
            running: Mutex::default(),
            paused: watch::channel(false).0,
            question: Mutex::default(),
            asking: tokio::sync::Mutex::default(),
            asking_next: Mutex::default(),
            just_allowed: Mutex::default(),
            told_skills: Mutex::default(),
            told_memory: Mutex::default(),
            lanes,
            saving: Mutex::default(),
            save_waits: AtomicBool::new(false),
            deleted: AtomicBool::new(false),
            part_chars: AtomicU64::new(24_000),
            calls: AtomicU64::new(0),
            no_pictures: AtomicBool::new(false),
            person_checks: Mutex::default(),
            left_sites: Mutex::default(),
            offers: Mutex::default(),
            macros: Mutex::default(),
            in_macro: Mutex::default(),
            surfaces: Mutex::default(),
            same: Mutex::default(),
        })
    }

    /// What an AI app gets. A small model gets less.
    pub fn tool_set(&self) -> tools::ToolSet {
        tools::ToolSet {
            browsing: self.shared.common.browsing_on(),
            connectors: !self.connectors().is_empty(),
            routines: self.may_make_routines(),
            skills: self.has_skills(),
            memory: self.shared.common.settings().memory_on,
            notes: self.has_notes(),
            pictures: !self.no_pictures.load(Ordering::Relaxed),
            outside: lock(&self.record).outside.is_some(),
            ..tools::ToolSet::ALL
        }
    }

    pub fn emit(&self, event: ChatEvent) {
        let _ = self.shared.events.send((self.id.clone(), event));
    }

    /// Writes the chat to disk without holding up the caller.
    pub fn save(self: &Arc<Self>) {
        // One that has not begun yet will write this change as well.
        if self.save_waits.swap(true, Ordering::SeqCst) {
            return;
        }
        let this = self.clone();
        match tokio::runtime::Handle::try_current() {
            Ok(handle) => drop(handle.spawn_blocking(move || this.save_now())),
            Err(_) => this.save_now(),
        }
    }

    pub fn save_now(&self) {
        // The newest state is read inside the lock, so an older one can never be written last.
        let _one = lock(&self.saving);
        self.save_waits.store(false, Ordering::SeqCst);
        if self.deleted.load(Ordering::SeqCst) {
            return;
        }
        let mut record = lock(&self.record).clone();
        record.memory = lock(&self.gate).memory.clone();
        let _ = self.shared.store.save(&record);
    }

    /// After this no save can bring the chat back.
    pub fn delete_files(&self) -> std::io::Result<()> {
        self.deleted.store(true, Ordering::SeqCst);
        let _one = lock(&self.saving);
        self.shared.store.delete(&self.id)
    }

    pub fn question(&self) -> Option<Question> {
        lock(&self.question).as_ref().map(|q| q.question.clone())
    }

    pub fn answer(&self, id: &str, choice: Choice) -> bool {
        let mut question = lock(&self.question);
        // An answer to an older card must not count for a newer one.
        if !question.as_ref().is_some_and(|q| q.question.id == id && q.question.choices.contains(&choice)) {
            return false;
        }
        question.take().is_some_and(|q| q.answer.send(Reaction::Choice(choice)).is_ok())
    }

    /// The person's own words for a question of the AI. No other card can be answered in this way.
    pub fn answer_in_words(&self, id: &str, words: String) -> bool {
        self.react(id, |kind| matches!(kind, QuestionKind::Ask { .. }) && !words.trim().is_empty(), Reaction::Words(words.clone()))
    }

    /// The person did their part, or could not. `note` comes from the app and may go to the AI.
    pub fn turn_done(&self, id: &str, done: bool, note: Option<String>) -> bool {
        let reaction = if done { Reaction::Done(note) } else { Reaction::CouldNot(note) };
        let fits = |kind: &QuestionKind| match kind {
            QuestionKind::YourTurn
            | QuestionKind::PersonCheck { .. }
            | QuestionKind::Private { .. }
            | QuestionKind::SignIn { .. }
            | QuestionKind::Connector { .. } => true,
            // Words answer it. Without any, the person only closes it.
            QuestionKind::Ask { .. } => !done,
            _ => false,
        };
        self.react(id, fits, reaction)
    }

    fn react(&self, id: &str, fits: impl Fn(&QuestionKind) -> bool, reaction: Reaction) -> bool {
        let mut question = lock(&self.question);
        if !question.as_ref().is_some_and(|q| q.question.id == id && fits(&q.question.kind)) {
            return false;
        }
        question.take().is_some_and(|q| q.answer.send(reaction).is_ok())
    }

    /// The AI has read this message, and said so.
    pub fn taken(&self, id: &str) {
        self.accepted(id);
        if let Some(message) = lock(&self.record).messages.iter_mut().rfind(|m| m.id == id) {
            message.unread = false;
        }
        self.emit(ChatEvent::Read { message: id.to_owned() });
    }

    /// The AI's app has this message, so it is not sent again. Nobody knows yet whether the AI read it.
    pub fn accepted(&self, id: &str) {
        if let Some(running) = lock(&self.running).as_mut() {
            running.open.retain(|(open, _)| open != id);
        }
    }

    /// What the person allowed for good, they allowed the AI of Selancar. An app from outside asks for itself.
    fn rules(&self) -> Rules {
        if lock(&self.record).outside.is_some() { Rules::default() } else { self.shared.rules() }
    }

    /// The app from outside that works here.
    fn outside_name(&self) -> Option<String> {
        lock(&self.record).outside.as_ref().map(|o| o.name.clone())
    }

    fn message_id(&self) -> String {
        lock(&self.running).as_ref().map(|r| r.message.clone()).unwrap_or_default()
    }

    /// Adds words to the answer.
    pub fn write(&self, text: &str) {
        if text.is_empty() {
            return;
        }
        let id = self.message_id();
        let mut record = lock(&self.record);
        let Some(message) = record.messages.iter_mut().rev().find(|m| m.id == id) else { return };
        match message.parts.last_mut() {
            Some(MessagePart::Text { text: all }) => all.push_str(text),
            _ => message.parts.push(MessagePart::Text { text: text.to_owned() }),
        }
        self.emit(ChatEvent::Text { message: id, text: text.to_owned() });
    }

    /// Starts a new paragraph, when an AI begins a new block of text.
    pub fn new_paragraph(&self) {
        let id = self.message_id();
        let ends_open = lock(&self.record)
            .messages
            .iter()
            .rev()
            .find(|m| m.id == id)
            .is_some_and(|m| matches!(m.parts.last(), Some(MessagePart::Text { text }) if !text.is_empty() && !text.ends_with("\n\n")));
        if ends_open {
            self.write("\n\n");
        }
    }

    pub fn add_part(&self, part: MessagePart) {
        let id = self.message_id();
        let mut record = lock(&self.record);
        let target = record.messages.iter().rposition(|m| m.id == id).or(record.messages.len().checked_sub(1));
        if let Some(message) = target.map(|i| &mut record.messages[i]) {
            message.parts.push(part.clone());
            self.emit(ChatEvent::PartAdded { message: message.id.clone(), part });
        }
    }

    pub fn status(&self, status: Status) {
        // What still ends while the person is in control must not look like work.
        if status != Status::Paused && *self.paused.borrow() {
            return;
        }
        // Another page may go on, and still the task needs the person.
        if !matches!(status, Status::Paused | Status::WaitingForPerson) && self.question().is_some() {
            return;
        }
        self.emit(ChatEvent::Status { status });
    }

    fn put_step(&self, step: &Step) {
        let id = self.message_id();
        let mut record = lock(&self.record);
        if let Some(message) = record.messages.iter_mut().rev().find(|m| m.id == id) {
            let old = message.parts.iter_mut().rev().find_map(|p| match p {
                MessagePart::Step { step: s } if s.id == step.id => Some(s),
                _ => None,
            });
            match old {
                Some(s) => *s = step.clone(),
                None => message.parts.push(MessagePart::Step { step: step.clone() }),
            }
        }
        self.emit(ChatEvent::StepChanged { message: id, step: step.clone() });
    }

    /// A new answer begins to count its steps.
    pub fn count_anew(&self) {
        self.calls.store(0, Ordering::Relaxed);
        lock(&self.same).clear();
        lock(&self.left_sites).clear();
    }

    /// The most often one step gave the same result in this answer.
    pub fn repeats(&self) -> u32 {
        lock(&self.same).values().copied().max().unwrap_or(0)
    }

    /// Does what an AI asked for. `stop` belongs to the answer the call came from.
    pub async fn call(self: &Arc<Self>, name: &str, args: &Value, stop: &Stop) -> Reply {
        if stop.is_stopped() {
            return Reply::error("The person stopped this task.");
        }
        let lane = tools::lane(name, args, &lock(&self.numbers));
        let pass = self.lanes.join(lane.clone());
        if self.lanes.rest() == Rest::Held {
            self.status(Status::PagesPaused);
        }
        let work = async {
            pass.begin().await;
            // The person is using the page. AI waits until it gets it back.
            if *self.paused.borrow() {
                self.status(Status::Paused);
                let _ = self.paused.subscribe().wait_for(|p| !*p).await;
            }
            let reply = self.call_one(name, args, lane == Lane::NewPage).await;
            if pass.met_another() {
                lock(&self.numbers).is_unclear = true;
            } else if lane != Lane::Alone && !reply.is_error {
                lock(&self.numbers).is_unclear = false;
            }
            reply
        };
        if self.calls.fetch_add(1, Ordering::Relaxed) >= MAX_CALLS {
            return Reply::error("This task has used all its steps. Say what was done and what is left, and stop.");
        }
        let reply = tokio::select! {
            biased;
            _ = stop.stopped() => {
                self.close_question();
                Reply::error("The person stopped this task.")
            }
            reply = work => reply,
        };
        drop(pass);
        if !stop.is_stopped() {
            match self.lanes.rest() {
                Rest::Idle => self.status(Status::Thinking),
                Rest::Held => self.status(Status::PagesPaused),
                Rest::Working => {}
            }
        }
        *lock(&self.same).entry(tools::same_step(name, args, &reply.text)).or_default() += 1;
        reply
    }

    /// - `is_opening`: Another one that opens a tab may run beside it.
    async fn call_one(self: &Arc<Self>, name: &str, args: &Value, is_opening: bool) -> Reply {
        let request = tools::parse(name, args, &lock(&self.numbers));
        let (action, part) = match request {
            Err(why) => return Reply::mistake(why),
            Ok(Request::ListTabs) => return self.list_tabs().await,
            Ok(Request::ConnectorTools { connector, query }) => return self.connector_tools(&connector, &query).await,
            Ok(Request::UseConnector { connector, tool, arguments }) => return self.use_connector(&connector, &tool, arguments).await,
            Ok(Request::MakeRoutine(plan)) => return self.make_routine(*plan).await,
            Ok(Request::UseSkill { skill, file }) => return self.use_skill(&skill, file.as_deref()).await,
            Ok(Request::SaveSkill(text)) => return self.save_skill(*text).await,
            Ok(Request::ChangeSkill { skill, change }) => return self.change_skill(&skill, change).await,
            Ok(Request::MoreTools { group }) => return self.more_tools(&group),
            Ok(Request::AskPerson { question, options, many }) => return self.ask_person(&question, &options, many).await,
            Ok(Request::YourTurn { tab, task }) => return self.your_turn(tab, &task).await,
            Ok(Request::SignIn { tab }) => return self.sign_in(tab).await,
            Ok(Request::PrivateEntry { tab, element }) => return self.private_entry(tab, element).await,
            Ok(Request::SetUpConnector { name, address, needs_key, about }) => return self.set_up_connector(&name, &address, needs_key, &about).await,
            Ok(Request::Remember { text, instead_of }) => return self.remember(&text, instead_of.as_deref()).await,
            Ok(Request::FindChats { query }) => return self.find_chats(&query).await,
            Ok(Request::Collect { title, columns, rows }) => return self.collect(&title, &columns, &rows),
            Ok(Request::ShowCard { card }) => return self.show_card(&card),
            Ok(Request::MakeCard { messages }) => return self.make_card(&messages),
            Ok(Request::Remind { text, when }) => return self.remind(&text, when).await,
            Ok(Request::TellWhenDone) => return self.tell_when_done().await,
            Ok(Request::FindNotes { query }) => return self.find_notes(&query).await,
            Ok(Request::ReadNote { note, part }) => return self.read_note(&note, part).await,
            Ok(Request::SaveNote { note, text }) => return self.save_note(&note, &text).await,
            Ok(Request::SaveResult { name, format, text }) => match self.file_text(format, text) {
                Ok(text) => (BrowserAction::SaveFile { name, format, text }, 1),
                Err(why) => return Reply::mistake(why),
            },
            Ok(Request::Do { action, part }) => (action, part),
            Ok(Request::RunMacro { tab, name, blanks, goes_on }) => {
                let known = lock(&self.macros).get(&tab).and_then(|all| all.iter().find(|m| m.name == name).cloned());
                match known {
                    Some(it) => match it.blanks.iter().find(|b| !goes_on && !blanks.contains_key(*b)) {
                        Some(blank) => return Reply::mistake(format!("Fill in the blank {}.", tools::clip(blank, 80))),
                        None => (BrowserAction::RunMacro { tab, id: it.id, name, blanks, goes_on }, 1),
                    },
                    None => return Reply::mistake("The person has no macro with that name for the page in this tab. Do the steps yourself."),
                }
            }
            Ok(Request::UsePageAction { tab, name, input }) => {
                let known = lock(&self.offers).get(&tab).and_then(|all| all.iter().find(|o| o.name == name)).map(|o| o.id.clone());
                match known {
                    Some(offer) => (BrowserAction::UseOffer { tab, offer, name, input }, 1),
                    None => return Reply::mistake("The page has no action with that name. List its actions with page_actions first."),
                }
            }
            Ok(Request::Upload { tab, element, attachment }) => match self.attachment(&attachment) {
                Some((path, name)) => (BrowserAction::Upload { tab, element, path, name }, 1),
                None => return Reply::mistake("The person attached no file with that name to this chat."),
            },
        };

        let mut step: Option<Step> = None;
        let mut allowed: Vec<Need> = Vec::new();
        let mut allowed_for: Option<Facts> = None;
        let mut asked = 0;
        let mut checked = 0;
        // Held from before the last look at the page until the answer is used.
        let mut asking = None;
        let rules = || self.rules();
        loop {
            let mut facts = match self.browser_call(self.shared.browser.facts(self.id.clone(), action.clone())).await {
                Ok(facts) => facts,
                Err(e) => return self.finish(step, Err(e.to_string())),
            };
            let check = self.needs(&action, &facts);
            draft::keep(&action, &mut facts, &check.needs);
            // A yes is for what the card showed. If that is something else now, it is asked again.
            if allowed_for.as_ref().is_some_and(|before| !same_thing(before, &facts)) {
                allowed.clear();
                allowed_for = None;
            }
            let rules = rules();
            let verdict = lock(&self.gate).check(&check, &rules, &allowed, now());
            let shown = step.get_or_insert_with(|| new_step(&action, &facts));
            shown.important |= gate::is_important(&check.needs);
            match verdict {
                Verdict::Deny(why) => {
                    shown.state = StepState::NotAllowed;
                    shown.ended_at = Some(now());
                    self.put_step(shown);
                    return Reply::error(why);
                }
                Verdict::Ask { needs, choices } => {
                    if asking.is_none() {
                        let (turn, had_to_wait) = self.turn_to_ask(facts.tab.as_ref().map(|t| t.id.clone()), shown).await;
                        asking = Some(turn);
                        // Meanwhile the page may be another one, or the yes for it was given already.
                        if had_to_wait {
                            continue;
                        }
                    }
                    asked += 1;
                    if asked > 3 {
                        return self.finish(step, Err("The page keeps changing while the person is asked. Nothing was done.".into()));
                    }
                    shown.state = StepState::WaitingForPerson;
                    self.put_step(shown);
                    let decision = self.ask(Some(&action), &facts, &needs, choices, true).await;
                    if decision != Decision::Yes {
                        shown.state = StepState::NotAllowed;
                        shown.ended_at = Some(now());
                        self.put_step(shown);
                        self.save();
                        return Reply::error(if decision == Decision::Change { WANTS_TO_CHANGE } else { SAID_NO });
                    }
                    // The page may have changed while the card was open, so everything is looked at again.
                    allowed.extend(needs);
                    allowed_for = Some(facts);
                    continue;
                }
                Verdict::Allow => {}
            }
            asking = None;
            // Allowed for the whole task before. Nobody saw this one, so there is nothing to compare it with.
            if allowed_for.is_none() {
                draft::forget(&mut facts);
            }
            let has_draft = facts.elements.iter().any(|e| e.draft.is_some() || e.purchase.is_some());
            shown.state = StepState::Running;
            self.put_step(shown);
            self.status(match check.level {
                Level::Read | Level::Find => Status::Reading { site: shown.site.clone() },
                _ => Status::Acting { site: shown.site.clone() },
            });
            let tab = facts.tab.clone();
            self.allow_for_a_moment(tab.as_ref().map(|t| t.id.clone()), check.needs.clone(), is_opening);
            let of_macro = if let BrowserAction::RunMacro { tab, .. } = &action { Some(InMacro::new(self, tab)) } else { None };
            let result = self.browser_call(self.shared.browser.perform(self.id.clone(), Some(shown.id.clone()), action.clone(), facts)).await;
            drop(of_macro);
            if let Some(it) = lock(&self.just_allowed).iter_mut().find(|a| a.tab == tab.as_ref().map(|t| t.id.clone())) {
                it.at = Instant::now();
            }
            return match (result, tab) {
                // The site wants a person first. The step is still to be done, with the same permission.
                (Err(BrowserError::PersonCheck { maker }), Some(tab)) if checked < 3 => {
                    checked += 1;
                    if let Err(no) = self.person_check(&tab, &maker).await {
                        return self.finish(step, Err(no.text));
                    }
                    continue;
                }
                // The page wrote something else into it after the yes. The person sees that before anything is sent.
                (Err(BrowserError::PageChanged), _) if has_draft && asked < 3 => continue,
                (Err(e), _) => self.finish(step, Err(e.to_string())),
                (Ok(outcome), _) => {
                    lock(&self.gate).learned(&action, &outcome);
                    let Some((maker, tab)) = outcome.person_check.clone().zip(outcome.tab.clone()) else {
                        let reply = self.describe(&action, &outcome, part);
                        return self.finish(step, Ok((outcome, reply)));
                    };
                    let looks = matches!(action, BrowserAction::ReadPage { .. } | BrowserAction::TakePicture { .. } | BrowserAction::FindInPage { .. });
                    let mut reply = if looks { Reply::default() } else { self.describe(&action, &outcome, part) };
                    self.finish(step.take(), Ok((outcome, Reply::default())));
                    if let Err(no) = self.person_check(&tab, &maker).await {
                        return no;
                    }
                    // The AI wanted to see the page and not the test, so it is looked at again.
                    if looks && checked < 3 {
                        checked += 1;
                        continue;
                    }
                    reply.text.push_str("\nThe site tested whether a person is there, and the person did it. Read the page to see where it is now.");
                    reply
                }
            };
        }
    }

    /// Waits behind the cards that were there first. Says whether there were any.
    async fn turn_to_ask(self: &Arc<Self>, tab: Option<String>, step: &mut Step) -> (tokio::sync::MutexGuard<'_, ()>, bool) {
        if let Ok(turn) = self.asking.try_lock() {
            return (turn, false);
        }
        step.state = StepState::WaitingForPerson;
        self.put_step(step);
        (self.wait_to_ask(tab).await, true)
    }

    async fn wait_to_ask(&self, tab: Option<String>) -> tokio::sync::MutexGuard<'_, ()> {
        let count = {
            let mut next = lock(&self.asking_next);
            next.push(tab.clone());
            next.len() as u32
        };
        let _waits = WaitsToAsk { chat: self, tab };
        self.emit(ChatEvent::QuestionsWait { count });
        self.asking.lock().await
    }

    pub fn questions_waiting(&self) -> u32 {
        lock(&self.asking_next).len() as u32
    }

    fn allow_for_a_moment(&self, tab: Option<String>, needs: Vec<Need>, is_opening: bool) {
        // Of two tabs that are made at once, nobody can say which one a wish comes from. Then neither has a yes yet.
        let needs = if is_opening && self.lanes.openings() > 1 { vec![] } else { needs };
        let mut all = lock(&self.just_allowed);
        all.retain(|a| a.tab != tab && a.at.elapsed() < ACTION_TIME);
        all.push(JustAllowed { tab, at: Instant::now(), needs });
    }

    /// What this page may do because of the last step on it. A tab that AI does not know yet was just opened by a step,
    /// and has what that step had when it can only be that one.
    fn just_allowed(&self, tab: &str) -> Vec<Need> {
        let is_known = lock(&self.numbers).tabs.iter().any(|t| t == tab);
        let all = lock(&self.just_allowed);
        let mut fresh = all.iter().filter(|a| a.at.elapsed() < REACTION_TIME);
        if let Some(own) = all.iter().find(|a| a.tab.as_deref() == Some(tab)) {
            return if own.at.elapsed() < REACTION_TIME { own.needs.clone() } else { vec![] };
        }
        match (fresh.next(), fresh.next()) {
            (Some(only), None) if !is_known => only.needs.clone(),
            _ => vec![],
        }
    }

    /// The person took one of several pages, or gives it back.
    pub fn hold_page(&self, tab: &str, is_held: bool) {
        self.lanes.hold(tab, is_held);
        match self.lanes.rest() {
            Rest::Held => self.status(Status::PagesPaused),
            Rest::Idle if !is_held => self.status(Status::Thinking),
            _ => {}
        }
    }

    pub fn unpause(&self) {
        self.lanes.let_all_go();
        self.paused.send_replace(false);
    }

    fn needs(&self, action: &BrowserAction, facts: &Facts) -> Check {
        let mut check = gate::needs(action, facts, &lock(&self.gate));
        if !self.shared.common.browsing_on() && matches!(check.level, Level::Navigate | Level::Act) {
            check.needs.push(Need::Never("AI browsing is turned off in Settings. You can still read the shared tabs.".into()));
        }
        check
    }

    async fn browser_call<T>(&self, call: impl Future<Output = Result<T, BrowserError>>) -> Result<T, BrowserError> {
        tokio::time::timeout(ACTION_TIME, call).await.unwrap_or(Err(BrowserError::NotPossible { reason: say!("It took too long.") }))
    }

    fn finish(self: &Arc<Self>, step: Option<Step>, result: Result<(Outcome, Reply), String>) -> Reply {
        let reply = match result {
            Err(reason) => {
                if let Some(mut step) = step {
                    step.state = StepState::Failed { reason: reason.clone() };
                    step.ended_at = Some(now());
                    self.put_step(&step);
                }
                Reply::error(reason)
            }
            Ok((outcome, reply)) => {
                if let Some(mut step) = step {
                    step.state = StepState::Done;
                    step.ended_at = Some(now());
                    step.before = outcome.before;
                    step.after = outcome.after;
                    step.can_undo = outcome.undo.is_some();
                    if let Some(tab) = &outcome.tab {
                        step.url = Some(tab.url.clone());
                        step.site = site::site_of_text(&tab.url);
                        step.page_title = Some(tab.title.clone());
                    }
                    if let Some(token) = outcome.undo {
                        lock(&self.record).undo.insert(step.id.clone(), token);
                    }
                    self.put_step(&step);
                }
                reply
            }
        };
        self.save();
        reply
    }

    /// Shows a card and waits. True when the person said yes in one of the offered ways.
    async fn ask(self: &Arc<Self>, action: Option<&BrowserAction>, facts: &Facts, needs: &[Need], mut choices: Vec<Choice>, has_turn: bool) -> Decision {
        let draft = action.and_then(|a| draft::card(a, facts, needs));
        if draft.is_some() {
            choices = draft::choices();
        }
        let (mut title, mut details) = gate::question(action, facts, needs);
        if let Some(draft) = &draft {
            if let Some(site) = facts.tab.as_ref().and_then(|t| site::site_of_text(&t.url)) {
                title = draft::title(draft, &site).unwrap_or(title);
            }
            // The words that are typed stand in the draft, all of them.
            if matches!(action, Some(BrowserAction::TypeText { .. })) {
                details.remove(0);
            }
        }
        let site = facts.tab.as_ref().and_then(|t| site::site_of_text(&t.url));
        let tab = facts.tab.as_ref().map(|t| t.id.clone());
        self.ask_card(
            Card { title, details, site, tab, by_page: action.is_none(), kind: QuestionKind::Approval, connector: None, draft, has_turn },
            needs,
            choices,
        )
        .await
    }

    async fn ask_card(self: &Arc<Self>, card: Card, needs: &[Need], choices: Vec<Choice>) -> Decision {
        let title = card.title.clone();
        let Reaction::Choice(choice) = self.open_card(card, needs, choices).await else { return Decision::No };
        let yes = self.shared.change_settings(|s| lock(&self.gate).answer(needs, choice, &mut s.rules));
        self.add_part(MessagePart::Answered { title, choice: choice.into() });
        match choice {
            _ if yes => Decision::Yes,
            Choice::Change => Decision::Change,
            _ => Decision::No,
        }
    }

    async fn open_card(self: &Arc<Self>, card: Card, needs: &[Need], mut choices: Vec<Choice>) -> Reaction {
        if self.outside_name().is_some() {
            choices.retain(|c| *c != Choice::AlwaysOnThisSite);
        }
        let Card { title, details, site, tab, by_page, kind, connector, draft, has_turn } = card;
        let _turn = match (has_turn, self.asking.try_lock()) {
            (true, _) => None,
            (false, Ok(turn)) => Some(turn),
            (false, Err(_)) => Some(self.wait_to_ask(tab.clone()).await),
        };
        let question = Question {
            id: random_id(12),
            title,
            details,
            site,
            tab,
            choices,
            important: gate::is_important(needs),
            kind,
            connector,
            draft,
            asker: self.outside_name(),
        };
        let (answer, answered) = oneshot::channel();
        *lock(&self.question) = Some(OpenQuestion { question: question.clone(), answer, by_page });
        self.status(Status::WaitingForPerson);
        self.emit(ChatEvent::Question { question: question.clone() });
        let reaction = answered.await.unwrap_or(Reaction::Choice(Choice::DontAllow));
        self.emit(ChatEvent::QuestionClosed { id: question.id });
        reaction
    }

    pub fn close_question(&self) {
        if let Some(open) = lock(&self.question).take() {
            self.emit(ChatEvent::QuestionClosed { id: open.question.id });
        }
    }

    /// At the end of an answer. A page that wants to leave because of the last click may still wait.
    pub fn close_question_of_step(&self) {
        if lock(&self.question).as_ref().is_some_and(|q| !q.by_page) {
            self.close_question();
        }
    }

    /// The app asks this before a page that AI works in goes elsewhere, saves a file or wants more.
    pub async fn page_event(self: &Arc<Self>, tab: TabFacts, event: PageEvent) -> bool {
        // The task may have ended right after the click that made the page do this.
        let stop = lock(&self.running).as_ref().map(|r| r.stop.clone()).unwrap_or_default();
        let check = gate::needs_of_event(&event, &tab, &lock(&self.gate));
        let once = self.just_allowed(&tab.id);
        let rules = self.rules();
        let verdict = lock(&self.gate).check(&check, &rules, &once, now());
        let (needs, choices) = match verdict {
            Verdict::Allow => return true,
            Verdict::Deny(_) => return false,
            // A card for it is open or waits already, so the page cannot stack a second one behind it.
            Verdict::Ask { .. } if self.asks_about(&tab.id) => return false,
            Verdict::Ask { needs, choices } => (needs, choices),
        };
        let mut facts = Facts { tab: Some(tab), ..Default::default() };
        facts.changes = match event {
            PageEvent::GoesTo { url, .. } => vec![tools::clip(&url, 300)],
            PageEvent::Downloads { name, .. } => vec![say!("File: {file}", file = tools::clip(&tools::visible(&name), 120))],
            PageEvent::Asks { question } => vec![say!("The page asks: “{question}”", question = tools::clip(&tools::visible(&question), 300))],
            PageEvent::WantsMore { .. } => vec![],
        };
        tokio::select! {
            _ = stop.stopped() => false,
            decision = self.ask(None, &facts, &needs, choices, false) => decision == Decision::Yes,
        }
    }

    /// The app asks this before each step of a macro that this chat runs. The same rules hold as if AI did it itself.
    /// - Returns: Why not, or none when it may.
    pub async fn macro_step(self: &Arc<Self>, action: BrowserAction, facts: Facts) -> Option<String> {
        let tab = facts.tab.as_ref().map(|t| t.id.clone()).unwrap_or_default();
        if !lock(&self.in_macro).contains(&tab) || matches!(action, BrowserAction::RunMacro { .. }) {
            return Some("No macro runs here.".into());
        }
        let stop = lock(&self.running).as_ref().map(|r| r.stop.clone()).unwrap_or_default();
        let check = self.needs(&action, &facts);
        let rules = self.rules();
        let verdict = lock(&self.gate).check(&check, &rules, &[], now());
        let (needs, choices) = match verdict {
            Verdict::Allow => {
                self.allow_for_a_moment(Some(tab), check.needs, false);
                return None;
            }
            Verdict::Deny(why) => return Some(why),
            Verdict::Ask { needs, choices } => (needs, choices),
        };
        let decision = tokio::select! {
            _ = stop.stopped() => return Some("The task was stopped.".into()),
            decision = self.ask(Some(&action), &facts, &needs, choices, false) => decision,
        };
        if decision != Decision::Yes {
            return Some(if decision == Decision::Change { WANTS_TO_CHANGE } else { SAID_NO }.into());
        }
        self.allow_for_a_moment(Some(tab), check.needs, false);
        None
    }

    fn asks_about(&self, tab: &str) -> bool {
        // One without a page is about the whole task.
        let is_it = |of: &Option<String>| of.as_deref().is_none_or(|t| t == tab);
        self.question().is_some_and(|q| is_it(&q.tab)) || lock(&self.asking_next).iter().any(is_it)
    }

    async fn list_tabs(&self) -> Reply {
        let result =
            self.browser_call(self.shared.browser.perform(self.id.clone(), None, BrowserAction::FindTabs { query: String::new() }, Facts::default())).await;
        match result {
            Err(e) => Reply::error(e.to_string()),
            Ok(outcome) => {
                let tabs: Vec<_> = {
                    let gate = lock(&self.gate);
                    outcome.tabs.into_iter().filter(|t| gate.can_see(t)).collect()
                };
                Reply { text: self.tab_list(&tabs, "This chat has no tabs. Open a page, or ask the person to add one with @."), ..Default::default() }
            }
        }
    }

    fn tab_list(&self, tabs: &[TabFacts], none: &str) -> String {
        if tabs.is_empty() {
            return none.to_owned();
        }
        let mut numbers = lock(&self.numbers);
        let lines: Vec<_> = tabs
            .iter()
            .map(|t| {
                let n = numbers.tab_number(&t.id);
                let current = if numbers.current.as_deref() == Some(&t.id) { " (current)" } else { "" };
                format!("Tab {n}{current}: {} | {}", tools::clip(&tools::visible(&t.title), 120), tools::clip(&t.url, 200))
            })
            .collect();
        if numbers.current.is_none() {
            numbers.current = Some(tabs[0].id.clone());
        }
        tools::untrusted("tab titles", &lines.join("\n"))
    }

    fn describe(&self, action: &BrowserAction, outcome: &Outcome, part: usize) -> Reply {
        match action {
            BrowserAction::ReadDownload { name } => {
                let lines: Vec<&str> = outcome.page.iter().filter_map(|p| if let PagePart::Text { text } = p { Some(text.as_str()) } else { None }).collect();
                let text = tools::part_of(&tools::visible_lines(&lines.join("\n")), part, self.part_chars.load(Ordering::Relaxed) as usize);
                return Reply { text: tools::untrusted(&format!("the file {name}"), &text), ..Default::default() };
            }
            BrowserAction::PageProblems { .. } => {
                let line = |f: &Found| tools::clip(&tools::visible(&format!("{}: {} {}", f.title, f.key, f.detail)), 400);
                let lines: Vec<String> = outcome.found.iter().take(40).map(line).collect();
                let text =
                    if lines.is_empty() { "Selancar found no errors and no failed requests.".into() } else { tools::untrusted("the page", &lines.join("\n")) };
                return Reply { text, ..Default::default() };
            }
            _ => {}
        }
        if let BrowserAction::FindOffers { tab } = action {
            let offers = offers::usable(outcome.offers.clone());
            let list = offers::list(&offers);
            lock(&self.offers).insert(tab.clone(), offers);
            let text = if list.is_empty() { "This page offers no actions.".into() } else { tools::untrusted("the page", &list) };
            return Reply { text, ..Default::default() };
        }
        if let (BrowserAction::UseOffer { name, .. }, Some(tab)) = (action, &outcome.tab) {
            let said: Vec<&str> = outcome.page.iter().filter_map(|p| if let PagePart::Text { text } = p { Some(text.as_str()) } else { None }).collect();
            let room = (self.part_chars.load(Ordering::Relaxed) as usize).clamp(500, 8_000);
            let said = tools::clip(&tools::visible_lines(&said.join("\n")), room);
            let mut text = format!("The page ran {name}. The tab shows {}. Read it to see what changed.", tools::clip(&tab.url, 300));
            if let Some(note) = &outcome.note {
                text.push_str(&format!(" {note}"));
            }
            if !said.is_empty() {
                text.push_str(&format!("\n{}", tools::untrusted("the page", &said)));
            }
            return Reply { text, ..Default::default() };
        }
        // Said once for each page, not after every step.
        let are_new = outcome.tab.as_ref().is_some_and(|t| lock(&self.macros).insert(t.id.clone(), outcome.macros.clone()).as_ref() != Some(&outcome.macros));
        if let (BrowserAction::RunMacro { name, .. }, Some(tab)) = (action, &outcome.tab) {
            let said: Vec<&str> = outcome.page.iter().filter_map(|p| if let PagePart::Text { text } = p { Some(text.as_str()) } else { None }).collect();
            let room = (self.part_chars.load(Ordering::Relaxed) as usize).clamp(500, 8_000);
            let said = tools::clip(&tools::visible_lines(&said.join("\n")), room);
            let mut text = match &outcome.note {
                Some(note) => tools::untrusted("the browser", &tools::clip(&tools::visible(note), 1_000)),
                None => format!("The macro {} is done, all of its steps.", tools::clip(&tools::visible(name), 80)),
            };
            text.push_str(&format!(" The tab shows {}.", tools::clip(&tab.url, 300)));
            if !said.is_empty() {
                text.push_str(&format!(" It gave back:\n{}", tools::untrusted("the page", &said)));
            }
            return Reply { text, ..Default::default() };
        }
        let mut text = Vec::new();
        if let Some(note) = &outcome.note {
            text.push(tools::untrusted("the browser", &tools::clip(&tools::visible(note), 400)));
        }
        let shows_page = matches!(action, BrowserAction::ReadPage { .. }) || !outcome.page.is_empty();
        match &outcome.tab {
            Some(tab) if shows_page => {
                let size = self.part_chars.load(Ordering::Relaxed) as usize;
                text.push(tools::render_page(tab, &outcome.page, part, size, &mut lock(&self.numbers)));
                text.extend(self.skills_for(&tab.url));
                let offers = offers::usable(outcome.offers.clone()).len();
                if offers > 0 && self.tool_set().browsing && !self.tool_set().outside && lock(&self.gate).mode_now() != Mode::ReadOnly {
                    text.push(format!("This page offers {offers} actions of its own to AI. The tool page_actions of the group page lists them."));
                }
            }
            Some(tab) => {
                let mut numbers = lock(&self.numbers);
                let n = numbers.tab_number(&tab.id);
                numbers.current = Some(tab.id.clone());
                text.push(format!("Done. Tab {n} now shows {}", tools::clip(&tab.url, 300)));
            }
            None => {}
        }
        if are_new && !outcome.macros.is_empty() && self.tool_set().browsing && lock(&self.gate).mode_now() != Mode::ReadOnly {
            let list: Vec<_> = outcome.macros.iter().take(12).map(macro_line).collect();
            let list = tools::untrusted("the person's macros", &list.join("\n"));
            let how =
                if self.tool_set().small || self.tool_set().outside { "run_macro" } else { "use_tool, the tool run_macro and the arguments macro and blanks" };
            text.push(format!("The person has macros for this site. When one does what is asked, run it with {how} instead of doing its steps:\n{list}"));
        }
        if let Some(tab) = &outcome.opened {
            let mut numbers = lock(&self.numbers);
            let n = numbers.tab_number(&tab.id);
            numbers.current = Some(tab.id.clone());
            text.push(format!("It opened a new tab, {n}, with {}", tools::clip(&tab.url, 300)));
        }
        if matches!(action, BrowserAction::FindTabs { .. }) {
            text.push(self.tab_list(&outcome.tabs, "No tab fits."));
        } else if matches!(
            action,
            BrowserAction::FindHistory { .. }
                | BrowserAction::FindBookmarks { .. }
                | BrowserAction::FindDownloads { .. }
                | BrowserAction::FindSettings { .. }
                | BrowserAction::FindQuickLinks { .. }
        ) {
            let lines: Vec<_> = outcome
                .found
                .iter()
                .take(50)
                .map(|f| {
                    format!(
                        "{} | {} | {}",
                        tools::clip(&tools::visible(&f.title), 120),
                        tools::clip(&tools::visible(&f.key), 200),
                        tools::clip(&tools::visible(&f.detail), 120)
                    )
                })
                .collect();
            text.push(if lines.is_empty() { "Nothing found.".into() } else { tools::untrusted("the person's browser", &lines.join("\n")) });
        }
        if let (Some(before), Some(after)) = (&outcome.before, &outcome.after) {
            text.push(format!("Changed from {} to {}. The person can undo it.", tools::clip(before, 100), tools::clip(after, 100)));
        }
        if text.is_empty() {
            text.push("Done.".into());
        }
        Reply { text: text.join("\n"), picture: outcome.picture.clone(), ..Default::default() }
    }

    fn attachment(&self, name: &str) -> Option<(String, String)> {
        let record = lock(&self.record);
        let file = record.messages.iter().rev().flat_map(|m| &m.attachments).find(|a| a.name == name || a.id == name)?;
        let path = self.shared.store.attachment(&self.id, &file.id).ok()?;
        Some((path.to_str()?.to_owned(), file.name.clone()))
    }

    pub async fn undo(self: &Arc<Self>, step: &str) -> Result<(), BrowserError> {
        let token = lock(&self.record).undo.get(step).cloned().ok_or(BrowserError::NotPossible { reason: say!("This step can no longer be undone.") })?;
        match token.strip_prefix(wish::OWN) {
            Some(own) => {
                let undo = serde_json::from_str(own).map_err(|_| BrowserError::NotPossible { reason: say!("This step can no longer be undone.") })?;
                self.undo_own(undo).map_err(|reason| BrowserError::NotPossible { reason })?
            }
            None => self.browser_call(self.shared.browser.undo(token)).await?,
        }
        let mut changed = None;
        {
            let mut record = lock(&self.record);
            record.undo.remove(step);
            for message in &mut record.messages {
                for part in &mut message.parts {
                    if let MessagePart::Step { step: s } = part
                        && s.id == step
                    {
                        s.state = StepState::Undone;
                        s.can_undo = false;
                        changed = Some((message.id.clone(), s.clone()));
                    }
                }
            }
        }
        if let Some((message, step)) = changed {
            self.emit(ChatEvent::StepChanged { message, step });
        }
        self.save();
        Ok(())
    }
}

fn macro_line(it: &MacroFacts) -> String {
    let name = tools::clip(&tools::visible(&it.name), 80);
    if it.blanks.is_empty() {
        return name;
    }
    let blanks: Vec<_> = it.blanks.iter().map(|b| tools::clip(&tools::visible(b), 40)).collect();
    format!("{name} (blanks: {})", blanks.join(", "))
}

/// For as long as the app goes through the steps of a macro.
struct InMacro<'a>(&'a ChatState, String);

impl<'a> InMacro<'a> {
    fn new(of: &'a ChatState, tab: &str) -> Self {
        lock(&of.in_macro).insert(tab.into());
        Self(of, tab.into())
    }
}

impl Drop for InMacro<'_> {
    fn drop(&mut self) {
        lock(&self.0.in_macro).remove(&self.1);
    }
}

/// Whether two looks at a page show the same target. Its scroll position or title may differ.
fn same_thing(a: &Facts, b: &Facts) -> bool {
    let tab = |f: &Facts| f.tab.as_ref().map(|t| (t.id.clone(), t.url.clone()));
    tab(a) == tab(b)
        && a.elements == b.elements
        && a.target_url == b.target_url
        && a.changes == b.changes
        && a.setting == b.setting
        && a.offer == b.offer
        && a.person_macro == b.person_macro
}

fn new_step(action: &BrowserAction, facts: &Facts) -> Step {
    use BrowserAction as A;
    let site = facts.tab.as_ref().and_then(|t| site::site_of_text(&t.url));
    let name = |text: &str, max: usize| tools::clip(&tools::visible(text), max);
    let button = || facts.elements.first().map(|e| name(&e.label, 60)).filter(|l| !l.is_empty()).unwrap_or_else(|| say!("a button without a name"));
    let page = || facts.tab.as_ref().map(|t| name(&t.title, 60)).filter(|t| !t.is_empty()).or_else(|| site.clone()).unwrap_or_else(|| say!("a page"));
    // With the site where there is one, and without it for below a line that names it.
    let mut here = None;
    let mut on_site = |with: &dyn Fn(&str) -> StepWords, without: StepWords| match &site {
        Some(site) => {
            here = Some(without);
            with(site)
        }
        None => without,
    };
    let (kind, words) = match action {
        A::ReadPage { .. } => (StepKind::Read, step!("Reading {page}", "Read {page}", "Could not read {page}", page = page())),
        A::TakePicture { .. } => (StepKind::Look, step!("Looking at {page}", "Looked at {page}", "Could not look at {page}", page = page())),
        A::FindInPage { text, .. } => {
            let text = tools::clip(text, 40);
            let without = step!("Looking for “{text}”", "Looked for “{text}”", "Could not look for “{text}”", text);
            let with =
                |site: &str| step!("Looking for “{text}” on {site}", "Looked for “{text}” on {site}", "Could not look for “{text}” on {site}", text, site);
            (StepKind::Find, on_site(&with, without))
        }
        A::Scroll { .. } => {
            let with = |site: &str| step!("Scrolling on {site}", "Scrolled on {site}", "Could not scroll on {site}", site);
            (StepKind::Scroll, on_site(&with, step!("Scrolling", "Scrolled", "Could not scroll")))
        }
        A::OpenAddress { url, .. } => {
            let page = site::site_of_text(url).unwrap_or_else(|| say!("a page"));
            (StepKind::Open, step!("Opening {page}", "Opened {page}", "Could not open {page}", page))
        }
        A::Search { query, .. } => {
            let query = tools::clip(query, 60);
            (StepKind::Search, step!("Searching for “{query}”", "Searched for “{query}”", "Could not search for “{query}”", query))
        }
        A::GoBack { .. } => {
            let with = |site: &str| step!("Going back on {site}", "Went back on {site}", "Could not go back on {site}", site);
            (StepKind::Back, on_site(&with, step!("Going back", "Went back", "Could not go back")))
        }
        A::Click { .. } => {
            let button = button();
            let with = |site: &str| step!("Clicking {button} on {site}", "Clicked {button} on {site}", "Could not click {button} on {site}", button, site);
            (StepKind::Click, on_site(&with, step!("Clicking {button}", "Clicked {button}", "Could not click {button}", button)))
        }
        A::TypeText { .. } => {
            let field = button();
            let without = step!("Typing into {field}", "Typed into {field}", "Could not type into {field}", field);
            let with =
                |site: &str| step!("Typing into {field} on {site}", "Typed into {field} on {site}", "Could not type into {field} on {site}", field, site);
            (StepKind::Type, on_site(&with, without))
        }
        A::FindOffers { .. } => {
            let page = page();
            (StepKind::Read, step!("Looking at what {page} offers", "Looked at what {page} offers", "Could not look at what {page} offers", page))
        }
        A::UseOffer { name: offer, .. } => {
            let offer = name(offer, 60);
            let with = |site: &str| step!("Using “{offer}” of {site}", "Used “{offer}” of {site}", "Could not use “{offer}” of {site}", offer, site);
            (StepKind::Click, on_site(&with, step!("Using “{offer}”", "Used “{offer}”", "Could not use “{offer}”", offer)))
        }
        A::RunMacro { name: it, .. } => {
            let it = name(it, 60);
            let with = |site: &str| step!("Running “{it}” on {site}", "Ran “{it}” on {site}", "Could not run “{it}” on {site}", it, site);
            (StepKind::Click, on_site(&with, step!("Running “{it}”", "Ran “{it}”", "Could not run “{it}”", it)))
        }
        A::FillIn { fields, .. } => {
            let n = fields.len();
            let without = StepWords {
                doing: count!(n, "Filling in 1 field", "Filling in {n} fields"),
                done: count!(n, "Filled in 1 field", "Filled in {n} fields"),
                could_not: count!(n, "Could not fill in 1 field", "Could not fill in {n} fields"),
            };
            let with = |site: &str| StepWords {
                doing: count!(n, "Filling in 1 field on {site}", "Filling in {n} fields on {site}", site),
                done: count!(n, "Filled in 1 field on {site}", "Filled in {n} fields on {site}", site),
                could_not: count!(n, "Could not fill in 1 field on {site}", "Could not fill in {n} fields on {site}", site),
            };
            (StepKind::Type, on_site(&with, without))
        }
        A::Choose { option, .. } => {
            let option = tools::clip(option, 40);
            let with = |site: &str| step!("Choosing {option} on {site}", "Chose {option} on {site}", "Could not choose {option} on {site}", option, site);
            (StepKind::Choose, on_site(&with, step!("Choosing {option}", "Chose {option}", "Could not choose {option}", option)))
        }
        A::Upload { name, .. } => {
            let file = tools::clip(name, 60);
            let with = |site: &str| step!("Uploading {file} to {site}", "Uploaded {file} to {site}", "Could not upload {file} to {site}", file, site);
            (StepKind::Upload, on_site(&with, step!("Uploading {file}", "Uploaded {file}", "Could not upload {file}", file)))
        }
        A::FindTabs { .. } => (StepKind::Find, step!("Looking through open tabs", "Looked through open tabs", "Could not look through open tabs")),
        A::FindHistory { .. } => (StepKind::Find, step!("Searching history", "Searched history", "Could not search history")),
        A::FindBookmarks { .. } => (StepKind::Find, step!("Searching bookmarks", "Searched bookmarks", "Could not search bookmarks")),
        A::FindDownloads { .. } => (StepKind::Find, step!("Searching downloads", "Searched downloads", "Could not search downloads")),
        A::FindSettings { .. } => (StepKind::Find, step!("Searching settings", "Searched settings", "Could not search settings")),
        A::FindQuickLinks { .. } => (StepKind::Find, step!("Looking at Quick Links", "Looked at Quick Links", "Could not look at Quick Links")),
        A::Show { target } => (
            StepKind::Show,
            match target {
                ShowTarget::History => step!("Showing history", "Showed history", "Could not show history"),
                ShowTarget::Bookmarks => step!("Showing bookmarks", "Showed bookmarks", "Could not show bookmarks"),
                ShowTarget::Downloads => step!("Showing downloads", "Showed downloads", "Could not show downloads"),
                ShowTarget::Settings | ShowTarget::Setting { .. } => step!("Showing settings", "Showed settings", "Could not show settings"),
            },
        ),
        A::ShowTab { .. } => (StepKind::Show, step!("Showing a tab", "Showed a tab", "Could not show a tab")),
        A::CloseTabs { tabs } => (
            StepKind::Organize,
            StepWords {
                doing: count!(tabs.len(), "Closing 1 tab", "Closing {n} tabs"),
                done: count!(tabs.len(), "Closed 1 tab", "Closed {n} tabs"),
                could_not: count!(tabs.len(), "Could not close 1 tab", "Could not close {n} tabs"),
            },
        ),
        A::GroupTabs { tabs, name } => {
            let (n, group) = (tabs.len(), tools::clip(name, 40));
            let words = StepWords {
                doing: count!(n, "Grouping 1 tab as {group}", "Grouping {n} tabs as {group}", group),
                done: count!(n, "Grouped 1 tab as {group}", "Grouped {n} tabs as {group}", group),
                could_not: count!(n, "Could not group 1 tab as {group}", "Could not group {n} tabs as {group}", group),
            };
            (StepKind::Organize, words)
        }
        A::PinTabs { tabs, pinned: true } => (
            StepKind::Organize,
            StepWords {
                doing: count!(tabs.len(), "Pinning 1 tab", "Pinning {n} tabs"),
                done: count!(tabs.len(), "Pinned 1 tab", "Pinned {n} tabs"),
                could_not: count!(tabs.len(), "Could not pin 1 tab", "Could not pin {n} tabs"),
            },
        ),
        A::PinTabs { tabs, pinned: false } => (
            StepKind::Organize,
            StepWords {
                doing: count!(tabs.len(), "Unpinning 1 tab", "Unpinning {n} tabs"),
                done: count!(tabs.len(), "Unpinned 1 tab", "Unpinned {n} tabs"),
                could_not: count!(tabs.len(), "Could not unpin 1 tab", "Could not unpin {n} tabs"),
            },
        ),
        A::MoveTabs { tabs, .. } => (
            StepKind::Organize,
            StepWords {
                doing: count!(tabs.len(), "Moving 1 tab", "Moving {n} tabs"),
                done: count!(tabs.len(), "Moved 1 tab", "Moved {n} tabs"),
                could_not: count!(tabs.len(), "Could not move 1 tab", "Could not move {n} tabs"),
            },
        ),
        A::SplitTabs { .. } => {
            (StepKind::Organize, step!("Showing two tabs side by side", "Showed two tabs side by side", "Could not show two tabs side by side"))
        }
        A::SaveBookmark { title, .. } => {
            (StepKind::Organize, step!("Bookmarking {page}", "Bookmarked {page}", "Could not bookmark {page}", page = name(title, 60)))
        }
        A::SaveQuickLink { link } => (
            StepKind::Organize,
            step!("Adding the Quick Link {name}", "Added the Quick Link {name}", "Could not add the Quick Link {name}", name = name(&link.name, 60)),
        ),
        A::MakeTheme { .. } => (StepKind::Setting, step!("Changing the theme", "Changed the theme", "Could not change the theme")),
        A::ChangeSetting { key, .. } => {
            let setting = facts.setting.as_ref().map(|s| &s.title).unwrap_or(key);
            (StepKind::Setting, step!("Changing {setting}", "Changed {setting}", "Could not change {setting}", setting))
        }
        A::Remove { kind, .. } => (
            StepKind::Remove,
            match kind {
                RemoveKind::Bookmarks => step!("Removing bookmarks", "Removed bookmarks", "Could not remove bookmarks"),
                RemoveKind::History => step!("Removing history", "Removed history", "Could not remove history"),
                RemoveKind::SiteData => step!("Removing site data", "Removed site data", "Could not remove site data"),
                RemoveKind::Extensions => step!("Removing an extension", "Removed an extension", "Could not remove an extension"),
            },
        ),
        A::InstallExtension { .. } => (StepKind::Create, step!("Installing an extension", "Installed an extension", "Could not install an extension")),
        A::SaveFile { name, .. } => {
            let file = tools::clip(name, 60);
            (StepKind::Create, step!("Saving {file} to Downloads", "Saved {file} to Downloads", "Could not save {file} to Downloads", file))
        }
        A::ReadDownload { name: file } => {
            (StepKind::Read, step!("Reading the file {file}", "Read the file {file}", "Could not read the file {file}", file = name(file, 60)))
        }
        A::PageProblems { .. } => (
            StepKind::Look,
            step!("Checking what is wrong with {page}", "Checked what is wrong with {page}", "Could not check what is wrong with {page}", page = page()),
        ),
        // These have a card or a line of their own.
        A::HandOver { .. } | A::TakeBack { .. } | A::TellWhenDone => (StepKind::Person, step!("Waiting for you", "Waited for you", "Waited for you")),
    };
    Step { here, url: facts.tab.as_ref().map(|t| t.url.clone()), page_title: facts.tab.as_ref().map(|t| t.title.clone()), site, ..wish::own_step(kind, words) }
}

/// Sends news about routines to the app.
pub async fn deliver_news(mut news: mpsc::UnboundedReceiver<RoutineNews>, listener: Arc<dyn ChatListener>) {
    while let Some(first) = news.recv().await {
        tokio::time::sleep(Duration::from_millis(16)).await;
        let mut batch = vec![first];
        while let Ok(more) = news.try_recv() {
            if more != RoutineNews::Changed || batch.last() != Some(&more) {
                batch.push(more);
            }
        }
        listener.routines(batch);
    }
}

/// Sends events to the app, at most once per frame for each chat, with words joined.
pub async fn deliver(mut events: mpsc::UnboundedReceiver<(String, ChatEvent)>, listener: Arc<dyn ChatListener>) {
    while let Some(first) = events.recv().await {
        tokio::time::sleep(Duration::from_millis(16)).await;
        let mut order: Vec<String> = Vec::new();
        let mut batches: HashMap<String, Vec<ChatEvent>> = HashMap::new();
        let mut next = Some(first);
        while let Some((chat, event)) = next {
            let batch = batches.entry(chat.clone()).or_insert_with(|| {
                order.push(chat);
                Vec::new()
            });
            match (batch.last_mut(), event) {
                (Some(ChatEvent::Text { message, text }), ChatEvent::Text { message: same, text: more }) if *message == same => text.push_str(&more),
                (Some(ChatEvent::Status { status }), ChatEvent::Status { status: newer }) => *status = newer,
                (_, event) => batch.push(event),
            }
            next = events.try_recv().ok();
        }
        for chat in order {
            let batch = batches.remove(&chat).unwrap_or_default();
            listener.changed(chat, batch);
        }
    }
}
