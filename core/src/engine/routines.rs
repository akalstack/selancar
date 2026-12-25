//! Lets routines run: waits for the next one that is due, gives it a chat of its own, keeps to its limits and
//! writes down how it ended.

use super::*;
use crate::actions::{BrowserError, StepKind};
use crate::routines::page::Snapshot;
use crate::routines::time::{self, When};
use crate::routines::*;
use crate::say::{count, say};
use crate::store::OfRoutine;
use crate::tools::{clip, untrusted, visible};

/// Runs that work at the same time. Those that wait for the person do not count.
const AT_ONCE: usize = 2;
/// Nothing sleeps longer than this, in case the clock was changed without a word.
const LONGEST_SLEEP: u64 = 900;
/// How long a card of a routine stays open.
const PERSON_PATIENCE: u64 = 12 * 3600;
const TRIES: u32 = 2;
/// A run that was cut off longer ago than this is not worth starting again.
const STILL_FRESH: u64 = 12 * 3600;

const SYSTEM: &str = "\n\nRoutine\nThis task was started by a routine of the person, and nobody is watching. Do it without asking back. When something needs a yes, use the tool anyway: a card opens and waits for the person. End with a short result that says what is new or what was done, the most important first. If there is nothing to tell, say so in one sentence.";

pub(super) fn system_of(connectors: &[String], skills: &str, memory: &str, has_notes: bool, record: &Record) -> String {
    let system = system(connectors, skills, memory, has_notes);
    if record.routine.is_some() { system + SYSTEM } else { system }
}

impl Inner {
    /// Runs as long as the engine. Without a routine that waits for a time it sleeps until something changes.
    pub(super) async fn keep_time(me: Weak<Inner>, shared: Arc<Shared>) {
        loop {
            let changed = shared.routines.wake.notified();
            let Some(inner) = me.upgrade() else { return };
            shared.routines.looks.0.fetch_add(1, Ordering::SeqCst);
            let next = inner.start_what_is_due();
            shared.routines.looks.1.fetch_add(1, Ordering::SeqCst);
            drop(inner);
            match next {
                None => changed.await,
                Some(at) => {
                    let wait = at.saturating_sub(shared.routines.now()).clamp(1, LONGEST_SLEEP);
                    tokio::select! {
                        _ = tokio::time::sleep(Duration::from_secs(wait)) => {}
                        _ = changed => {}
                    }
                }
            }
        }
    }

    pub(super) fn routines_must_be_on(&self) -> Result<()> {
        self.must_be_on()?;
        if self.shared.common.settings().routines_on { Ok(()) } else { Err(other(say!("Routines are turned off in Settings."))) }
    }

    /// Whether this one may run now. A macro alone has nothing to do with AI, so its switches do not count.
    fn may_run(&self, plan: &RoutinePlan) -> Result<()> {
        if plan.macro_alone().is_none() {
            return self.routines_must_be_on();
        }
        if self.shared.routines.quitting.load(Ordering::SeqCst) { Err(EngineError::AiIsOff) } else { Ok(()) }
    }

    fn with_own_connectors(&self, mut plan: RoutinePlan) -> RoutinePlan {
        let settings = lock(&self.shared.settings);
        plan.connectors.retain(|id| settings.connectors.iter().any(|c| c.id == *id));
        plan
    }

