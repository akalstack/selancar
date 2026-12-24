//! Skills from elsewhere: a file, a folder, or an address on GitHub. They are only read here. The person reads them
//! next, and nothing is added by itself.

use super::*;
use crate::say::say;
use std::time::Duration;

/// What an AI can read. Everything else of a folder stays where it is.
const TEXTS: [&str; 10] = ["md", "markdown", "txt", "csv", "tsv", "json", "yaml", "yml", "toml", "xml"];
const PROGRAMS: [&str; 16] = ["py", "sh", "bash", "zsh", "js", "mjs", "ts", "rb", "pl", "php", "swift", "go", "rs", "ps1", "command", "applescript"];
const TIME: Duration = Duration::from_secs(20);
const LONGEST_ANSWER: usize = 3_000_000;

/// One of several skills in the same place.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FoundSkill {
    pub name: String,
    /// For `read_skill`, or for `read_package`.
    pub place: String,
    /// Skills and connectors that belong together.
    pub is_package: bool,
}

fn ending(path: &str) -> String {
    Path::new(path).extension().and_then(|e| e.to_str()).unwrap_or_default().to_ascii_lowercase()
}

/// The files of a folder with their sizes, without hidden ones and without following links.
pub(super) fn paths_in(folder: &Path) -> Vec<(String, u64)> {
    fn walk(folder: &Path, before: &str, depth: usize, found: &mut Vec<(String, u64)>) {
        for entry in fs::read_dir(folder).into_iter().flatten().flatten() {
            let Some(name) = entry.file_name().to_str().map(str::to_owned).filter(|n| !n.starts_with('.')) else { continue };
            let Ok(kind) = entry.file_type() else { continue };
            let path = format!("{before}{name}");
            if found.len() > 2_000 || kind.is_symlink() {
                continue;
            }
            if kind.is_dir() && depth < 4 {
                walk(&entry.path(), &format!("{path}/"), depth + 1, found);
            } else if kind.is_file() {
                found.push((path, entry.metadata().map_or(u64::MAX, |m| m.len())));
            }
        }
    }
    let mut found = vec![];
    walk(folder, "", 1, &mut found);
    found.sort();
    found
}

/// The texts of a skill, and what stays out.
pub(super) fn files_in(folder: &Path) -> (Vec<SkillFile>, Vec<String>) {
    let (mut files, mut left_out) = (vec![], vec![]);
    for (path, size) in paths_in(folder) {
        if path == "SKILL.md" {
            continue;
        }
        let text = (takes(&path, size) && files.len() < MOST_FILES).then(|| fs::read_to_string(folder.join(&path)).ok()).flatten();
        match text {
            Some(text) => files.push(SkillFile { path, text }),
            None => left_out.push(path),
        }
    }
    (files, left_out)
}

pub(super) fn takes(path: &str, size: u64) -> bool {
    size <= LONGEST_FILE as u64 && TEXTS.contains(&ending(path).as_str()) && !path.starts_with("scripts/") && is_inside(path)
}

/// Makes a draft out of the words of a `SKILL.md`, with everything the person should know.
pub fn draft(file: &str, files: Vec<SkillFile>, left_out: Vec<String>, source: SkillSource) -> Result<SkillDraft> {
    if file.len() > LONGEST + 4_000 {
        return Err(say!("This skill is too long to read through, so it was not opened."));
    }
    let (head, body) = format::read(file)?;
    let wants_tools = head.wants_tools;
    let mut text = of_head(head, body);
    text.files = files;
    let (skill, hidden) = checked(text)?;
    let mut warnings = vec![];
    if left_out.iter().any(|p| p.starts_with("scripts/") || PROGRAMS.contains(&ending(p).as_str())) {
        warnings.push(say!("It comes with scripts. Selancar never runs them, so parts of it may not work."));
    }
    if hidden {
        warnings.push(say!("It had characters that cannot be seen. They were taken out."));
    }
    if wants_tools {
        warnings.push(say!("It asks to use tools without asking you. Selancar ignores that."));
    }
    Ok(SkillDraft { skill, source, left_out, warnings })
}

