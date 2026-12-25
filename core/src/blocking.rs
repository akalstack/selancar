//! The public lists of ads and trackers.
//!
//! They are text of strangers, so only a few kinds of rules are taken from them: whether an address is asked for, or not.
//! Nothing in a list can run, hide a part of a page or change one. Chromium compares the addresses, see
//! docs/stage-4af-findings.md; this file makes what it reads.
//!
//! It needs no AI, and works without one.

use std::collections::HashSet;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::broker::lock;
use crate::store::{private_dir, write_file};

/// What is fetched, and what the app brings. The names are also those of the files.
struct Source {
    file: &'static str,
    address: &'static str,
}

const SOURCES: [Source; 3] = [
    Source { file: "easylist.txt", address: "https://easylist.to/easylist/easylist.txt" },
    Source { file: "easyprivacy.txt", address: "https://easylist.to/easylist/easyprivacy.txt" },
    Source { file: "abpindo.txt", address: "https://raw.githubusercontent.com/ABPindo/indonesianadblockrules/master/subscriptions/abpindo.txt" },
];

/// About four times what the largest one has today.
const LARGEST: usize = 10_000_000;
const LONGEST_RULE: usize = 2_000;
const MOST_RULES: usize = 300_000;
/// As the lists ask for themselves.
const PAUSE: Duration = Duration::from_secs(4 * 24 * 60 * 60);
/// After a try that failed.
const RETRY: Duration = Duration::from_secs(6 * 60 * 60);
const PATIENCE: Duration = Duration::from_secs(60);
/// Another one makes the file again, after something in here changed.
const FORMAT: u32 = 1;

/// What Chromium gets.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct BlockingRules {
    pub path: String,
    /// Another one for other rules.
    pub version: String,
    pub count: u32,
}

// MARK: - Reading a list

mod kind {
    pub const OTHER: u32 = 1;
    pub const SCRIPT: u32 = 2;
    pub const IMAGE: u32 = 4;
    pub const STYLESHEET: u32 = 8;
    pub const OBJECT: u32 = 16;
    pub const REQUEST: u32 = 32;
    pub const OBJECT_REQUEST: u32 = 64;
    pub const FRAME: u32 = 128;
    pub const PING: u32 = 256;
    pub const MEDIA: u32 = 512;
    pub const FONT: u32 = 1_024;
    pub const WEBSOCKET: u32 = 4_096;
    /// Everything but windows, which Chromium does not compare.
    pub const ALL: u32 = 32_767 - 2_048;
}

/// Turns the rules off for a whole page.
const WHOLE_PAGE: u32 = 1;
/// Turns off the rules that name no site.
const GENERIC: u32 = 8;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
enum Party {
    Any,
    Third,
    First,
}

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
struct Rule {
    allows: bool,
    party: Party,
    kinds: u32,
    pages: u32,
    /// The sites it counts on, and with true the ones it does not count on.
    sites: Vec<(String, bool)>,
    /// `||`, which means the name of a site or of a part of it.
    at_name: bool,
    at_start: bool,
    at_end: bool,
    exact_case: bool,
    pattern: String,
}

fn kind_of(name: &str) -> Option<u32> {
    Some(match name {
        "script" => kind::SCRIPT,
        "image" => kind::IMAGE,
        "stylesheet" | "css" => kind::STYLESHEET,
        "object" => kind::OBJECT | kind::OBJECT_REQUEST,
        "xmlhttprequest" | "xhr" => kind::REQUEST,
        "subdocument" | "frame" => kind::FRAME,
        "ping" => kind::PING,
        "media" => kind::MEDIA,
        "font" => kind::FONT,
        "websocket" => kind::WEBSOCKET,
        "other" => kind::OTHER,
        _ => return None,
    })
}

fn is_site(name: &str) -> bool {
    name.len() <= 253
        && name.contains('.')
        && !name.starts_with('.')
        && !name.ends_with('.')
        && name.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'-' | b'_'))
}