    /// Starts everything that is due and has room, and says when to look again.
    fn start_what_is_due(self: &Arc<Self>) -> Option<u64> {
        // One profile after the other, because they share the room.
        let _turn = lock(&self.house.turn);
        let routines = &self.shared.routines;
        if routines.quitting.load(Ordering::SeqCst) {
            return None;
        }
        let has_ai = self.routines_must_be_on().is_ok();
        let (now, zone) = (routines.now(), routines.clock.zone());
        let mut room = AT_ONCE.saturating_sub(self.house.profiles().iter().map(|p| p.busy_runs()).sum());
        let is_paused = self.shared.common.settings().routines_paused;
        let mut next: Option<u64> = None;
        let mut soon = |at: u64| next = Some(next.map_or(at, |n: u64| n.min(at)));

        // First what already stands in line, then what is due now.
        let may_start = |r: &&Run| r.state == RunState::Waiting && (!is_paused || r.why == RunWhy::Click);
        let ids: Vec<(String, Option<String>)> = routines.read(|b| {
            b.all
                .iter()
                .filter(|k| has_ai || k.routine.plan.macro_alone().is_some())
                .map(|k| (k.routine.id.clone(), k.runs.iter().find(may_start).map(|r| r.id.clone())))
                .collect()
        });
        for (routine, run) in &ids {
            if let Some(run) = run.as_ref().filter(|_| room > 0)
                && self.start_run(routine, run)
            {
                room -= 1;
            }
        }
        if is_paused {
            return None;
        }
        for (id, _) in ids {
            let Some(mut kept) = routines.read(|b| b.all.iter().find(|k| k.routine.id == id).cloned()) else { continue };
            if !kept.routine.on || kept.open_run().is_some() {
                continue;
            }
            let when = kept.routine.plan.when.clone();
            let before = kept.progress.clone();
            // One that runs once must not run again because a clock was set back.
            if !matches!(when, When::Once { .. }) {
                time::repair(&mut kept.progress, now, &zone);
            }
            if kept.progress != before {
                let fixed = kept.progress.clone();
                let _ = routines.change_one(&id, |k| k.progress = fixed);
            }
            if kept.is_used_up(now) {
                if when != When::Click {
                    soon(kept.free_again(now));
                }
                continue;
            }
            match time::due(&when, &kept.progress, now, &zone) {
                Some(due) if matches!(when, When::PageChange { .. }) => {
                    self.look_at_page(&id, due.progress);
                    soon(now + u64::from(FEWEST_MINUTES) * 60);
                }
                Some(due) => {
                    // It keeps its place, since its time only counts as handled once it starts.
                    if room == 0 {
                        continue;
                    }
                    let run = Run::new(if due.late { RunWhy::Late } else { RunWhy::Time }, now);
                    let run_id = run.id.clone();
                    let saved = routines.change_one(&id, |k| {
                        k.progress = due.progress;
                        k.routine.on = !matches!(when, When::Once { .. });
                        k.runs.push(run);
                    });
                    match saved {
                        Ok(_) => {
                            if self.start_run(&id, &run_id) {
                                room -= 1;
                            }
                            soon(now + 60);
                        }
                        // The disk is full, perhaps. Later is better than a run that nobody remembers.
                        Err(_) => soon(now + 300),
                    }
                }
                None => {
                    if let Some(at) = time::next(&when, &kept.progress, now, &zone) {
                        soon(at);
                    }
                }
            }
        }
        next
    }

    /// They were turned off. What is under way ends at once.
    pub(super) async fn stop_routines(&self) {
        let sessions: Vec<_> = lock(&self.sessions).values().filter(|s| lock(&s.state.record).routine.is_some()).cloned().collect();
        for session in sessions {
            self.halt(&session).await;
        }
        let now = self.shared.routines.now();
        if self.shared.routines.read(|b| b.all.iter().any(|k| k.open_run().is_some())) {
            let _ = self.shared.routines.change(|b| {
                let with_ai = b.all.iter_mut().filter(|k| k.routine.plan.macro_alone().is_none());
                for run in with_ai.flat_map(|k| &mut k.runs).filter(|r| r.state == RunState::Waiting) {
                    (run.state, run.ended_at) = (RunState::Stopped, Some(now));
                }
            });
        }
    }

    fn busy_runs(&self) -> usize {
        let macros = lock(&self.shared.routines.macros).values().filter(|m| m.asks().is_none()).count();
        let sessions = lock(&self.sessions);
        let chats = sessions
            .values()
            .filter(|s| lock(&s.state.record).routine.is_some() && lock(&s.state.running).is_some())
            .filter(|s| s.state.question().is_none() && !*s.state.paused.borrow())
            .count();
        macros + chats
    }

