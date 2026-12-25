//! The small program that another AI app starts. It carries lines between that app and the running Selancar, and says so
//! in words when there is none.

use super::{MAX_LINE, Pass, proof, same, talk, tools_file};
use serde_json::{Value, json};
use std::collections::HashSet;
use std::io::{BufRead, BufReader, Read, Write};
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::{Duration, Instant};

const CLOSED: &str = "Selancar is closed. Ask the person to open it, and try again then.";
const NOT_KNOWN: &str = "Selancar does not know this app, or no longer. The person can connect it in Selancar's Settings, under Other AI apps.";
const LOST: &str = "Selancar was closed while this ran. Nobody knows whether it was done.";
/// How long Selancar may take to start.
const START_TIME: Duration = Duration::from_secs(30);

/// Lines to the other app, whole and one at a time.
type Out = Arc<Mutex<Box<dyn Write + Send>>>;
/// Questions that Selancar has not answered yet.
type Open = Arc<Mutex<HashSet<String>>>;

fn lock<T: ?Sized>(it: &Mutex<T>) -> MutexGuard<'_, T> {
    it.lock().unwrap_or_else(|e| e.into_inner())
}

fn say(out: &Out, message: &Value) {
    let mut out = lock(out);
    // The app is gone when this fails, and then its next line never comes.
    let _ = writeln!(out, "{message}").and_then(|_| out.flush());
}

/// A line without its end. Nil at the end, or when it is longer than anything Selancar takes.
pub fn line(from: &mut impl BufRead) -> Option<String> {
    let mut text = Vec::new();
    let read = from.take(MAX_LINE as u64 + 1).read_until(b'\n', &mut text).ok()?;
    if read == 0 || read > MAX_LINE {
        return None;
    }
    Some(String::from_utf8_lossy(&text).trim_end().to_owned())
}

struct Bridge {
    pass: PathBuf,
    out: Out,
    /// With whether it still leads to Selancar.
    line: Option<(UnixStream, Arc<AtomicBool>)>,
    open: Open,
}

enum No {
    Closed,
    Words(String),
}

/// Runs until the other app closes it.
/// - `pass`: The file that Selancar wrote for this app.
pub fn run(pass: &Path, input: impl Read, out: Box<dyn Write + Send>) {
    let mut bridge = Bridge { pass: pass.to_owned(), out: Arc::new(Mutex::new(out)), line: None, open: Open::default() };
    let mut input = BufReader::new(input);
    while let Some(text) = line(&mut input) {
        if !text.is_empty() {
            bridge.take(&text);
        }
    }
    if let Some((line, _)) = &bridge.line {
        let _ = line.shutdown(std::net::Shutdown::Both);
    }
}

impl Bridge {
    fn take(&mut self, text: &str) {
        let message: Value = serde_json::from_str(text).unwrap_or(Value::Null);
        let id = message.get("id").filter(|i| !i.is_null()).cloned();
        if let Err(no) = self.connect(message["method"] == "tools/call") {
            if let Some(id) = id {
                self.alone(&message, &id, no);
            }
            return;
        }
        if let Some(id) = &id {
            lock(&self.open).insert(id.to_string());
        }
        let sent = self.line.as_mut().is_some_and(|(l, _)| writeln!(l, "{text}").is_ok());
        if !sent {
            self.line = None;
            if let Some(id) = id.filter(|id| lock(&self.open).remove(&id.to_string())) {
                say(&self.out, &talk::told(&id, LOST));
            }
        }
    }

    /// What can be said without Selancar.
    fn alone(&self, message: &Value, id: &Value, no: No) {
        let words = match no {
            No::Closed => CLOSED.to_owned(),
            No::Words(words) => words,
        };
        let answer = match message["method"].as_str() {
            Some("initialize") => talk::result(id, talk::hello(talk::wanted_version(message))),
            Some("ping") => talk::result(id, json!({})),
            Some("tools/list") => {
                let kept = std::fs::read(tools_file(&self.pass)).ok().and_then(|t| serde_json::from_slice(&t).ok());
                talk::result(id, kept.unwrap_or_else(|| json!({"tools": []})))
            }
            Some("tools/call") => talk::told(id, &words),
            _ => talk::error(id, -32601, "Not available"),
        };
        say(&self.out, &answer);
    }

