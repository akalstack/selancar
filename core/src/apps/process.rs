//! Finds and runs an installed AI app, with nothing around it that it does not need.

use crate::broker::lock;
use crate::chat::*;
use crate::say::say;
use std::collections::VecDeque;
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::process::{Child, ChildStdin, ChildStdout, Command};

/// An app opened from the Dock does not know the folders a terminal knows, so the usual ones are listed.
pub fn program_folders() -> Vec<PathBuf> {
    let home = std::env::var_os("HOME").map(PathBuf::from).unwrap_or_default();
    let mut folders: Vec<PathBuf> = [".local/bin", ".opencode/bin", ".claude/local", ".bun/bin", ".volta/bin", ".npm-global/bin", ".cargo/bin", "bin"]
        .iter()
        .map(|d| home.join(d))
        .collect();
    folders.extend(["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"].map(PathBuf::from));
    folders.extend(std::env::var_os("PATH").iter().flat_map(std::env::split_paths).filter(|p| p.is_absolute()));
    let mut seen = std::collections::HashSet::new();
    folders.retain(|f| seen.insert(f.clone()));
    folders
}

pub fn find_program(name: &str) -> Option<PathBuf> {
    program_folders().into_iter().map(|f| f.join(name)).find(|p| is_program(p))
}

fn is_program(path: &Path) -> bool {
    let Ok(meta) = std::fs::metadata(path) else { return false };
    #[cfg(unix)]
    let executable = std::os::unix::fs::PermissionsExt::mode(&meta.permissions()) & 0o111 != 0;
    #[cfg(not(unix))]
    let executable = true;
    meta.is_file() && executable
}

/// Only what an app needs to find its own login and the network. Keys in the environment stay out: a chat
/// that seems to use a plan must not run on somebody's API key.
const KEPT: &[&str] = &[
    "HOME",
    "USER",
    "LOGNAME",
    "SHELL",
    "TMPDIR",
    "LANG",
    "LC_ALL",
    "LC_CTYPE",
    "__CF_USER_TEXT_ENCODING",
    "CLAUDE_CONFIG_DIR",
    "CODEX_HOME",
    "XDG_CONFIG_HOME",
    "XDG_DATA_HOME",
    "XDG_STATE_HOME",
    "XDG_CACHE_HOME",
    "HTTPS_PROXY",
    "HTTP_PROXY",
    "NO_PROXY",
    "https_proxy",
    "http_proxy",
    "no_proxy",
    "SSL_CERT_FILE",
    "NODE_EXTRA_CA_CERTS",
    "SYSTEMROOT",
    "APPDATA",
    "LOCALAPPDATA",
    "USERPROFILE",
];

pub fn environment() -> Vec<(String, String)> {
    let mut env: Vec<_> = KEPT.iter().filter_map(|k| Some(((*k).to_owned(), std::env::var(k).ok()?))).collect();
    let path = std::env::join_paths(program_folders()).ok().and_then(|p| p.into_string().ok()).unwrap_or_else(|| "/usr/bin:/bin".into());
    env.push(("PATH".into(), path));
    env
}

/// Pictures travel as text, so lines may be long, but not without end.
const MAX_LINE: usize = 32 * 1024 * 1024;

/// A running app. Dropping it ends it and everything it started.
pub struct Running {
    child: Child,
    /// Outlives a crash of Selancar for a moment. Dropped after `child`.
    _guard: Option<Child>,
    pub pid: u32,
    stdin: Option<ChildStdin>,
    output: BufReader<ChildStdout>,
    /// A line that is not complete yet, so giving up on it loses nothing.
    part: Vec<u8>,
    last_errors: Arc<Mutex<VecDeque<String>>>,
    /// Reads them until there are no more.
    errors: Option<tokio::task::JoinHandle<()>>,
}

