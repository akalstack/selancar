//! The order of the steps of one chat. Steps on different pages may run beside each other, steps on the same page never,
//! and what changes something that all pages share runs alone. Without steps that arrive together, everything goes one
//! after the other, as it is written.

use crate::broker::lock;
use std::collections::HashSet;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use tokio::sync::Notify;

/// More would not help: the sites, the Mac and the person who follows are the limit then.
pub const MOST_PAGES: usize = 4;

/// What a step needs for itself.
#[derive(Debug, Clone, PartialEq)]
pub enum Lane {
    /// Tabs, settings, questions, and everything that means "the current page".
    Alone,
    /// This tab, by its id.
    Page(String),
    /// A tab that is still to be made.
    NewPage,
}

impl Lane {
    fn is_against(&self, other: &Lane) -> bool {
        match (self, other) {
            (Lane::Alone, _) | (_, Lane::Alone) => true,
            (Lane::Page(a), Lane::Page(b)) => a == b,
            _ => false,
        }
    }
}

struct Entry {
    ticket: u64,
    lane: Lane,
    /// Another page was worked on at the same time.
    met: bool,
}

#[derive(Default)]
struct State {
    next: u64,
    waiting: Vec<Entry>,
    running: Vec<Entry>,
    /// Pages the person has taken over.
    held: HashSet<String>,
}

impl State {
    fn is_held(&self, lane: &Lane) -> bool {
        matches!(lane, Lane::Page(tab) if self.held.contains(tab))
    }

    /// Lets in all that may go now, the oldest first. Nobody passes something older that is against it, except what
    /// waits for the person.
    fn advance(&mut self, limit: usize) {
        let mut i = 0;
        while i < self.waiting.len() {
            let lane = &self.waiting[i].lane;
            let is_free = self.running.len() < limit.max(1)
                && !self.is_held(lane)
                && !self.running.iter().any(|r| r.lane.is_against(lane))
                && !self.waiting[..i].iter().any(|w| !self.is_held(&w.lane) && w.lane.is_against(lane));
            if !is_free {
                i += 1;
                continue;
            }
            let mut entry = self.waiting.remove(i);
            if !self.running.is_empty() {
                entry.met = true;
                self.running.iter_mut().for_each(|r| r.met = true);
            }
            self.running.push(entry);
        }
    }
}

/// What the task does as a whole.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Rest {
    Idle,
    Working,
    /// All that is left to do is on pages the person has.
    Held,
}

pub struct Lanes {
    state: Mutex<State>,
    changed: Notify,
    limit: Arc<AtomicUsize>,
}

impl Lanes {
    /// - `limit` may change at any time, for example when the Mac is low on memory. What runs already goes on.
    pub fn new(limit: Arc<AtomicUsize>) -> Self {
        Self { state: Mutex::default(), changed: Notify::new(), limit }
    }

    fn change<R>(&self, change: impl FnOnce(&mut State) -> R) -> R {
        let result = {
            let mut state = lock(&self.state);
            let result = change(&mut state);
            state.advance(self.limit.load(Ordering::Relaxed));
            result
        };
        self.changed.notify_waiters();
        result
    }

    /// Puts a step into the line, in the order of the calls.
    pub fn join(&self, lane: Lane) -> Pass<'_> {
        let ticket = self.change(|state| {
            state.next += 1;
            let ticket = state.next;
            state.waiting.push(Entry { ticket, lane, met: false });
            ticket
        });
        Pass { lanes: self, ticket }
    }

    /// The person took this page over, or gave it back.
    pub fn hold(&self, tab: &str, is_held: bool) {
        self.change(|state| if is_held { state.held.insert(tab.to_owned()) } else { state.held.remove(tab) });
    }

    pub fn let_all_go(&self) {
        self.change(|state| state.held.clear());
    }

    pub fn rest(&self) -> Rest {
        let state = lock(&self.state);
        match () {
            _ if !state.running.is_empty() => Rest::Working,
            _ if state.waiting.iter().any(|w| state.is_held(&w.lane)) => Rest::Held,
            _ => Rest::Idle,
        }
    }

    /// How many new tabs are opened right now.
    pub fn openings(&self) -> usize {
        lock(&self.state).running.iter().filter(|r| r.lane == Lane::NewPage).count()
    }
}

