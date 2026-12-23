//! The person's own notes folder in a chat. Reading changes what the chat may do afterwards: see `Need::Notes`.

use super::wish::{Undo, own_step};
use super::*;
use crate::say::{say, step};
use crate::tools::clip;
use std::path::PathBuf;

const SHOWN: usize = 8;

pub(super) struct Folder {
    root: PathBuf,
    may_save: bool,
}

impl ChatState {
    /// Nil when none is connected, or when this is a routine that may not use it.
    pub(super) fn notes_folder(&self) -> Option<Folder> {
        let folder = lock(&self.shared.settings).notes.clone()?;
        let of_routine = lock(&self.record).routine.clone();
        if of_routine.is_some_and(|r| !r.notes) {
            return None;
        }
        // Looked up anew, because it may have moved or become a link since.
        let root = std::fs::canonicalize(&folder.path).ok().filter(|p| p.is_dir())?;
        Some(Folder { root, may_save: folder.may_save })
    }

    pub(super) fn undo_note(&self, path: &str, before: Option<&str>, after: &str) -> Result<(), String> {
        let folder = self.notes_folder().ok_or_else(|| say!("The notes folder is no longer connected."))?;
        match before {
            Some(before) => self.shared.notes.save(&folder.root, path, Some(after), before),
            None => self.shared.notes.unmake(&folder.root, path, after),
        }
    }

    pub fn has_notes(&self) -> bool {
        self.notes_folder().is_some()
    }

    fn folder(&self) -> Result<Folder, Reply> {
        self.notes_folder().ok_or_else(|| Reply::error("No notes folder is connected here. The person can choose one in Settings, under AI."))
    }

    pub(super) async fn find_notes(self: &Arc<Self>, query: &str) -> Reply {
        let folder = match self.folder() {
            Ok(folder) => folder,
            Err(no) => return no,
        };
        let mut step = own_step(
            StepKind::Find,
            step!(
                "Searching your notes for “{query}”",
                "Searched your notes for “{query}”",
                "Could not search your notes for “{query}”",
                query = clip(&tools::visible(query), 40)
            ),
        );
        if let Err(no) = self.may_read_notes(&mut step) {
            return no;
        }
        let (me, query) = (self.clone(), query.to_owned());
        let hits = tokio::task::spawn_blocking(move || me.shared.notes.find(&folder.root, &query, SHOWN)).await.unwrap_or_default();
        if hits.is_empty() {
            return self.did(step, Ok("No note fits.".into()), None);
        }
        lock(&self.gate).read_a_note();
        let lines: Vec<String> = hits.iter().map(|h| format!("{} | {}", tools::visible(&h.path), h.part)).collect();
        self.did(step, Ok(tools::untrusted("the person's notes", &lines.join("\n"))), None)
    }

    pub(super) async fn read_note(self: &Arc<Self>, path: &str, part: usize) -> Reply {
        let folder = match self.folder() {
            Ok(folder) => folder,
            Err(no) => return no,
        };
        let mut step = own_step(
            StepKind::Note,
            step!("Reading the note {name}", "Read the note {name}", "Could not read the note {name}", name = clip(&tools::visible(path), 80)),
        );
        step.url = Some(format!("note:{path}"));
        if let Err(no) = self.may_read_notes(&mut step) {
            return no;
        }
        let (me, wanted) = (self.clone(), path.to_owned());
        let text = tokio::task::spawn_blocking(move || me.shared.notes.read(&folder.root, &wanted)).await.unwrap_or(Err("The note could not be read.".into()));
        match text {
            Err(why) => {
                // A name that leads elsewhere is not something to click on.
                step.url = None;
                self.did(step, Err(why), None)
            }
            Ok(text) => {
                lock(&self.gate).read_a_note();
                let text = tools::part_of(&text, part, self.part_chars.load(Ordering::Relaxed) as usize);
                self.did(step, Ok(tools::untrusted(&format!("the note {path}"), &text)), None)
            }
        }
    }

    /// Notes are found and read in every mode, but not by a task that keeps to its sites.
    fn may_read_notes(self: &Arc<Self>, step: &mut Step) -> Result<(), Reply> {
        let is_routine = lock(&self.gate).is_routine();
        // It was turned on for this routine, so its sites say nothing about it.
        if is_routine { Ok(()) } else { self.may_ask(step, Level::Read) }
    }

    pub(super) async fn save_note(self: &Arc<Self>, path: &str, text: &str) -> Reply {
        let folder = match self.folder() {
            Ok(folder) => folder,
            Err(no) => return no,
        };
        if !folder.may_save {
            return Reply::error("The person lets you read their notes and not write them. They can change that in Settings, under AI.");
        }
        let text = tools::visible_lines(text).trim_end().to_owned() + "\n";
        let notes = &self.shared.notes;
        let before = match notes.now(&folder.root, path) {
            Ok(before) => before,
            Err(why) => return Reply::mistake(why),
        };
        if before.as_ref() == Some(&text) {
            return Reply::mistake("Nothing would change.");
        }
        let name = clip(&tools::visible(path), 100);
        let is_new = before.is_none();
        let words = match is_new {
            true => step!("Making the note {name}", "Made the note {name}", "Could not make the note {name}", name),
            false => step!("Changing the note {name}", "Changed the note {name}", "Could not change the note {name}", name),
        };
        let mut step = own_step(StepKind::Note, words);
        let card = Card {
            title: if is_new { say!("Save this note?") } else { say!("Change this note?") },
            details: vec![path.to_owned()],
            kind: QuestionKind::Words { before: before.clone(), after: text.clone() },
            ..Default::default()
        };
        if let Err(no) = self.may(&mut step, Level::Selancar, vec![Need::Review], card).await {
            return no;
        }
        let saved = notes.save(&folder.root, path, before.as_deref(), &text);
        if saved.is_ok() {
            step.url = Some(format!("note:{path}"));
        }
        let undo = saved.is_ok().then(|| Undo::NoteSaved { path: path.to_owned(), before, after: text });
        self.did(step, saved.map(|_| "The note is saved.".into()), undo)
    }
}
