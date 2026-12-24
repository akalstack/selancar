//! What an AI may remember about a person: one plain Markdown file in the profile's folder, with one line for each
//! memory. The person can read and change it in any app, so it is read anew each time.

use crate::say::say;
use crate::tools::{clip, visible};
use std::fs;
use std::io;
use std::path::{Path, PathBuf};

const MOST: usize = 200;
const LONGEST: usize = 400;
/// All of it goes along with every task, so it stays short.
pub(crate) const FOR_AI: usize = 6_000;
const LARGEST_FILE: u64 = 256 * 1024;
const HEAD: &str = "# Memory\n\nWhat AI in Selancar may remember about you. One line for each. You can change this file.\n\n";

#[derive(Debug, Clone)]
pub struct Notebook {
    file: PathBuf,
}

fn of_line(line: &str) -> Option<String> {
    let line = line.trim_start();
    let text = line.strip_prefix("- ").or_else(|| line.strip_prefix("* ")).or_else(|| line.strip_prefix("+ "))?;
    Some(clip(&visible(text), LONGEST)).filter(|t| !t.is_empty())
}

fn checked(text: &str) -> Result<String, String> {
    let text = visible(text);
    match text.chars().count() {
        0 => Err(say!("There is nothing to remember.")),
        n if n > LONGEST => Err(say!("A memory has at most {most} characters. Keep one fact in it.", most = LONGEST)),
        _ => Ok(text),
    }
}

impl Notebook {
    pub fn new(profile: &Path) -> Self {
        Self { file: profile.join("memory").join("Memory.md") }
    }

    pub fn file(&self) -> &Path {
        &self.file
    }

    fn text(&self) -> Result<String, String> {
        match fs::metadata(&self.file) {
            Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(HEAD.into()),
            Err(e) => return Err(e.to_string()),
            Ok(facts) if facts.len() > LARGEST_FILE => return Err(say!("The memory file is too large.")),
            Ok(_) => {}
        }
        fs::read(&self.file).map(|data| String::from_utf8_lossy(&data).into_owned()).map_err(|e| e.to_string())
    }

    pub fn all(&self) -> Vec<String> {
        self.text().unwrap_or_default().lines().filter_map(of_line).take(MOST).collect()
    }

    /// Nothing of the person's own words in the file is touched, only the line it is about.
    fn write(&self, lines: Vec<String>) -> Result<(), String> {
        let folder = self.file.parent().expect("it is in a folder");
        crate::store::private_dir(folder).map_err(|e| e.to_string())?;
        let next = folder.join(".Memory.md.new");
        let text = lines.join("\n").trim_end().to_owned() + "\n";
        fs::write(&next, text).and_then(|_| fs::rename(&next, &self.file)).map_err(|e| say!("It could not be saved: {reason}", reason = e))
    }

    fn lines(&self) -> Result<Vec<String>, String> {
        Ok(self.text()?.lines().map(str::to_owned).collect())
    }

    /// Makes sure the file is there, for "Show in Finder".
    pub fn begin(&self) -> Result<(), String> {
        if self.file.exists() { Ok(()) } else { self.write(self.lines()?) }
    }

    pub fn add(&self, text: &str) -> Result<String, String> {
        let text = checked(text)?;
        let known = self.all();
        if known.contains(&text) {
            return Err(say!("This is remembered already."));
        }
        if known.len() >= MOST {
            return Err(say!("The memory is full. Something has to be forgotten first."));
        }
        let mut lines = self.lines()?;
        lines.push(format!("- {text}"));
        self.write(lines)?;
        Ok(text)
    }

    pub fn change(&self, old: &str, new: &str) -> Result<String, String> {
        let new = checked(new)?;
        let mut lines = self.lines()?;
        let line = lines.iter_mut().find(|l| of_line(l).as_deref() == Some(old)).ok_or(say!("This memory is not there any more."))?;
        *line = format!("- {new}");
        self.write(lines)?;
        Ok(new)
    }

    pub fn remove(&self, text: &str) -> Result<(), String> {
        let mut lines = self.lines()?;
        let at = lines.iter().position(|l| of_line(l).as_deref() == Some(text)).ok_or(say!("This memory is not there any more."))?;
        lines.remove(at);
        self.write(lines)
    }

    /// Some lines make room for others, all in one step. The new ones stand where the last of the old ones was, because the
    /// newest count most. An old one that the person changed or removed meanwhile is left alone.
    pub fn swap(&self, old: &[String], new: &[String]) -> Result<(), String> {
        let mut lines = self.lines()?;
        let mut place = None;
        for text in old {
            if let Some(at) = lines.iter().position(|l| of_line(l).as_deref() == Some(text)) {
                lines.remove(at);
                place = Some(place.map_or(at, |p: usize| if at < p { p - 1 } else { at }));
            }
        }
        let known: Vec<String> = lines.iter().filter_map(|l| of_line(l)).collect();
        let place = place.unwrap_or(lines.len());
        let added: Vec<String> = new.iter().filter(|t| !known.contains(t)).map(|t| format!("- {t}")).collect();
        lines.splice(place..place, added);
        self.write(lines)
    }

    /// For the instructions of an AI. The newest count most when there are too many.
    pub fn for_ai(&self) -> String {
        let mut size = 0;
        let mut kept: Vec<String> = self
            .all()
            .into_iter()
            .rev()
            .take_while(|t| {
                size += t.len() + 3;
                size <= FOR_AI
            })
            .map(|t| format!("- {t}"))
            .collect();
        kept.reverse();
        kept.join("\n")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_the_person_wrote_in_the_file_stays() {
        let dir = tempfile::tempdir().unwrap();
        let book = Notebook::new(dir.path());
        assert!(book.all().is_empty());
        book.add("Flies with  Garuda\u{200b}").unwrap();
        assert!(book.add("Flies with Garuda").is_err(), "once is enough");
        let text = fs::read_to_string(book.file()).unwrap() + "\n## Mine\nA line of my own.\n* Writes dates as 24 December\n";
        fs::write(book.file(), &text).unwrap();
        assert_eq!(book.all(), ["Flies with Garuda", "Writes dates as 24 December"]);
        book.change("Flies with Garuda", "Flies with Pelita").unwrap();
        book.remove("Writes dates as 24 December").unwrap();
        let now = fs::read_to_string(book.file()).unwrap();
        assert!(now.contains("## Mine\nA line of my own.") && book.all() == ["Flies with Pelita"]);
        assert!(book.change("Flies with Garuda", "x").is_err() && book.remove("no").is_err());
    }

    #[test]
    fn it_stays_short_for_an_ai() {
        let dir = tempfile::tempdir().unwrap();
        let book = Notebook::new(dir.path());
        assert!(book.add(&"a".repeat(LONGEST + 1)).is_err() && book.add(" \n ").is_err());
        for i in 0..60 {
            book.add(&format!("{i} {}", "word ".repeat(60).trim())).unwrap();
        }
        let text = book.for_ai();
        assert!(text.len() <= FOR_AI && text.contains("- 59 ") && !text.contains("- 0 "));
        assert_eq!(book.add("one\n- two\n# three").unwrap(), "one - two # three", "a memory is one line");
    }
}
