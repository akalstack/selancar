//! Gets OpenCode when the person asks for it: one fixed version from its own releases, checked before it is used.

use super::process;
use crate::chat::*;
use crate::say::say;
use crate::store::private_dir;
use sha2::{Digest, Sha256};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use tokio::io::AsyncWriteExt;

/// Moves only with a new Selancar.
pub const VERSION: &str = "2.6.7";

/// What is fetched, and how it is recognized.
pub struct Source {
    pub address: String,
    pub size: u64,
    pub sha256: String,
    /// The team that must have signed the program. None in tests, where it is a script.
    pub team: Option<&'static str>,
}

impl Source {
    pub fn opencode() -> Self {
        Self {
            address: format!("https://github.com/anomalyco/opencode/releases/download/v{VERSION}/opencode-darwin-arm64.zip"),
            size: 113_797_936,
            sha256: "d9e33dc8611784f98bfdf290a43fa3cd08c6c3da81e241bea583fe09c728ce51".into(),
            team: Some("5NZ4Q7NXJ4"),
        }
    }
}

fn place(root: &Path) -> PathBuf {
    root.join("programs").join(format!("opencode-{VERSION}"))
}

/// The one Selancar got, when it is there.
pub fn program(root: &Path) -> Option<PathBuf> {
    Some(place(root).join("opencode")).filter(|p| p.is_file())
}

/// Every version. An older one is of no use after an update.
pub fn remove(root: &Path) {
    let _ = std::fs::remove_dir_all(root.join("programs"));
}

/// Fetches, checks and unpacks it. `done` counts the bytes. Nothing half stays when it fails or is given up.
pub async fn get(root: &Path, source: &Source, done: &AtomicU64) -> Result<PathBuf, Problem> {
    let folder = root.join("programs");
    let work = folder.join(format!("part-{}", crate::random_id(6)));
    private_dir(&work).map_err(|_| no_room())?;
    let work = Half(work);
    let zip = work.0.join("opencode.zip");
    fetch(source, &zip, done).await?;
    let unpacked = work.0.join("new");
    run("/usr/bin/ditto", &["-x".into(), "-k".into(), zip.display().to_string(), unpacked.display().to_string()]).await.map_err(|()| no_room())?;
    let program = unpacked.join("opencode");
    let wrong = || Problem::new(ProblemKind::NotSafe, say!("The download was not the real OpenCode, so it was thrown away."));
    // Never a link to something else.
    if !std::fs::symlink_metadata(&program).is_ok_and(|m| m.is_file()) {
        return Err(wrong());
    }
    if let Some(team) = source.team {
        let rule = format!("=anchor apple generic and certificate leaf[subject.OU] = \"{team}\"");
        run("/usr/bin/codesign", &["--verify".into(), "--strict".into(), "-R".into(), rule, program.display().to_string()]).await.map_err(|()| wrong())?;
    }
    #[cfg(unix)]
    std::fs::set_permissions(&program, std::os::unix::fs::PermissionsExt::from_mode(0o700)).map_err(|_| no_room())?;
    let place = place(root);
    let _ = std::fs::remove_dir_all(&place);
    std::fs::rename(&unpacked, &place).map_err(|_| no_room())?;
    // An older version is of no use any more.
    for entry in std::fs::read_dir(&folder).into_iter().flatten().flatten() {
        if entry.path() != place && entry.file_name().to_string_lossy().starts_with("opencode-") {
            let _ = std::fs::remove_dir_all(entry.path());
        }
    }
    Ok(place.join("opencode"))
}

struct Half(PathBuf);

impl Drop for Half {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

fn no_room() -> Problem {
    Problem::new(ProblemKind::Other, say!("OpenCode could not be saved. Is there enough room on this Mac?"))
}

async fn fetch(source: &Source, to: &Path, done: &AtomicU64) -> Result<(), Problem> {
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
        return Err(Problem::new(ProblemKind::NotSafe, say!("The download was not the real OpenCode, so it was thrown away.")));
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