    /// Gives a run its own chat and lets the AI begin. False when it could not start, which is written down.
    fn start_run(self: &Arc<Self>, routine: &str, run: &str) -> bool {
        let routines = &self.shared.routines;
        let extra = lock(&routines.extras).remove(run);
        let chat = random_id(20);
        let Some(plan) = routines.plan_of(routine) else { return false };
        if plan.just_remind {
            self.end_run(routine, run, RunState::Done, clip(&visible(&plan.task), 300));
            return false;
        }
        if let Some(macro_alone) = plan.macro_alone().cloned() {
            return self.start_macro(routine, run, plan, macro_alone);
        }
        let ai = plan.ai.clone().or(ai_for(AiWork::Routines, &self.shared.common.settings().shown()));
        let now = now();
        let mut record = Record {
            waiting: vec![],
            id: chat.clone(),
            title: plan.title.clone(),
            created_at: now,
            updated_at: now,
            ai: ai.unwrap_or(AiChoice::app(AiKind::ClaudeCode)),
            mode: Mode::Auto,
            messages: vec![],
            memory: Default::default(),
            summary: None,
            undo: BTreeMap::new(),
            connectors: plan.connectors.clone(),
            routine: Some(OfRoutine { id: routine.to_owned(), sites: plan.sites.clone(), may_act: plan.may_act, notes: plan.notes }),
            outside: None,
        };
        for site in &plan.sites {
            for address in [format!("https://{site}"), format!("http://{site}")] {
                record.memory.person_sites.extend(site::site_of_text(&address));
            }
        }
        if let (Some(_), When::PageChange { url, .. }) = (&extra, &plan.when) {
            // The page was read for it, perhaps while signed in.
            record.memory.read_a_page = true;
            record.memory.private_sources.extend(site::site_of_text(url));
        }
        // The chat is there first, so whoever hears of the run can open it.
        if self.shared.store.save(&record).is_err() {
            self.end_run(routine, run, RunState::Failed { reason: say!("The chat could not be saved. The disk may be full.") }, String::new());
            return false;
        }
        // From here on it counts as started, whatever happens next.
        let begun = routines.change_one(routine, |k| {
            let found = k.runs.iter_mut().find(|r| r.id == run)?;
            (found.state, found.tries) = (RunState::Running, found.tries + 1);
            let old = found.chat.replace(chat.clone());
            let more = k.runs.len().saturating_sub(KEPT_RUNS);
            let gone: Vec<String> = k.runs.drain(..more).filter_map(|r| r.chat).chain(old).collect();
            Some(gone)
        });
        let Ok(Some(Some(gone))) = begun else { return false };
        let me = self.clone();
        self.handle.spawn(async move {
            for chat in gone {
                let _ = me.delete(&chat).await;
            }
        });

        let session = self.add(record);
        let skill = plan.skill.as_ref().map(|id| self.skill(id).map(|s| MessageSkill { id: s.id, title: s.skill.title, ways: vec![] })).transpose();
        let started = skill.and_then(|skill| self.start(&session, Outgoing { text: words_of(&plan), skill, ..Default::default() }, extra));
        match started {
            Err(e) => {
                self.end_run(routine, run, RunState::Failed { reason: e.to_string() }, String::new());
                false
            }
            Ok(()) => {
                let (me, routine, run) = (self.clone(), routine.to_owned(), run.to_owned());
                self.handle.spawn(async move { me.watch(session, routine, run, plan).await });
                true
            }
        }
    }

    /// The app does the macro. There is no chat, no AI is started, and nothing is sent to one.
    fn start_macro(self: &Arc<Self>, routine: &str, run: &str, plan: RoutinePlan, what: RoutineMacro) -> bool {
        let routines = &self.shared.routines;
        let begun = routines.change_one(routine, |k| {
            let found = k.runs.iter_mut().find(|r| r.id == run)?;
            (found.state, found.tries) = (RunState::Running, found.tries + 1);
            let more = k.runs.len().saturating_sub(KEPT_RUNS);
            Some(k.runs.drain(..more).filter_map(|r| r.chat).collect::<Vec<_>>())
        });
        let Ok(Some(Some(gone))) = begun else { return false };
        let work = MacroWork::default();
        lock(&routines.macros).insert(run.to_owned(), work.clone());
        let (me, routine, run) = (self.clone(), routine.to_owned(), run.to_owned());
        self.handle.spawn(async move {
            for chat in gone {
                let _ = me.delete(&chat).await;
            }
            let (end, result) = me.watch_macro(&routine, &run, &plan, what, &work).await;
            lock(&me.shared.routines.macros).remove(&run);
            // Selancar ends. The next start writes down that this run was cut off.
            if !me.shared.routines.quitting.load(Ordering::SeqCst) {
                me.end_run(&routine, &run, end, result);
            }
        });
        true
    }

