//! Reads and writes `SKILL.md`, the open Agent Skills format: a head between two `---` lines, and words for an AI
//! below it. See https://agentskills.io/specification.md
//!
//! The head is YAML, of which only the part that the format uses is read here: names with text, one map, and long
//! text over several lines. It forgives what other apps forgive, such as a colon inside a description.

use crate::say::say;
use std::collections::BTreeMap;

pub const TITLE: &str = "selancar-title";
pub const SITES: &str = "selancar-sites";
/// The addresses it begins on, instead of the front pages of its sites.
pub const START: &str = "selancar-start";
/// "all" when it needs each of its sites. Otherwise it works on one of them.
pub const OPEN: &str = "selancar-open";
/// The connectors it can use, by their ids in the Gallery: "github, atlassian".
pub const CONNECTORS: &str = "selancar-connectors";
/// What it needs whatever tool the person has for it: "tickets, mail".
pub const ROLES: &str = "selancar-roles";
/// Those of its connectors, roles and sites it cannot do without.
pub const NEEDS: &str = "selancar-needs";
/// "none" when it starts without a further word.
pub const WORDS: &str = "selancar-words";

#[derive(Debug, Clone, Default, PartialEq)]
pub struct Head {
    pub name: String,
    pub description: String,
    pub license: String,
    pub compatibility: String,
    pub metadata: BTreeMap<String, String>,
    /// It asks for tools without asking the person. Selancar never gives that.
    pub wants_tools: bool,
}

/// The head and the words below it.
pub fn read(file: &str) -> Result<(Head, String), String> {
    let none = || Err(say!("This is not a skill. A skill begins with its name and description between two lines of ---."));
    let file = file.trim_start_matches('\u{feff}').replace("\r\n", "\n");
    let mut lines = file.trim_start().split('\n');
    if lines.next().map(str::trim_end) != Some("---") {
        return none();
    }
    let mut head_lines = vec![];
    let mut ended = false;
    for line in lines.by_ref() {
        if matches!(line.trim_end(), "---" | "...") {
            ended = true;
            break;
        }
        head_lines.push(line.replace('\t', "  "));
    }
    if !ended {
        return none();
    }
    let mut head = Head::default();
    let mut at = 0;
    while at < head_lines.len() {
        let line = &head_lines[at];
        at += 1;
        let Some((key, value)) = pair(line).filter(|_| indent(line) == 0) else { continue };
        let from = at;
        while at < head_lines.len() && (indent(&head_lines[at]) > 0 || head_lines[at].trim().is_empty() || head_lines[at].starts_with("- ")) {
            at += 1;
        }
        let below = &head_lines[from..at];
        match key.as_str() {
            "name" => head.name = text(value, below),
            "description" => head.description = text(value, below),
            "license" => head.license = text(value, below),
            "compatibility" => head.compatibility = text(value, below),
            "allowed-tools" => head.wants_tools = true,
            "metadata" => head.metadata = map(below),
            _ => {}
        }
    }
    Ok((head, lines.collect::<Vec<_>>().join("\n").trim().to_owned()))
}

pub fn write(head: &Head, body: &str) -> String {
    // Text in JSON's quotes is YAML as well.
    let quote = |s: &str| serde_json::to_string(s).unwrap_or_default();
    let mut out = format!("---\nname: {}\ndescription: {}\n", head.name, quote(&head.description));
    for (key, value) in [("license", &head.license), ("compatibility", &head.compatibility)] {
        if !value.is_empty() {
            out += &format!("{key}: {}\n", quote(value));
        }
    }
    if !head.metadata.is_empty() {
        out += "metadata:\n";
        for (key, value) in &head.metadata {
            out += &format!("  {key}: {}\n", quote(value));
        }
    }
    out + "---\n\n" + body.trim() + "\n"
}

fn indent(line: &str) -> usize {
    line.len() - line.trim_start_matches(' ').len()
}

fn pair(line: &str) -> Option<(String, &str)> {
    let line = line.trim();
    if line.starts_with(['#', '-']) {
        return None;
    }
    let (key, value) = line.split_once(':')?;
    let key = key.trim().trim_matches(['"', '\'']);
    let is_key = !key.is_empty() && key.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.'));
    is_key.then(|| (key.to_ascii_lowercase(), value.trim()))
}

