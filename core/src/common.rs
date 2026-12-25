//! What all profiles share: who can answer, the switches that turn AI on or off, and the one folder on disk.
//!
//! Chats, allowed sites, connectors and routines are not here. They belong to a profile, see `engine.rs`.

use crate::api::api_address;
use crate::broker::lock;
use crate::chat::{AiChoice, AiKind};
use crate::connectors;
use crate::engine::KeyStorage;
use crate::gallery::Shelf;
use crate::now;
use crate::site;
use crate::skills::Skills;
use crate::store::{CommonSettings, Settings, Store, flush, read_json, valid_id, write_json};
use serde::{Deserialize, Serialize};
use std::fs::{self, File};
use std::io;
use std::path::{Path, PathBuf};
use std::sync::atomic::AtomicUsize;
use std::sync::{Arc, Mutex};
use std::time::Duration;

/// How long the files of before stay after they were moved into the first profile.
const KEEP_BEFORE: u64 = 3 * 86_400;
/// Another Selancar may still be ending, for example the one before an update.
const PATIENCE: Duration = Duration::from_secs(6);
const BEFORE: [&str; 3] = ["ai-settings.json", "routines.json", "chats"];

pub struct Common {
    root: PathBuf,
    settings: Mutex<CommonSettings>,
    pub skills: Skills,
    pub gallery: Shelf,
    /// Held as long as this lives, so two Selancars never write over each other.
    in_use: Mutex<Option<File>>,
    /// How many pages of one task AI may work on at once.
    pub pages_at_once: Arc<AtomicUsize>,
}

/// Written last, so what it says is true.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
struct Layout {
    version: u32,
    /// The profile that got everything there was before, and when.
    #[serde(default)]
    moved: Option<(String, u64)>,
}

fn pages() -> Arc<AtomicUsize> {
    Arc::new(AtomicUsize::new(crate::lanes::MOST_PAGES))
}

impl Common {
    /// Opens the folder and brings it into today's order. What was there before profiles goes to `first`.
    pub fn open(root: PathBuf, first: &str, keys: &dyn KeyStorage) -> io::Result<Self> {
        if !valid_id(first) {
            return Err(io::Error::new(io::ErrorKind::InvalidInput, "not a profile"));
        }
        crate::store::private_dir(&root)?;
        let in_use = take(&root)?;
        settle(&root, first)?;
        crate::store::private_dir(&root.join("empty"))?;
        let settings = read_json(&root.join("shared.json")).unwrap_or_default();
        let (skills, gallery) = (Skills::open(&root), Shelf::new(&root));
        let common = Self { root, settings: Mutex::new(settings), skills, gallery, in_use: Mutex::new(Some(in_use)), pages_at_once: pages() };
        common.sweep(keys);
        Ok(common)
    }

    /// Nothing of it is kept, for the check of an AI app.
    pub fn nowhere() -> Self {
        let root = std::env::temp_dir().join("selancar-nowhere");
        let (skills, gallery) = (Skills::open(&root), Shelf::new(&root));
        Self { root, settings: Mutex::default(), skills, gallery, in_use: Mutex::default(), pages_at_once: pages() }
    }

    /// Another core may open the folder from now on.
    pub fn let_go(&self) {
        lock(&self.in_use).take();
    }

    pub fn settings(&self) -> CommonSettings {
        lock(&self.settings).clone()
    }

    pub fn change<R>(&self, change: impl FnOnce(&mut CommonSettings) -> R) -> R {
        let mut settings = lock(&self.settings);
        let result = change(&mut settings);
        // Failing to save must not stop a chat. The choice holds until Selancar quits.
        let _ = write_json(&self.root.join("shared.json"), &*settings);
        result
    }

    /// Whether what this AI reads stays on this computer or in the person's own network.
    pub fn is_local(&self, ai: &AiChoice) -> bool {
        let settings = lock(&self.settings);
        let api = settings.apis.iter().find(|a| ai.kind == AiKind::Api && Some(&a.id) == ai.connection.as_ref());
        api.and_then(|a| api_address(&a.address).ok()).is_some_and(|u| site::place_of(&u) != site::Place::Internet)
    }

    pub fn browsing_on(&self) -> bool {
        lock(&self.settings).browsing_on
    }

    pub fn root(&self) -> &std::path::Path {
        &self.root
    }

    /// An empty folder the AI apps start in, so there is nothing around them.
    pub fn empty_dir(&self) -> PathBuf {
        self.root.join("empty")
    }

    /// Where an app keeps its settings when it runs with a key, so that its normal login takes no part.
    pub fn key_home(&self, kind: AiKind) -> PathBuf {
        self.root.join("with-key").join(crate::apps::program_name(kind).unwrap_or("api"))
    }