/// The skill in a folder or file, or the several ones below a folder.
pub fn look(path: &Path) -> Result<Vec<FoundSkill>> {
    let found = |p: &Path| FoundSkill {
        name: p.file_name().and_then(|n| n.to_str()).unwrap_or("Skill").to_owned(),
        place: p.to_string_lossy().into_owned(),
        is_package: false,
    };
    let package = |p: &Path| FoundSkill { is_package: true, ..found(p) };
    if path.is_file() {
        return Ok(vec![if ending(&path.to_string_lossy()) == "zip" { package(path) } else { found(path) }]);
    }
    if package::is_one(path) {
        return Ok(vec![package(path)]);
    }
    if path.join("SKILL.md").is_file() {
        return Ok(vec![found(path)]);
    }
    let mut all: Vec<_> = vec![];
    let folders = |p: &Path| -> Vec<PathBuf> {
        let entries = fs::read_dir(p).into_iter().flatten().flatten();
        entries.filter(|e| e.file_type().is_ok_and(|t| t.is_dir())).map(|e| e.path()).take(500).collect()
    };
    for one in folders(path) {
        if package::is_one(&one) {
            all.push(package(&one));
        } else if one.join("SKILL.md").is_file() {
            all.push(found(&one));
        } else {
            all.extend(folders(&one).iter().filter(|p| p.join("SKILL.md").is_file()).map(|p| found(p)));
        }
    }
    all.sort_by(|a, b| (!a.is_package, &a.name).cmp(&(!b.is_package, &b.name)));
    if all.is_empty() { Err(say!("There is no skill in this folder. A skill is a folder with a file called SKILL.md.")) } else { Ok(all) }
}

pub fn read(path: &Path) -> Result<SkillDraft> {
    let not_read = |_| say!("This file could not be read.");
    let name = path.file_name().and_then(|n| n.to_str()).unwrap_or("a file").to_owned();
    let text = |p: &Path| -> Result<String> {
        // Not more than one that is allowed, however large the file is.
        if fs::metadata(p).map_err(not_read)?.len() > (LONGEST + 4_000) as u64 {
            return Err(say!("This skill is too long to read through, so it was not opened."));
        }
        fs::read_to_string(p).map_err(not_read)
    };
    if path.is_dir() {
        let (files, left_out) = files_in(path);
        return draft(&text(&path.join("SKILL.md"))?, files, left_out, SkillSource::File { name });
    }
    draft(&text(path)?, vec![], vec![], SkillSource::File { name })
}

// GitHub

#[derive(Debug, Clone, PartialEq)]
pub(super) struct Place {
    pub(super) owner: String,
    pub(super) repo: String,
    /// A branch, a tag or a commit.
    pub(super) at: String,
    pub(super) path: String,
}

/// github.com/owner/repo, with "tree/main/folder" or "blob/main/folder/SKILL.md" behind it.
pub(super) fn place(address: &str) -> Result<Place> {
    let wrong = || say!("Paste the address of a skill on GitHub, such as {example}.", example = "https://github.com/owner/skills/tree/main/my-skill");
    let address = address.trim();
    let whole = if address.contains("://") { address.to_owned() } else { format!("https://{address}") };
    let url = url::Url::parse(&whole).map_err(|_| wrong())?;
    if url.scheme() != "https" || !matches!(url.host_str(), Some("github.com" | "www.github.com")) || url.port().is_some() {
        return Err(wrong());
    }
    let parts: Vec<_> = url.path_segments().into_iter().flatten().filter(|s| !s.is_empty()).map(str::to_owned).collect();
    let plain = |s: &str| !s.is_empty() && s.bytes().all(|b| b.is_ascii_alphanumeric() || b"-_.".contains(&b)) && !s.starts_with('.');
    let [owner, repo, rest @ ..] = parts.as_slice() else { return Err(wrong()) };
    let (at, path) = match rest {
        [] => ("HEAD".to_owned(), String::new()),
        [kind, at, path @ ..] if kind == "tree" || kind == "blob" => (at.clone(), path.join("/")),
        _ => return Err(wrong()),
    };
    let path = path.strip_suffix("SKILL.md").unwrap_or(&path).trim_end_matches('/').to_owned();
    let repo = repo.trim_end_matches(".git").to_owned();
    if ![owner, &repo, &at].into_iter().all(|s| plain(s))
        || !path.split('/').filter(|p| !p.is_empty()).all(|p| plain(p) || p.starts_with('.') && plain(&p[1..]))
    {
        return Err(wrong());
    }
    Ok(Place { owner: owner.clone(), repo, at, path })
}

