//! When a routine is due. Nothing here looks at a real clock, so every odd day can be tested.
//!
//! Set times are compared as they stand on a clock on the wall: a time is handled once the wall has shown it.
//! So an hour that is shown twice in autumn runs once, one that is left out in spring runs right after the
//! gap, and a flight to another zone neither repeats nor loses the day's run.

use jiff::civil::{Date, DateTime, time};
use jiff::tz::TimeZone;
use jiff::{Timestamp, ToSpan};
use serde::{Deserialize, Serialize};
use std::sync::Mutex;

pub trait Clock: Send + Sync {
    /// Seconds since 1970.
    fn now(&self) -> u64;
    fn zone(&self) -> TimeZone;
    /// The app heard that the computer moved to another zone.
    fn moved(&self, _zone: &str) {}
}

/// The computer's own clock.
#[derive(Default)]
pub struct SystemClock(Mutex<Option<TimeZone>>);

impl Clock for SystemClock {
    fn now(&self) -> u64 {
        crate::now()
    }
    fn zone(&self) -> TimeZone {
        crate::broker::lock(&self.0).clone().unwrap_or_else(TimeZone::system)
    }
    fn moved(&self, zone: &str) {
        if let Ok(zone) = TimeZone::get(zone) {
            *crate::broker::lock(&self.0) = Some(zone);
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum When {
    /// Only when the person starts it.
    Click,
    /// At one time on these days. 1 is Monday and 7 is Sunday. `at` counts minutes from midnight.
    Days {
        days: Vec<u8>,
        at: u16,
    },
    Every {
        minutes: u32,
    },
    /// One time, in seconds since 1970.
    Once {
        at: u64,
    },
    /// Looks at a page without AI, and runs only when it changed. With `words`, only lines with one of them count.
    PageChange {
        url: String,
        minutes: u32,
        words: String,
    },
}

/// How far a routine has come. Written down before a run starts, so no crash can start it twice.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Progress {
    /// The last time on the wall that was handled.
    pub wall: Option<DateTime>,
    /// The last start or look, in seconds since 1970.
    pub at: u64,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Due {
    pub progress: Progress,
    /// It should have run a while ago, when the computer was off, asleep or busy.
    pub late: bool,
}

const LATE: u64 = 600;
/// Zones lie at most 26 hours apart. Anything further ahead was a wrong clock.
const FURTHEST: i64 = 26;

pub fn wall(now: u64, zone: &TimeZone) -> DateTime {
    zone.to_datetime(Timestamp::from_second(now as i64).unwrap_or(Timestamp::UNIX_EPOCH))
}

fn slot(date: Date, days: &[u8], at: u16) -> Option<DateTime> {
    let day = date.weekday().to_monday_one_offset() as u8;
    days.contains(&day).then(|| date.to_datetime(time((at / 60).min(23) as i8, (at % 60) as i8, 0, 0)))
}

/// Everything until now counts as handled.
pub fn begin(now: u64, zone: &TimeZone) -> Progress {
    Progress { wall: Some(wall(now, zone)), at: now }
}

/// A clock that ran ahead and was set right must not silence a routine until that day comes.
pub fn repair(progress: &mut Progress, now: u64, zone: &TimeZone) {
    let here = wall(now, zone);
    if progress.wall.is_none_or(|w| here.checked_add(FURTHEST.hours()).is_ok_and(|limit| w > limit)) {
        progress.wall = Some(here);
    }
    if progress.at > now + 60 {
        progress.at = now;
    }
}

/// Whether it should run now. However many times were missed, it is one run.
pub fn due(when: &When, progress: &Progress, now: u64, zone: &TimeZone) -> Option<Due> {
    match when {
        When::Click => None,
        When::Once { at } => (now >= *at && progress.at < *at).then(|| Due { progress: Progress { wall: progress.wall, at: now }, late: now > at + LATE }),
        When::Days { days, at } => {
            let here = wall(now, zone);
            let found = (0..8).filter_map(|back| slot(here.date().checked_sub(back.days()).ok()?, days, *at)).find(|s| *s <= here)?;
            if progress.wall.is_some_and(|w| found <= w) {
                return None;
            }
            let late = here.checked_sub((LATE as i64).seconds()).is_ok_and(|limit| found < limit);
            Some(Due { progress: Progress { wall: Some(found), at: now }, late })
        }
        When::Every { minutes } | When::PageChange { minutes, .. } => {
            let planned = progress.at + u64::from(*minutes) * 60;
            (now >= planned).then(|| Due { progress: Progress { wall: progress.wall, at: now }, late: now > planned + LATE })
        }
    }
}

/// When to look again, in seconds since 1970.
pub fn next(when: &When, progress: &Progress, now: u64, zone: &TimeZone) -> Option<u64> {
    match when {
        When::Click => None,
        When::Once { at } => (progress.at < *at).then_some(*at),
        When::Days { days, at } => {
            let here = wall(now, zone);
            let after = progress.wall.map_or(here, |w| w.max(here));
            (0..9).filter_map(|on| slot(after.date().checked_add(on.days()).ok()?, days, *at)).find(|s| *s > after).and_then(|s| {
                // A time that is left out in spring comes right after the gap.
                Some(zone.to_ambiguous_zoned_datetime(s).compatible().ok()?.timestamp().as_second().max(0) as u64)
            })
        }
        When::Every { minutes } | When::PageChange { minutes, .. } => Some(progress.at + u64::from(*minutes) * 60),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn zone(name: &str) -> TimeZone {
        TimeZone::get(name).unwrap()
    }

    fn at(zone: &TimeZone, text: &str) -> u64 {
        let wall: DateTime = text.parse().unwrap();
        zone.to_ambiguous_zoned_datetime(wall).compatible().unwrap().timestamp().as_second() as u64
    }

    const EVERY_DAY: [u8; 7] = [1, 2, 3, 4, 5, 6, 7];

    fn daily(at: u16) -> When {
        When::Days { days: EVERY_DAY.to_vec(), at }
    }

    /// Plays the clock minute by minute, with the moments the computer is awake, and tells when it ran.
    fn play(when: &When, start: u64, minutes: u64, look: impl Fn(u64) -> Option<TimeZone>) -> Vec<(u64, bool)> {
        let mut progress = begin(start, &look(start).unwrap());
        let mut runs = vec![];
        for minute in 0..minutes {
            let now = start + minute * 60;
            let Some(zone) = look(now) else { continue };
            repair(&mut progress, now, &zone);
            if let Some(due) = due(when, &progress, now, &zone) {
                progress = due.progress;
                runs.push((now, due.late));
            }
        }
        runs
    }

    #[test]
    fn a_time_that_comes_twice_runs_once_and_one_that_is_left_out_still_runs() {
        for (name, day) in [("America/New_York", "2026-11-01"), ("Europe/Berlin", "2026-10-25")] {
            let zone = zone(name);
            for minute in [0, 59, 90, 119, 120, 150, 180] {
                let start = at(&zone, &format!("{day}T00:00")) - 3600;
                let runs = play(&daily(minute), start, 24 * 60, |_| Some(zone.clone()));
                assert_eq!(runs.len(), 1, "{name} at {minute}: {runs:?}");
                assert!(!runs[0].1);
            }
        }
        // On this day the clock goes from 02:00 to 03:00.
        let zone = zone("America/New_York");
        let start = at(&zone, "2026-03-08T00:00");
        let runs = play(&daily(150), start, 23 * 60, |_| Some(zone.clone()));
        assert_eq!(runs.iter().map(|r| r.0).collect::<Vec<_>>(), [at(&zone, "2026-03-08T03:00")]);
    }

    #[test]
    fn a_whole_year_has_one_run_for_each_chosen_day() {
        for name in ["America/New_York", "Asia/Jakarta", "Australia/Lord_Howe", "America/Sao_Paulo", "Africa/Casablanca"] {
            let zone = zone(name);
            let start = at(&zone, "2026-01-01T00:00") - 60;
            // Only every fifth minute, to keep the test quick.
            for minute in [0, 125, 1435] {
                let mut progress = begin(start, &zone);
                let mut runs = 0;
                for step in 0..365 * 288 {
                    let now = start + step * 300;
                    if let Some(found) = due(&daily(minute), &progress, now, &zone) {
                        progress = found.progress;
                        runs += 1;
                    }
                }
                assert!((364..=365).contains(&runs), "{name} at {minute}: {runs}");
            }
        }
    }

    #[test]
    fn many_missed_times_are_one_late_run() {
        let zone = zone("Asia/Jakarta");
        let start = at(&zone, "2026-12-01T00:00");
        // Asleep from the first evening until the fifth day at noon.
        let asleep = at(&zone, "2026-12-01T20:00")..at(&zone, "2026-12-05T12:00");
        let runs = play(&daily(9 * 60), start, 6 * 24 * 60, |now| (!asleep.contains(&now)).then(|| zone.clone()));
        assert_eq!(runs, [(at(&zone, "2026-12-01T09:00"), false), (at(&zone, "2026-12-05T12:00"), true), (at(&zone, "2026-12-06T09:00"), false)]);
        let every = When::Every { minutes: 60 };
        let runs = play(&every, start, 5 * 24 * 60, |now| (!asleep.contains(&now)).then(|| zone.clone()));
        assert_eq!(runs.iter().filter(|r| r.1).count(), 1);
        assert_eq!(runs.len(), 19 + 1 + 11);
    }

    #[test]
    fn a_flight_neither_repeats_nor_loses_the_run_of_a_day() {
        let (home, west, east) = (zone("Asia/Jakarta"), zone("America/Los_Angeles"), zone("Pacific/Auckland"));
        let start = at(&home, "2026-06-01T00:00");
        // Nine in the morning at home, then the same day shows nine again further west.
        let change = at(&home, "2026-06-01T12:00");
        let runs = play(&daily(9 * 60), start, 60 * 60, |now| Some(if now < change { home.clone() } else { west.clone() }));
        assert_eq!(runs.iter().map(|r| r.0).collect::<Vec<_>>(), [at(&home, "2026-06-01T09:00"), at(&west, "2026-06-02T09:00")]);
        // To the east the morning is skipped on the wall, so it runs right after landing.
        let change = at(&home, "2026-06-01T08:00");
        let runs = play(&daily(9 * 60), start, 30 * 60, |now| Some(if now < change { home.clone() } else { east.clone() }));
        assert_eq!(runs.iter().map(|r| r.0).collect::<Vec<_>>(), [change, at(&east, "2026-06-02T09:00")]);
    }

    #[test]
    fn a_wrong_clock_does_not_silence_it() {
        let zone = zone("Asia/Jakarta");
        let now = at(&zone, "2026-06-01T08:00");
        let far = at(&zone, "2030-01-01T10:00");
        for when in [daily(9 * 60), When::Every { minutes: 60 }] {
            let mut progress = due(&when, &begin(now, &zone), far, &zone).unwrap().progress;
            repair(&mut progress, now, &zone);
            assert_eq!(due(&when, &progress, now, &zone), None);
            assert!(due(&when, &progress, at(&zone, "2026-06-01T09:00"), &zone).is_some());
        }
        // A clock that is set back a little does not run it again.
        let mut progress = due(&daily(9 * 60), &begin(now, &zone), at(&zone, "2026-06-01T09:00"), &zone).unwrap().progress;
        repair(&mut progress, at(&zone, "2026-06-01T08:58"), &zone);
        assert_eq!(due(&daily(9 * 60), &progress, at(&zone, "2026-06-01T09:01"), &zone), None);
    }

    #[test]
    fn the_next_time_is_never_in_the_past() {
        let zone = zone("America/New_York");
        for (now, minute, expected) in [
            ("2026-12-23T08:00", 540, "2026-12-23T09:00"),
            ("2026-12-23T09:00", 540, "2026-12-24T09:00"),
            ("2026-03-08T01:00", 150, "2026-03-08T03:30"),
            ("2026-11-01T00:30", 90, "2026-11-01T01:30"),
        ] {
            let time = at(&zone, now);
            assert_eq!(next(&daily(minute), &begin(time, &zone), time, &zone), Some(at(&zone, expected)), "{now}");
        }
        let weekdays = When::Days { days: vec![1, 5], at: 540 };
        let friday = at(&zone, "2026-12-25T10:00");
        assert_eq!(next(&weekdays, &begin(friday, &zone), friday, &zone), Some(at(&zone, "2026-12-28T09:00")));
        assert_eq!(next(&When::Days { days: vec![], at: 1 }, &begin(friday, &zone), friday, &zone), None);
    }
}