pub fn start(program: &Path, args: &[String], env: &[(String, String)], folder: &Path) -> Result<Running, Problem> {
    let name = program.file_name().and_then(|n| n.to_str()).unwrap_or("This app").to_owned();
    let mut command = Command::new(program);
    command.args(args).env_clear().envs(env.iter().map(|(k, v)| (k, v))).current_dir(folder);
    command.stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::piped()).kill_on_drop(true);
    #[cfg(unix)]
    command.process_group(0);
    let mut child = command.spawn().map_err(|_| Problem::new(ProblemKind::NotInstalled, say!("{name} could not be started.", name)))?;
    let guard = child.id().and_then(guard);
    let last_errors = Arc::new(Mutex::new(VecDeque::new()));
    let errors = child.stderr.take().map(|stderr| {
        let keep = last_errors.clone();
        tokio::spawn(async move {
            let mut lines = BufReader::new(stderr).lines();
            while let Ok(Some(line)) = lines.next_line().await {
                let mut keep = lock(&keep);
                keep.push_back(crate::tools::clip(&line, 300));
                if keep.len() > 5 {
                    keep.pop_front();
                }
            }
        })
    });
    Ok(Running {
        pid: child.id().unwrap_or(0),
        stdin: child.stdin.take(),
        output: BufReader::new(child.stdout.take().expect("piped")),
        part: vec![],
        child,
        _guard: guard,
        last_errors,
        errors,
    })
}

/// Ends the app when Selancar is gone without having ended it, as after a crash. A server such as OpenCode's would
/// otherwise run on until the next restart of the computer. The guard only waits for its input to close, which the
/// system does for a program that ends in any way.
#[cfg(unix)]
fn guard(app: u32) -> Option<Child> {
    let mut command = Command::new("/bin/sh");
    command.args(["-c", "while read -r _; do :; done; kill -KILL -- \"-$1\"", "selancar-guard", &app.to_string()]);
    command.env_clear().current_dir("/").stdin(Stdio::piped()).stdout(Stdio::null()).stderr(Stdio::null());
    command.kill_on_drop(true).process_group(0);
    command.spawn().ok()
}

#[cfg(not(unix))]
fn guard(_: u32) -> Option<Child> {
    None
}

impl Running {
    pub async fn send(&mut self, value: &serde_json::Value) -> Result<(), Problem> {
        self.write_line(&value.to_string()).await
    }

    pub async fn write_line(&mut self, text: &str) -> Result<(), Problem> {
        let line = format!("{text}\n");
        let ended = Problem::new(ProblemKind::AppEnded, say!("The program has stopped."));
        let stdin = self.stdin.as_mut().ok_or(ended.clone())?;
        stdin.write_all(line.as_bytes()).await.map_err(|_| ended.clone())?;
        stdin.flush().await.map_err(|_| ended)
    }

    /// The next line it writes. Safe to give up on and call again.
    pub async fn line(&mut self) -> Result<String, Problem> {
        loop {
            let new = self.output.fill_buf().await.unwrap_or_default();
            if new.is_empty() {
                self.hear_last_words().await;
                return Err(self.ended());
            }
            let end = new.iter().position(|b| *b == b'\n');
            let used = end.map_or(new.len(), |e| e + 1);
            self.part.extend_from_slice(&new[..end.unwrap_or(used)]);
            self.output.consume(used);
            if self.part.len() > MAX_LINE {
                return Err(Problem::new(ProblemKind::BadAnswer, say!("It wrote more at once than Selancar reads.")));
            }
            if end.is_some() {
                let line = String::from_utf8_lossy(&std::mem::take(&mut self.part)).into_owned();
                return Ok(line.trim_end_matches('\r').to_owned());
            }
        }
    }

    /// Its last error comes on another way and may arrive a moment later. Something it started may keep that way open.
    async fn hear_last_words(&mut self) {
        if let Some(errors) = self.errors.as_mut().filter(|e| !e.is_finished()) {
            let _ = tokio::time::timeout(Duration::from_millis(500), errors).await;
        }
    }

    pub fn ended(&self) -> Problem {
        let text = match lock(&self.last_errors).back() {
            Some(line) => say!("The program stopped by itself. It said: {said}", said = crate::tools::visible(line)),
            None => say!("The program stopped by itself."),
        };
        Problem::new(ProblemKind::AppEnded, text)
    }

    pub fn is_alive(&mut self) -> bool {
        matches!(self.child.try_wait(), Ok(None))
    }

