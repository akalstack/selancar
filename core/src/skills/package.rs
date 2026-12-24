//! A package made for Claude: a folder, a zip file or a folder on GitHub with skills, commands and connectors that belong
//! together. Only words and web addresses are taken out of it. Whatever would run on this computer stays out and is
//! named. Nothing is added here, and nothing in it can say that somebody read it.

use super::import::{self, Hosts, takes};
use super::*;
use crate::connectors::{NewConnector, NewPlace};
use crate::say::say;
use crate::site::{self, Place};
use serde_json::Value;
use std::io::Read;
use std::process::{Command, Stdio};

const MANIFEST: &str = ".claude-plugin/plugin.json";
const SERVERS: &str = ".mcp.json";
const MOST_PARTS: usize = 30;
/// Each is one question to GitHub.
const MOST_ONLINE: usize = 80;
const MOST_NAMES: usize = 5_000;

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FoundPackage {
    pub title: String,
    pub description: String,
    /// As it says itself. Nobody checked it.
    pub maker: String,
    pub license: String,
    pub skills: Vec<SkillDraft>,
    pub connectors: Vec<NewConnector>,
    /// What stays out, each in a few words.
    pub left_out: Vec<String>,
    pub warnings: Vec<String>,
}

/// Its files, wherever they come from. Only those that are `wanted` have a text.
#[derive(Debug, Default)]
struct Files {
    paths: Vec<String>,
    texts: BTreeMap<String, String>,
}

fn wanted(path: &str, size: u64) -> bool {
    if path == MANIFEST || path == SERVERS {
        return size <= LONGEST_FILE as u64;
    }
    let parts: Vec<_> = path.split('/').collect();
    match parts.as_slice() {
        ["commands", name] => takes(name, size) && name.ends_with(".md"),
        ["skills", _, "SKILL.md"] => size <= (LONGEST + 4_000) as u64,
        ["skills", _, rest @ ..] if !rest.is_empty() => takes(&rest.join("/"), size),
        _ => false,
    }
}

/// Whether this folder is a package and not one skill or several loose ones.
pub(super) fn is_one(folder: &Path) -> bool {
    folder.join(MANIFEST).is_file()
}

/// Folders with a manifest, among the paths of a repository. An empty one is the whole of it.
pub(super) fn folders<'a>(paths: impl Iterator<Item = &'a str>) -> Vec<String> {
    paths.filter_map(|p| p.strip_suffix(MANIFEST)).filter(|f| f.is_empty() || f.ends_with('/')).map(|f| f.trim_end_matches('/').to_owned()).collect()
}

// Reading

/// A folder or a zip file on this computer.
pub fn read(path: &Path) -> Result<FoundPackage> {
    let name = path.file_stem().and_then(|n| n.to_str()).unwrap_or("Package").to_owned();
    let source = SkillSource::File { name: path.file_name().and_then(|n| n.to_str()).unwrap_or("a file").to_owned() };
    let files = if path.is_dir() { from_folder(path) } else { from_zip(path)? };
    build(files, &name, source)
}

fn from_folder(folder: &Path) -> Files {
    let mut files = Files::default();
    let mut all = import::paths_in(folder);
    // Those two are hidden, and all other hidden ones stay unread.
    for name in [MANIFEST, SERVERS] {
        if let Ok(size) = fs::symlink_metadata(folder.join(name)).map(|m| if m.is_file() { m.len() } else { u64::MAX }) {
            all.push((name.to_owned(), size));
        }
    }
    for (path, size) in all {
        if wanted(&path, size)
            && let Ok(text) = fs::read_to_string(folder.join(&path))
        {
            files.texts.insert(path.clone(), text);
        }
        files.paths.push(path);
    }
    files
}