fn text(value: &str, below: &[String]) -> String {
    let first = value.split_whitespace().next().unwrap_or_default();
    if matches!(first.trim_end_matches(['-', '+']), "|" | ">") {
        let depth = below.iter().filter(|l| !l.trim().is_empty()).map(|l| indent(l)).min().unwrap_or(0);
        let lines: Vec<_> = below.iter().map(|l| l.get(depth..).unwrap_or_default().trim_end()).collect();
        if first.starts_with('|') {
            return lines.join("\n").trim().to_owned();
        }
        // A folded text: an empty line is a new one, every other line goes on.
        return lines.join("\n").trim().split("\n\n").map(|p| p.split_whitespace().collect::<Vec<_>>().join(" ")).collect::<Vec<_>>().join("\n");
    }
    let mut all = value.to_owned();
    for line in below.iter().map(|l| l.trim()).filter(|l| !l.is_empty() && !l.starts_with('#')) {
        if !all.is_empty() {
            all.push(' ');
        }
        all += line;
    }
    unquote(&all)
}

fn unquote(text: &str) -> String {
    let text = text.trim();
    if let Some(inner) = text.strip_prefix('"') {
        let mut out = String::new();
        let mut chars = inner.chars();
        while let Some(c) = chars.next() {
            match c {
                '"' => return out,
                '\\' => match chars.next() {
                    Some('n') => out.push('\n'),
                    Some('t') => out.push('\t'),
                    Some('u') => {
                        let code: String = chars.by_ref().take(4).collect();
                        out.extend(u32::from_str_radix(&code, 16).ok().and_then(char::from_u32));
                    }
                    Some(other) => out.push(other),
                    None => {}
                },
                c => out.push(c),
            }
        }
        return out;
    }
    if let Some(inner) = text.strip_prefix('\'').and_then(|t| t.strip_suffix('\'')) {
        return inner.replace("''", "'");
    }
    text.split(" #").next().unwrap_or_default().trim_end().to_owned()
}

fn map(below: &[String]) -> BTreeMap<String, String> {
    let depth = below.iter().filter(|l| pair(l).is_some()).map(|l| indent(l)).min().unwrap_or(0);
    let mut found = BTreeMap::new();
    let mut at = 0;
    while at < below.len() {
        let line = &below[at];
        at += 1;
        let Some((key, value)) = pair(line).filter(|_| indent(line) == depth) else { continue };
        let from = at;
        while at < below.len() && (indent(&below[at]) > depth || below[at].trim().is_empty()) {
            at += 1;
        }
        found.insert(key, text(value, &below[from..at]));
    }
    found
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn skills_of_other_apps_can_be_read() {
        let file = "---\r\nname: pdf-processing\r\ndescription: Extract text. Use when: the person mentions PDFs, or \"forms\"\r\nlicense: Apache-2.0 # see below\r\nmetadata:\r\n  author: example-org\r\n  version: \"1.0\"\r\nallowed-tools: Bash(git:*) Read\r\n---\r\n\r\n# PDF\r\n\r\n    indented\r\n---\r\nstill text\r\n";
        let (head, body) = read(file).unwrap();
        assert_eq!(head.name, "pdf-processing");
        assert_eq!(head.description, "Extract text. Use when: the person mentions PDFs, or \"forms\"");
        assert_eq!(head.license, "Apache-2.0");
        assert_eq!(head.metadata.get("version").map(String::as_str), Some("1.0"));
        assert!(head.wants_tools);
        assert!(body.starts_with("# PDF") && body.contains("    indented") && body.ends_with("still text"), "{body}");
    }

    #[test]
    fn long_text_over_lines() {
        let read = |d: &str| read(&format!("---\nname: a\ndescription: {d}\nlicense: MIT\n---\nx")).unwrap().0;
        assert_eq!(read(">-\n  One\n  two\n\n  three").description, "One two\nthree");
        assert_eq!(read("|\n  One\n    two").description, "One\n  two");
        assert_eq!(read("One\n  two").description, "One two");
        assert_eq!(read("'it''s'").description, "it's");
        assert_eq!(read(">\n  One").license, "MIT");
    }

    #[test]
    fn what_is_written_is_read_back() {
        let metadata = [(TITLE.to_owned(), "Q: \"why\"?\n# no".to_owned()), (SITES.to_owned(), "a.com, b.com".to_owned())].into();
        let head = Head { name: "a-b".into(), description: "One: \\ two\u{1F600}".into(), license: "MIT".into(), metadata, ..Default::default() };
        let (again, body) = read(&write(&head, "Do this.\n\n---\n\nThen that.")).unwrap();
        assert_eq!((again, body.as_str()), (head, "Do this.\n\n---\n\nThen that."));
    }

    #[test]
    fn anything_else_is_not_a_skill() {
        for file in ["", "Hello", "---\nname: a", "# Title\n---\nname: a\n---"] {
            assert!(read(file).is_err(), "{file}");
        }
    }
}