    pub fn cache_file(&self) -> PathBuf {
        self.root.join("checked-apps.json")
    }

    pub fn store(&self, profile: &str) -> io::Result<Store> {
        if !valid_id(profile) {
            return Err(io::Error::new(io::ErrorKind::InvalidInput, "not a profile"));
        }
        let is_first = layout(&self.root).and_then(|l| l.moved).is_some_and(|(first, _)| first == profile);
        Store::open(self.profile_dir(profile), is_first.then(|| self.root.join("before-profiles")))
    }

    fn profile_dir(&self, id: &str) -> PathBuf {
        self.root.join("profiles").join(id)
    }

    /// Nobody may work in it any more. First it is out of reach, at once, and then it goes away. What a crash leaves of
    /// it goes at the next start.
    pub fn remove(&self, profile: &str, keys: &dyn KeyStorage) -> io::Result<()> {
        if !valid_id(profile) {
            return Err(io::Error::new(io::ErrorKind::InvalidInput, "not a profile"));
        }
        if layout(&self.root).and_then(|l| l.moved).is_some_and(|(first, _)| first == profile) {
            remove(&self.root.join("before-profiles"))?;
        }
        self.sweep(keys);
        let dir = self.profile_dir(profile);
        if dir.exists() {
            fs::rename(&dir, dir.with_extension("gone"))?;
            sync(&self.root.join("profiles"));
        }
        self.sweep(keys);
        self.skills.forget_profile(profile);
        Ok(())
    }

    /// Ends what `remove` began: first the keys, which nobody could find without the settings, then the files.
    fn sweep(&self, keys: &dyn KeyStorage) {
        for entry in fs::read_dir(self.root.join("profiles")).into_iter().flatten().flatten() {
            let path = entry.path();
            if path.extension().is_none_or(|e| e != "gone") {
                continue;
            }
            for connector in read_json::<Settings>(&path.join("settings.json")).unwrap_or_default().connectors {
                keys.remove(connectors::key_name(&connector.id));
            }
            let _ = fs::remove_dir_all(path);
        }
    }
}

fn take(root: &Path) -> io::Result<File> {
    let file = File::options().create(true).truncate(false).write(true).open(root.join("in-use"))?;
    let start = std::time::Instant::now();
    loop {
        match file.try_lock() {
            Ok(()) => return Ok(file),
            Err(fs::TryLockError::WouldBlock) if start.elapsed() < PATIENCE => std::thread::sleep(Duration::from_millis(50)),
            Err(fs::TryLockError::WouldBlock) => return Err(io::Error::new(io::ErrorKind::WouldBlock, "another Selancar uses its chats")),
            Err(fs::TryLockError::Error(e)) => return Err(e),
        }
    }
}

fn layout(root: &Path) -> Option<Layout> {
    read_json(&root.join("layout.json")).ok()
}

fn sync(dir: &Path) {
    let _ = File::open(dir).and_then(|d| flush(&d));
}

fn remove(path: &Path) -> io::Result<()> {
    let result = if path.is_dir() { fs::remove_dir_all(path) } else { fs::remove_file(path) };
    match result {
        Err(e) if e.kind() != io::ErrorKind::NotFound => Err(e),
        _ => Ok(()),
    }
}

/// Copies a folder or a file. On the Mac's own file system this shares the blocks, so it takes no room and no time.
fn copy(from: &Path, to: &Path) -> io::Result<()> {
    if !from.is_dir() {
        fs::copy(from, to)?;
        return Ok(());
    }
    crate::store::private_dir(to)?;
    for entry in fs::read_dir(from)? {
        let entry = entry?;
        copy(&entry.path(), &to.join(entry.file_name()))?;
    }
    Ok(())
}