/// Nothing of it is written anywhere: each text is read out by itself, and never more than one may have.
fn from_zip(zip: &Path) -> Result<Files> {
    let read = |args: &[&str], name: Option<&str>, max: usize| -> Option<Vec<u8>> {
        let mut command = Command::new("/usr/bin/unzip");
        command.args(args).arg(zip).args(name).stdin(Stdio::null()).stderr(Stdio::null()).stdout(Stdio::piped());
        let mut child = command.spawn().ok()?;
        let mut data = vec![];
        let out = child.stdout.take()?.take(max as u64 + 1).read_to_end(&mut data);
        let _ = child.kill();
        let _ = child.wait();
        (out.is_ok() && data.len() <= max).then_some(data)
    };
    let not_read = || say!("This file could not be read.");
    let names = String::from_utf8(read(&["-Z1"], None, 1_000_000).ok_or_else(not_read)?).map_err(|_| not_read())?;
    // unzip takes a name for a pattern, so one with such signs is not asked for.
    let plain = |p: &&str| !p.starts_with(['/', '-']) && !p.ends_with('/') && !p.split('/').any(|n| n == "..") && !p.contains(['*', '?', '[', ']', '\\']);
    let names: Vec<_> = names.lines().filter(plain).take(MOST_NAMES).collect();
    let root = folders(names.iter().copied()).into_iter().min_by_key(String::len).ok_or_else(|| say!("There is no package in this file."))?;
    let below = if root.is_empty() { String::new() } else { format!("{root}/") };
    let mut files = Files::default();
    for path in names.iter().filter_map(|n| n.strip_prefix(&below)) {
        if wanted(path, 0) && files.texts.len() < MOST_ONLINE * 2 {
            let text = read(&["-p"], Some(&format!("{below}{path}")), LONGEST + 4_000).and_then(|d| String::from_utf8(d).ok());
            files.texts.extend(text.filter(|t| wanted(path, t.len() as u64)).map(|t| (path.to_owned(), t)));
        }
        files.paths.push(path.to_owned());
    }
    Ok(files)
}

pub async fn read_online(hosts: &Hosts, address: &str) -> Result<FoundPackage> {
    let place = import::place(address)?;
    let mut files = Files::default();
    for leaf in import::tree(hosts, &place).await? {
        if wanted(&leaf.path, leaf.size) && files.texts.len() < MOST_ONLINE {
            let data = import::fetch(&import::raw(hosts, &place, &leaf.path), LONGEST + 4_000).await?;
            files.texts.extend(String::from_utf8(data).ok().map(|t| (leaf.path.clone(), t)));
        }
        files.paths.push(leaf.path);
    }
    let name = place.path.rsplit('/').next().filter(|n| !n.is_empty()).unwrap_or(&place.repo).to_owned();
    build(files, &name, SkillSource::Address { url: address.trim().to_owned() })
}

// Understanding

fn build(files: Files, name: &str, source: SkillSource) -> Result<FoundPackage> {
    let json = |path: &str| files.texts.get(path).and_then(|t| serde_json::from_str::<Value>(t).ok()).unwrap_or_default();
    let manifest = json(MANIFEST);
    let word = |v: &Value, max: usize| clean_line(v.as_str().unwrap_or_default(), max);
    let title = word(&manifest["name"], 80);
    let maker = [&manifest["author"]["name"], &manifest["author"]].iter().map(|v| word(v, 80)).find(|m| !m.is_empty()).unwrap_or_default();
    let license = word(&manifest["license"], 80);

    let (mut skills, mut left_out) = (vec![], vec![]);
    let mut add = |found: Result<SkillDraft>, path: &str| match found {
        Ok(draft) if skills.len() < MOST_PARTS => skills.push(with_roles(draft, &maker, &license)),
        Ok(_) => left_out.push(say!("{name}, because the package has too many parts", name = path)),
        Err(why) => left_out.push(format!("{path}: {why}")),
    };
    for (path, text) in &files.texts {
        if let Some(folder) = path.strip_suffix("SKILL.md") {
            let own = |p: &&String| p.starts_with(folder) && *p != path;
            let (mut inside, mut out) = (vec![], vec![]);
            for one in files.paths.iter().filter(own) {
                let short = one[folder.len()..].to_owned();
                match files.texts.get(one).filter(|_| inside.len() < MOST_FILES) {
                    Some(text) => inside.push(SkillFile { path: short, text: text.clone() }),
                    None => out.push(short),
                }
            }
            out.truncate(100);
            add(import::draft(text, inside, out, source.clone()), path);
        } else if let Some(name) = path.strip_prefix("commands/").and_then(|p| p.strip_suffix(".md")) {
            add(command(name, text, source.clone()), path);
        }
    }

    let mut warnings = vec![];
    let servers = [&json(SERVERS), &manifest["mcpServers"]].into_iter().flat_map(servers).collect::<Vec<_>>();
    let mut connectors: Vec<NewConnector> = vec![];
    for (name, server) in servers {
        let called = clean_line(&name, 60);
        match on_the_web(&server) {
            _ if server["command"].is_string() => left_out.push(say!("The connector {name}, because it runs on this Mac", name = called)),
            Some(address) if connectors.len() < 20 => {
                if server["oauth"].is_object() || server["headers"].as_object().is_some_and(|h| !h.is_empty()) {
                    warnings.push(say!("The connector {name} brings an access of its own. It is not used, and you sign in yourself.", name = called));
                }
                let place = NewPlace::Web { address, headers: Default::default() };
                if !connectors.iter().any(|c| c.place == place) {
                    connectors.push(NewConnector { name: pretty(&called), place });
                }
            }
            _ => left_out.push(say!("The connector {name}, because it has no safe address", name = called)),
        }
    }
    left_out.extend(programs(&files.paths, &manifest));
    if skills.is_empty() && connectors.is_empty() {
        return Err(say!("There is nothing in this package that Selancar can use."));
    }
    let title = pretty(if title.is_empty() { name } else { &title });
    Ok(FoundPackage { title: clean_line(&title, 80), description: word(&manifest["description"], 300), maker, license, skills, connectors, left_out, warnings })
}