    /// Keeps a macro within its time. Whoever waits for the person does not use it up.
    async fn watch_macro(&self, routine: &str, run: &str, plan: &RoutinePlan, what: RoutineMacro, work: &MacroWork) -> (RunState, String) {
        let pace = self.shared.routines.pace;
        let job = self.shared.browser.run_macro(run.to_owned(), what, plan.sites.clone());
        tokio::pin!(job);
        let (mut worked, mut waited) = (0, 0);
        let mut told = None;
        loop {
            tokio::select! {
                done = &mut job => return match done {
                    Ok(text) => (RunState::Done, clip(&visible(&text), 300)),
                    Err(BrowserError::NotPossible { reason }) => (RunState::Failed { reason }, String::new()),
                    Err(e) => (RunState::Failed { reason: e.to_string() }, String::new()),
                },
                _ = work.stop.stopped() => return (RunState::Stopped, String::new()),
                _ = tokio::time::sleep(pace.tick) => {}
            }
            let question = work.asks();
            if question.is_some() {
                waited += pace.counts;
            } else {
                (worked, waited) = (worked + pace.counts, 0);
            }
            if question != told {
                told = question.clone();
                // Another one may work while this one waits.
                self.house.wake_all();
                if let Some(question) = question {
                    let title = plan.title.clone();
                    self.shared.routines.tell(RoutineNews::NeedsYou { routine: routine.to_owned(), chat: None, title, question });
                }
            }
            if worked > u64::from(plan.minutes) * 60 {
                let reason = count!(plan.minutes, "It took longer than 1 minute.", "It took longer than {n} minutes.");
                return (RunState::Failed { reason }, String::new());
            }
            if waited > PERSON_PATIENCE {
                return (RunState::Failed { reason: say!("It waited for your answer for 12 hours.") }, String::new());
            }
        }
    }

    /// Keeps a run within its time, and writes down how it ended.
    async fn watch(self: Arc<Self>, session: Arc<Session>, routine: String, run: String, plan: RoutinePlan) {
        let pace = self.shared.routines.pace;
        let state = &session.state;
        let (mut worked, mut waited) = (0, 0);
        let mut told = None;
        let mut cut_off = None;
        loop {
            let ended = session.ended.notified();
            if lock(&state.running).is_none() {
                break;
            }
            tokio::select! {
                _ = ended => continue,
                _ = tokio::time::sleep(pace.tick) => {}
            }
            let question = state.question();
            if question.is_some() || *state.paused.borrow() {
                waited += pace.counts;
            } else {
                (worked, waited) = (worked + pace.counts, 0);
            }
            if let Some(q) = question
                && told.as_ref() != Some(&q.id)
            {
                told = Some(q.id);
                // Another one may work while this one waits.
                self.house.wake_all();
                self.shared.routines.tell(RoutineNews::NeedsYou {
                    routine: routine.clone(),
                    chat: Some(state.id.clone()),
                    title: plan.title.clone(),
                    question: q.title,
                });
            }
            let why = if worked > u64::from(plan.minutes) * 60 {
                Some(count!(plan.minutes, "It took longer than 1 minute.", "It took longer than {n} minutes."))
            } else if waited > PERSON_PATIENCE {
                Some(say!("It waited for your answer for 12 hours."))
            } else {
                None
            };
            if why.is_some() {
                cut_off = why;
                self.halt(&session).await;
            }
        }
        // Selancar ends. The next start finds out what became of this run.
        if self.shared.routines.quitting.load(Ordering::SeqCst) {
            return;
        }
        let (end, result) = ending_of(&lock(&state.record));
        let end = match cut_off {
            Some(reason) => RunState::Failed { reason },
            None => end.unwrap_or(RunState::Stopped),
        };
        self.end_run(&routine, &run, end, result);
        // Its AI app is not needed for a follow-up. Nobody waits here.
        if let Some((_, mut backend)) = session.backend.lock().await.take() {
            backend.close().await;
        }
    }

