//! Chats and settings of a profile on disk. One folder for each chat, so deleting a chat is deleting its folder.

use crate::chat::*;
use crate::connectors::Connector;
use crate::gate::{Memory, Mode, Rules};
use crate::outside::{OfOutside, OutsideApp};
use serde::{Deserialize, Serialize, de::DeserializeOwned};
use std::collections::BTreeMap;
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Record {
    pub id: String,
    pub title: String,
    pub created_at: u64,
    pub updated_at: u64,
    pub ai: AiChoice,
    pub mode: Mode,
    pub messages: Vec<Message>,
    #[serde(default)]
    pub memory: Memory,
    /// What earlier messages said, for long chats.
    #[serde(default)]
    pub summary: Option<Summary>,
    /// Step id to the app's undo token.
    #[serde(default)]
    pub undo: BTreeMap<String, String>,
    /// Ids of the connectors the person chose for this chat.
    #[serde(default)]
    pub connectors: Vec<String>,
    #[serde(default)]
    pub routine: Option<OfRoutine>,
    /// Another AI app works here, and none of Selancar.
    #[serde(default)]
    pub outside: Option<OfOutside>,
    /// Goes out when the AI is done.
    #[serde(default)]
    pub waiting: Vec<WaitingMessage>,
}

/// The routine that started a chat, and what it had to keep to at that time.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct OfRoutine {
    pub id: String,
    pub sites: Vec<String>,
    pub may_act: bool,
    /// Whether it may read the person's notes.
    #[serde(default)]
    pub notes: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Summary {
    pub text: String,
    /// The messages before this position are in it.
    pub covers: usize,
}

/// What belongs to one profile.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct Settings {
    pub rules: Rules,
    pub connectors: Vec<Connector>,
    /// The person's own notes, which AI may read.
    pub notes: Option<NotesFolder>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct NotesFolder {
    pub path: String,
    /// AI may suggest to write a note. The person still sees each one first.
    pub may_save: bool,
}

/// What all profiles share.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct CommonSettings {
    pub ai_on: bool,
    pub browsing_on: bool,
    pub connectors_on: bool,
    pub routines_on: bool,
    /// The person holds all routines back for a while. One they start by hand still runs.
    pub routines_paused: bool,
    /// AI may remember things about the person.
    pub memory_on: bool,
    /// An AI joins and shortens memories now and then.
    pub tidies_memory: bool,
    /// For chats, and for everything else too until `models_apart`.
    pub default_ai: Option<AiChoice>,
    /// Routines and quick jobs may have a model of their own. Turned off, their choices are kept for the next time.
    pub models_apart: bool,
    /// Nil is the same as for chats.
    pub routine_ai: Option<AiChoice>,
    pub quick_ai: Option<AiChoice>,
    pub default_mode: Mode,
    pub apis: Vec<ApiConnection>,
    /// How each installed AI app is used. One that is not here uses its login.
    pub apps: Vec<AppUse>,
    pub logins: Vec<Login>,
    /// Chats of OpenCode that could not be removed yet, by login.
    pub leftovers: Vec<Leftover>,
    /// Other AI apps that the person let in.
    pub outside: Vec<OutsideApp>,
}

impl Default for CommonSettings {
    fn default() -> Self {
        Self {
            ai_on: true,
            browsing_on: true,
            default_ai: None,
            models_apart: false,
            routine_ai: None,
            quick_ai: None,
            connectors_on: true,
            routines_on: true,
            routines_paused: false,
            memory_on: true,
            tidies_memory: true,
            default_mode: Mode::Auto,
            apis: vec![],
            apps: vec![],
            logins: vec![],
            leftovers: vec![],
            outside: vec![],
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Leftover {
    pub login: Option<String>,
    pub session: String,
}

/// How an AI app is used. Nothing but the person changes it, so nobody pays for a key without having chosen it.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum AppWay {
    /// With the login the app has on this computer.
    #[default]
    SignIn,
    /// With a key of the person, which the service bills by use.
    Key,
    /// Neither started nor looked for.
    Off,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct AppUse {
    pub kind: AiKind,
    pub way: AppWay,
    /// The last four characters of the key, when there is one. The key is in the app's key storage.
    pub key_end: Option<String>,
    /// What it goes back to when it is turned on again.
    pub before_off: AppWay,
}

impl AppUse {
    pub fn new(kind: AiKind) -> Self {
        Self { kind, way: AppWay::SignIn, key_end: None, before_off: AppWay::SignIn }
    }

    pub fn set(&mut self, way: AppWay) {
        if way == AppWay::Off && self.way != AppWay::Off {
            self.before_off = self.way;
        }
        self.way = way;
    }
}

impl CommonSettings {
    pub fn app(&self, kind: AiKind) -> AppUse {
        self.apps.iter().find(|a| a.kind == kind).cloned().unwrap_or_else(|| AppUse::new(kind))
    }

    pub fn change_app(&mut self, kind: AiKind, change: impl FnOnce(&mut AppUse)) {
        let mut one = self.app(kind);
        change(&mut one);
        self.apps.retain(|a| a.kind != kind);
        self.apps.push(one);
    }
}

/// Another login of an AI app, such as work and personal. The folder is the one that app keeps it in.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct Login {
    pub id: String,
    pub kind: AiKind,
    pub name: String,
    pub folder: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum ApiStyle {
    OpenAi,
    Anthropic,
    /// Ollama's own way, because only there it can be told how much text to keep.
    Ollama,
}

/// An added API. The key is not here: it stays in the app's key storage under `id`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct ApiConnection {
    pub id: String,
    pub name: String,
    pub style: ApiStyle,
    pub address: String,
    pub has_key: bool,
    pub models: Vec<ApiModel>,
    /// The person turned it off. Its key and models stay.
    #[serde(default)]
    #[uniffi(default = false)]
    pub off: bool,
}

/// What the Test step found out about a model.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct ApiModel {
    pub id: String,
    /// Nil until it was tested.
    pub can_act: Option<bool>,
    pub reads_pictures: Option<bool>,
    /// How much text it can hold, in tokens, when the API says so.
    pub context: Option<u32>,
}

pub struct Store {
    root: PathBuf,
    /// Where a copy from before profiles may still be.
    copy: Option<PathBuf>,
    /// Its profile was removed, so nothing may be written any more.
    closed: AtomicBool,
}

pub fn valid_id(id: &str) -> bool {
    !id.is_empty() && id.len() <= 64 && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')
}

fn bad_id() -> io::Error {
    io::Error::new(io::ErrorKind::InvalidInput, "not a chat id")
}

impl Store {
    pub fn open(root: PathBuf, copy: Option<PathBuf>) -> io::Result<Self> {
        for dir in [root.clone(), root.join("chats")] {
            private_dir(&dir)?;
        }
        Ok(Self { root, copy, closed: AtomicBool::new(false) })
    }

