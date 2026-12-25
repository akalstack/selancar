//! Routines: tasks that run by themselves, with one click, at set times, or when a page changed. This part
//! knows what a routine is, writes down what ran, and says what is due. `engine/routines.rs` lets the AI work.

use crate::say::{self, count, say};
pub mod page;
pub mod time;
pub mod words;

use crate::broker::{Stop, lock};
use crate::chat::AiChoice;
use crate::store::{read_json, write_json};
use crate::tools::{clip, visible, visible_lines};
use crate::{random_id, site};
use jiff::tz::TimeZone;
use page::Snapshot;
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::io;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::Duration;
use time::{Clock, Progress, When};
use tokio::sync::{Notify, mpsc};

/// What the person decides about a routine.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct RoutinePlan {
    pub title: String,
    /// What AI should do, in the person's words. May be empty with a skill.
    pub task: String,
    /// The id of a skill it follows. The skill's text is read at each run, and its sites do not count here.
    #[serde(default)]
    #[uniffi(default)]
    pub skill: Option<String>,
    pub when: When,
    /// The only sites it may open. Empty means none.
    pub sites: Vec<String>,
    /// Ids of the connectors it may use.
    pub connectors: Vec<String>,
    /// Whether it may press, type and choose there. Without this it only opens and reads.
    pub may_act: bool,
    /// Nil for the AI chosen in Settings.
    pub ai: Option<AiChoice>,
    /// How long one run may take. Waiting for the person does not count.
    pub minutes: u32,
    pub runs_a_day: u32,
    /// Whether it may read the notes folder of the profile.
    #[serde(default)]
    #[uniffi(default)]
    pub notes: bool,
    /// No AI works. The person only gets `task` as a notification.
    #[serde(default)]
    #[uniffi(default)]
    pub just_remind: bool,
    /// A macro it starts.
    #[serde(default)]
    #[uniffi(default)]
    pub runs_macro: Option<RoutineMacro>,
}

/// A macro of the person. The app knows its steps, finds everything on the page and asks before what counts.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct RoutineMacro {
    pub id: String,
    pub name: String,
    /// The page where it begins.
    pub address: String,
    /// What goes into its blanks, by their names.
    pub blanks: HashMap<String, String>,
    /// AI starts it and does the rest of the task. Without this no AI is there at all, also while AI is off.
    pub with_ai: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct Routine {
    pub id: String,
    pub plan: RoutinePlan,
    pub on: bool,
    /// Why Selancar turned it off by itself.
    pub paused_because: Option<String>,
    pub created_at: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum RunWhy {
    Click,
    Time,
    /// Its time came while the Mac was off, asleep or busy.
    Late,
    PageChanged,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Enum)]
pub enum RunState {
    /// Another one has to end first.
    Waiting,
    Running,
    Done,
    Stopped,
    Failed {
        reason: String,
    },
    /// Selancar ended in the middle, after it had already changed something. It is not run again by itself.
    Interrupted,
}

impl Run {
    pub fn new(why: RunWhy, now: u64) -> Self {
        Self { id: random_id(16), why, started_at: now, ended_at: None, state: RunState::Waiting, chat: None, result: String::new(), tries: 0 }
    }
}