    fn end_run(&self, routine: &str, run: &str, state: RunState, result: String) {
        let routines = &self.shared.routines;
        let now = routines.now();
        let told = routines.change_one(routine, |k| {
            let found = k.runs.iter_mut().find(|r| r.id == run)?;
            (found.state, found.result, found.ended_at) = (state.clone(), result.clone(), Some(now));
            let chat = found.chat.clone();
            match &state {
                RunState::Done => k.failures = 0,
                RunState::Failed { .. } => k.failures += 1,
                _ => {}
            }
            let title = k.routine.plan.title.clone();
            let mut paused = None;
            if let RunState::Failed { reason } = &state
                && k.failures >= FAILURES
                && k.routine.on
                && k.routine.plan.when != When::Click
            {
                k.routine.on = false;
                k.failures = 0;
                let why = say!("It failed {n} times in a row. The last time: {reason}", n = FAILURES, reason);
                k.routine.paused_because = Some(why.clone());
                paused = Some(why);
            }
            Some((title, chat, paused))
        });
        if let Ok(Some(Some((title, chat, paused)))) = told {
            routines.tell(match paused {
                Some(reason) => RoutineNews::Paused { routine: routine.to_owned(), title, reason },
                None => RoutineNews::Ended { routine: routine.to_owned(), chat, title, state, result },
            });
        }
        self.house.wake_all();
    }

    // Pages

    /// Looks at the page of a routine without AI. Only a change starts a run.
    fn look_at_page(self: &Arc<Self>, id: &str, progress: time::Progress) {
        let routines = &self.shared.routines;
        if !lock(&routines.looking).insert(id.to_owned()) {
            return;
        }
        let (me, id) = (self.clone(), id.to_owned());
        self.handle.spawn(async move {
            me.look_now(&id, progress).await;
            lock(&me.shared.routines.looking).remove(&id);
            me.shared.routines.wake.notify_one();
        });
    }

    async fn look_now(self: &Arc<Self>, id: &str, progress: time::Progress) {
        let routines = &self.shared.routines;
        // Counted first, so a page that ends Selancar is not opened again and again.
        let Ok(Some(plan)) = routines.change_one(id, |k| {
            k.progress = progress;
            k.routine.plan.clone()
        }) else {
            return;
        };
        let When::PageChange { url, words, .. } = &plan.when else { return };
        let look = tokio::time::timeout(Duration::from_secs(90), self.shared.browser.check_page(id.to_owned(), url.clone())).await;
        let look = look.unwrap_or(Err(BrowserError::CouldNotLoad { reason: say!("It took too long.") }));
        let now = routines.now();
        let seen = match look {
            // A page that sends you to its sign-in says nothing about what is watched.
            Ok(page) if site::site_of_text(&page.url) != site::site_of_text(url) => {
                Err(say!("The page leads to {site} now. You may have to sign in there again.", site = site::site_of_text(&page.url).unwrap_or_default()))
            }
            Ok(page) => Ok(Snapshot::of(&page.text, now)),
            Err(e) => Err(say!("The page could not be looked at: {reason}", reason = e)),
        };
        let _ = routines.change_one(id, |k| {
            // The person changed or stopped it meanwhile.
            if k.routine.plan.when != plan.when || !k.routine.on || k.open_run().is_some() {
                return;
            }
            let new = match seen {
                Err(why) => {
                    k.failed_looks += 1;
                    k.note = Some(why.clone());
                    if k.failed_looks >= FAILED_LOOKS {
                        k.failed_looks = 0;
                        k.routine.on = false;
                        k.routine.paused_because = Some(why.clone());
                        routines.tell(RoutineNews::Paused { routine: id.to_owned(), title: k.routine.plan.title.clone(), reason: why });
                    }
                    return;
                }
                Ok(new) => new,
            };
            (k.failed_looks, k.note) = (0, None);
            let Some(change) = k.page.as_ref().map(|old| old.change(&new, words)) else {
                // The first look is what later ones are compared with.
                k.page = Some(new);
                return;
            };
            k.page = Some(new);
            if let Some(change) = change {
                let run = Run::new(RunWhy::PageChanged, now);
                let text = untrusted(url, &change.text());
                lock(&routines.extras).insert(
                    run.id.clone(),
                    format!(
                        "This is what changed on {url} since the last look:
{text}"
                    ),
                );
                k.runs.push(run);
            }
        });
    }