    /// From now on nothing is written, whoever still holds a chat.
    pub fn close(&self) {
        self.closed.store(true, Ordering::SeqCst);
    }

    fn must_be_open(&self) -> io::Result<()> {
        if self.closed.load(Ordering::SeqCst) { Err(io::Error::new(io::ErrorKind::NotFound, "this profile was removed")) } else { Ok(()) }
    }

    pub fn routines_file(&self) -> PathBuf {
        self.root.join("routines.json")
    }

    fn chat_dir(&self, id: &str) -> io::Result<PathBuf> {
        if valid_id(id) { Ok(self.root.join("chats").join(id)) } else { Err(bad_id()) }
    }

    pub fn save(&self, record: &Record) -> io::Result<()> {
        self.must_be_open()?;
        let dir = self.chat_dir(&record.id)?;
        private_dir(&dir)?;
        write_json(&dir.join("chat.json"), record)?;
        let summary = ChatSummary {
            id: record.id.clone(),
            title: record.title.clone(),
            created_at: record.created_at,
            updated_at: record.updated_at,
            ai: record.ai.clone(),
            routine: record.routine.as_ref().map(|r| r.id.clone()),
            outside: record.outside.clone(),
        };
        write_json(&dir.join("summary.json"), &summary)
    }

    pub fn folder(&self) -> &Path {
        &self.root
    }

    pub fn load(&self, id: &str) -> io::Result<Record> {
        read_json(&self.chat_dir(id)?.join("chat.json"))
    }

    /// Newest first. A damaged chat is left out instead of hiding all the others.
    pub fn list(&self) -> Vec<ChatSummary> {
        let mut chats: Vec<ChatSummary> =
            fs::read_dir(self.root.join("chats")).into_iter().flatten().flatten().filter_map(|e| read_json(&e.path().join("summary.json")).ok()).collect();
        chats.sort_by(|a, b| b.updated_at.cmp(&a.updated_at).then_with(|| a.id.cmp(&b.id)));
        chats
    }

    /// Removes the messages, the summary and the copies of attached files. Nothing goes to the Trash.
    pub fn delete(&self, id: &str) -> io::Result<()> {
        let dir = self.chat_dir(id)?;
        // The copy first, or a chat that was deleted could come back from it.
        for dir in self.copy.iter().map(|c| c.join("chats").join(id)).chain([dir]) {
            match fs::remove_dir_all(&dir) {
                Err(e) if e.kind() != io::ErrorKind::NotFound => return Err(e),
                _ => {}
            }
        }
        // So that it stays deleted after a power cut.
        flush(&fs::File::open(self.root.join("chats"))?)
    }

    pub fn attach(&self, chat: &str, attachment: &str, from: &Path) -> io::Result<()> {
        self.must_be_open()?;
        let to = self.attachment(chat, attachment)?;
        private_dir(to.parent().unwrap())?;
        fs::copy(from, &to)?;
        private_file(&to)
    }

    pub fn attach_data(&self, chat: &str, attachment: &str, data: &[u8]) -> io::Result<()> {
        self.must_be_open()?;
        let to = self.attachment(chat, attachment)?;
        private_dir(to.parent().unwrap())?;
        write_file(&to, data)
    }