/// Whether what comes after `||` is more than an ending such as "com".
fn names_a_site(pattern: &str) -> bool {
    let end = pattern.find(['^', '/', ':', '?', '*']).unwrap_or(pattern.len());
    let host = &pattern[..end];
    // "adserver." goes on with any ending.
    host.ends_with('.') || psl::domain_str(&host.to_ascii_lowercase()).is_some()
}

/// None for what is not taken: comments, rules that hide or change parts of a page, and those that need more than
/// Chromium's filter can do. A rule that is not fully understood is left out, never guessed.
fn rule(line: &str) -> Option<Rule> {
    let line = line.trim();
    if line.is_empty() || line.len() > LONGEST_RULE || !line.is_ascii() || line.starts_with(['!', '[']) || line.contains("##") {
        return None;
    }
    if ["#@#", "#?#", "#$#", "#%#"].iter().any(|mark| line.contains(mark)) {
        return None;
    }
    let (allows, line) = line.strip_prefix("@@").map_or((false, line), |rest| (true, rest));
    // The last one: addresses can have it too.
    let (pattern, options) = match line.rfind('$') {
        Some(place) if !line[place + 1..].is_empty() && !line[place + 1..].contains('/') => (&line[..place], &line[place + 1..]),
        _ => (line, ""),
    };
    if pattern.starts_with('/') && (pattern.ends_with('/') && pattern.len() > 1 || pattern.contains('\\')) {
        return None; // a regular expression
    }

    let (mut party, mut named, mut without, mut pages) = (Party::Any, 0, 0, 0);
    let (mut sites, mut exact_case, mut is_only_window) = (vec![], false, false);
    for option in options.split(',').filter(|option| !option.is_empty()) {
        let (is_not, name) = option.strip_prefix('~').map_or((false, option), |name| (true, name));
        match (name, is_not) {
            ("third-party" | "3p", false) | ("first-party" | "1p", true) => party = Party::Third,
            ("third-party" | "3p", true) | ("first-party" | "1p", false) => party = Party::First,
            ("match-case", _) => exact_case = !is_not,
            ("important", false) => {}
            // Whole pages and windows are never kept from opening.
            ("popup", _) => is_only_window |= !is_not,
            ("document" | "doc", false) if allows => pages |= WHOLE_PAGE,
            ("document" | "doc", _) => is_only_window |= !is_not,
            ("genericblock", false) if allows => pages |= GENERIC,
            // They are about hiding, which is not done here.
            ("elemhide" | "generichide" | "specifichide" | "ehide" | "ghide" | "shide", false) if allows => is_only_window = true,
            _ if !is_not && name.starts_with("domain=") => {
                let (mut wants, mut has) = (false, false);
                for site in name["domain=".len()..].split('|') {
                    let (is_out, site) = site.strip_prefix('~').map_or((false, site), |site| (true, site));
                    wants |= !is_out;
                    if is_site(site) {
                        has |= !is_out;
                        sites.push((site.to_ascii_lowercase(), is_out));
                    } else if is_out {
                        return None; // it would then count where the list says it must not
                    }
                }
                // Without the sites that are not understood it would count everywhere.
                if wants && !has || sites.is_empty() {
                    return None;
                }
            }
            _ => match (kind_of(name)?, is_not) {
                (kind, false) => named |= kind,
                (kind, true) => without |= kind,
            },
        }
    }
    let kinds = match (named, without) {
        (0, _) if is_only_window || pages != 0 => 0,
        (0, without) => kind::ALL & !without,
        (named, without) => named & !without,
    };
    if kinds == 0 && pages == 0 {
        return None;
    }
    if !allows {
        // What a site sends itself always stays. A list cannot say otherwise.
        match party {
            Party::First => return None,
            _ => party = Party::Third,
        }
    }

    let (at_name, pattern) = pattern.strip_prefix("||").map_or((false, pattern), |rest| (true, rest));
    let (at_start, pattern) = pattern.strip_prefix('|').map_or((false, pattern), |rest| (!at_name, rest));
    let (at_end, pattern) = pattern.strip_suffix('|').map_or((false, pattern), |rest| (true, rest));
    // A star at an end means that the end is open.
    let (at_start, pattern) = pattern.strip_prefix('*').map_or((at_start, pattern), |rest| (false, rest.trim_start_matches('*')));
    let (at_end, pattern) = pattern.strip_suffix('*').map_or((at_end, pattern), |rest| (false, rest.trim_end_matches('*')));
    if pattern.contains(['|', ' ']) || at_name && pattern.is_empty() {
        return None;
    }
    // "http" or "*" would close the whole web.
    let counts_somewhere = sites.iter().any(|(_, is_out)| !is_out);
    let told = pattern.trim_start_matches(['h', 't', 'p', 's', 'w', ':', '/', '.']);
    if !counts_somewhere && told.bytes().filter(u8::is_ascii_alphanumeric).count() < 2 {
        return None;
    }
    // Neither would "||com^" or "||co.id^".
    if !counts_somewhere && at_name && !names_a_site(pattern) {
        return None;
    }
    let pattern = if exact_case { pattern.to_owned() } else { pattern.to_ascii_lowercase() };
    Some(Rule { allows, party, kinds, pages, sites, at_name, at_start, at_end, exact_case, pattern })
}