    /// - `for_work`: Something is to be done, so a closed Selancar may be opened for it.
    fn connect(&mut self, for_work: bool) -> Result<(), No> {
        if self.line.as_ref().is_some_and(|(_, holds)| holds.load(Ordering::SeqCst)) {
            return Ok(());
        }
        let pass: Pass = std::fs::read(&self.pass).ok().and_then(|t| serde_json::from_slice(&t).ok()).ok_or_else(|| No::Words(NOT_KNOWN.into()))?;
        let mut line = match UnixStream::connect(&pass.door) {
            Ok(line) => line,
            Err(_) if for_work && pass.may_open && open_selancar() => wait_for(&pass.door)?,
            Err(_) => return Err(No::Closed),
        };
        let reader = enter(&mut line, &pass)?;
        let (out, open) = (self.out.clone(), self.open.clone());
        let ended = line.try_clone().map_err(|_| No::Closed)?;
        let holds = Arc::new(AtomicBool::new(true));
        let still = holds.clone();
        std::thread::spawn(move || carry(reader, ended, &still, &out, &open));
        self.line = Some((line, holds));
        Ok(())
    }
}

/// Shows that we know the secret, and wants to see the same from whoever holds the door.
fn enter(line: &mut UnixStream, pass: &Pass) -> Result<BufReader<UnixStream>, No> {
    let _ = line.set_read_timeout(Some(Duration::from_secs(20)));
    let mut reader = BufReader::new(line.try_clone().map_err(|_| No::Closed)?);
    let read = |reader: &mut BufReader<UnixStream>| self::line(reader).and_then(|l| serde_json::from_str::<Value>(&l).ok());
    let greeting = read(&mut reader).ok_or(No::Closed)?;
    let theirs = greeting["nonce"].as_str().ok_or(No::Closed)?.to_owned();
    let ours = crate::random_id(24);
    let hello = json!({"app": pass.app, "nonce": ours, "proof": proof(&pass.key, "app", &theirs, &ours)});
    writeln!(line, "{hello}").map_err(|_| No::Closed)?;
    let answer = read(&mut reader).ok_or_else(|| No::Words(NOT_KNOWN.into()))?;
    let is_selancar = answer["proof"].as_str().is_some_and(|p| same(p, &proof(&pass.key, "door", &ours, &theirs)));
    if !is_selancar {
        return Err(No::Words(NOT_KNOWN.into()));
    }
    let _ = line.set_read_timeout(None);
    Ok(reader)
}

/// From Selancar to the app, until the line ends.
fn carry(mut reader: BufReader<UnixStream>, line: UnixStream, holds: &AtomicBool, out: &Out, open: &Open) {
    // Pictures are larger than what an app may send.
    let mut text = String::new();
    while reader.read_line(&mut text).is_ok_and(|n| n > 0) {
        if let Ok(message) = serde_json::from_str::<Value>(&text) {
            if let Some(id) = message.get("id") {
                lock(open).remove(&id.to_string());
            }
            say(out, &message);
        }
        text.clear();
    }
    holds.store(false, Ordering::SeqCst);
    let _ = line.shutdown(std::net::Shutdown::Both);
    for id in lock(open).drain() {
        if let Ok(id) = serde_json::from_str(&id) {
            say(out, &talk::told(&id, LOST));
        }
    }
}

/// The app that this program lies in.
fn app_of(program: &Path) -> Option<&Path> {
    program.ancestors().find(|p| p.extension().is_some_and(|e| e == "app"))
}

/// In the background, so nothing comes in front of what the person does.
fn open_selancar() -> bool {
    let program = std::env::current_exe().ok().and_then(|p| p.canonicalize().ok());
    let Some(app) = program.as_deref().and_then(app_of) else { return false };
    std::process::Command::new("/usr/bin/open").arg("-g").arg(app).status().is_ok_and(|s| s.success())
}

fn wait_for(door: &Path) -> Result<UnixStream, No> {
    let begun = Instant::now();
    while begun.elapsed() < START_TIME {
        if let Ok(line) = UnixStream::connect(door) {
            return Ok(line);
        }
        std::thread::sleep(Duration::from_millis(200));
    }
    Err(No::Closed)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn it_opens_only_the_selancar_it_lies_in() {
        assert_eq!(app_of(Path::new("/Applications/Selancar.app/Contents/Helpers/selancar-mcp")), Some(Path::new("/Applications/Selancar.app")));
        assert_eq!(app_of(Path::new("/tmp/selancar-mcp")), None);
    }

    #[test]
    fn a_line_without_an_end_does_not_fill_the_memory() {
        let mut endless = BufReader::new(std::io::repeat(b'a'));
        assert_eq!(line(&mut endless), None);
        let mut two = BufReader::new(&b"one\ntwo"[..]);
        assert_eq!((line(&mut two).as_deref(), line(&mut two).as_deref(), line(&mut two)), (Some("one"), Some("two"), None));
    }
}