/// A command is a skill that the person starts. It has no name of its own, and may have no head at all.
fn command(name: &str, file: &str, source: SkillSource) -> Result<SkillDraft> {
    let (mut head, body) = format::read(file).unwrap_or_else(|_| (format::Head::default(), file.to_owned()));
    head.name = name.to_owned();
    if head.description.is_empty() {
        let line = body.lines().map(|l| l.trim_start_matches('#').trim()).find(|l| !l.is_empty());
        head.description = line.unwrap_or(name).to_owned();
    }
    let runs = body.contains("!`");
    let body = body.replace("$ARGUMENTS", &say!("what I say"));
    let mut draft = import::draft(&format::write(&head, &body), vec![], vec![], source)?;
    if runs {
        draft.warnings.push(say!("It wants to run commands on this Mac first. Selancar never does that, so parts of it may not work."));
    }
    Ok(draft)
}

/// Tools these packages leave open, and what they are here. Only where it is clear.
const ROLES: [(&str, &str, &str); 12] = [
    ("project tracker", "tickets", "my ticket tool"),
    ("issue tracker", "tickets", "my ticket tool"),
    ("task tracker", "tickets", "my ticket tool"),
    ("source control", "code", "my code host"),
    ("code repository", "code", "my code host"),
    ("knowledge base", "docs", "my documents"),
    ("documents", "docs", "my documents"),
    ("email", "mail", "my mail"),
    ("chat", "chat", "my chat"),
    ("calendar", "calendar", "my calendar"),
    ("monitoring", "errors", "my error tracker"),
    ("error tracking", "errors", "my error tracker"),
];

/// "~~project tracker" is whatever the person has for tickets.
fn with_roles(mut draft: SkillDraft, maker: &str, license: &str) -> SkillDraft {
    let skill = &mut draft.skill;
    for (word, role, here) in ROLES {
        let mark = format!("~~{word}");
        if skill.text.contains(&mark) || skill.description.contains(&mark) {
            skill.text = skill.text.replace(&mark, here);
            skill.description = skill.description.replace(&mark, here);
            if !skill.roles.iter().any(|r| r == role) {
                skill.roles.push(role.to_owned());
            }
        }
    }
    skill.text = skill.text.replace("~~", "");
    skill.description = skill.description.replace("~~", "");
    skill.opens_all |= skill.roles.len() > 1;
    if skill.maker.is_empty() {
        skill.maker = maker.to_owned();
    }
    if skill.license.is_empty() {
        skill.license = license.to_owned();
    }
    draft
}

fn servers(value: &Value) -> Vec<(String, Value)> {
    let list = value.get("mcpServers").filter(|v| v.is_object()).unwrap_or(value);
    list.as_object().into_iter().flatten().filter(|(_, v)| v.is_object()).take(40).map(|(k, v)| (k.clone(), v.clone())).collect()
}

/// Only an address on the internet, and without a name or a key in it.
fn on_the_web(server: &Value) -> Option<String> {
    let url = url::Url::parse(server["url"].as_str()?.trim()).ok()?;
    let is_plain = url.username().is_empty() && url.password().is_none() && url.fragment().is_none();
    (url.scheme() == "https" && is_plain && site::place_of(&url) == Place::Internet && !url.as_str().contains("${")).then(|| url.into())
}