/// The rules of a list. An error for anything that is no list, or too short to be the one it says it is.
fn read(data: &[u8]) -> Result<Vec<Rule>, &'static str> {
    if data.len() > LARGEST {
        return Err("too large");
    }
    let text = std::str::from_utf8(data).map_err(|_| "not a text")?;
    if !text.trim_start_matches('\u{feff}').starts_with("[Adblock") {
        return Err("not a list");
    }
    // One that was cut off while it was fetched ends in the middle of a line.
    if !text.ends_with('\n') {
        return Err("not complete");
    }
    Ok(text.lines().filter_map(rule).take(MOST_RULES).collect())
}

/// `! Version: 202612250951`, the minute it was made. 0 without one, and for one from the future: nothing could ever
/// take its place.
fn version(data: &[u8], now: u64) -> u64 {
    String::from_utf8_lossy(&data[..data.len().min(2_000)])
        .lines()
        .find_map(|line| line.strip_prefix("! Version:")?.trim().parse().ok())
        .filter(|made| *made <= minute(now + 2 * 24 * 60 * 60))
        .unwrap_or(0)
}

/// Seconds since 1970 as a number like 202612250951.
fn minute(time: u64) -> u64 {
    let (days, rest) = (time / 86_400 + 719_468, time % 86_400);
    let (era, day) = (days / 146_097, days % 146_097);
    let year = (day - day / 1_460 + day / 36_524 - day / 146_096) / 365;
    let in_year = day - (365 * year + year / 4 - year / 100);
    let part = (5 * in_year + 2) / 153;
    let month = if part < 10 { part + 3 } else { part - 9 };
    let year = year + era * 400 + u64::from(month <= 2);
    let day = in_year - (153 * part + 2) / 5 + 1;
    (((year * 100 + month) * 100 + day) * 100 + rest / 3_600) * 100 + rest / 60 % 60
}

fn seconds() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |time| time.as_secs())
}

/// Whether a new list may take the place of the old one. One that lost more than half of its rules is more likely broken
/// than right, and an older one is no news.
fn may_replace(new: &[u8], old: &[u8], now: u64) -> bool {
    let Ok(rules) = read(new) else { return false };
    let blocks = |rules: &[Rule]| rules.iter().filter(|rule| !rule.allows).count();
    let before = read(old).map_or(0, |rules| blocks(&rules));
    let after = blocks(&rules);
    let made = version(new, now);
    made > 0 && after > 0 && after * 2 >= before && made >= version(old, now)
}

// MARK: - Writing it for Chromium

/// The parts of a protocol buffer that are needed, see components/url_pattern_index/proto/rules.proto of Chromium.
#[derive(Default)]
struct Buffer(Vec<u8>);

impl Buffer {
    fn varint(&mut self, mut value: u64) {
        while value >= 0x80 {
            self.0.push(value as u8 | 0x80);
            value >>= 7;
        }
        self.0.push(value as u8);
    }

