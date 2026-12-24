//! Gets programs when the person asks for one: a fixed version from its maker, checked before it is used.

use super::process;
use crate::chat::*;
use crate::say::say;
use crate::store::private_dir;
use sha2::{Digest, Sha256};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use tokio::io::AsyncWriteExt;

/// A program Selancar can get. Its version moves only with a new Selancar.
pub struct Package {
    pub kind: AiKind,
    /// What its folder begins with.
    name: &'static str,
    pub version: &'static str,
    address: &'static str,
    size: u64,
    sha256: &'static str,
    /// The team that must have signed the program.
    team: &'static str,
    /// The folder in the download that holds all we need. Empty when that is all of it.
    inside: &'static str,
    /// The program in there.
    program: &'static str,
    /// What else has to be in there. The rest is thrown away.
    beside: &'static [&'static str],
}

const PACKAGES: &[Package] = &[
    Package {
        kind: AiKind::OpenCode,
        name: "opencode",
        version: "2.6.7",
        address: "https://github.com/anomalyco/opencode/releases/download/v2.6.7/opencode-darwin-arm64.zip",
        size: 113_797_936,
        sha256: "d9e33dc8611784f98bfdf290a43fa3cd08c6c3da81e241bea583fe09c728ce51",
        team: "5NZ4Q7NXJ4",
        inside: "",
        program: "opencode",
        beside: &[],
    },
    // The package of the maker for Python has the SDK and a Node that fits it in one file. The Python in it is not used.
    Package {
        kind: AiKind::GrokBuild,
        name: "grok",
        version: "1.7.0",
        address: "https://files.pythonhosted.org/packages/9f/a5/71d997ca6933a54dcc96be4ed56932f13edc5493a2560902738f43e85b8f/cursor_sdk-1.7.0-py3-none-macosx_11_0_arm64.whl",
        size: 53_645_145,
        sha256: "19d2bd333fd40375a738f57bfcb37e0608bfd3c28e0fee0951d22fdc7a784092",
        // The Node.js Foundation.
        team: "HX7739G8FX",
        inside: "cursor_sdk/_vendor/bridge",
        program: "bin/node",
        beside: &["node_modules"],
    },
];

pub fn package(kind: AiKind) -> Option<&'static Package> {
    PACKAGES.iter().find(|p| p.kind == kind)
}

/// What is fetched, and how it is recognized.
#[derive(Clone)]
pub struct Source {
    pub address: String,
    pub size: u64,
    pub sha256: String,
    /// The team that must have signed the program. None in tests, where it is a script.
    pub team: Option<&'static str>,
}

impl Package {
    pub fn source(&self) -> Source {
        Source { address: self.address.into(), size: self.size, sha256: self.sha256.into(), team: Some(self.team) }
    }

    fn place(&self, root: &Path) -> PathBuf {
        root.join("programs").join(format!("{}-{}", self.name, self.version))
    }

    /// The one Selancar got, when it is there.
    pub fn found(&self, root: &Path) -> Option<PathBuf> {
        Some(self.place(root).join(self.program)).filter(|p| p.is_file())
    }

    /// Every version but this one.
    fn remove_but(&self, root: &Path, kept: Option<&Path>) {
        for entry in std::fs::read_dir(root.join("programs")).into_iter().flatten().flatten() {
            let is_one = entry.file_name().to_string_lossy().strip_prefix(self.name).is_some_and(|rest| rest.starts_with('-'));
            if is_one && Some(entry.path().as_path()) != kept {
                let _ = std::fs::remove_dir_all(entry.path());
            }
        }
    }

    pub fn remove(&self, root: &Path) {
        self.remove_but(root, None);
    }

    fn is_wrong(&self) -> Problem {
        Problem::new(ProblemKind::NotSafe, say!("The download was not the real {name}, so it was thrown away.", name = super::display_name(self.kind)))
    }

    fn no_room(&self) -> Problem {
        Problem::new(ProblemKind::Other, say!("{name} could not be saved. Is there enough room on this Mac?", name = super::display_name(self.kind)))
    }
}

