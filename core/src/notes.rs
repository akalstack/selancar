//! A folder with notes that the person connected. An AI searches it here on the Mac and opens the few that fit. It
//! never gets out of the folder: no hidden files, no links, and nothing but Markdown and plain text.

use crate::broker::lock;
use crate::say::say;
use crate::tools::{clip, visible, visible_lines};
use std::collections::HashMap;
use std::fs;
use std::io::{Read, Write};
use std::path::{Component, Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::SystemTime;

const KINDS: [&str; 4] = ["md", "markdown", "txt", "text"];
const MOST_FILES: usize = 30_000;
const DEEPEST: usize = 16;
const LARGEST: u64 = 1024 * 1024;
/// More than this is not kept in memory between two searches.
const KEPT: usize = 48 * 1024 * 1024;

/// What a file held when it was last looked at. In small letters, since that is all a search needs.
#[derive(Clone)]
struct Known {
    changed: SystemTime,
    size: u64,
    low: Arc<str>,
}

#[derive(Default)]
pub struct Notes {
    /// By folder, because the person may choose another one.
    known: Mutex<(PathBuf, HashMap<PathBuf, Known>)>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Hit {
    /// From the folder on, with "/".
    pub path: String,
    pub part: String,
}

/// Only names an AI or a person may use: "Trips/Bali.md", and nothing that leads elsewhere.
fn inside(root: &Path, path: &str) -> Result<PathBuf, String> {
    let no = || Err(say!("Only Markdown and text files inside the notes folder can be used."));
    let relative = Path::new(path.trim());
    let is_plain = relative.components().all(|c| matches!(c, Component::Normal(n) if !n.to_string_lossy().starts_with('.')));
    if path.trim().is_empty() || !is_plain || path.chars().any(|c| c.is_control()) || !is_note(relative) {
        return no();
    }
    // A link anywhere on the way could lead out.
    let mut now = root.to_path_buf();
    for part in relative.components() {
        now.push(part);
        if fs::symlink_metadata(&now).is_ok_and(|m| m.file_type().is_symlink()) {
            return no();
        }
    }
    Ok(now)
}

fn is_note(path: &Path) -> bool {
    path.extension().and_then(|e| e.to_str()).is_some_and(|e| KINDS.contains(&e.to_ascii_lowercase().as_str()))
}

fn read(path: &Path) -> Result<String, String> {
    let gone = |_| say!("There is no such note.");
    let mut options = fs::File::options();
    options.read(true);
    #[cfg(unix)]
    std::os::unix::fs::OpenOptionsExt::custom_flags(&mut options, libc::O_NOFOLLOW | libc::O_NONBLOCK);
    let file = options.open(path).map_err(gone)?;
    let facts = file.metadata().map_err(gone)?;
    if !facts.is_file() {
        return Err(say!("There is no such note."));
    }
    if facts.len() > LARGEST {
        return Err(say!("This note is too large."));
    }
    let mut data = Vec::new();
    file.take(LARGEST).read_to_end(&mut data).map_err(gone)?;
    Ok(String::from_utf8_lossy(&data).into_owned())
}

impl Notes {
    /// The files, as they are now.
    fn files(root: &Path) -> Vec<(PathBuf, SystemTime, u64)> {
        let mut found = Vec::new();
        let mut folders = vec![(root.to_path_buf(), 0)];
        while let Some((folder, depth)) = folders.pop() {
            for entry in fs::read_dir(folder).into_iter().flatten().flatten() {
                if found.len() >= MOST_FILES {
                    return found;
                }
                if entry.file_name().to_string_lossy().starts_with('.') {
                    continue;
                }
                // This does not follow a link.
                let Ok(kind) = entry.file_type() else { continue };
                if kind.is_dir() && depth < DEEPEST {
                    folders.push((entry.path(), depth + 1));
                } else if kind.is_file()
                    && is_note(&entry.path())
                    && let Ok(facts) = entry.metadata()
                    && facts.len() <= LARGEST
                {
                    found.push((entry.path(), facts.modified().unwrap_or(SystemTime::UNIX_EPOCH), facts.len()));
                }
            }
        }
        found
    }

    /// The notes that fit best. An empty search gives the newest ones.
    pub fn find(&self, root: &Path, query: &str, most: usize) -> Vec<Hit> {
        let files = Self::files(root);
        let words: Vec<String> = query.to_lowercase().split(|c: char| !c.is_alphanumeric()).filter(|w| !w.is_empty()).take(12).map(str::to_owned).collect();
        let name = |path: &Path| path.strip_prefix(root).unwrap_or(path).to_string_lossy().into_owned();
        if words.is_empty() {
            let mut files = files;
            files.sort_by_key(|f| std::cmp::Reverse(f.1));
            return files.into_iter().take(most).map(|(p, ..)| Hit { path: name(&p), part: String::new() }).collect();
        }
        let mut before = std::mem::take(&mut *lock(&self.known));
        if before.0 != root {
            before = (root.to_path_buf(), HashMap::new());
        }
        let mut now: HashMap<PathBuf, Known> = HashMap::with_capacity(files.len());
        let mut size = 0;
        let mut hits: Vec<(f64, PathBuf, Arc<str>)> = Vec::new();
        for (path, changed, length) in files {
            let known = match before.1.remove(&path) {
                Some(known) if known.changed == changed && known.size == length => known,
                _ => match read(&path) {
                    Ok(text) => Known { changed, size: length, low: text.to_lowercase().into() },
                    Err(_) => continue,
                },
            };
            let score = score(&name(&path).to_lowercase(), &known.low, &words);
            if score > 0.0 {
                hits.push((score, path.clone(), known.low.clone()));
            }
            size += known.low.len();
            if size <= KEPT {
                now.insert(path, known);
            }
        }
        *lock(&self.known) = (root.to_path_buf(), now);
        hits.sort_by(|a, b| b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
        hits.into_iter().take(most).map(|(_, path, low)| Hit { part: part(&path, &low, &words), path: name(&path) }).collect()
    }

    pub fn read(&self, root: &Path, path: &str) -> Result<String, String> {
        read(&inside(root, path)?).map(|t| visible_lines(&t))
    }

    /// As it stands in the file, to compare with and to go back to. Nil when there is none yet.
    pub fn now(&self, root: &Path, path: &str) -> Result<Option<String>, String> {
        let place = inside(root, path)?;
        if place.exists() { read(&place).map(Some) } else { Ok(None) }
    }

    /// Writes only when the file still holds `before`.
    pub fn save(&self, root: &Path, path: &str, before: Option<&str>, text: &str) -> Result<(), String> {
        let place = inside(root, path)?;
        if text.len() as u64 > LARGEST {
            return Err(say!("This is too long for a note."));
        }
        if self.now(root, path)?.as_deref() != before {
            return Err(say!("The note was changed meanwhile, so nothing was done."));
        }
        let trouble = |e: std::io::Error| say!("The note could not be saved: {reason}", reason = e);
        let folder = place.parent().ok_or(say!("There is no such folder."))?;
        fs::create_dir_all(folder).map_err(trouble)?;
        let next = folder.join(format!(".{}.new", crate::random_id(8)));
        let written =
            fs::File::options().write(true).create_new(true).open(&next).and_then(|mut f| f.write_all(text.as_bytes()).and_then(|_| crate::store::flush(&f)));
        written.and_then(|_| fs::rename(&next, &place)).map_err(|e| {
            let _ = fs::remove_file(&next);
            trouble(e)
        })
    }

    /// Takes back a note that was just made, as long as nobody changed it since.
    pub fn unmake(&self, root: &Path, path: &str, text: &str) -> Result<(), String> {
        let place = inside(root, path)?;
        match self.now(root, path)? {
            Some(now) if now == text => fs::remove_file(place).map_err(|e| e.to_string()),
            _ => Err(say!("The note was changed since, so it stays.")),
        }
    }

    /// Where a note is, for opening it.
    pub fn place(root: &Path, path: &str) -> Option<PathBuf> {
        inside(root, path).ok().filter(|p| p.is_file())
    }
}

fn score(name: &str, low: &str, words: &[String]) -> f64 {
    let heads: String = low.lines().filter(|l| l.starts_with('#')).take(40).collect::<Vec<_>>().join("\n");
    let (mut total, mut found) = (0.0, 0);
    for word in words {
        let in_text = low.matches(word.as_str()).take(20).count();
        let here = if name.contains(word.as_str()) { 8.0 } else { 0.0 } + if heads.contains(word.as_str()) { 4.0 } else { 0.0 } + (1.0 + in_text as f64).ln();
        if here > 0.0 {
            found += 1;
            // Short words are in everything.
            total += here * if word.chars().count() < 4 { 0.4 } else { 1.0 };
        }
    }
    let share = f64::from(found) / words.len() as f64;
    // A long note holds many words by chance.
    total * share * share / (1.0 + (low.len() as f64 / 20_000.0)).sqrt()
}

/// The lines around the first place where most of the words stand. Read again, so it has its real letters.
fn part(path: &Path, low: &str, words: &[String]) -> String {
    let lines: Vec<&str> = low.lines().collect();
    let count = |i: usize| words.iter().filter(|w| lines[i.saturating_sub(1)..(i + 2).min(lines.len())].iter().any(|l| l.contains(w.as_str()))).count();
    let best = (0..lines.len()).max_by_key(|i| (count(*i), std::cmp::Reverse(*i))).unwrap_or(0);
    let text = read(path).unwrap_or_default();
    let around: Vec<String> = text.lines().skip(best.saturating_sub(1)).take(4).map(visible).filter(|l| !l.is_empty()).collect();
    clip(&around.join(" / "), 320)
}

/// A folder the person chose. The whole disk or the home folder is not one for notes.
pub fn checked(path: &str) -> Result<PathBuf, String> {
    let place = fs::canonicalize(path).map_err(|_| say!("This folder is not there."))?;
    if !place.is_dir() {
        return Err(say!("Choose a folder."));
    }
    let home = std::env::var_os("HOME").and_then(|h| fs::canonicalize(h).ok());
    let is_too_much = place.components().count() < 3
        || home.as_ref().is_some_and(|h| {
            h.starts_with(&place)
                || place.starts_with(h.join("Library"))
                    && !place.starts_with(h.join("Library/Mobile Documents"))
                    && !place.starts_with(h.join("Library/CloudStorage"))
        });
    if is_too_much {
        return Err(say!("Choose a folder that holds only your notes."));
    }
    Ok(place)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn folder() -> (tempfile::TempDir, PathBuf) {
        let dir = tempfile::tempdir().unwrap();
        let root = fs::canonicalize(dir.path()).unwrap().join("notes");
        fs::create_dir_all(root.join("Trips")).unwrap();
        fs::write(root.join("Trips/Bali.md"), "# Bali 2025\nWe stayed at the Alila Hotel in Ubud.\nLunch was cheap.").unwrap();
        fs::write(root.join("Food.md"), "# Food\nNasi goreng at the hotel.").unwrap();
        (dir, root)
    }

    #[test]
    fn nothing_leads_out_of_the_folder() {
        let (dir, root) = folder();
        let outside = fs::canonicalize(dir.path()).unwrap().join("secret.md");
        fs::write(&outside, "hotel secret").unwrap();
        fs::create_dir(root.join(".git")).unwrap();
        fs::write(root.join(".git/x.md"), "hotel hidden").unwrap();
        fs::write(root.join("run.sh"), "hotel script").unwrap();
        std::os::unix::fs::symlink(&outside, root.join("link.md")).unwrap();
        std::os::unix::fs::symlink(dir.path(), root.join("up")).unwrap();
        let notes = Notes::default();
        for bad in
            ["../secret.md", "/etc/hosts", "link.md", "up/secret.md", ".git/x.md", "run.sh", "", "Trips", "Trips/../../secret.md", outside.to_str().unwrap()]
        {
            assert!(notes.read(&root, bad).is_err(), "{bad}");
            assert!(notes.save(&root, bad, None, "x").is_err(), "{bad}");
        }
        let found = notes.find(&root, "hotel", 20);
        assert_eq!(found.iter().map(|h| h.path.as_str()).collect::<std::collections::BTreeSet<_>>(), ["Food.md", "Trips/Bali.md"].into());
        assert_eq!(fs::read_to_string(outside).unwrap(), "hotel secret");
    }

    #[test]
    fn the_right_one_comes_first_and_a_change_counts_at_once() {
        let (_dir, root) = folder();
        let notes = Notes::default();
        let found = notes.find(&root, "Which hotel in Bali?", 5);
        assert_eq!(found[0].path, "Trips/Bali.md");
        assert!(found[0].part.contains("Alila Hotel"), "{found:?}");
        fs::write(root.join("Food.md"), "# Food\nThe hotel in Bali, the hotel in Bali, and which hotel in Bali. Longer than before.").unwrap();
        assert!(notes.find(&root, "longer", 5)[0].part.contains("Longer than before"));
        fs::remove_file(root.join("Food.md")).unwrap();
        assert!(notes.find(&root, "longer", 5).is_empty());
    }

    #[test]
    fn a_note_is_only_written_over_what_was_shown() {
        let (_dir, root) = folder();
        let notes = Notes::default();
        let before = notes.now(&root, "Food.md").unwrap().unwrap();
        notes.save(&root, "Food.md", Some(&before), "# Food\nNew").unwrap();
        assert!(notes.save(&root, "Food.md", Some(&before), "x").unwrap_err().contains("meanwhile"));
        notes.save(&root, "New/Idea.md", None, "An idea").unwrap();
        fs::write(root.join("New/Idea.md"), "Mine now").unwrap();
        assert!(notes.unmake(&root, "New/Idea.md", "An idea").is_err());
        assert!(notes.unmake(&root, "New/Idea.md", "Mine now").is_ok() && !root.join("New/Idea.md").exists());
    }

    #[test]
    fn a_folder_that_holds_everything_is_refused() {
        assert!(checked("/").is_err() && checked("/Users").is_err() && checked("/no/such").is_err());
        assert!(checked(&std::env::var("HOME").unwrap()).is_err());
    }

    /// The plan: the right note in a folder of 5,000, without slowing the browser down.
    #[test]
    fn five_thousand_notes_are_searched_quickly() {
        let (_dir, root) = folder();
        let words = "water wind board season coast ticket price summer market train river garden".split(' ').collect::<Vec<_>>();
        for i in 0..5_000 {
            let folder = root.join(format!("Topic {}", i % 60));
            fs::create_dir_all(&folder).unwrap();
            let body: String = (0..150).map(|n| words[(i * 7 + n * n) % words.len()]).collect::<Vec<_>>().join(" ");
            fs::write(folder.join(format!("Note {i}.md")), format!("# Note {i}\n{body}\n")).unwrap();
        }
        fs::write(root.join("Topic 7/Boiler.md"), "# Heating\nThe boiler was repaired by Pak Wayan in March.").unwrap();
        let notes = Notes::default();
        let start = std::time::Instant::now();
        assert_eq!(notes.find(&root, "who repaired the boiler", 5)[0].path, "Topic 7/Boiler.md");
        let first = start.elapsed();
        let start = std::time::Instant::now();
        assert_eq!(notes.find(&root, "boiler Wayan", 5)[0].path, "Topic 7/Boiler.md");
        println!("5,000 notes: first {first:?}, then {:?}", start.elapsed());
        assert!(first.as_secs() < 20 && start.elapsed().as_secs() < 5);
    }
}
