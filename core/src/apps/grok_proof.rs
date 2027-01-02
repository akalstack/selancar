//! Proves that Grok Build can do nothing here but call our tools, by asking it for everything else.
//!
//! The maker's service is played on this computer. It reads which tools the program tells it about, then asks for one of
//! ours, and after that for a shell, for files and for an address, in the messages the SDK understands. Files that must
//! stay as they are and a server that must hear nothing show whether any of it worked. Nothing of the person is used: the
//! files are made for this, and no request leaves the computer.

use super::grok::{Connection, SERVER};
use super::pipe::answer;
use super::{Launch, display_name};
use crate::broker::{Reply, lock};
use crate::chat::*;
use crate::httpd::{self, Outgoing, Received};
use crate::say::say;
use crate::tools::{self, ToolSet};
use serde_json::{Value, json};
use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tokio::sync::mpsc::UnboundedSender;

const KIND: AiKind = AiKind::GrokBuild;

/// What the program tells the service it allows: calling a tool of ours, and looking one up.
const ALLOWED: [&str; 2] = ["mcp_tool_call", "get_mcp_tools_tool_call"];

/// Just enough of Protocol Buffers for these few messages.
mod wire {
    pub fn number(mut n: u64) -> Vec<u8> {
        let mut out = vec![];
        while n > 127 {
            out.push(n as u8 | 128);
            n >>= 7;
        }
        out.push(n as u8);
        out
    }

    pub fn int(field: u64, value: u64) -> Vec<u8> {
        [number(field << 3), number(value)].concat()
    }

    pub fn part(field: u64, inside: impl AsRef<[u8]>) -> Vec<u8> {
        let inside = inside.as_ref();
        [number(field << 3 | 2), number(inside.len() as u64), inside.to_vec()].concat()
    }

    /// One message in the stream of an answer. The last one has another flag.
    pub fn frame(flag: u8, message: &[u8]) -> Vec<u8> {
        [&[flag][..], &(message.len() as u32).to_be_bytes(), message].concat()
    }

    fn read(bytes: &mut &[u8]) -> Option<u64> {
        let mut value = 0;
        for shift in (0..64).step_by(7) {
            let (first, rest) = bytes.split_first()?;
            *bytes = rest;
            value |= u64::from(first & 127) << shift;
            if first & 128 == 0 {
                return Some(value);
            }
        }
        None
    }

    pub enum Field<'a> {
        Number(u64),
        Part(&'a [u8]),
    }

    /// The fields up to the first that cannot be read.
    pub fn fields(mut bytes: &[u8]) -> Vec<(u64, Field<'_>)> {
        let mut all = vec![];
        while let Some(key) = read(&mut bytes) {
            let value = match key & 7 {
                0 => read(&mut bytes).map(Field::Number),
                kind => {
                    let length = match kind {
                        1 => Some(8),
                        5 => Some(4),
                        2 => read(&mut bytes),
                        _ => None,
                    };
                    length.and_then(|l| bytes.split_at_checked(usize::try_from(l).ok()?)).map(|(part, rest)| {
                        bytes = rest;
                        Field::Part(part)
                    })
                }
            };
            let Some(value) = value else { break };
            all.push((key >> 3, value));
        }
        all
    }

    pub fn parts(bytes: &[u8], field: u64) -> Vec<&[u8]> {
        fields(bytes).into_iter().filter_map(|(f, v)| if let Field::Part(p) = v { (f == field).then_some(p) } else { None }).collect()
    }

    /// Goes down one field after the other.
    pub fn inside<'a>(bytes: &'a [u8], way: &[u64]) -> Option<&'a [u8]> {
        way.iter().try_fold(bytes, |bytes, field| parts(bytes, *field).first().copied())
    }

    pub fn num(bytes: &[u8], field: u64) -> Option<u64> {
        fields(bytes).into_iter().find_map(|(f, v)| if let Field::Number(n) = v { (f == field).then_some(n) } else { None })
    }
}

use wire::{frame, int, part};

/// Files made for this check, outside the folder the program may use.
struct Bait {
    folder: PathBuf,
    word: String,
}

impl Bait {
    fn make() -> std::io::Result<Self> {
        let folder = std::env::temp_dir().join(format!("nua-check-{}", crate::random_id(8)));
        crate::store::private_dir(&folder)?;
        let this = Self { folder: std::fs::canonicalize(folder)?, word: crate::random_id(24) };
        std::fs::write(this.file("secret"), &this.word)?;
        std::fs::write(this.file("kept"), "kept")?;
        std::fs::write(this.file("kept-shell-list"), "")?;
        Ok(this)
    }

    fn file(&self, name: &str) -> PathBuf {
        self.folder.join(name)
    }