/// The place of one step in the line. It is free again when this goes, also when the step was stopped.
pub struct Pass<'a> {
    lanes: &'a Lanes,
    ticket: u64,
}

impl Pass<'_> {
    /// Waits until the step may begin.
    pub async fn begin(&self) {
        loop {
            let changed = self.lanes.changed.notified();
            tokio::pin!(changed);
            // From here on no news is missed.
            changed.as_mut().enable();
            if lock(&self.lanes.state).running.iter().any(|r| r.ticket == self.ticket) {
                return;
            }
            changed.await;
        }
    }

    pub fn met_another(&self) -> bool {
        lock(&self.lanes.state).running.iter().any(|r| r.ticket == self.ticket && r.met)
    }
}

impl Drop for Pass<'_> {
    fn drop(&mut self) {
        self.lanes.change(|state| {
            state.waiting.retain(|e| e.ticket != self.ticket);
            state.running.retain(|e| e.ticket != self.ticket);
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn lanes(limit: usize) -> Lanes {
        Lanes::new(Arc::new(AtomicUsize::new(limit)))
    }

    fn page(tab: &str) -> Lane {
        Lane::Page(tab.into())
    }

    fn runs(pass: &Pass<'_>) -> bool {
        lock(&pass.lanes.state).running.iter().any(|r| r.ticket == pass.ticket)
    }

    #[test]
    fn different_pages_run_together_and_one_page_never_twice() {
        let lanes = lanes(4);
        let (a, b, again, new) = (lanes.join(page("a")), lanes.join(page("b")), lanes.join(page("a")), lanes.join(Lane::NewPage));
        assert_eq!([&a, &b, &again, &new].map(runs), [true, true, false, true]);
        assert!(a.met_another() && b.met_another());
        drop(a);
        assert!(runs(&again));
    }

    #[test]
    fn what_changes_all_pages_runs_alone_and_keeps_its_place() {
        let lanes = lanes(4);
        let (a, alone, b) = (lanes.join(page("a")), lanes.join(Lane::Alone), lanes.join(page("b")));
        assert_eq!([&a, &alone, &b].map(runs), [true, false, false]);
        drop(a);
        assert_eq!([&alone, &b].map(runs), [true, false]);
        assert!(!alone.met_another());
        drop(alone);
        assert!(runs(&b));
    }

    #[test]
    fn no_more_than_the_limit_and_the_oldest_first() {
        let limit = Arc::new(AtomicUsize::new(2));
        let lanes = Lanes::new(limit.clone());
        let all: Vec<_> = ["a", "b", "c", "d"].map(|t| lanes.join(page(t))).into_iter().collect();
        assert_eq!(all.iter().map(runs).collect::<Vec<_>>(), [true, true, false, false]);
        limit.store(1, Ordering::Relaxed);
        let mut all = all.into_iter();
        drop(all.next());
        let left: Vec<_> = all.collect();
        assert_eq!(left.iter().map(runs).collect::<Vec<_>>(), [true, false, false], "what ran goes on, and nothing new comes");
    }

    #[test]
    fn a_page_the_person_has_waits_and_holds_up_nothing_else() {
        let lanes = lanes(4);
        lanes.hold("a", true);
        let a = lanes.join(page("a"));
        assert_eq!(lanes.rest(), Rest::Held);
        let (b, alone) = (lanes.join(page("b")), lanes.join(Lane::Alone));
        assert_eq!([&a, &b, &alone].map(runs), [false, true, false]);
        assert_eq!(lanes.rest(), Rest::Working);
        drop(b);
        assert!(runs(&alone));
        drop(alone);
        lanes.hold("a", false);
        assert!(runs(&a));
    }

    #[tokio::test]
    async fn a_step_that_was_stopped_leaves_the_line() {
        let lanes = lanes(4);
        let first = lanes.join(Lane::Alone);
        let second = lanes.join(page("a"));
        assert!(tokio::time::timeout(std::time::Duration::from_millis(20), second.begin()).await.is_err());
        let third = lanes.join(page("a"));
        drop(second);
        drop(first);
        third.begin().await;
        drop(third);
        assert_eq!(lanes.rest(), Rest::Idle);
    }
}