/// Until 2026-12-23 there was one set of chats for everybody. It goes to the first profile.
///
/// The old files are only read until `layout.json` says that the new ones are complete. Whenever this is cut off
/// before that, the next start begins again from the old ones. After it, they are kept for some days.
fn settle(root: &Path, first: &str) -> io::Result<()> {
    let marker = root.join("layout.json");
    let before = root.join("before-profiles");
    let has_old = || BEFORE.iter().any(|name| root.join(name).exists());
    if !marker.exists() {
        let mut moved = None;
        if has_old() {
            let next = root.join("moving");
            remove(&next)?;
            crate::store::private_dir(&next)?;
            let old = root.join("ai-settings.json");
            if old.exists() {
                // A disk that cannot be read stops the move. A file without sense never had any.
                let text = fs::read(old)?;
                let all: CommonSettings = serde_json::from_slice(&text).unwrap_or_default();
                let own: Settings = serde_json::from_slice(&text).unwrap_or_default();
                write_json(&root.join("shared.json"), &all)?;
                write_json(&next.join("settings.json"), &own)?;
            }
            for name in ["routines.json", "chats"] {
                if root.join(name).exists() {
                    copy(&root.join(name), &next.join(name))?;
                }
            }
            sync(&next);
            let place = root.join("profiles").join(first);
            // Left by a move that was cut off. Nobody can have used it.
            remove(&place)?;
            crate::store::private_dir(&root.join("profiles"))?;
            fs::rename(&next, &place)?;
            sync(&root.join("profiles"));
            moved = Some((first.to_owned(), now()));
        }
        write_json(&marker, &Layout { version: 2, moved })?;
        sync(root);
    }
    if has_old() {
        crate::store::private_dir(&before)?;
        for name in BEFORE {
            let (from, to) = (root.join(name), before.join(name));
            if from.exists() {
                remove(&to)?;
                fs::rename(from, to)?;
            }
        }
        sync(root);
    }
    let Some((first, at)) = layout(root).and_then(|l| l.moved) else { return Ok(()) };
    if before.exists() {
        heal(&before.join("chats"), &root.join("profiles").join(first).join("chats"));
        if now().saturating_sub(at) > KEEP_BEFORE {
            remove(&before)?;
        }
    }
    Ok(())
}

