//! What AI remembers about the person, and the notes folder, as the app shows them. Both belong to one profile.

use super::*;
use crate::notebook::Notebook;
use crate::notes::Notes;
use crate::say::say;
use crate::store::NotesFolder;
use crate::tidying::{TidyRequest, TidyState, Tidying};
use std::path::Path;

impl Inner {
    fn notebook(&self) -> Notebook {
        Notebook::new(self.shared.store.folder())
    }

    fn tidying(&self) -> (Tidying, u64) {
        (Tidying::new(self.notebook()), self.shared.routines.now())
    }
}

#[uniffi::export]
impl Engine {
    /// As they stand in the file, oldest first.
    pub async fn memories(&self) -> Result<Vec<String>> {
        self.on_disk(|inner| Ok(inner.notebook().all())).await
    }

    pub async fn add_memory(&self, text: String) -> Result<String> {
        self.on_disk(move |inner| inner.notebook().add(&text).map_err(other)).await
    }

    pub async fn change_memory(&self, old: String, new: String) -> Result<String> {
        self.on_disk(move |inner| inner.notebook().change(&old, &new).map_err(other)).await
    }

    pub async fn forget_memory(&self, text: String) -> Result<()> {
        self.on_disk(move |inner| inner.notebook().remove(&text).map_err(other)).await
    }

    /// The file they are in, for "Show in Finder". It is made when there is none yet.
    pub async fn memory_file(&self) -> Result<String> {
        self.on_disk(|inner| {
            let book = inner.notebook();
            book.begin().map_err(other)?;
            Ok(book.file().to_string_lossy().into_owned())
        })
        .await
    }

    // Tidying

    pub async fn memory_tidying(&self) -> Result<TidyState> {
        self.on_disk(|inner| {
            let (tidying, now) = inner.tidying();
            Ok(tidying.state(now))
        })
        .await
    }

    /// What to ask the AI for quick jobs. Nil when there is nothing to tidy.
    pub async fn memory_to_tidy(&self) -> Result<Option<TidyRequest>> {
        self.on_disk(|inner| {
            let (tidying, now) = inner.tidying();
            Ok(tidying.ask(now))
        })
        .await
    }

    /// Keeps of the answer what Selancar can check itself.
    pub async fn tidy_memory(&self, request: TidyRequest, answer: String) -> Result<TidyState> {
        self.on_disk(move |inner| {
            let (tidying, now) = inner.tidying();
            tidying.take(&request.memories, &answer, now).map_err(other)
        })
        .await
    }

    /// Without an id, all of the last 30 days. With `undone` false they are made again.
    pub async fn undo_tidying(&self, id: Option<String>, undone: bool) -> Result<()> {
        self.on_disk(move |inner| {
            let (tidying, now) = inner.tidying();
            match id {
                Some(id) => tidying.undo(&id, undone, now),
                None => tidying.undo_all(undone, now),
            }
            .map_err(other)
        })
        .await
    }

    /// Which of the memories in a question is right. Nil keeps all of them.
    pub async fn answer_memory_question(&self, id: String, right: Option<String>) -> Result<()> {
        self.on_disk(move |inner| {
            let (tidying, now) = inner.tidying();
            match right {
                Some(right) => tidying.answer(&id, &right, now),
                None => tidying.keep_all(&id, now),
            }
            .map_err(other)
        })
        .await
    }

    pub async fn keep_memory_as_it_is(&self, text: String, keeps: bool) -> Result<()> {
        self.on_disk(move |inner| {
            let (tidying, now) = inner.tidying();
            tidying.keep(&text, keeps, now).map_err(other)
        })
        .await
    }

    pub async fn notes_folder(&self) -> Result<Option<NotesFolder>> {
        self.on_disk(|inner| Ok(lock(&inner.shared.settings).notes.clone())).await
    }

    /// Nil disconnects it. No file is touched either way.
    pub async fn set_notes_folder(&self, folder: Option<NotesFolder>) -> Result<()> {
        self.on_disk(move |inner| {
            if let Some(folder) = &folder {
                let path = std::fs::canonicalize(&folder.path).ok().filter(|p| p.is_dir()).ok_or_else(|| other(say!("This folder cannot be opened.")))?;
                let home = std::env::var_os("HOME").and_then(|h| std::fs::canonicalize(h).ok());
                let own = std::fs::canonicalize(inner.shared.store.folder()).ok();
                // All of a person's files are not their notes.
                if [home, own].iter().flatten().any(|inside: &std::path::PathBuf| inside.starts_with(&path)) || path == Path::new("/") {
                    return Err(other(say!("Choose the folder that holds your notes, and not one that holds everything.")));
                }
            }
            inner.shared.change_settings(|s| s.notes = folder);
            Ok(())
        })
        .await
    }

    /// Where a note is on the disk, for opening it. Nil when it is gone.
    pub async fn note_file(&self, path: String) -> Result<Option<String>> {
        self.on_disk(move |inner| {
            let folder = lock(&inner.shared.settings).notes.clone();
            let root = folder.and_then(|f| std::fs::canonicalize(f.path).ok());
            Ok(root.and_then(|root| Notes::place(&root, &path)).map(|p| p.to_string_lossy().into_owned()))
        })
        .await
    }
}