    // After a start of Selancar

    /// Runs that were cut off by a quit or a crash. One that had not done anything yet starts once more.
    pub(super) fn recover_runs(&self) {
        let routines = &self.shared.routines;
        let store = &self.shared.store;
        // The power went between the chat of a run and the run itself.
        let is_empty = routines.read(|b| b.all.is_empty());
        for chat in store.list().into_iter().filter(|c| c.routine.is_some() && !is_empty) {
            if !routines.read(|b| b.all.iter().flat_map(|k| &k.runs).any(|r| r.chat.as_ref() == Some(&chat.id))) {
                let _ = store.delete(&chat.id);
            }
        }
        if !routines.read(|b| b.all.iter().any(|k| k.open_run().is_some())) {
            return;
        }
        let (now, zone) = (routines.now(), routines.clock.zone());
        let _ = routines.change(|book| {
            for kept in &mut book.all {
                // Its next time has come as well, so that run does the work of both.
                let is_due = time::due(&kept.routine.plan.when, &kept.progress, now, &zone).is_some();
                let is_on = kept.routine.on || kept.routine.plan.when == When::Click;
                let is_macro = kept.routine.plan.macro_alone().is_some();
                for run in kept.runs.iter_mut().filter(|r| r.state.is_open()) {
                    let record = run.chat.as_ref().and_then(|c| store.load(c).ok());
                    let (end, result) = record.as_ref().map(ending_of).unwrap_or_default();
                    // Nobody wrote down how far a macro came, so it may have done something.
                    let acted = record.as_ref().is_some_and(has_acted) || is_macro && run.state == RunState::Running;
                    if end == Some(RunState::Done) {
                        (run.state, run.result, run.ended_at) = (RunState::Done, result, Some(now));
                        kept.failures = 0;
                    } else if !acted && run.tries < TRIES && is_on && !is_due && now.saturating_sub(run.started_at) < STILL_FRESH {
                        run.state = RunState::Waiting;
                    } else {
                        (run.state, run.result, run.ended_at) = (RunState::Interrupted, result, Some(now));
                    }
                }
            }
        });
    }
}

/// What AI is told: the macro first, then what the person wrote.
fn words_of(plan: &RoutinePlan) -> String {
    let Some(m) = &plan.runs_macro else { return plan.task.clone() };
    let mut lines = vec![say!("Open {address} and run my macro “{name}”. Tell me what it gave back.", address = m.address, name = m.name)];
    let mut blanks: Vec<_> = m.blanks.iter().collect();
    blanks.sort();
    lines.extend(blanks.into_iter().map(|(name, value)| format!("“{name}”: {value}")));
    if !plan.task.is_empty() {
        lines.push(plan.task.clone());
    }
    lines.join("\n")
}

/// How the last answer of a run ended, and what it said.
fn ending_of(record: &Record) -> (Option<RunState>, String) {
    let Some(answer) = record.messages.iter().rfind(|m| m.author == Author::Ai) else { return (None, String::new()) };
    let last_words = answer.parts.iter().rev().find_map(|p| if let MessagePart::Text { text } = p { Some(clip(&visible(text), 300)) } else { None });
    let state = match &answer.ending {
        None | Some(Ending::Stopped) => None,
        Some(Ending::Done) => Some(RunState::Done),
        Some(Ending::StepLimit) => Some(RunState::Failed { reason: say!("It needed too many steps.") }),
        Some(Ending::Stuck { reason }) => Some(RunState::Failed { reason: reason.clone() }),
        Some(Ending::Failed { problem }) => Some(RunState::Failed { reason: problem.text.clone() }),
    };
    (state, last_words.unwrap_or_default())
}

/// Whether a run may have changed something in the world. When it is unclear, it did.
fn has_acted(record: &Record) -> bool {
    record.messages.iter().flat_map(|m| &m.parts).any(|p| match p {
        MessagePart::Step { step } => {
            let looks = matches!(
                step.kind,
                StepKind::Read | StepKind::Look | StepKind::Scroll | StepKind::Open | StepKind::Search | StepKind::Back | StepKind::Find | StepKind::Show
            ) || step.kind == StepKind::Connector && !step.important;
            !looks && !matches!(step.state, StepState::NotAllowed | StepState::WaitingForPerson)
        }
        _ => false,
    })
}