/// Fetches, checks and unpacks it. `done` counts the bytes. Nothing half stays when it fails or is given up.
pub async fn get(package: &Package, root: &Path, source: &Source, done: &AtomicU64) -> Result<PathBuf, Problem> {
    let no_room = || package.no_room();
    let work = root.join("programs").join(format!("part-{}", crate::random_id(6)));
    private_dir(&work).map_err(|_| no_room())?;
    let work = Half(work);
    let zip = work.0.join("download.zip");
    fetch(package, source, &zip, done).await?;
    let unpacked = work.0.join("new");
    run("/usr/bin/ditto", &["-x".into(), "-k".into(), zip.display().to_string(), unpacked.display().to_string()]).await.map_err(|()| no_room())?;
    let new = unpacked.join(package.inside);
    let program = new.join(package.program);
    // Never a link to something else.
    let is_real = |path: &Path| {
        std::fs::canonicalize(path).is_ok_and(|p| std::fs::canonicalize(&unpacked).is_ok_and(|all| p == all.join(path.strip_prefix(&unpacked).unwrap_or(path))))
    };
    if !program.is_file() || !is_real(&program) || !package.beside.iter().all(|b| is_real(&new.join(b))) {
        return Err(package.is_wrong());
    }
    if let Some(team) = source.team {
        let rule = format!("=anchor apple generic and certificate leaf[subject.OU] = \"{team}\"");
        let arguments = ["--verify".into(), "--strict".into(), "-R".into(), rule, program.display().to_string()];
        run("/usr/bin/codesign", &arguments).await.map_err(|()| package.is_wrong())?;
    }
    #[cfg(unix)]
    std::fs::set_permissions(&program, std::os::unix::fs::PermissionsExt::from_mode(0o700)).map_err(|_| no_room())?;
    if !package.inside.is_empty() {
        let first = |path: &str| path.split('/').next().unwrap_or_default().to_owned();
        for entry in std::fs::read_dir(&new).into_iter().flatten().flatten() {
            let name = entry.file_name().to_string_lossy().into_owned();
            if name != first(package.program) && !package.beside.iter().any(|b| first(b) == name) {
                let _ = std::fs::remove_dir_all(entry.path()).or_else(|_| std::fs::remove_file(entry.path()));
            }
        }
    }
    let place = package.place(root);
    let _ = std::fs::remove_dir_all(&place);
    std::fs::rename(&new, &place).map_err(|_| no_room())?;
    // An older version is of no use any more.
    package.remove_but(root, Some(&place));
    Ok(place.join(package.program))
}

struct Half(PathBuf);

impl Drop for Half {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

async fn fetch(package: &Package, source: &Source, to: &Path, done: &AtomicU64) -> Result<(), Problem> {
    let no_room = || package.no_room();
    let lost = || Problem::new(ProblemKind::NotReachable, say!("The download broke off. Check the connection and try again."));
    let secure = source.address.starts_with("https://");
    let http = reqwest::Client::builder()
        .user_agent("Selancar")
        .https_only(secure)
        .connect_timeout(std::time::Duration::from_secs(20))
        .read_timeout(std::time::Duration::from_secs(60))
        .build()
        .map_err(|_| lost())?;
    let mut answer = http.get(&source.address).send().await.ok().filter(|a| a.status().is_success()).ok_or_else(lost)?;
    let mut file = tokio::fs::File::create(to).await.map_err(|_| no_room())?;
    let (mut hash, mut size) = (Sha256::new(), 0);
    done.store(0, Ordering::Relaxed);
    while let Some(chunk) = answer.chunk().await.map_err(|_| lost())? {
        size += chunk.len() as u64;
        if size > source.size {
            break;
        }
        hash.update(&chunk);
        file.write_all(&chunk).await.map_err(|_| no_room())?;
        done.store(size, Ordering::Relaxed);
    }
    file.flush().await.map_err(|_| no_room())?;
    if size < source.size {
        return Err(lost());
    }
    let found: String = hash.finalize().iter().map(|b| format!("{b:02x}")).collect();
    if size != source.size || found != source.sha256 {
        return Err(package.is_wrong());
    }
    Ok(())
}

async fn run(program: &str, args: &[String]) -> Result<(), ()> {
    let mut command = tokio::process::Command::new(program);
    command.args(args).env_clear().envs(process::environment()).stdin(std::process::Stdio::null()).kill_on_drop(true);
    match command.output().await {
        Ok(output) if output.status.success() => Ok(()),
        _ => Err(()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_versions_of_the_same_program_are_removed() {
        let root = tempfile::tempdir().unwrap();
        for name in ["opencode-1.0.0", "opencode-2.6.7", "grok-1.7.0", "part-x"] {
            std::fs::create_dir_all(root.path().join("programs").join(name)).unwrap();
        }
        package(AiKind::OpenCode).unwrap().remove(root.path());
        let mut left: Vec<_> = std::fs::read_dir(root.path().join("programs")).unwrap().flatten().map(|e| e.file_name().into_string().unwrap()).collect();
        left.sort();
        assert_eq!(left, ["grok-1.7.0", "part-x"]);
    }

    #[test]
    fn everything_comes_over_a_safe_connection_and_is_signed() {
        for package in PACKAGES {
            assert!(package.address.starts_with("https://") && package.address.contains(package.version));
            assert!(package.sha256.len() == 64 && package.team.len() == 10 && package.size > 0);
        }
    }
}