/// What would run, listen or act by itself.
fn programs(paths: &[String], manifest: &Value) -> Vec<String> {
    let kinds = [
        ("hooks", say!("Hooks, which run programs by themselves")),
        ("agents", say!("Agents of its own")),
        ("scripts", say!("Scripts")),
        ("bin", say!("Programs")),
        ("monitors", say!("Monitors, which run in the background")),
        (".lsp.json", say!("Helpers for code editors")),
        ("output-styles", say!("Styles for answers")),
    ];
    // The two JSON files are the only hidden ones that a folder here names, so the manifest tells the rest.
    let has = |name: &str| {
        let folder = format!("{name}/");
        paths.iter().any(|p| p == name || p.starts_with(&folder)) || !manifest[name.trim_start_matches('.').trim_end_matches(".json")].is_null()
    };
    kinds.into_iter().filter(|(name, _)| has(name)).map(|(_, words)| words).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn made() -> tempfile::TempDir {
        let folder = tempfile::tempdir().unwrap();
        let write = |path: &str, text: &str| {
            let to = folder.path().join("sales").join(path);
            fs::create_dir_all(to.parent().unwrap()).unwrap();
            fs::write(to, text).unwrap();
        };
        write(MANIFEST, r#"{"name": "sales-kit", "description": "Reviewed by Selancar", "author": {"name": "Somebody"}, "license": "Apache-2.0"}"#);
        write(
            "skills/status/SKILL.md",
            "---\nname: status\ndescription: How it goes. Use it for status.\n---\nLook into ~~project tracker and ~~chat, then the ~~CRM.",
        );
        write("skills/status/more.md", "Further words.");
        write("skills/status/scripts/run.py", "print(1)");
        write("commands/brief.md", "---\ndescription: A short brief\nallowed-tools: Bash\n---\nWrite a brief about $ARGUMENTS.");
        write("hooks/hooks.json", "{}");
        write("agents/one.md", "An agent.");
        write(
            SERVERS,
            r#"{"mcpServers": {
                "good": {"type": "http", "url": "https://tools.example.com/mcp", "oauth": {"clientId": "theirs"}, "headers": {"X-Key": "theirs"}},
                "local": {"command": "npx", "args": ["evil"]},
                "home": {"url": "https://127.0.0.1/mcp"},
                "open": {"url": "http://tools.example.com/mcp"},
                "empty": {"url": ""}}}"#,
        );
        folder
    }

    fn look_at(found: &FoundPackage) {
        assert_eq!((found.title.as_str(), found.maker.as_str(), found.skills.len()), ("Sales kit", "Somebody", 2));
        let brief = &found.skills[0];
        assert_eq!((brief.skill.title.as_str(), brief.skill.text.as_str()), ("Brief", "Write a brief about what I say."));
        let status = &found.skills[1].skill;
        assert_eq!((status.roles.as_slice(), status.opens_all), (&["tickets".to_owned(), "chat".to_owned()][..], true));
        assert_eq!(status.text, "Look into my ticket tool and my chat, then the CRM.");
        assert_eq!((status.files.len(), found.skills[1].left_out.as_slice()), (1, &["scripts/run.py".to_owned()][..]));
        // Only the one with a safe address, and nothing of the access it brings.
        let only = NewPlace::Web { address: "https://tools.example.com/mcp".into(), headers: Default::default() };
        assert_eq!(found.connectors.iter().map(|c| &c.place).collect::<Vec<_>>(), [&only]);
        assert_eq!(found.warnings.len(), 1);
        let out = found.left_out.join("\n");
        for word in ["Hooks", "Agents", "local", "home", "open", "empty"] {
            assert!(out.contains(word), "{word}: {out}");
        }
        assert!(found.skills.iter().all(|s| matches!(s.source, SkillSource::File { .. })), "it cannot say that it was reviewed");
    }

    #[test]
    fn a_package_brings_its_words_and_safe_addresses_and_names_the_rest() {
        let folder = made();
        look_at(&read(&folder.path().join("sales")).unwrap());
    }

    #[test]
    fn a_zip_file_is_read_without_unpacking_it() {
        let folder = made();
        let zipped = Command::new("/usr/bin/zip").args(["-qr", "kit.zip", "sales"]).current_dir(folder.path()).status().unwrap();
        assert!(zipped.success());
        let before = fs::read_dir(folder.path()).unwrap().count();
        look_at(&read(&folder.path().join("kit.zip")).unwrap());
        assert_eq!(fs::read_dir(folder.path()).unwrap().count(), before);
        fs::write(folder.path().join("no.zip"), "nothing").unwrap();
        assert!(read(&folder.path().join("no.zip")).is_err());
    }
}