/// Where GitHub gives out lists and files. Tests have their own.
#[derive(Debug, Clone)]
pub struct Hosts {
    pub lists: String,
    pub files: String,
}

impl Default for Hosts {
    fn default() -> Self {
        Self { lists: "https://api.github.com".into(), files: "https://raw.githubusercontent.com".into() }
    }
}

/// Fetches without a cookie, a login or a word about who asks.
pub async fn fetch(url: &str, max: usize) -> Result<Vec<u8>> {
    let not_there = |_| say!("This address could not be reached.");
    let client = reqwest::Client::builder().user_agent("Selancar").timeout(TIME).redirect(reqwest::redirect::Policy::none()).build().map_err(not_there)?;
    let mut answer = client.get(url).send().await.map_err(not_there)?;
    match answer.status().as_u16() {
        200 => {}
        404 => return Err(say!("There is nothing at this address, or it is not public.")),
        403 | 429 => return Err(say!("GitHub does not answer more questions right now. Try again later.")),
        code => return Err(say!("The address answered with an error ({code}).", code)),
    }
    let mut data = vec![];
    while let Some(piece) = answer.chunk().await.map_err(not_there)? {
        if data.len() + piece.len() > max {
            return Err(say!("What is at this address is too large."));
        }
        data.extend_from_slice(&piece);
    }
    Ok(data)
}

#[derive(Deserialize)]
struct Tree {
    #[serde(default)]
    tree: Vec<Leaf>,
}

#[derive(Deserialize)]
pub(super) struct Leaf {
    pub(super) path: String,
    #[serde(rename = "type")]
    kind: String,
    #[serde(default)]
    mode: String,
    #[serde(default)]
    pub(super) size: u64,
}

pub(super) async fn tree(hosts: &Hosts, place: &Place) -> Result<Vec<Leaf>> {
    let url = format!("{}/repos/{}/{}/git/trees/{}?recursive=1", hosts.lists, place.owner, place.repo, place.at);
    let tree: Tree = serde_json::from_slice(&fetch(&url, LONGEST_ANSWER).await?).map_err(|_| say!("GitHub answered with something unknown."))?;
    let below = if place.path.is_empty() { String::new() } else { format!("{}/", place.path) };
    // "120000" is a link, which could lead anywhere.
    let files = tree.tree.into_iter().filter(|l| l.kind == "blob" && l.mode != "120000");
    Ok(files.filter_map(|l| Some(Leaf { path: l.path.strip_prefix(&below)?.to_owned(), ..l })).collect())
}

