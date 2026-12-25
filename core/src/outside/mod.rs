//! Other AI apps on this computer that work in Selancar, such as Claude Code in a terminal.
//!
//! The other app starts a small program from Selancar's bundle (`src/bin/selancar-mcp.rs`) and speaks the Model
//! Context Protocol with it. That program talks to the running Selancar through a socket in a private folder. Nothing
//! listens on the network, and no web page can reach a socket like that.
//!
//! `callers` says who is there, `bridge` is the small program, `talk` the protocol. What an app does goes through
//! `engine::outside` into a chat of its own, with the same broker and gate as every AI.

pub mod bridge;
pub mod callers;
pub mod talk;

use crate::gate::Mode;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::path::{Path, PathBuf};

/// An app that the person connected.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct OutsideApp {
    pub id: String,
    /// As the person knows it. The app itself cannot change it.
    pub name: String,
    /// Which of the known apps it is, for its picture and for taking it out again. Nil for any other.
    pub known: Option<String>,
    /// The profile it works in. Nil until the person said yes.
    pub profile: Option<String>,
    pub mode: Mode,
    pub paused: bool,
    /// It may open Selancar when that is closed.
    pub may_open: bool,
    /// The program that the person allowed. No other gets in with the same secret.
    pub program: Option<OutsideProgram>,
    /// Another program that came with the secret of this one. The person can allow it instead.
    #[serde(default)]
    pub stranger: Option<OutsideProgram>,
    pub added_at: u64,
    pub used_at: Option<u64>,
}

/// What macOS says about a program. Never what the program says about itself.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct OutsideProgram {
    pub path: String,
    pub name: String,
    /// Who signed it, such as "Anthropic PBC". Nil when nobody did.
    pub maker: Option<String>,
    pub team: Option<String>,
    pub identifier: Option<String>,
    /// Such as node: it runs the programs of many makers, and macOS sees no difference between them.
    pub runs_others: bool,
}

impl OutsideProgram {
    /// An update moves a program to another place, and its maker stays. One that nobody signed has only its place.
    pub fn is_same(&self, other: &Self) -> bool {
        match (&self.team, &other.team) {
            (Some(a), Some(b)) => a == b && self.identifier == other.identifier && self.identifier.is_some(),
            (None, None) => self.path == other.path,
            _ => false,
        }
    }
}

/// The app wants to work here for the first time.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct OutsideAsk {
    pub app: String,
    pub name: String,
    pub program: OutsideProgram,
}

/// The app that a chat belongs to, when no AI of Selancar works in it.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct OfOutside {
    pub app: String,
    pub name: String,
}

/// What Selancar does for the way in.
#[uniffi::export(with_foreign)]
pub trait OutsideWatcher: Send + Sync {
    /// Who signed a running program. `token` is the kernel's own word for the process of a connection, and empty for
    /// others. Nil when it is gone, or no longer what it was.
    fn program(&self, pid: u32, token: Vec<u8>) -> Option<OutsideProgram>;
    /// The one card of the first connection. Answered with `answer_outside`.
    fn asks(&self, ask: OutsideAsk);
    /// The card is no longer needed.
    fn asks_no_more(&self, app: String);
    /// Work begins in a profile that is not open.
    fn wakes(&self, profile: String);
    /// The list of apps is another one.
    fn changed(&self);
}

/// What the small program needs to get in. A file in a private folder, so the secret never stands in the settings of the
/// other app, which people copy and publish.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Pass {
    pub app: String,
    pub key: String,
    pub door: PathBuf,
    pub may_open: bool,
}

/// Kept beside the pass, so that the other app knows the tools while Selancar is closed.
pub fn tools_file(pass: &Path) -> PathBuf {
    pass.with_extension("tools.json")
}

/// Shows that somebody knows the secret without sending it. `side` keeps an answer from being used the other way round.
pub fn proof(key: &str, side: &str, theirs: &str, ours: &str) -> String {
    // HMAC, as in RFC 2104.
    let mut block = [0u8; 64];
    let hashed = Sha256::digest(key.as_bytes());
    block[..32].copy_from_slice(&hashed);
    let pad = |with: u8| block.map(|b| b ^ with);
    let inner = Sha256::new().chain_update(pad(0x36)).chain_update(format!("{side}\n{theirs}\n{ours}")).finalize();
    let all = Sha256::new().chain_update(pad(0x5c)).chain_update(inner).finalize();
    all.iter().map(|b| format!("{b:02x}")).collect()
}

pub fn same(a: &str, b: &str) -> bool {
    a.len() == b.len() && a.bytes().zip(b.bytes()).fold(0, |d, (x, y)| d | (x ^ y)) == 0
}

/// One line of the socket, also the longest that an app may send.
pub const MAX_LINE: usize = 1024 * 1024;

#[cfg(test)]
mod tests {
    use super::*;

    fn program(path: &str, team: Option<&str>) -> OutsideProgram {
        let words = team.map(str::to_owned);
        OutsideProgram {
            path: path.into(),
            name: "it".into(),
            maker: words.clone(),
            identifier: words.as_ref().map(|_| "com.example.it".into()),
            team: words,
            runs_others: false,
        }
    }

    #[test]
    fn an_update_stays_the_same_program_and_another_maker_does_not() {
        assert!(program("/a/1", Some("AAAA")).is_same(&program("/a/2", Some("AAAA"))));
        assert!(!program("/a/1", Some("AAAA")).is_same(&program("/a/1", Some("BBBB"))));
        assert!(!program("/a/1", Some("AAAA")).is_same(&program("/a/1", None)));
        assert!(program("/a/1", None).is_same(&program("/a/1", None)));
        assert!(!program("/a/1", None).is_same(&program("/a/2", None)));
    }

    #[test]
    fn a_proof_is_for_one_side_and_one_time() {
        let one = proof("key", "app", "a", "b");
        assert_eq!(one, proof("key", "app", "a", "b"));
        for other in [proof("kez", "app", "a", "b"), proof("key", "door", "a", "b"), proof("key", "app", "b", "a"), proof("key", "app", "a", "c")] {
            assert_ne!(one, other);
        }
    }
}