#[uniffi::export]
impl Engine {
    /// All routines, oldest first.
    pub async fn routines(&self) -> Result<Vec<RoutineInfo>> {
        self.on_disk(|inner| Ok(inner.shared.routines.describe())).await
    }

    /// Puts a plan in order without saving it, or says what is wrong.
    pub fn check_routine(&self, plan: RoutinePlan) -> Result<RoutinePlan> {
        self.inner.shared.routines.checked(plan).map_err(other)
    }

    pub fn routine_words(&self, plan: RoutinePlan) -> String {
        self.inner.shared.routines.when_words(&plan)
    }

    pub fn routine_runs_a_week(&self, plan: RoutinePlan) -> u32 {
        plan.runs_a_week()
    }

    /// A draft from the person's own sentence, without an AI.
    pub fn guess_routine(&self, text: String) -> RoutinePlan {
        words::guess(&text)
    }

    /// What to ask an AI, so that `read_routine` understands its answer.
    pub fn routine_question(&self, text: String) -> String {
        words::question(&text)
    }

    pub fn read_routine(&self, answer: String) -> Result<RoutinePlan> {
        words::read(&answer).map_err(other)
    }

    pub async fn add_routine(&self, plan: RoutinePlan) -> Result<Routine> {
        self.on_disk(move |inner| {
            inner.may_run(&plan)?;
            let plan = inner.with_own_connectors(plan);
            inner.shared.routines.add(plan).map_err(other)
        })
        .await
    }

    /// Changes one. A run under way keeps what it began with.
    pub async fn change_routine(&self, id: String, plan: RoutinePlan) -> Result<()> {
        self.on_disk(move |inner| {
            let routines = &inner.shared.routines;
            let is_new_time = routines.plan_of(&id).is_some_and(|old| old.when != plan.when);
            let plan = if is_new_time { routines.checked(plan) } else { plan.checked() };
            let plan = inner.with_own_connectors(plan.map_err(other)?);
            let fresh = time::begin(routines.now(), &routines.clock.zone());
            let done = routines.change_one(&id, |k| {
                if k.routine.plan.when != plan.when {
                    // A new time begins now, and another page has nothing to be compared with.
                    (k.progress, k.page, k.note, k.failed_looks) = (fresh, None, None, 0);
                    // It turned itself off after its one run.
                    k.routine.on |= matches!(plan.when, When::Once { .. });
                }
                k.routine.plan = plan;
            })?;
            routines.wake.notify_one();
            done.ok_or_else(no_routine)
        })
        .await
    }

    pub async fn set_routine_on(&self, id: String, on: bool) -> Result<()> {
        self.on_disk(move |inner| {
            let routines = &inner.shared.routines;
            if on && matches!(routines.plan_of(&id).map(|p| p.when), Some(When::Once { at }) if at <= routines.now()) {
                return Err(other(say!("This time has passed already.")));
            }
            let fresh = time::begin(routines.now(), &routines.clock.zone());
            let done = routines.change_one(&id, |k| {
                if on && !k.routine.on {
                    // What passed while it was off is not made up for.
                    k.progress = fresh;
                    (k.failures, k.failed_looks, k.note) = (0, 0, None);
                }
                k.routine.on = on;
                k.routine.paused_because = None;
            })?;
            routines.wake.notify_one();
            done.ok_or_else(no_routine)
        })
        .await
    }

    /// Runs one now, also when it is off.
    pub async fn run_routine(&self, id: String) -> Result<()> {
        self.on_disk(move |inner| {
            let routines = &inner.shared.routines;
            inner.may_run(&routines.plan_of(&id).ok_or_else(no_routine)?)?;
            let now = routines.now();
            let done = routines.change_one(&id, |k| {
                if k.open_run().is_some() {
                    return false;
                }
                k.runs.push(Run::new(RunWhy::Click, now));
                true
            })?;
            routines.wake.notify_one();
            match done {
                None => Err(no_routine()),
                Some(false) => Err(other(say!("It is already running."))),
                Some(true) => Ok(()),
            }
        })
        .await
    }

