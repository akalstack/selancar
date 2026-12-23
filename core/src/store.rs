//! Chats and settings on disk. One folder for each chat, so deleting a chat is deleting its folder.

use crate::chat::*;
use crate::connectors::Connector;
use crate::gate::{Memory, Mode, Rules};
use serde::{Deserialize, Serialize, de::DeserializeOwned};
use std::collections::BTreeMap;
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};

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
}

/// The routine that started a chat, and what it had to keep to at that time.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct OfRoutine {
    pub id: String,
    pub sites: Vec<String>,
    pub may_act: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Summary {
    pub text: String,
    /// The messages before this position are in it.
    pub covers: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct Settings {
    pub ai_on: bool,
    pub browsing_on: bool,
    pub default_ai: Option<AiChoice>,
    pub default_mode: Mode,
    pub rules: Rules,
    pub apis: Vec<ApiConnection>,
    pub logins: Vec<Login>,
    /// Chats of OpenCode that could not be removed yet, by login.
    pub leftovers: Vec<Leftover>,
    pub connectors_on: bool,
    pub connectors: Vec<Connector>,
    pub routines_on: bool,
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            ai_on: true,
            browsing_on: true,
            default_ai: None,
            default_mode: Mode::Auto,
            rules: Rules::default(),
            apis: vec![],
            logins: vec![],
            leftovers: vec![],
            connectors_on: true,
            connectors: vec![],
            routines_on: true,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Leftover {
    pub login: Option<String>,
    pub session: String,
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
}

fn valid_id(id: &str) -> bool {
    !id.is_empty() && id.len() <= 64 && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')
}

fn bad_id() -> io::Error {
    io::Error::new(io::ErrorKind::InvalidInput, "not a chat id")
}

impl Store {
    pub fn open(root: PathBuf) -> io::Result<Self> {
        for dir in [root.clone(), root.join("chats"), root.join("empty")] {
            private_dir(&dir)?;
        }
        Ok(Self { root })
    }

    /// An empty folder the AI apps start in, so there is nothing around them.
    pub fn empty_dir(&self) -> PathBuf {
        self.root.join("empty")
    }

    pub fn routines_file(&self) -> PathBuf {
        self.root.join("routines.json")
    }

    pub fn cache_file(&self) -> PathBuf {
        self.root.join("checked-apps.json")
    }

    fn chat_dir(&self, id: &str) -> io::Result<PathBuf> {
        if valid_id(id) { Ok(self.root.join("chats").join(id)) } else { Err(bad_id()) }
    }

    pub fn save(&self, record: &Record) -> io::Result<()> {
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
        };
        write_json(&dir.join("summary.json"), &summary)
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
        match fs::remove_dir_all(&dir) {
            Err(e) if e.kind() != io::ErrorKind::NotFound => return Err(e),
            _ => {}
        }
        // So that it stays deleted after a power cut.
        fs::File::open(self.root.join("chats"))?.sync_all()
    }

    pub fn attach(&self, chat: &str, attachment: &str, from: &Path) -> io::Result<()> {
        let to = self.attachment(chat, attachment)?;
        private_dir(to.parent().unwrap())?;
        fs::copy(from, &to)?;
        private_file(&to)
    }

    pub fn attach_data(&self, chat: &str, attachment: &str, data: &[u8]) -> io::Result<()> {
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
        read_json(&self.root.join("ai-settings.json")).unwrap_or_default()
    }

    pub fn save_settings(&self, settings: &Settings) -> io::Result<()> {
        write_json(&self.root.join("ai-settings.json"), settings)
    }
}

pub fn read_json<T: DeserializeOwned>(path: &Path) -> io::Result<T> {
    Ok(serde_json::from_slice(&fs::read(path)?)?)
}

pub fn write_json<T: Serialize>(path: &Path, value: &T) -> io::Result<()> {
    write_file(path, &serde_json::to_vec(value)?)
}

/// Writes next to the file first, so a crash leaves the old one whole.
fn write_file(path: &Path, data: &[u8]) -> io::Result<()> {
    let next = path.with_extension(format!("new-{}", crate::random_id(4)));
    let result = (|| {
        let mut options = fs::OpenOptions::new();
        options.write(true).create_new(true);
        #[cfg(unix)]
        std::os::unix::fs::OpenOptionsExt::mode(&mut options, 0o600);
        let mut file = options.open(&next)?;
        file.write_all(data)?;
        file.sync_data()?;
        fs::rename(&next, path)
    })();
    if result.is_err() {
        let _ = fs::remove_file(&next);
    }
    result
}

fn private_dir(dir: &Path) -> io::Result<()> {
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
        }
    }

    #[test]
    fn deleting_leaves_nothing_behind() {
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path().join("ai")).unwrap();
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
        let store = Store::open(dir.path().join("ai")).unwrap();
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
        let store = Store::open(dir.path().join("ai")).unwrap();
        store.save(&record("a", 1)).unwrap();
        let mode = |p: PathBuf| fs::metadata(p).unwrap().permissions().mode() & 0o777;
        assert_eq!(mode(dir.path().join("ai/chats/a")), 0o700);
        assert_eq!(mode(dir.path().join("ai/chats/a/chat.json")), 0o600);
    }

    #[test]
    fn a_damaged_chat_does_not_hide_others() {
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path().to_owned()).unwrap();
        store.save(&record("a", 1)).unwrap();
        store.save(&record("b", 1)).unwrap();
        fs::write(dir.path().join("chats/b/summary.json"), "{").unwrap();
        assert_eq!(store.list().len(), 1);
    }
}