impl RunState {
    pub fn is_open(&self) -> bool {
        matches!(self, Self::Waiting | Self::Running)
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct Run {
    pub id: String,
    pub why: RunWhy,
    pub started_at: u64,
    pub ended_at: Option<u64>,
    pub state: RunState,
    /// Where to read what it did. Nil when that chat was deleted.
    pub chat: Option<String>,
    /// The end of the answer, in short.
    pub result: String,
    /// How often it was started. More than once only when Selancar ended before the run did anything.
    #[serde(default)]
    pub tries: u32,
}

/// A routine with everything the page about it shows.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct RoutineInfo {
    pub routine: Routine,
    /// Nil when nothing is planned.
    pub next_at: Option<u64>,
    /// Newest first.
    pub runs: Vec<Run>,
    /// The most it can run in a week by itself. Runs count toward the plan of the AI.
    pub runs_a_week: u32,
    /// Why it waits, such as a page that does not open.
    pub note: Option<String>,
    /// The last look at the page it watches.
    pub looked_at: Option<u64>,
    /// What a macro without AI asks the person right now, before a step that counts.
    pub asks: Option<String>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum RoutineNews {
    /// Something about them changed. Read them again.
    Changed,
    /// A card is open, and nobody may be looking.
    NeedsYou {
        routine: String,
        /// Nil when no AI works, and the question stands on the page.
        chat: Option<String>,
        title: String,
        question: String,
    },
    Ended {
        routine: String,
        chat: Option<String>,
        title: String,
        state: RunState,
        result: String,
    },
    /// Selancar turned it off after it failed again and again.
    Paused {
        routine: String,
        title: String,
        reason: String,
    },
}

pub const FEWEST_MINUTES: u32 = 15;
const MOST_RUNS: u32 = 48;
const MOST_MINUTES: u32 = 60;
pub const KEPT_RUNS: usize = 30;
pub const FAILURES: u32 = 3;
/// A page may be away for a while. Looking costs nothing, so this has more patience.
pub const FAILED_LOOKS: u32 = 10;
const MOST_ROUTINES: usize = 200;
const DAY: u64 = 86_400;

impl RoutinePlan {
    /// The usual limits, and nothing it may do.
    pub fn empty() -> Self {
        Self {
            title: String::new(),
            task: String::new(),
            skill: None,
            when: When::Click,
            sites: vec![],
            connectors: vec![],
            may_act: false,
            ai: None,
            minutes: 10,
            runs_a_day: 4,
            notes: false,
            just_remind: false,
            runs_macro: None,
        }
    }

    /// The macro of a routine that has nothing to do with AI.
    pub fn macro_alone(&self) -> Option<&RoutineMacro> {
        self.runs_macro.as_ref().filter(|m| !m.with_ai)
    }

    /// Puts a plan in order, or says what is wrong with it. Everything that makes one comes through here.
    pub fn checked(mut self) -> Result<Self, String> {
        self.title = clip(visible(&self.title).split_whitespace().collect::<Vec<_>>().join(" ").trim(), 80);
        self.task = visible_lines(&self.task).trim().to_owned();
        if self.task.is_empty() && self.skill.is_none() && self.runs_macro.is_none() {
            return Err(say!("Say what the routine should do."));
        }
        if self.task.chars().count() > 8000 {
            return Err(say!("The task is too long."));
        }
        if let Some(m) = self.runs_macro.as_mut() {
            m.name = clip(visible(&m.name).trim(), 80);
            if m.id.is_empty() || m.name.is_empty() || m.blanks.len() > 50 || m.blanks.values().any(|v| v.chars().count() > 8000) {
                return Err(say!("This macro cannot run in a routine."));
            }
            if self.title.is_empty() {
                self.title = m.name.clone();
            }
        }
        if self.title.is_empty() {
            self.title = clip(self.task.lines().next().unwrap_or_default(), 60);
        }
        let mut sites = vec![];
        for site in std::mem::take(&mut self.sites) {
            let name = site_name(&site).ok_or_else(|| format!("“{}” is not the name of a site.", clip(&visible(&site), 60)))?;
            if !sites.contains(&name) {
                sites.push(name);
            }
        }
        if sites.len() > 50 {
            return Err(say!("Choose at most 50 sites."));
        }
        match &mut self.when {
            When::Click | When::Once { .. } => {}
            When::Days { days, at } => {
                days.retain(|d| (1..=7).contains(d));
                days.sort_unstable();
                days.dedup();
                if days.is_empty() {
                    return Err(say!("Choose at least one day."));
                }
                if *at >= 24 * 60 {
                    return Err(say!("This is not a time of day."));
                }
            }
            When::Every { minutes } => *minutes = (*minutes).clamp(FEWEST_MINUTES, 7 * 24 * 60),
            When::PageChange { url, minutes, words } => {
                let address = site::web_address(url).map_err(|_| say!("Enter the address of the page to watch."))?;
                let name = site_name(address.as_str()).ok_or(say!("Enter the address of the page to watch."))?;
                // What it is about has to be open to it.
                if !site::is_on(address.as_str(), &sites) {
                    sites.push(name);
                }
                *url = address.into();
                *minutes = (*minutes).clamp(FEWEST_MINUTES, 7 * 24 * 60);
                *words = clip(visible(words).trim(), 200);
            }
        }
        if self.just_remind {
            // Nothing works then, so nothing has to be allowed.
            if self.task.is_empty() {
                return Err(say!("Say what to remind you of."));
            }
            self = Self { title: self.title, task: self.task, when: self.when, just_remind: true, ..Self::empty() };
            sites.clear();
        }
        if let Some(m) = self.runs_macro.as_mut() {
            m.address = site::web_address(&m.address).map_err(|_| say!("The macro has no page to begin on."))?.into();
            if !site::is_on(&m.address, &sites) {
                return Err(say!("The macro begins on a site this routine may not open."));
            }
            // A macro presses and types.
            self.may_act = true;
        }
        if self.macro_alone().is_some() {
            // Nothing of AI, so nothing has to be allowed for it.
            (self.task, self.skill, self.connectors, self.ai, self.notes) = (String::new(), None, vec![], None, false);
        }
        self.sites = sites;
        self.connectors.dedup();
        self.minutes = self.minutes.clamp(1, MOST_MINUTES);
        self.runs_a_day = self.runs_a_day.clamp(1, MOST_RUNS);
        Ok(self)
    }

    pub fn runs_a_week(&self) -> u32 {
        let most = 7 * self.runs_a_day;
        match &self.when {
            When::Click => 0,
            When::Once { .. } => 1,
            When::Days { days, .. } => days.len() as u32,
            When::Every { minutes } | When::PageChange { minutes, .. } => (7 * 24 * 60 / minutes.max(&1)).min(most),
        }
    }

    /// As it stands on the card and in the list: "Every Monday and Friday at 09:00".
    pub fn when_words(&self, zone: &TimeZone) -> String {
        let time = |minutes: u16| format!("{:02}:{:02}", minutes / 60, minutes % 60);
        match &self.when {
            When::Click => say!("When you start it"),
            When::Once { at } => {
                let at = time::wall(*at, zone);
                let weekday = say::weekday(at.weekday().to_monday_one_offset() as u8).unwrap_or_default();
                let time = at.strftime("%H:%M");
                say!("Once, on {weekday}, {day} {month} {year} at {time}", weekday, day = at.day(), month = say::month(at.month()), year = at.year(), time)
            }
            When::Days { days, at } => {
                let time = time(*at);
                match days.as_slice() {
                    [1, 2, 3, 4, 5, 6, 7] => say!("Every day at {time}", time),
                    [1, 2, 3, 4, 5] => say!("Every weekday at {time}", time),
                    _ => say!("Every {days} at {time}", days = say::list(&days.iter().filter_map(|d| say::weekday(*d)).collect::<Vec<_>>()), time),
                }
            }
            When::Every { minutes } => match *minutes {
                m if m % 1440 == 0 => count!(m / 1440, "Every day", "Every {n} days"),
                m if m % 60 == 0 => count!(m / 60, "Every hour", "Every {n} hours"),
                m => count!(m, "Every minute", "Every {n} minutes"),
            },
            When::PageChange { url, minutes, words } => {
                let page = clip(url, 200);
                let what = match words.is_empty() {
                    true => say!("When {page} changes.", page),
                    false => say!("When {page} changes and it is about “{words}”.", page, words),
                };
                let looks = match *minutes {
                    m if m % 1440 == 0 => count!(m / 1440, "Looks every day", "Looks every {n} days"),
                    m if m % 60 == 0 => count!(m / 60, "Looks every hour", "Looks every {n} hours"),
                    m => count!(m, "Looks every minute", "Looks every {n} minutes"),
                };
                format!("{what} {looks}")
            }
        }
    }
}

/// "github.com" from what a person or an AI wrote. "com" alone would stand for every site that ends in it.
pub fn site_name(text: &str) -> Option<String> {
    let text = text.trim();
    let url = site::web_address(text).or_else(|_| site::web_address(&format!("http://{text}"))).ok()?;
    let host = url.host_str()?.trim_end_matches('.').to_ascii_lowercase();
    let host = host.strip_prefix("www.").unwrap_or(&host).to_owned();
    let plain = host.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'.');
    let whole = host == "localhost" || matches!(url.host(), Some(url::Host::Ipv4(_))) || psl::domain_str(&host).is_some();
    (plain && whole).then(|| url.port().map(|p| format!("{host}:{p}")).unwrap_or(host))
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Kept {
    pub routine: Routine,
    #[serde(default)]
    pub progress: Progress,
    /// In a row.
    #[serde(default)]
    pub failures: u32,
    #[serde(default)]
    pub failed_looks: u32,
    #[serde(default)]
    pub page: Option<Snapshot>,
    #[serde(default)]
    pub note: Option<String>,
    /// Oldest first.
    #[serde(default)]
    pub runs: Vec<Run>,
}

impl Kept {
    pub fn open_run(&self) -> Option<&Run> {
        self.runs.iter().find(|r| r.state.is_open())
    }

    /// The most runs of a day are counted over the last 24 hours, so midnight does not start a new burst.
    pub fn is_used_up(&self, now: u64) -> bool {
        let recent = self.runs.iter().filter(|r| now.saturating_sub(r.started_at) < DAY).count();
        recent as u32 >= self.routine.plan.runs_a_day
    }

    pub fn free_again(&self, now: u64) -> u64 {
        let recent: Vec<_> = self.runs.iter().map(|r| r.started_at).filter(|at| now.saturating_sub(*at) < DAY).collect();
        let most = self.routine.plan.runs_a_day as usize;
        recent.get(recent.len().saturating_sub(most)).map_or(now, |at| at + DAY)
    }
}

/// All routines, on disk in one file.
#[derive(Default, Clone, Serialize, Deserialize)]
pub struct Book {
    #[serde(default)]
    pub all: Vec<Kept>,
}

/// How fast the time of a run goes. Tests make it faster.
#[derive(Clone, Copy)]
pub struct Pace {
    pub tick: Duration,
    /// Seconds that count for each tick.
    pub counts: u64,
}

impl Default for Pace {
    fn default() -> Self {
        Self { tick: Duration::from_secs(1), counts: 1 }
    }
}

pub struct Routines {
    file: PathBuf,
    book: Mutex<Book>,
    pub clock: Arc<dyn Clock>,
    pub pace: Pace,
    /// Something changed, so what is due has to be found out anew.
    pub wake: Notify,
    news: mpsc::UnboundedSender<RoutineNews>,
    /// Pages that are looked at right now.
    pub looking: Mutex<HashSet<String>>,
    /// What changed on a page, for a run that is about to start.
    pub extras: Mutex<HashMap<String, String>>,
    /// Macros that work now without AI, by their run.
    pub macros: Mutex<HashMap<String, MacroWork>>,
    pub quitting: std::sync::atomic::AtomicBool,
    /// How often what is due was looked for: begun and finished. Only so that a test knows when it was done.
    pub looks: (std::sync::atomic::AtomicUsize, std::sync::atomic::AtomicUsize),
}

/// A macro that works without AI. The app does its steps.
#[derive(Clone, Default)]
pub struct MacroWork {
    pub stop: Stop,
    asks: Arc<Mutex<Option<String>>>,
}

impl MacroWork {
    pub fn asks(&self) -> Option<String> {
        lock(&self.asks).clone()
    }
    pub fn ask(&self, question: Option<String>) {
        *lock(&self.asks) = question;
    }
}

impl Routines {
    pub fn open(file: PathBuf, clock: Arc<dyn Clock>, pace: Pace, news: mpsc::UnboundedSender<RoutineNews>) -> Self {
        let book = match read_json::<Book>(&file) {
            Ok(book) => book,
            Err(e) => {
                // A damaged file is kept beside, so nothing the person wrote is lost by the next save.
                if e.kind() != io::ErrorKind::NotFound {
                    let _ = std::fs::rename(&file, file.with_extension("damaged"));
                }
                Book::default()
            }
        };
        Self {
            file,
            book: Mutex::new(book),
            clock,
            pace,
            wake: Notify::new(),
            news,
            looking: Mutex::default(),
            extras: Mutex::default(),
            macros: Mutex::default(),
            quitting: Default::default(),
            looks: Default::default(),
        }
    }

    pub fn now(&self) -> u64 {
        self.clock.now()
    }

    pub fn tell(&self, news: RoutineNews) {
        let _ = self.news.send(news);
    }

    pub fn read<R>(&self, look: impl FnOnce(&Book) -> R) -> R {
        look(&lock(&self.book))
    }

    /// Changes the book and writes it down. When that fails nothing has changed, so a run that could not be
    /// remembered never starts.
    pub fn change<R>(&self, change: impl FnOnce(&mut Book) -> R) -> io::Result<R> {
        let result = {
            let mut book = lock(&self.book);
            let mut next = book.clone();
            let result = change(&mut next);
            write_json(&self.file, &next)?;
            *book = next;
            result
        };
        self.tell(RoutineNews::Changed);
        Ok(result)
    }

    pub fn change_one<R>(&self, id: &str, change: impl FnOnce(&mut Kept) -> R) -> io::Result<Option<R>> {
        self.change(|book| book.all.iter_mut().find(|k| k.routine.id == id).map(change))
    }

    pub fn plan_of(&self, id: &str) -> Option<RoutinePlan> {
        self.read(|b| b.all.iter().find(|k| k.routine.id == id).map(|k| k.routine.plan.clone()))
    }

    /// The run stays in the list, without a chat to open.
    pub fn forget_chat(&self, chat: &str) {
        let is_it = |r: &Run| r.chat.as_deref() == Some(chat) && !r.state.is_open();
        if self.read(|b| b.all.iter().any(|k| k.runs.iter().any(is_it))) {
            let _ = self.change(|b| b.all.iter_mut().flat_map(|k| &mut k.runs).filter(|r| is_it(r)).for_each(|r| r.chat = None));
        }
    }

    /// Puts a plan in order. One that runs once has to lie ahead.
    pub fn checked(&self, plan: RoutinePlan) -> Result<RoutinePlan, String> {
        let plan = plan.checked()?;
        match plan.when {
            When::Once { at } if at <= self.now() => Err(say!("This time has passed already.")),
            When::Once { at } if at > self.now() + 5 * 366 * DAY => Err(say!("This is too far ahead.")),
            _ => Ok(plan),
        }
    }

    pub fn when_words(&self, plan: &RoutinePlan) -> String {
        plan.when_words(&self.clock.zone())
    }

    /// A new one, from now on.
    pub fn add(&self, plan: RoutinePlan) -> Result<Routine, String> {
        let plan = self.checked(plan)?;
        let now = self.now();
        let routine = Routine { id: random_id(16), plan, on: true, paused_because: None, created_at: now };
        let progress = time::begin(now, &self.clock.zone());
        let kept = Kept { routine: routine.clone(), progress, failures: 0, failed_looks: 0, page: None, note: None, runs: vec![] };
        let added = self
            .change(|book| {
                // Reminders that had their day.
                book.all.retain(|k| !(k.routine.plan.just_remind && !k.routine.on && now > k.progress.at + 7 * DAY));
                let fits = book.all.len() < MOST_ROUTINES;
                if fits {
                    book.all.push(kept);
                }
                fits
            })
            .map_err(|e| say!("The routine could not be saved: {reason}", reason = e))?;
        if !added {
            return Err(say!("There are too many routines. Remove one first."));
        }
        self.wake.notify_one();
        Ok(routine)
    }

    pub fn describe(&self) -> Vec<RoutineInfo> {
        let (now, zone) = (self.now(), self.clock.zone());
        let macros = lock(&self.macros).clone();
        self.read(|book| {
            book.all
                .iter()
                .map(|k| {
                    let plan = &k.routine.plan;
                    let is_used_up = k.is_used_up(now);
                    let next_at = k
                        .routine
                        .on
                        .then(|| time::next(&plan.when, &k.progress, now, &zone))
                        .flatten()
                        .map(|at| if is_used_up { at.max(k.free_again(now)) } else { at })
                        .map(|at| at.max(now));
                    RoutineInfo {
                        routine: k.routine.clone(),
                        next_at,
                        runs: k.runs.iter().rev().cloned().collect(),
                        runs_a_week: plan.runs_a_week(),
                        note: k.note.clone().or_else(|| (is_used_up && next_at.is_some()).then(|| say!("It ran as often as it may in a day."))),
                        looked_at: k.page.as_ref().map(|p| p.at),
                        asks: k.open_run().and_then(|r| macros.get(&r.id)).and_then(|m| m.asks()),
                    }
                })
                .collect()
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    pub fn plan(when: When) -> RoutinePlan {
        RoutinePlan {
            title: "Morning".into(),
            task: "Read the news.".into(),
            skill: None,
            when,
            sites: vec!["news.test".into()],
            connectors: vec![],
            may_act: false,
            ai: None,
            minutes: 10,
            runs_a_day: 4,
            ..RoutinePlan::empty()
        }
    }

    #[test]
    fn a_plan_is_put_in_order() {
        let mut wide = plan(When::PageChange { url: "https://shop.example/item?id=1".into(), minutes: 1, words: String::new() });
        wide.sites = vec!["https://www.News.example/today".into(), "news.example".into(), "127.0.0.1:8124".into(), "g\u{456}thub.com".into()];
        (wide.minutes, wide.runs_a_day) = (9999, 0);
        let wide = wide.checked().unwrap();
        assert_eq!(wide.sites, ["news.example", "127.0.0.1:8124", "xn--gthub-n2e.com", "shop.example"]);
        assert_eq!((wide.minutes, wide.runs_a_day), (60, 1));
        assert!(matches!(wide.when, When::PageChange { minutes: 15, .. }));
        for bad in ["com", "co.uk", "*.com", "*", "", "file:///etc", "javascript:1", "a b"] {
            let mut plan = plan(When::Click);
            plan.sites = vec![bad.into()];
            assert!(plan.checked().is_err(), "{bad}");
        }
        for when in [
            When::Days { days: vec![], at: 1 },
            When::Days { days: vec![9], at: 1 },
            When::Days { days: vec![1], at: 1440 },
            When::PageChange { url: "file:///x".into(), minutes: 60, words: String::new() },
        ] {
            assert!(plan(when.clone()).checked().is_err(), "{when:?}");
        }
    }

    #[test]
    fn a_macro_alone_takes_nothing_of_ai_along() {
        let what = |address: &str, with_ai| {
            let m = RoutineMacro { id: "m1".into(), name: "Offers".into(), address: address.into(), blanks: HashMap::new(), with_ai };
            let all = RoutinePlan { runs_macro: Some(m), connectors: vec!["mail".into()], notes: true, ..plan(When::Click) };
            all.checked()
        };
        let alone = what("https://news.test/offers", false).unwrap();
        assert!(alone.macro_alone().is_some() && alone.may_act);
        assert_eq!((alone.task.as_str(), alone.connectors.len(), alone.notes, alone.ai), ("", 0, false, None));
        let both = what("https://news.test/offers", true).unwrap();
        assert!(both.macro_alone().is_none() && both.may_act && both.notes && !both.task.is_empty());
        assert!(what("https://shop.test/", false).is_err(), "a site it may not open");
        assert!(what("file:///etc/hosts", false).is_err());
    }

    #[test]
    fn the_words_say_when_and_how_often() {
        let words = |when| plan(when).when_words(&TimeZone::UTC);
        assert_eq!(words(When::Days { days: vec![1, 2, 3, 4, 5], at: 545 }), "Every weekday at 09:05");
        assert_eq!(words(When::Days { days: vec![1, 3, 5], at: 0 }), "Every Monday, Wednesday and Friday at 00:00");
        assert_eq!(words(When::Every { minutes: 60 }), "Every hour");
        assert_eq!(words(When::Every { minutes: 90 }), "Every 90 minutes");
        assert_eq!(plan(When::Every { minutes: 60 }).runs_a_week(), 28);
        assert_eq!(plan(When::Days { days: vec![2], at: 0 }).runs_a_week(), 1);
        assert_eq!(plan(When::Click).runs_a_week(), 0);
    }

    #[test]
    fn a_damaged_file_is_kept_and_a_failed_save_changes_nothing() {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("routines.json");
        std::fs::write(&file, "{ oh").unwrap();
        let (news, _heard) = mpsc::unbounded_channel();
        let routines = Routines::open(file.clone(), Arc::new(time::SystemClock::default()), Pace::default(), news);
        assert!(file.with_extension("damaged").exists());
        routines.add(plan(When::Click)).unwrap();
        std::fs::remove_dir_all(dir.path()).unwrap();
        assert!(routines.add(plan(When::Click)).is_err());
        assert_eq!(routines.read(|b| b.all.len()), 1);
    }
}