    pub fn attachment(&self, chat: &str, attachment: &str) -> io::Result<PathBuf> {
        if !valid_id(attachment) {
            return Err(bad_id());
        }
        Ok(self.chat_dir(chat)?.join("files").join(attachment))
    }

    pub fn settings(&self) -> Settings {
        read_json(&self.root.join("settings.json")).unwrap_or_default()
    }

    pub fn save_settings(&self, settings: &Settings) -> io::Result<()> {
        write_json(&self.root.join("settings.json"), settings)
    }
}

pub fn read_json<T: DeserializeOwned>(path: &Path) -> io::Result<T> {
    Ok(serde_json::from_slice(&fs::read(path)?)?)
}

pub fn write_json<T: Serialize>(path: &Path, value: &T) -> io::Result<()> {
    write_file(path, &serde_json::to_vec(value)?)
}

/// Until it lies on the disk itself, so that it is still there after a power cut. A Mac waits for all it has to write then,
/// one after the other. Tests leave that out: they spent most of their time on it. No finished app does.
pub fn flush(file: &fs::File) -> io::Result<()> {
    if cfg!(debug_assertions) && std::env::var_os("SELANCAR_TESTS_NEVER_FLUSH").is_some() {
        return Ok(());
    }
    file.sync_all()
}

/// Writes next to the file first, so a crash leaves the old one whole.
pub fn write_file(path: &Path, data: &[u8]) -> io::Result<()> {
    let next = path.with_extension(format!("new-{}", crate::random_id(4)));
    let result = (|| {
        let mut options = fs::OpenOptions::new();
        options.write(true).create_new(true);
        #[cfg(unix)]
        std::os::unix::fs::OpenOptionsExt::mode(&mut options, 0o600);
        let mut file = options.open(&next)?;
        file.write_all(data)?;
        flush(&file)?;
        fs::rename(&next, path)
    })();
    if result.is_err() {
        let _ = fs::remove_file(&next);
    }
    result
}

pub fn private_dir(dir: &Path) -> io::Result<()> {
    fs::create_dir_all(dir)?;
    #[cfg(unix)]
    fs::set_permissions(dir, std::os::unix::fs::PermissionsExt::from_mode(0o700))?;
    Ok(())
}

fn private_file(_file: &Path) -> io::Result<()> {
    #[cfg(unix)]
    fs::set_permissions(_file, std::os::unix::fs::PermissionsExt::from_mode(0o600))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn record(id: &str, at: u64) -> Record {
        Record {
            id: id.into(),
            title: "Secret plans".into(),
            created_at: at,
            updated_at: at,
            ai: AiChoice::app(AiKind::Codex),
            mode: Mode::Auto,
            messages: vec![],
            memory: Memory::default(),
            summary: None,
            undo: BTreeMap::new(),
            connectors: vec![],
            routine: None,
            outside: None,
            waiting: vec![],
        }
    }

    #[test]
    fn deleting_leaves_nothing_behind() {
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path().join("ai"), None).unwrap();
        store.save(&record("a", 1)).unwrap();
        store.save(&record("b", 2)).unwrap();
        store.attach_data("a", "file1", b"Secret plans").unwrap();
        assert_eq!(store.list().iter().map(|c| c.id.as_str()).collect::<Vec<_>>(), ["b", "a"]);
        store.delete("a").unwrap();
        assert!(store.load("a").is_err());
        store.delete("b").unwrap();
        store.delete("b").unwrap();
        fn walk(dir: &Path, found: &mut Vec<PathBuf>) {
            for entry in fs::read_dir(dir).unwrap().flatten() {
                if entry.path().is_dir() { walk(&entry.path(), found) } else { found.push(entry.path()) }
            }
        }
        let mut files = vec![];
        walk(dir.path(), &mut files);
        assert!(files.is_empty(), "{files:?}");
    }

    #[test]
    fn ids_cannot_leave_the_folder() {
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path().join("ai"), None).unwrap();
        for id in ["..", "../x", "", "a/b", "."] {
            assert!(store.delete(id).is_err() && store.load(id).is_err() && store.attachment("a", id).is_err(), "{id}");
        }
        assert!(dir.path().join("ai").exists());
    }

    #[cfg(unix)]
    #[test]
    fn only_the_person_can_read_chats() {
        use std::os::unix::fs::PermissionsExt;
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path().join("ai"), None).unwrap();
        store.save(&record("a", 1)).unwrap();
        let mode = |p: PathBuf| fs::metadata(p).unwrap().permissions().mode() & 0o777;
        assert_eq!(mode(dir.path().join("ai/chats/a")), 0o700);
        assert_eq!(mode(dir.path().join("ai/chats/a/chat.json")), 0o600);
    }

    #[test]
    fn a_damaged_chat_does_not_hide_others() {
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path().to_owned(), None).unwrap();
        store.save(&record("a", 1)).unwrap();
        store.save(&record("b", 1)).unwrap();
        fs::write(dir.path().join("chats/b/summary.json"), "{").unwrap();
        assert_eq!(store.list().len(), 1);
    }
}