    /// Waits until it ends by itself, and says whether all went well. What it writes is of no interest.
    pub async fn finished(&mut self) -> bool {
        while self.line().await.is_ok() {}
        self.child.wait().await.is_ok_and(|s| s.success())
    }

    fn signal(&self, signal: i32) {
        #[cfg(unix)]
        if self.pid > 1 {
            // The group, so helpers it started end as well.
            unsafe { libc::killpg(self.pid as i32, signal) };
        }
    }

    /// Asks it to end, and makes it end after two seconds.
    pub async fn end(mut self) {
        self.stdin = None;
        #[cfg(unix)]
        self.signal(libc::SIGTERM);
        let _ = tokio::time::timeout(Duration::from_secs(2), self.child.wait()).await;
    }
}

impl Drop for Running {
    fn drop(&mut self) {
        #[cfg(unix)]
        self.signal(libc::SIGKILL);
    }
}

/// What a program says in one go. Nil when it fails or takes long.
pub async fn output(program: &Path, arguments: &[&str], environment: &[(String, String)], folder: &Path) -> Option<String> {
    let mut command = Command::new(program);
    command.args(arguments).env_clear().envs(environment.iter().map(|(k, v)| (k, v))).current_dir(folder).stdin(Stdio::null()).kill_on_drop(true);
    let output = tokio::time::timeout(Duration::from_secs(20), command.output()).await.ok()?.ok()?;
    output.status.success().then(|| String::from_utf8_lossy(&output.stdout).into_owned())
}

pub async fn version(program: &Path) -> Option<String> {
    let mut command = Command::new(program);
    command.arg("--version").env_clear().envs(environment()).stdin(Stdio::null()).kill_on_drop(true);
    let output = tokio::time::timeout(Duration::from_secs(10), command.output()).await.ok()?.ok()?;
    let text = String::from_utf8_lossy(&output.stdout);
    text.split_whitespace().map(|w| w.trim_start_matches('v')).find(|w| w.contains('.') && w.starts_with(|c: char| c.is_ascii_digit())).map(str::to_owned)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keys_in_the_environment_stay_out() {
        let names: Vec<_> = environment().into_iter().map(|(k, _)| k).collect();
        for key in ["ANTHROPIC_API_KEY", "OPENAI_API_KEY", "ANTHROPIC_BASE_URL", "CLAUDE_CODE_OAUTH_TOKEN", "SSH_AUTH_SOCK"] {
            assert!(!KEPT.contains(&key) && !names.iter().any(|n| n == key));
        }
    }

    fn runs(pid: i32) -> bool {
        unsafe { libc::kill(pid, 0) == 0 }
    }

    /// A crash closes the guard's input and nothing else.
    #[tokio::test]
    async fn the_app_ends_when_selancar_is_gone() {
        let dir = tempfile::tempdir().unwrap();
        let mut app = start(Path::new("/bin/sh"), &["-c".into(), "sleep 300 & echo $!; wait".into()], &environment(), dir.path()).unwrap();
        let helper: i32 = app.line().await.unwrap().trim().parse().unwrap();
        tokio::time::sleep(Duration::from_millis(200)).await;
        assert!(app.is_alive() && runs(helper));
        app._guard.as_mut().unwrap().stdin = None;
        let ended = tokio::time::timeout(Duration::from_secs(5), app.child.wait()).await;
        assert!(ended.is_ok(), "the app still runs");
        for _ in 0..50 {
            if !runs(helper) {
                return;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        panic!("the helper still runs");
    }

    #[tokio::test]
    async fn helpers_end_with_the_app() {
        let dir = tempfile::tempdir().unwrap();
        let mut app = start(Path::new("/bin/sh"), &["-c".into(), "sleep 300 & echo $!; wait".into()], &environment(), dir.path()).unwrap();
        let helper: i32 = app.line().await.unwrap().trim().parse().unwrap();
        assert_eq!(unsafe { libc::kill(helper, 0) }, 0);
        app.end().await;
        for _ in 0..50 {
            if unsafe { libc::kill(helper, 0) } != 0 {
                return;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        panic!("the helper still runs");
    }
}