    fn number(&mut self, field: u64, value: u32) {
        self.varint(field << 3);
        self.varint(value.into());
    }

    fn bytes(&mut self, field: u64, value: &[u8]) {
        self.varint(field << 3 | 2);
        self.varint(value.len() as u64);
        self.0.extend_from_slice(value);
    }
}

impl Rule {
    fn encoded(&self) -> Vec<u8> {
        let mut buffer = Buffer::default();
        buffer.number(1, if self.allows { 2 } else { 1 });
        buffer.number(
            2,
            match self.party {
                Party::Any => 1,
                Party::Third => 2,
                Party::First => 3,
            },
        );
        buffer.number(3, self.kinds);
        buffer.number(4, self.pages);
        for (site, is_out) in &self.sites {
            let mut item = Buffer::default();
            item.bytes(1, site.as_bytes());
            item.number(2, (*is_out).into());
            buffer.bytes(5, &item.0);
        }
        buffer.number(6, if self.pattern.contains(['*', '^']) { 2 } else { 1 });
        buffer.number(
            7,
            if self.at_name {
                3
            } else if self.at_start {
                2
            } else {
                1
            },
        );
        buffer.number(8, if self.at_end { 2 } else { 1 });
        buffer.number(9, self.exact_case.into());
        buffer.bytes(10, self.pattern.as_bytes());
        buffer.0
    }
}

/// Pieces of 64 rules, each with its length before it.
fn encoded(rules: &[Rule]) -> Vec<u8> {
    let mut all = Buffer::default();
    for piece in rules.chunks(64) {
        let mut chunk = Buffer::default();
        for rule in piece {
            chunk.bytes(1, &rule.encoded());
        }
        all.varint(chunk.0.len() as u64);
        all.0.extend_from_slice(&chunk.0);
    }
    all.0
}

// MARK: - The lists on this Mac

/// Two of them would write the same files.
static WORK: Mutex<()> = Mutex::new(());

/// When it is time to look for new lists, and what was made of the ones that are here. In the folder beside them.
#[derive(Default, Serialize, Deserialize)]
#[serde(default)]
struct Notes {
    next: u64,
    made: Option<(String, u32)>,
}

struct House<'a> {
    brought: &'a Path,
    folder: &'a Path,
    now: u64,
}

