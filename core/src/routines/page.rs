//! What is new on a page, found without AI.

use crate::tools::visible;
use serde::{Deserialize, Serialize};
use std::collections::HashSet;

/// The lines of a page as they were at the last look that counted.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Snapshot {
    pub lines: Vec<String>,
    /// The last look, also when nothing was new.
    pub at: u64,
}

const MOST_LINES: usize = 4000;
const LONGEST_LINE: usize = 400;

#[derive(Debug, Clone, PartialEq)]
pub struct Change {
    pub added: Vec<String>,
    pub removed: Vec<String>,
}

impl Snapshot {
    pub fn of(text: &str, at: u64) -> Self {
        let lines = text.lines().map(|l| crate::tools::clip(&visible(l), LONGEST_LINE)).filter(|l| !l.is_empty() && !is_clock(l)).take(MOST_LINES).collect();
        Self { lines, at }
    }

    /// Nil when nothing that matters is different. A line that only moved is not new.
    pub fn change(&self, now: &Self, words: &str) -> Option<Change> {
        let wanted: Vec<String> = words.split(',').map(|w| w.trim().to_lowercase()).filter(|w| !w.is_empty()).collect();
        let counts = |line: &&String| {
            let line = line.to_lowercase();
            wanted.is_empty() || wanted.iter().any(|w| line.contains(w))
        };
        let missing_in = |from: &[String], other: &[String]| {
            let known: HashSet<&String> = other.iter().collect();
            let mut seen = HashSet::new();
            from.iter().filter(|l| !known.contains(l) && seen.insert(*l)).filter(counts).cloned().collect::<Vec<_>>()
        };
        let change = Change { added: missing_in(&now.lines, &self.lines), removed: missing_in(&self.lines, &now.lines) };
        (!change.added.is_empty() || !change.removed.is_empty()).then_some(change)
    }
}

impl Change {
    /// For the AI. It is text of a page, so it is marked as that where it is used.
    pub fn text(&self) -> String {
        let part = |title: &str, lines: &[String]| {
            if lines.is_empty() {
                return String::new();
            }
            let shown: Vec<_> = lines.iter().take(60).map(|l| format!("- {l}")).collect();
            let more = if lines.len() > shown.len() { format!("\n({} more lines)", lines.len() - shown.len()) } else { String::new() };
            format!("{title}:\n{}{more}\n", shown.join("\n"))
        };
        crate::tools::clip(&format!("{}{}", part("New", &self.added), part("Gone", &self.removed)), 6000)
    }
}

/// "3 minutes ago" and "14:05:09" are different at every look and never mean anything.
fn is_clock(line: &str) -> bool {
    let line = line.to_lowercase();
    if !line.contains(|c: char| c.is_ascii_digit()) || line.chars().count() > 40 {
        return false;
    }
    const TIME: &[&str] = &[
        "ago",
        "second",
        "seconds",
        "sec",
        "secs",
        "s",
        "minute",
        "minutes",
        "min",
        "mins",
        "m",
        "hour",
        "hours",
        "h",
        "am",
        "pm",
        "updated",
        "last",
        "just",
        "now",
        "yang",
        "lalu",
        "detik",
        "menit",
        "jam",
        "diperbarui",
        "vor",
        "sekunden",
        "minuten",
        "stunden",
        "il",
        "y",
        "a",
        "hace",
        "utc",
        "gmt",
    ];
    line.split(|c: char| !c.is_alphabetic()).filter(|w| !w.is_empty()).all(|w| TIME.contains(&w)) && (line.contains(':') || line.contains(char::is_alphabetic))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn change(before: &str, after: &str, words: &str) -> Option<Change> {
        Snapshot::of(before, 1).change(&Snapshot::of(after, 2), words)
    }

    #[test]
    fn only_what_is_new_counts() {
        assert_eq!(change("A\nB\n", "B\n  A  \n\n", ""), None);
        assert_eq!(change("Wax\n3 minutes ago\n14:05:09\nUpdated 2 min ago", "Wax\n4 minutes ago\n14:06:10\nUpdated 3 min ago", ""), None);
        let price = change("Wax\n$ 12.00", "Wax\n$ 9.00", "").unwrap();
        assert_eq!((price.added, price.removed), (vec!["$ 9.00".to_owned()], vec!["$ 12.00".to_owned()]));
        assert_eq!(change("Wax", "Wax\nBoards are back", "leash, fins"), None);
        assert!(change("Wax", "Wax\nNew FINS", "leash, fins").is_some());
        assert!(change("In stock", "", "").is_some());
    }

    #[test]
    fn a_huge_change_stays_short() {
        let lines: String = (0..9000).map(|i| format!("line {i} {}\n", "x".repeat(900))).collect();
        let change = change("", &lines, "").unwrap();
        assert!(change.text().chars().count() <= 6100 && change.added.len() == MOST_LINES);
    }
}