/// While the copy is there, a chat that did not arrive whole comes from it once more. A deleted one is gone from both.
fn heal(from: &Path, to: &Path) {
    for entry in fs::read_dir(from).into_iter().flatten().flatten() {
        let (old, new) = (entry.path(), to.join(entry.file_name()));
        let is_whole = |chat: &Path| read_json::<crate::store::Record>(&chat.join("chat.json")).is_ok();
        if !is_whole(&new) && is_whole(&old) {
            let _ = remove(&new).and_then(|()| copy(&old, &new));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeSet;

    struct Keys(Mutex<BTreeSet<String>>);
    impl KeyStorage for Keys {
        fn read(&self, _: String) -> Option<String> {
            None
        }
        fn write(&self, id: String, _: String) -> bool {
            lock(&self.0).insert(id)
        }
        fn remove(&self, id: String) {
            lock(&self.0).remove(&id);
        }
    }

    fn keys() -> Keys {
        Keys(Mutex::new(["connector-mei5vinkw7vq", "59axw5uxnzkp", "connector-other"].map(str::to_owned).into()))
    }

    /// Made with the app as it was before profiles.
    fn old() -> tempfile::TempDir {
        let dir = tempfile::tempdir().unwrap();
        copy(&Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/data/before-profiles"), dir.path()).unwrap();
        dir
    }

    fn check(root: &Path, first: &str) {
        let common = Common::open(root.to_owned(), first, &keys()).unwrap();
        let shared = common.settings();
        assert!(!shared.models_apart && shared.routine_ai.is_none() && shared.quick_ai.is_none(), "one model for everything, as before");
        assert_eq!(shared.default_ai.unwrap().connection.as_deref(), Some("59axw5uxnzkp"));
        assert_eq!(shared.apis.len(), 1);
        let store = common.store(first).unwrap();
        let own = store.settings();
        assert_eq!(own.connectors.len(), 1);
        assert_eq!(own.rules.always_sites.iter().map(String::as_str).collect::<Vec<_>>(), ["shop.example"]);
        assert_eq!(store.list().len(), 2);
        for chat in store.list() {
            assert!(!store.load(&chat.id).unwrap().messages.is_empty());
        }
        assert!(std::fs::read_to_string(store.routines_file()).unwrap().contains("Morning mail"));
        // Nobody else gets any of it.
        let other = common.store("other").unwrap();
        assert!(other.list().is_empty() && other.settings().connectors.is_empty() && !other.routines_file().exists());
        assert!(other.settings().rules.always_sites.is_empty());
    }

    #[test]
    fn what_was_there_goes_to_the_first_profile() {
        let dir = old();
        check(dir.path(), "one");
        assert!(dir.path().join("before-profiles/chats").exists() && !dir.path().join("chats").exists());
        // Another first profile later changes nothing.
        let common = Common::open(dir.path().to_owned(), "two", &keys()).unwrap();
        assert!(common.store("two").unwrap().list().is_empty() && common.store("one").unwrap().list().len() == 2);
    }

    /// Every state that a crash can leave behind, made by hand.
    #[test]
    fn the_move_can_be_cut_off_anywhere() {
        let cut: [fn(&Path); 6] = [
            // Half copied.
            |r| copy(&r.join("ai-settings.json"), &r.join("moving")).unwrap(),
            |r| {
                private(r, "moving/chats");
                fs::write(r.join("shared.json"), "{}").unwrap();
            },
            // In its place, but not yet declared complete.
            |r| {
                private(r, "profiles/one/chats/half");
                fs::write(r.join("profiles/one/settings.json"), "{").unwrap();
            },
            // Complete, and the old files are still where they were.
            |r| {
                drop(Common::open(r.to_owned(), "one", &keys()).unwrap());
                for name in BEFORE {
                    fs::rename(r.join("before-profiles").join(name), r.join(name)).unwrap();
                }
            },
            // Only some of them were put away.
            |r| {
                drop(Common::open(r.to_owned(), "one", &keys()).unwrap());
                fs::rename(r.join("before-profiles/chats"), r.join("chats")).unwrap();
            },
            // A chat that did not reach the disk whole.
            |r| {
                drop(Common::open(r.to_owned(), "one", &keys()).unwrap());
                fs::write(r.join("profiles/one/chats/yss443b9uzkfc6jezbvz/chat.json"), "").unwrap();
            },
        ];
        fn private(root: &Path, dir: &str) {
            crate::store::private_dir(&root.join(dir)).unwrap();
        }
        for (n, cut) in cut.into_iter().enumerate() {
            let dir = old();
            cut(dir.path());
            println!("cut {n}");
            check(dir.path(), "one");
            check(dir.path(), "one");
            assert!(!dir.path().join("moving").exists());
        }
    }

    #[test]
    fn the_copy_goes_after_some_days_and_with_a_deleted_chat_at_once() {
        let dir = old();
        let common = Common::open(dir.path().to_owned(), "one", &keys()).unwrap();
        let store = common.store("one").unwrap();
        let copy = dir.path().join("before-profiles/chats/yss443b9uzkfc6jezbvz");
        assert!(copy.exists());
        store.delete("yss443b9uzkfc6jezbvz").unwrap();
        assert!(!copy.exists());
        drop(common);
        let common = Common::open(dir.path().to_owned(), "one", &keys()).unwrap();
        assert_eq!(common.store("one").unwrap().list().len(), 1, "it does not come back");
        drop(common);
        let long_ago = Layout { version: 2, moved: Some(("one".into(), now() - KEEP_BEFORE - 5)) };
        write_json(&dir.path().join("layout.json"), &long_ago).unwrap();
        let common = Common::open(dir.path().to_owned(), "one", &keys()).unwrap();
        assert!(!dir.path().join("before-profiles").exists() && common.store("one").unwrap().list().len() == 1);
    }

    #[test]
    fn a_removed_profile_takes_its_keys_with_it_also_after_a_crash() {
        let left = |keys: &Keys| lock(&keys.0).iter().cloned().collect::<Vec<_>>();
        let dir = old();
        let keys = keys();
        let common = Common::open(dir.path().to_owned(), "one", &keys).unwrap();
        common.store("two").unwrap();
        common.remove("two", &keys).unwrap();
        assert_eq!(left(&keys).len(), 3, "another profile's keys stay");
        common.remove("one", &keys).unwrap();
        assert_eq!(left(&keys), ["59axw5uxnzkp", "connector-other"], "the key of the API is everybody's");
        assert!(fs::read_dir(dir.path().join("profiles")).unwrap().next().is_none());
        assert!(!dir.path().join("before-profiles").exists());
        drop(common);

        // Cut off after the first step.
        let (dir, keys) = (old(), self::tests::keys());
        drop(Common::open(dir.path().to_owned(), "one", &keys).unwrap());
        fs::rename(dir.path().join("profiles/one"), dir.path().join("profiles/one.gone")).unwrap();
        drop(Common::open(dir.path().to_owned(), "two", &keys).unwrap());
        assert_eq!(left(&keys), ["59axw5uxnzkp", "connector-other"]);
        for id in ["..", "", "one.gone", "a/b"] {
            assert!(Common::open(dir.path().to_owned(), id, &keys).is_err(), "{id}");
        }
    }

    #[test]
    fn two_never_use_the_folder_at_once() {
        let dir = tempfile::tempdir().unwrap();
        let first = Common::open(dir.path().to_owned(), "one", &keys()).unwrap();
        let path = dir.path().to_owned();
        let second = std::thread::spawn(move || Common::open(path, "one", &keys()).map(|_| std::time::Instant::now()));
        std::thread::sleep(Duration::from_millis(200));
        let ended = std::time::Instant::now();
        drop(first);
        assert!(second.join().unwrap().unwrap() >= ended, "it waits for the other one to end");
    }
}