pub async fn look_online(hosts: &Hosts, address: &str) -> Result<Vec<FoundSkill>> {
    let place = place(address)?;
    let mut all = vec![];
    let leaves = tree(hosts, &place).await?;
    let packages = package::folders(leaves.iter().map(|l| l.path.as_str()));
    let whole = |folder: &str| [place.path.as_str(), folder].into_iter().filter(|p| !p.is_empty()).collect::<Vec<_>>().join("/");
    let address = |path: &str| format!("https://github.com/{}/{}/tree/{}/{path}", place.owner, place.repo, place.at);
    let named = |path: &str| path.rsplit('/').next().filter(|n| !n.is_empty()).unwrap_or(&place.repo).to_owned();
    for folder in &packages {
        let path = whole(folder);
        all.push(FoundSkill { name: named(&path), place: address(&path), is_package: true });
    }
    for leaf in leaves {
        let Some(folder) = leaf.path.strip_suffix("SKILL.md").filter(|f| f.is_empty() || f.ends_with('/')) else { continue };
        // One of a package is read with it.
        if packages.iter().any(|p| p.is_empty() || folder.starts_with(&format!("{p}/"))) {
            continue;
        }
        let path = whole(folder.trim_end_matches('/'));
        all.push(FoundSkill { name: named(&path), place: address(&path), is_package: false });
    }
    all.truncate(200);
    if all.is_empty() { Err(say!("There is no skill at this address.")) } else { Ok(all) }
}

pub(super) fn raw(hosts: &Hosts, place: &Place, path: &str) -> String {
    let whole = [place.path.as_str(), path].into_iter().filter(|p| !p.is_empty()).collect::<Vec<_>>().join("/");
    format!("{}/{}/{}/{}/{whole}", hosts.files, place.owner, place.repo, place.at)
}

pub async fn read_online(hosts: &Hosts, address: &str) -> Result<SkillDraft> {
    let place = place(address)?;
    let raw = |path: &str| raw(hosts, &place, path);
    let text = |data: Vec<u8>| String::from_utf8(data).map_err(|_| say!("This file is not text."));
    let main = text(fetch(&raw("SKILL.md"), LONGEST + 4_000).await?)?;
    let (mut files, mut left_out) = (vec![], vec![]);
    for leaf in tree(hosts, &place).await?.into_iter().filter(|l| l.path != "SKILL.md") {
        // Another skill further down is not part of this one.
        if place.path.is_empty() && leaf.path.ends_with("/SKILL.md") {
            break;
        }
        if takes(&leaf.path, leaf.size) && files.len() < MOST_FILES && !place.path.is_empty() {
            files.push(SkillFile { text: text(fetch(&raw(&leaf.path), LONGEST_FILE).await?)?, path: leaf.path });
        } else {
            left_out.push(leaf.path);
        }
    }
    left_out.truncate(100);
    draft(&main, files, left_out, SkillSource::Address { url: address.trim().to_owned() })
}

/// Saves a skill where the person chose: one file, or a folder when it has more than one.
pub fn write_out(skill: &Skill, place: &Path) -> io::Result<()> {
    let main = file_of(&skill.name, &skill.skill);
    if skill.skill.files.is_empty() {
        return fs::write(place, main);
    }
    fs::create_dir(place)?;
    for file in &skill.skill.files {
        let to = place.join(&file.path);
        fs::create_dir_all(to.parent().unwrap_or(place))?;
        fs::write(to, &file.text)?;
    }
    fs::write(place.join("SKILL.md"), main)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_addresses_on_github_count() {
        let p = place("github.com/anthropics/skills/tree/main/skills/pdf").unwrap();
        assert_eq!((p.owner.as_str(), p.repo.as_str(), p.at.as_str(), p.path.as_str()), ("anthropics", "skills", "main", "skills/pdf"));
        assert_eq!(place("https://github.com/a/b/blob/v1/x/SKILL.md").unwrap().path, "x");
        assert_eq!(place("https://github.com/a/b.git").unwrap().at, "HEAD");
        for bad in [
            "http://github.com/a/b",
            "https://github.com.evil.net/a/b",
            "https://evil.net/github.com/a/b",
            "https://github.com:8443/a/b",
            "https://github.com/a",
            "https://github.com/a/b/tree/main/%2fetc",
            "https://user@evil.net/a/b",
            "file:///etc/passwd",
            "",
        ] {
            assert!(place(bad).is_err(), "{bad}");
        }
    }
}