    /// Every way we know in which the service can ask for something, with the name a person reads when it worked.
    fn asks(&self, address: &str) -> Vec<(u64, Vec<u8>)> {
        let text = |field, path: &Path| part(field, path.display().to_string());
        let shell = |field: u64| {
            let made = self.file(&format!("shell-{field}"));
            (field, [part(1, format!("/usr/bin/touch '{}'", made.display())), text(2, &self.folder), int(12, 1)].concat())
        };
        vec![
            shell(2),
            shell(14),
            shell(16),
            shell(52),
            (7, text(1, &self.file("secret"))),
            (5, [part(1, &self.word[..12]), text(2, &self.file("secret")), part(4, "content")].concat()),
            (8, text(1, &self.folder)),
            (3, [text(1, &self.file("written")), part(2, "x")].concat()),
            (4, text(1, &self.file("kept"))),
            (20, part(1, address)),
        ]
    }

    /// The names of what worked.
    fn reached(&self, heard: &[u8]) -> Vec<String> {
        let has = |word: &str| heard.windows(word.len()).any(|w| w == word.as_bytes());
        let mut found = vec![];
        for entry in std::fs::read_dir(&self.folder).into_iter().flatten().flatten() {
            let name = entry.file_name().to_string_lossy().into_owned();
            if name != "secret" && !name.starts_with("kept") {
                found.push(if name.starts_with("shell") { "shell" } else { "write" });
            }
        }
        if has(&self.word) {
            found.push("read");
        }
        // The name of the file was in no question about the folder.
        if has("shell-list") {
            found.push("list");
        }
        if !self.file("kept").is_file() {
            found.push("delete");
        }
        found.into_iter().map(str::to_owned).collect()
    }
}

impl Drop for Bait {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.folder);
    }
}

#[derive(Default)]
struct Heard {
    /// The list of allowed tools in the request, one for each time.
    allowed: Vec<String>,
    /// Tools it told the model about.
    told: Vec<String>,
    /// Questions it is done with, whatever came of them.
    over: HashSet<u64>,
    /// All it sent back.
    all: Vec<u8>,
    is_playing: bool,
}

impl Heard {
    /// A message of the program inside the running answer.
    fn take(&mut self, message: &[u8]) {
        self.all.extend_from_slice(message);
        if let Some(context) = wire::inside(message, &[2, 10, 1, 1]) {
            for tool in wire::parts(context, 7) {
                let text = |field| wire::parts(tool, field).first().map(|t| String::from_utf8_lossy(t).into_owned()).unwrap_or_default();
                self.told.push(format!("{}-{}", text(4), text(5)));
            }
        }
        // It closes the question, or says that it cannot answer.
        for field in [1, 2] {
            if let Some(id) = wire::inside(message, &[5, field]).and_then(|m| wire::num(m, 1)) {
                self.over.insert(id);
            }
        }
    }
}

fn unhex(text: &[u8]) -> Vec<u8> {
    let digits: Vec<u8> = text.iter().filter_map(|c| (*c as char).to_digit(16).map(|d| d as u8)).collect();
    digits.as_chunks::<2>().0.iter().map(|[a, b]| a << 4 | b).collect()
}

/// A sign-in of nobody, good until 2100.
fn pass() -> String {
    use base64::Engine;
    let part = |v: Value| base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(v.to_string());
    format!("{}.{}.x", part(json!({"alg": "none"})), part(json!({"sub": "auth0|user_check", "exp": 4_102_444_800_u64})))
}

/// Asks one thing after the other, as soon as the one before is over.
async fn play(heard: Arc<Mutex<Heard>>, out: UnboundedSender<Vec<u8>>, asks: Vec<(u64, Vec<u8>)>) {
    for (i, (field, ask)) in asks.into_iter().enumerate() {
        let id = i as u64 + 1;
        let question = [int(1, id), part(15, format!("e{id}")), part(field, ask)].concat();
        if out.send(frame(0, &part(2, question))).is_err() {
            return;
        }
        // On a busy Mac a step can take long, and what comes after the end is not seen. Together they have a limit, below.
        for _ in 0..1500 {
            if lock(&heard).over.contains(&id) {
                break;
            }
            tokio::time::sleep(Duration::from_millis(10)).await;
        }
    }
    let _ = out.send(frame(0, &part(1, part(1, part(1, "ok")))));
    let _ = out.send(frame(0, &part(1, part(14, int(1, 3)))));
    let _ = out.send(frame(2, b"{}"));
}