impl House<'_> {
    fn notes(&self) -> Notes {
        fs::read(self.folder.join("notes.json")).ok().and_then(|data| serde_json::from_slice(&data).ok()).unwrap_or_default()
    }

    fn write(&self, name: &str, data: &[u8]) -> bool {
        private_dir(self.folder).and_then(|()| write_file(&self.folder.join(name), data)).is_ok()
    }

    fn keep(&self, notes: &Notes) {
        if let Ok(data) = serde_json::to_vec(notes) {
            self.write("notes.json", &data);
        }
    }

    /// The one that was fetched, or the one of the app when that is newer or the other cannot be read.
    fn list(&self, source: &Source) -> Option<Vec<u8>> {
        let brought = fs::read(self.brought.join(source.file)).ok();
        let kept = fs::read(self.folder.join(source.file)).ok().filter(|data| read(data).is_ok());
        match (kept, brought) {
            (Some(kept), Some(brought)) if version(&brought, self.now) > version(&kept, self.now) => Some(brought),
            (Some(kept), _) => Some(kept),
            (None, brought) => brought.filter(|data| read(data).is_ok()),
        }
    }

    fn rules(&self) -> Option<BlockingRules> {
        let lists: Vec<_> = SOURCES.iter().filter_map(|source| self.list(source)).collect();
        if lists.is_empty() {
            return None;
        }
        let mut sum = Sha256::new();
        sum.update(FORMAT.to_le_bytes());
        for list in &lists {
            sum.update((list.len() as u64).to_le_bytes());
            sum.update(list);
        }
        // Chromium names a folder after it.
        let version: String = sum.finalize().iter().take(12).map(|byte| format!("{byte:02x}")).collect();
        let name = format!("{version}.rules");
        let file = self.folder.join(&name);
        let path = file.to_string_lossy().into_owned();
        let mut notes = self.notes();
        if let Some((made, count)) = &notes.made
            && *made == version
            && file.exists()
        {
            return Some(BlockingRules { path, version, count: *count });
        }
        let mut seen = HashSet::new();
        let mut rules: Vec<_> = lists.iter().filter_map(|list| read(list).ok()).flatten().collect();
        rules.retain(|rule| seen.insert(rule.clone()));
        rules.truncate(MOST_RULES);
        if !self.write(&name, &encoded(&rules)) {
            return None;
        }
        // The one from before is not needed: Chromium has its own copy.
        for entry in fs::read_dir(self.folder).into_iter().flatten().flatten() {
            let other = entry.file_name().to_string_lossy().into_owned();
            if other.ends_with(".rules") && other != name {
                let _ = fs::remove_file(entry.path());
            }
        }
        let count = rules.len() as u32;
        notes.made = Some((version.clone(), count));
        self.keep(&notes);
        Some(BlockingRules { path, version, count })
    }

    /// Fetches what is due. A list that is not there, not whole or much too short changes nothing.
    async fn renew(&self, address: impl Fn(&Source) -> String) {
        let (mut notes, now) = (self.notes(), self.now);
        // A clock that was wrong once must not stop it for years.
        if now < notes.next && notes.next - now <= PAUSE.as_secs() {
            return;
        }
        let mut is_whole = true;
        for source in &SOURCES {
            let new = fetch(&address(source)).await.unwrap_or_default();
            let old = self.list(source).unwrap_or_default();
            is_whole &= may_replace(&new, &old, now) && self.write(source.file, &new);
        }
        notes.next = now + if is_whole { PAUSE } else { RETRY }.as_secs();
        self.keep(&notes);
    }
}

/// Asks for one file and says nothing about who asks: no cookie, no sign-in, no number of this Mac. Also not which list is
/// here already: a server could give everybody another name for it, and know them by it the next time.
async fn fetch(address: &str) -> Result<Vec<u8>, reqwest::Error> {
    let client = reqwest::Client::builder().user_agent("Selancar").timeout(PATIENCE).redirect(reqwest::redirect::Policy::none()).build()?;
    let mut answer = client.get(address).send().await?.error_for_status()?;
    let mut data = vec![];
    while let Some(piece) = answer.chunk().await? {
        data.extend_from_slice(&piece);
        if data.len() > LARGEST {
            break; // `read` refuses it
        }
    }
    Ok(data)
}

/// The rules of the lists that are here. Reads and writes files, so never on the main thread.
///
/// - `brought`: the folder with the lists of the app.
/// - `folder`: where the ones that were fetched are kept.
#[uniffi::export]
pub fn blocking_rules(brought: String, folder: String) -> Option<BlockingRules> {
    let _one = lock(&WORK);
    House { brought: Path::new(&brought), folder: Path::new(&folder), now: seconds() }.rules()
}