    /// Stops the run under way, or takes it out of the line.
    pub async fn stop_routine(&self, id: String) -> Result<()> {
        self.on_disk(move |inner| {
            let routines = &inner.shared.routines;
            let now = routines.now();
            let chat = routines.change_one(&id, |k| {
                let run = k.runs.iter_mut().find(|r| r.state.is_open())?;
                if run.state == RunState::Waiting {
                    (run.state, run.ended_at) = (RunState::Stopped, Some(now));
                    return None;
                }
                if let Some(work) = lock(&routines.macros).get(&run.id) {
                    work.stop.stop();
                }
                run.chat.clone()
            })?;
            if let Some(session) = chat.flatten().and_then(|c| lock(&inner.sessions).get(&c).cloned()) {
                inner.stop(&session);
            }
            Ok(())
        })
        .await
    }

    /// Removes a routine, its runs and what they wrote.
    pub async fn remove_routine(&self, id: String) -> Result<()> {
        let inner = self.inner.clone();
        self.on_core(async move {
            let runs = inner.shared.routines.change(|book| {
                let at = book.all.iter().position(|k| k.routine.id == id)?;
                Some(book.all.remove(at).runs)
            })?;
            let runs = runs.unwrap_or_default();
            for work in runs.iter().filter_map(|r| lock(&inner.shared.routines.macros).get(&r.id).cloned()) {
                work.stop.stop();
            }
            for chat in runs.into_iter().filter_map(|r| r.chat) {
                inner.delete(&chat).await?;
            }
            Ok(())
        })
        .await
    }

    /// A plan made from a chat, for the person to look through. Its sites are those the chat went to.
    pub async fn routine_from_chat(&self, chat: String) -> Result<RoutinePlan> {
        self.on_disk(move |inner| {
            let session = inner.session(&chat)?;
            let record = lock(&session.state.record).clone();
            let last = record.messages.iter().rfind(|m| m.author == Author::Person);
            let (task, skill) = (last.map(Message::text).unwrap_or_default(), last.and_then(|m| m.skill.as_ref()).map(|s| s.id.clone()));
            let mut sites: Vec<String> = vec![];
            for message in &record.messages {
                sites.extend(message.only_sites.iter().cloned());
                for part in &message.parts {
                    if let MessagePart::Step { step } = part
                        && matches!(step.state, StepState::Done)
                        && let Some(url) = &step.url
                        && let Some(site) = site_name(url)
                    {
                        sites.push(site);
                    }
                }
            }
            let mut seen = std::collections::HashSet::new();
            sites.retain(|s| seen.insert(s.clone()));
            sites.truncate(20);
            Ok(RoutinePlan {
                title: record.title.clone(),
                task,
                skill,
                sites,
                connectors: record.connectors.clone(),
                ai: Some(record.ai.clone()),
                ..RoutinePlan::empty()
            })
        })
        .await
    }

    /// A macro of a routine waits for the person before a step that counts, or goes on when `question` is nil.
    pub fn macro_asks(&self, run: String, question: Option<String>) {
        let routines = &self.inner.shared.routines;
        let Some(work) = lock(&routines.macros).get(&run).cloned() else { return };
        work.ask(question);
        routines.tell(RoutineNews::Changed);
    }

    /// The app calls this when the computer woke up, or its clock or zone changed. `zone` is a name such as
    /// "Asia/Jakarta".
    pub fn look_at_clock(&self, zone: Option<String>) {
        let routines = &self.inner.shared.routines;
        if let Some(zone) = zone {
            routines.clock.moved(&zone);
        }
        routines.wake.notify_one();
    }
}

impl Engine {
    /// For tests, which must not guess how long it takes: how many looks at the clock have begun, and whether all of
    /// them are done, with the pages they led to.
    #[doc(hidden)]
    pub fn looks_at_clock(&self) -> (usize, bool) {
        let routines = &self.inner.shared.routines;
        let done = routines.looks.1.load(Ordering::SeqCst);
        let has_pages = !lock(&routines.looking).is_empty();
        let begun = routines.looks.0.load(Ordering::SeqCst);
        (begun, begun == done && !has_pages)
    }
}

fn no_routine() -> EngineError {
    other(say!("This routine was removed."))
}