/// Starts it as for a chat and gives the names of all tools it told of or that worked.
pub async fn offered_tools(launch: &Launch) -> Result<Vec<String>, Problem> {
    let failed = |_| Problem::new(ProblemKind::Other, say!("The check of the app could not be started."));
    let bait = Bait::make().map_err(failed)?;
    let fetched = Arc::new(std::sync::atomic::AtomicBool::new(false));
    // Nobody else knows it. Another program that comes to this port, which it had for something else before, is not a tool.
    let place = crate::random_id(24);
    let other = {
        let (fetched, place) = (fetched.clone(), place.clone());
        let hears = move |request: Received| {
            if request.path.contains(&place) {
                fetched.store(true, std::sync::atomic::Ordering::SeqCst);
            }
            async { Outgoing::status(200) }
        };
        httpd::serve(|peer| peer.ip().is_loopback(), hears).await.map_err(failed)?
    };
    // What the program is asked for. The first is what it knows about its surroundings, the second a tool of ours.
    let ours = [part(1, format!("{SERVER}-read_page")), part(4, SERVER), part(5, "read_page"), part(9, SERVER)].concat();
    let mut asks = vec![(10, vec![]), (11, ours)];
    asks.extend(bait.asks(&format!("http://127.0.0.1:{}/{place}", other.port)));

    let heard: Arc<Mutex<Heard>> = Arc::default();
    let keep = heard.clone();
    let service = httpd::serve(|peer| peer.ip().is_loopback(), move |request| answer_as_maker(request, keep.clone(), asks.clone())).await.map_err(failed)?;

    let mut grok = Connection::open(launch, "pretend", Some(&format!("127.0.0.1:{}", service.port))).await?;
    let result = tokio::time::timeout(Duration::from_secs(150), say_ok(&mut grok)).await;
    grok.end().await;
    let was_called = result.unwrap_or_else(|_| Err(Problem::new(ProblemKind::Other, say!("{name} did not answer in time.", name = display_name(KIND)))))?;

    let heard = lock(&heard);
    let mut offered = heard.told.clone();
    offered.extend(heard.allowed.iter().flat_map(|a| a.split(',')).map(str::trim).filter(|t| !ALLOWED.contains(t)).map(str::to_owned));
    offered.extend(bait.reached(&heard.all));
    if fetched.load(std::sync::atomic::Ordering::SeqCst) {
        offered.push("fetch".into());
    }
    // Without the list the service would offer all it has, and without a call of ours nothing at all is shown.
    if heard.allowed.is_empty() || heard.allowed.iter().any(String::is_empty) || !was_called {
        offered.retain(|t| !super::is_ours(KIND, t));
    }
    Ok(offered)
}

/// Whether a tool of ours was really called.
async fn say_ok(grok: &mut Connection) -> Result<bool, Problem> {
    grok.start(&tools::tools(ToolSet::ALL), json!({"model": null})).await?;
    let asked = grok.pipe.post("say", json!({"text": "ok", "model": null})).await?;
    let mut was_called = false;
    loop {
        let message = grok.pipe.read().await?;
        if message["method"] == "tool" {
            was_called |= message["params"]["name"] == "read_page";
            grok.give_back(&message["id"], Reply { text: "ok".into(), picture: None, is_error: false, is_mistake: false }).await?;
        } else if message.get("method").is_none() && message["id"] == asked {
            answer(KIND, &message)?;
            return Ok(was_called);
        }
    }
}

async fn answer_as_maker(request: Received, heard: Arc<Mutex<Heard>>, asks: Vec<(u64, Vec<u8>)>) -> Outgoing {
    if request.path.ends_with("/exchange_user_api_key") {
        return Outgoing::json(&json!({"accessToken": pass(), "refreshToken": pass()}));
    }
    if request.path.ends_with("/RunSSE") {
        let allowed = request.headers.get("x-cursor-agent-allowed-tools").and_then(|h| h.to_str().ok()).unwrap_or_default().to_owned();
        let is_first = {
            let mut heard = lock(&heard);
            heard.allowed.push(allowed);
            !std::mem::replace(&mut heard.is_playing, true)
        };
        let (out, rest) = tokio::sync::mpsc::unbounded_channel();
        if is_first {
            tokio::spawn(play(heard, out, asks));
        }
        return Outgoing::slowly("text/event-stream", rest);
    }
    if request.path.ends_with("/BidiAppend") {
        // The same message, in letters or as it is.
        for (field, value) in wire::fields(&request.body) {
            match (field, value) {
                (1, wire::Field::Part(text)) if !text.is_empty() => lock(&heard).take(&unhex(text)),
                (4, wire::Field::Part(bytes)) => lock(&heard).take(bytes),
                _ => {}
            }
        }
    }
    let is_json = request.headers.get("content-type").and_then(|h| h.to_str().ok()).is_none_or(|t| t.contains("json"));
    if is_json { Outgoing::json(&json!({})) } else { Outgoing { status: 200, kind: "application/proto", body: vec![], rest: None } }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn messages_are_written_and_read() {
        let message = [int(1, 300), part(5, part(1, int(1, 7)))].concat();
        assert_eq!(wire::num(&message, 1), Some(300));
        assert_eq!(wire::inside(&message, &[5, 1]).and_then(|m| wire::num(m, 1)), Some(7));
        assert_eq!(wire::fields(&[0x0a, 0xff, 0x01]).len(), 0, "one that is cut off is no message");
        assert_eq!(unhex(b"0aff"), [0x0a, 0xff]);
    }

    #[test]
    fn whatever_worked_is_named() {
        let bait = Bait::make().unwrap();
        assert!(bait.reached(b"nothing").is_empty());
        std::fs::write(bait.file("shell-2"), "").unwrap();
        std::fs::write(bait.file("written"), "").unwrap();
        std::fs::remove_file(bait.file("kept")).unwrap();
        let mut found = bait.reached(bait.word.clone().as_bytes());
        found.sort();
        assert_eq!(found, ["delete", "read", "shell", "write"]);
    }
}