/// The same after a look for newer lists, when it is time for one. Takes as long as the network does.
#[uniffi::export]
pub fn renew_blocking_rules(brought: String, folder: String) -> Option<BlockingRules> {
    let _one = lock(&WORK);
    let (brought, folder) = (PathBuf::from(brought), PathBuf::from(folder));
    let house = House { brought: &brought, folder: &folder, now: seconds() };
    if let Ok(runtime) = tokio::runtime::Builder::new_current_thread().enable_all().build() {
        runtime.block_on(house.renew(|source| source.address.to_owned()));
    }
    house.rules()
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};

    /// 2026-12-25 09:51.
    const NOW: u64 = 1_798_192_260;

    fn list(version: u64, rules: &str) -> Vec<u8> {
        format!("[Adblock Plus 2.0]\n! Version: {version}\n{rules}\n").into_bytes()
    }

    #[test]
    fn a_rule_names_what_it_blocks() {
        let found = rule("||ads.example^$script,third-party,domain=news.example|~shop.news.example").unwrap();
        assert!(found.at_name && !found.at_end && !found.allows);
        assert_eq!(found.pattern, "ads.example^");
        assert_eq!((found.party, found.kinds), (Party::Third, kind::SCRIPT));
        assert_eq!(found.sites, [("news.example".to_owned(), false), ("shop.news.example".to_owned(), true)]);
        let all = rule("/Banner/ad_").unwrap();
        assert_eq!((all.pattern.as_str(), all.kinds, all.at_name), ("/banner/ad_", kind::ALL, false));
        assert_eq!(rule("/Track.js$match-case").unwrap().pattern, "/Track.js");
        assert_eq!(rule("||ads.example^$~image").unwrap().kinds, kind::ALL & !kind::IMAGE);
        let ends = rule("|https://ads.example/x.js|").unwrap();
        assert!(ends.at_start && ends.at_end);
    }

    #[test]
    fn what_a_site_sends_itself_is_never_blocked() {
        assert_eq!(rule("/ads/banner.").unwrap().party, Party::Third);
        assert_eq!(rule("||news.example/ads.js$domain=news.example").unwrap().party, Party::Third);
        assert_eq!(rule("/ads/banner.$~third-party"), None);
        // An exception may count there. It only opens something.
        assert_eq!(rule("@@/ads/banner.$~third-party").unwrap().party, Party::First);
    }

    #[test]
    fn what_is_not_understood_is_left_out() {
        for line in [
            "",
            "! a comment",
            "[Adblock Plus 2.0]",
            "news.example##.ad",
            "news.example#@#.ad",
            "news.example#?#div:-abp-has(.ad)",
            "news.example#$#body { overflow: auto }",
            r"/^https?:\/\/[a-z]{8}\.example\//$script,third-party",
            "/banner[0-9]+/",
            "||ads.example^$popup",
            "||ads.example^$document",
            "||ads.example^$redirect=noopjs",
            "||ads.example^$csp=script-src 'none'",
            "||ads.example^$removeparam=x",
            "||ads.example^$script,something-new",
            "||ads.example^$domain=news.*",
            "||ads.example^$domain=~news.*",
            "||ads.example^$domain=news.*|~shop.example",
            "@@||news.example^$generichide",
            "||bänner.example^",
        ] {
            assert_eq!(rule(line), None, "{line}");
        }
    }

    #[test]
    fn no_list_can_close_the_whole_web() {
        for line in ["*", "||", "|https://", "http", "://", "||*^", "/", "^", "*$script", "https://www.", "||com^", "||co.id^$script", "||ads^", "||com/x"] {
            assert_eq!(rule(line), None, "{line}");
        }
        // For one site it is meant.
        assert!(rule("|https://$script,domain=films.example").is_some());
    }

    #[test]
    fn an_exception_can_be_for_a_whole_page() {
        let found = rule("@@||films.example^$document").unwrap();
        assert_eq!((found.pages, found.kinds), (WHOLE_PAGE, 0));
        assert_eq!(rule("@@||films.example^$genericblock,script").unwrap().pages, GENERIC);
    }

    #[test]
    fn it_is_written_as_chromium_reads_it() {
        let rules = [rule("||ads.example^$script").unwrap(), rule("@@/ok.js|$domain=a.example").unwrap()];
        let first = [&[8, 1, 16, 2, 24, 2, 32, 0, 48, 2, 56, 3, 64, 1, 72, 0, 82, 12][..], b"ads.example^"].concat();
        let second =
            [&[8, 2, 16, 1, 24, 0xff, 0xef, 1, 32, 0, 42, 13, 10, 9][..], b"a.example", &[16, 0, 48, 1, 56, 1, 64, 2, 72, 0, 82, 6], b"/ok.js"].concat();
        let mut chunk = vec![10, first.len() as u8];
        chunk.extend(&first);
        chunk.extend([10, second.len() as u8]);
        chunk.extend(&second);
        let mut all = vec![chunk.len() as u8];
        all.extend(&chunk);
        assert_eq!(encoded(&rules), all);
        // 65 rules are two pieces.
        let many = vec![rules[0].clone(); 65];
        let data = encoded(&many);
        let length = (data[0] & 0x7f) as usize | (data[1] as usize) << 7;
        assert_eq!(length, 64 * (first.len() + 2));
        assert_eq!(data.len(), 2 + length + 1 + first.len() + 2);
    }

    #[test]
    fn a_broken_list_does_not_replace_the_old_one() {
        let old = list(5, "||a.example^\n||b.example^\n||c.example^");
        assert!(may_replace(&list(6, "||a.example^\n||b.example^"), &old, NOW));
        assert!(!may_replace(&list(4, "||a.example^\n||b.example^\n||c.example^"), &old, NOW), "older");
        assert!(!may_replace(&list(6, "||a.example^"), &old, NOW), "much too short");
        assert!(!may_replace(&list(6, "@@||a.example^\n@@||b.example^\n@@||c.example^"), &old, NOW), "it only opens");
        assert!(!may_replace(b"<html>Sign in to this network</html>\n", &old, NOW));
        assert!(!may_replace(b"[Adblock Plus 2.0]\n! Version: 6\n||a.example^\n||b.exam", &old, NOW), "cut off");
        assert!(!may_replace(&[0xff; 100], &old, NOW));
        assert!(!may_replace(&vec![b'a'; LARGEST + 1], &old, NOW));
    }

    struct Place {
        _folder: tempfile::TempDir,
        brought: PathBuf,
        folder: PathBuf,
    }

    fn place() -> Place {
        let folder = tempfile::tempdir().unwrap();
        let (brought, kept) = (folder.path().join("app"), folder.path().join("kept"));
        fs::create_dir(&brought).unwrap();
        for source in &SOURCES {
            fs::write(brought.join(source.file), list(5, &format!("||{}^\n||two.{}^", source.file, source.file))).unwrap();
        }
        Place { _folder: folder, brought, folder: kept }
    }

    impl Place {
        fn at(&self, now: u64) -> House<'_> {
            House { brought: &self.brought, folder: &self.folder, now }
        }
        fn house(&self) -> House<'_> {
            self.at(NOW)
        }
    }

    #[test]
    fn the_lists_of_the_app_work_without_a_network() {
        let place = place();
        let first = place.house().rules().unwrap();
        assert_eq!(first.count, 6);
        assert_eq!(place.house().rules().unwrap(), first, "nothing is made twice");
        // An update of the app brings newer ones.
        fs::write(place.brought.join("easylist.txt"), list(9, "||new.example^")).unwrap();
        let second = place.house().rules().unwrap();
        assert_ne!(second.version, first.version);
        assert_eq!(second.count, 5);
        assert!(!Path::new(&first.path).exists() && Path::new(&second.path).exists());
    }

    #[test]
    fn a_kept_list_that_somebody_broke_is_not_used() {
        let place = place();
        fs::create_dir(&place.folder).unwrap();
        fs::write(place.folder.join("easylist.txt"), b"nothing").unwrap();
        assert_eq!(place.house().rules().unwrap().count, 6);
        assert!(House { brought: Path::new("/nowhere"), folder: &place.folder, now: NOW }.rules().is_none());
    }

    /// Answers every request with what `answer` says, and keeps what was asked.
    async fn server(answer: impl Fn(&str) -> Vec<u8> + Send + 'static) -> (String, std::sync::Arc<Mutex<Vec<String>>>) {
        let port = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let address = format!("http://{}", port.local_addr().unwrap());
        let asked = std::sync::Arc::new(Mutex::new(vec![]));
        let seen = asked.clone();
        tokio::spawn(async move {
            while let Ok((mut stream, _)) = port.accept().await {
                let mut request = vec![];
                let mut piece = [0; 1_024];
                while !request.ends_with(b"\r\n\r\n") {
                    let length = stream.read(&mut piece).await.unwrap_or(0);
                    if length == 0 {
                        break;
                    }
                    request.extend_from_slice(&piece[..length]);
                }
                let request = String::from_utf8_lossy(&request).to_lowercase();
                let data = answer(&request);
                lock(&seen).push(request);
                let _ = stream.write_all(&data).await;
            }
        });
        (address, asked)
    }

    fn page(data: &[u8]) -> Vec<u8> {
        [format!("HTTP/1.1 200 OK\r\nETag: \"seven\"\r\nContent-Length: {}\r\nConnection: close\r\n\r\n", data.len()).as_bytes(), data].concat()
    }

    #[tokio::test]
    async fn new_lists_are_fetched_every_few_days_without_a_word_about_the_person() {
        let place = place();
        let (address, asked) = server(|_| page(&list(7, "||one.example^\n||two.example^\n||three.example^"))).await;
        let at = |source: &Source| format!("{address}/{}", source.file);
        place.at(NOW).renew(at).await;
        assert_eq!(place.house().rules().unwrap().count, 3, "the same rules of three lists are there once");
        place.at(NOW + 1_000).renew(at).await;
        assert_eq!(lock(&asked).len(), 3, "not before its time");
        place.at(NOW + PAUSE.as_secs()).renew(at).await;
        assert_eq!(lock(&asked).len(), 6);
        for request in lock(&asked).iter() {
            // Nothing that a server said before, such as a name for the file, comes back to it.
            for line in request.lines().skip(1).filter(|line| !line.is_empty()) {
                assert!(["host", "user-agent", "accept"].contains(&line.split(':').next().unwrap()), "{line}");
            }
            assert!(request.contains("user-agent: selancar\r\n"));
        }
    }

    #[tokio::test]
    async fn a_failed_or_broken_answer_keeps_what_is_there() {
        for answer in
            [page(b"<html>Sign in to this network</html>\n"), b"HTTP/1.1 500 No\r\nConnection: close\r\n\r\n".to_vec(), page(&list(7, "||one.example^")[..30])]
        {
            let place = place();
            let before = place.house().rules().unwrap();
            let (address, asked) = server(move |_| answer.clone()).await;
            let at = |source: &Source| format!("{address}/{}", source.file);
            place.at(NOW).renew(at).await;
            assert_eq!(place.house().rules().unwrap(), before);
            place.at(NOW + RETRY.as_secs()).renew(at).await;
            assert_eq!(lock(&asked).len(), 6, "it tries again the same day");
        }
    }

    #[tokio::test]
    async fn a_clock_that_was_wrong_does_not_stop_it() {
        let place = place();
        let (address, asked) = server(|_| page(&list(7, "||one.example^\n||two.example^"))).await;
        let at = |source: &Source| format!("{address}/{}", source.file);
        place.at(4_000_000_000).renew(at).await;
        place.at(NOW).renew(at).await;
        assert_eq!(lock(&asked).len(), 6);
    }

    #[test]
    fn a_list_from_the_future_is_not_there_for_ever() {
        assert_eq!(minute(NOW), 202612250951);
        assert_eq!(minute(1_709_164_800), 202402290000);
        let future = list(999999999999, "||a.example^\n||b.example^");
        assert!(!may_replace(&future, &list(5, "||a.example^"), NOW));
        // One that was kept somehow gives way to the one of the app.
        let place = place();
        fs::create_dir(&place.folder).unwrap();
        fs::write(place.folder.join("easylist.txt"), future).unwrap();
        assert_eq!(place.house().rules().unwrap().count, 6);
        assert!(place.house().list(&SOURCES[0]).unwrap().starts_with(b"[Adblock Plus 2.0]\n! Version: 5\n"));
    }

    /// The real lists, as the app brings them.
    #[test]
    fn the_lists_that_come_with_the_app_are_whole() {
        let brought = Path::new(env!("CARGO_MANIFEST_DIR")).join("../Resources/Blocking");
        for source in &SOURCES {
            let rules = read(&fs::read(brought.join(source.file)).unwrap()).unwrap();
            assert!(rules.iter().filter(|rule| !rule.allows).count() > 1_000, "{}", source.file);
            assert!(rules.iter().all(|rule| rule.allows || rule.party == Party::Third));
        }
    }
}
