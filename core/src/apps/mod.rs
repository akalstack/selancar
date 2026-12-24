//! AI apps that are installed on this computer. Each keeps its own login. The core never reads or stores it.

use crate::say::say;
pub mod acp;
pub mod claude;
pub mod codex;
pub mod get;
pub mod grok;
pub mod grok_proof;
pub mod key;
pub mod mcp;
pub mod muse;
pub mod opencode;
pub mod own;
pub mod pipe;
pub mod probe;
pub mod process;

use crate::chat::*;
use std::path::{Path, PathBuf};

/// The name our tools carry inside an app.
pub const SERVER: &str = "selancar";

/// How to start an app.
#[derive(Debug, Clone)]
pub struct Launch {
    pub program: PathBuf,
    /// The folder of an extra login. Nil for the normal one.
    pub login: Option<String>,
    /// Used instead of a login. `login` is then a folder made for it.
    pub key: Option<key::Key>,
    /// An empty folder to run in.
    pub folder: PathBuf,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct ModelInfo {
    pub id: String,
    pub name: String,
    /// How long it can be told to think. Empty when it cannot.
    pub efforts: Vec<String>,
    /// How long it thinks when nobody chose. Nil when the app does not say.
    pub default_effort: Option<String>,
    pub fast: bool,
    pub reads_pictures: bool,
    pub can_act: bool,
    /// What this login uses while the person has not picked one. Exactly one of a list that is not empty.
    pub is_default: bool,
    /// The app itself keeps it behind the newer ones.
    pub is_older: bool,
}

/// The default first and the older ones last. An app that names no default uses the first of its list.
fn in_order(mut models: Vec<ModelInfo>) -> Vec<ModelInfo> {
    let default = models.iter().position(|m| m.is_default).or(models.iter().position(|m| !m.is_older)).unwrap_or(0);
    for (i, model) in models.iter_mut().enumerate() {
        model.is_default = i == default;
    }
    models.sort_by_key(|m| (!m.is_default, m.is_older));
    models
}

/// One line in the list of AIs.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct AppInfo {
    pub kind: AiKind,
    /// The id of an extra login, or nil.
    pub login: Option<String>,
    pub installed: bool,
    pub version: Option<String>,
    pub signed_in: bool,
    /// Its own tools are proven to be off, it is signed in and it can be used.
    pub ready: bool,
    /// One line on how to fix it, when it is not ready.
    pub problem: Option<Problem>,
    pub models: Vec<ModelInfo>,
    pub usage: Option<PlanUsage>,
}

impl AppInfo {
    pub fn empty(kind: AiKind, login: Option<String>) -> Self {
        Self { kind, login, installed: false, version: None, signed_in: false, ready: false, problem: None, models: vec![], usage: None }
    }
}

pub fn program_name(kind: AiKind) -> Option<&'static str> {
    match kind {
        AiKind::ClaudeCode => Some("claude"),
        AiKind::Codex => Some("codex"),
        AiKind::OpenCode => Some("opencode"),
        // Names its files here. Selancar always uses the one it got itself.
        AiKind::GrokBuild => Some("grok"),
        AiKind::Antigravity => Some("agy"),
        AiKind::Muse => Some("muse"),
        AiKind::Api => None,
    }
}

pub fn display_name(kind: AiKind) -> &'static str {
    match kind {
        AiKind::ClaudeCode => "Claude Code",
        AiKind::Codex => "Codex",
        AiKind::OpenCode => "OpenCode",
        AiKind::GrokBuild => "Grok Build",
        AiKind::Antigravity => "Antigravity",
        // The AI is called Muse. This is the program.
        AiKind::Muse => "Muse Code",
        AiKind::Api => "API",
    }
}

/// Starts the app's own sign-in. Only for makers who describe this for other products: Anthropic does not allow others to
/// offer its login, and Meta has to be asked first, so for those the person does it in Terminal.
pub fn starts_sign_in(kind: AiKind) -> bool {
    matches!(kind, AiKind::Codex | AiKind::GrokBuild)
}

pub fn sign_in_command(kind: AiKind) -> Option<&'static str> {
    match kind {
        AiKind::ClaudeCode => Some("claude"),
        AiKind::Codex => Some("codex login"),
        AiKind::OpenCode => Some("opencode auth login"),
        // Its login belongs to the program. Selancar neither reads nor copies it.
        AiKind::Antigravity => Some("agy acp --login"),
        AiKind::Muse => Some("muse"),
        AiKind::GrokBuild | AiKind::Api => None,
    }
}

/// Nobody needs longer, and a forgotten one must not wait forever.
const SIGN_IN_LASTS: std::time::Duration = std::time::Duration::from_secs(600);

/// Codex opens the browser itself and keeps its login. Waits until that is over, and ends the app when it is given up.
pub async fn sign_in_to_codex(launch: &Launch) -> Result<(), Problem> {
    let name = display_name(AiKind::Codex);
    let mut app = process::start(&launch.program, &["login".into()], &codex::environment(launch), &launch.folder)?;
    match tokio::time::timeout(SIGN_IN_LASTS, app.finished()).await {
        Ok(true) => Ok(()),
        Ok(false) => Err(Problem::new(ProblemKind::NotSignedIn, say!("The sign-in to {name} did not work. Try again.", name))),
        Err(_) => Err(Problem::new(ProblemKind::NotSignedIn, say!("The sign-in to {name} took too long. Try again.", name))),
    }
}

/// What an app puts before the names of our tools.
fn forms(kind: AiKind) -> &'static [&'static str] {
    match kind {
        AiKind::ClaudeCode => &["mcp__selancar__"],
        AiKind::OpenCode => &["selancar_"],
        AiKind::GrokBuild => &["custom-user-tools-"],
        AiKind::Antigravity => &["mcp_selancar_"],
        AiKind::Muse => &["mcp__selancar__", "selancar__"],
        AiKind::Codex | AiKind::Api => &[""],
    }
}

fn has_name_of_ours(tool: &str) -> bool {
    crate::tools::tools(crate::tools::ToolSet::ALL).iter().any(|t| t.name == tool)
}

/// Whether a tool an app names is one of ours, in the form this app gives it.
pub fn is_ours(kind: AiKind, tool: &str) -> bool {
    forms(kind).iter().filter_map(|form| tool.strip_prefix(form)).any(has_name_of_ours)
}

/// Whether a model that called this only got the name of one of our tools wrong. Such a call can do nothing: with our
/// form in front it goes to our own server, which knows no such tool, and the check has shown that the app has none of
/// its own with a plain name of ours. The app tells the model, and the task goes on. Every other name may be a tool that
/// was hidden from the check, so it ends the task. Never allow anything because of this.
pub fn is_slip(kind: AiKind, tool: &str) -> bool {
    !is_ours(kind, tool) && (has_name_of_ours(tool) || forms(kind).iter().any(|form| !form.is_empty() && tool.len() > form.len() && tool.starts_with(form)))
}

/// Everything the list needs about one app. Costs nothing of the person's plan.
///
/// `login` is the id of an extra one, and `launch` starts the app with it. Nil when the app is not there.
pub async fn look_at(kind: AiKind, login: Option<String>, launch: Option<Launch>, cache: &Path) -> AppInfo {
    let name = display_name(kind);
    let mut info = AppInfo::empty(kind, login);
    let Some(launch) = launch else {
        info.problem = Some(Problem::new(ProblemKind::NotInstalled, format!("{name} is not installed.")));
        return info;
    };
    info.installed = true;
    info.version = match kind {
        // The program is Node, whose version says nothing here.
        AiKind::GrokBuild => get::package(kind).map(|p| p.version.to_owned()),
        _ => process::version(&launch.program).await,
    };
    if let Err(problem) = probe::prove(kind, &launch, cache).await {
        info.problem = Some(problem);
        return info;
    }
    let about = match kind {
        AiKind::ClaudeCode => claude::about(&launch).await.map(|a| (a.signed_in, a.models, a.usage)),
        AiKind::Codex => codex::about(&launch).await.map(|a| (a.signed_in, a.models, a.usage)),
        // Free models work in OpenCode without a login, so having a model is what counts.
        AiKind::OpenCode => opencode::about(&launch.program, launch.login.as_deref(), &launch.folder).await.map(|m| (!m.is_empty(), m, None)),
        AiKind::GrokBuild => grok::about(&launch).await.map(|a| (a.signed_in, a.models, None)),
        AiKind::Antigravity => acp::about(&launch).await.map(|a| (a.signed_in, a.models, None)),
        AiKind::Muse => muse::about(&launch).await.map(|a| (a.signed_in, a.models, a.usage)),
        AiKind::Api => return info,
    };
    match about {
        Err(problem) => info.problem = Some(launch.problem(problem)),
        Ok((signed_in, models, usage)) => {
            (info.signed_in, info.models, info.usage) = (signed_in, models, usage);
            info.ready = signed_in;
            if !signed_in {
                info.problem = Some(launch.problem(pipe::not_signed_in(kind)));
            }
        }
    }
    info
}

/// What a key may use. None without a key, and when the list cannot be had right now, so the app shows its own.
async fn allowed(kind: AiKind, launch: &Launch) -> Result<Option<Vec<String>>, Problem> {
    let Some(key) = &launch.key else { return Ok(None) };
    match key.models(kind).await {
        Ok(models) => Ok(Some(models)),
        Err(problem) if problem.kind == ProblemKind::KeyRefused => Err(problem),
        Err(_) => Ok(None),
    }
}

pub fn window_name(key: &str) -> String {
    match key {
        "five_hour" => say!("5 hours"),
        "seven_day" => say!("Week"),
        other => match other.strip_prefix("seven_day_") {
            Some(model) => say!("Week, {model}", model = capital(model)),
            None => capital(&other.replace('_', " ")),
        },
    }
}

fn capital(text: &str) -> String {
    let mut chars = text.chars();
    chars.next().map(|c| c.to_uppercase().chain(chars).collect()).unwrap_or_default()
}

/// A random UUID, which Claude Code wants as the name of a message.
pub fn uuid() -> String {
    let mut b = crate::random_bytes::<16>();
    b[6] = b[6] & 0x0f | 0x40;
    b[8] = b[8] & 0x3f | 0x80;
    let hex: String = b.iter().map(|b| format!("{b:02x}")).collect();
    format!("{}-{}-{}-{}-{}", &hex[..8], &hex[8..12], &hex[12..16], &hex[16..20], &hex[20..])
}

/// "2026-12-23T01:00:00Z" or with an offset, as seconds since 1970.
pub fn seconds_of(time: &str) -> Option<u64> {
    let number = |from: usize, to: usize| time.get(from..to)?.parse::<i64>().ok();
    let (year, month, day) = (number(0, 4)?, number(5, 7)?, number(8, 10)?);
    let (hour, minute, second) = (number(11, 13)?, number(14, 16)?, number(17, 19)?);
    // Days since 1970 in the Gregorian calendar.
    let y = if month <= 2 { year - 1 } else { year };
    let era = y.div_euclid(400);
    let of_era = y.rem_euclid(400);
    let of_year = (153 * ((month + 9) % 12) + 2) / 5 + day - 1;
    let days = era * 146_097 + of_era * 365 + of_era / 4 - of_era / 100 + of_year - 719_468;
    let rest = &time[19..];
    let offset = rest
        .rfind(['+', '-'])
        .and_then(|at| {
            let sign = if rest.as_bytes()[at] == b'-' { -1 } else { 1 };
            let zone = &rest[at + 1..];
            Some(sign * (zone.get(0..2)?.parse::<i64>().ok()? * 3600 + zone.get(3..5).and_then(|m| m.parse::<i64>().ok()).unwrap_or(0) * 60))
        })
        .unwrap_or(0);
    u64::try_from(days * 86_400 + hour * 3600 + minute * 60 + second - offset).ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_times() {
        assert_eq!(seconds_of("1970-01-01T00:00:00Z"), Some(0));
        assert_eq!(seconds_of("2026-12-23T00:00:00.123Z"), Some(1_797_984_000));
        assert_eq!(seconds_of("2026-12-23T07:00:00+07:00"), Some(1_797_984_000));
        assert_eq!(seconds_of("soon"), None);
    }

    #[test]
    fn a_wrong_name_of_our_own_tool_is_only_a_slip() {
        for (kind, form) in [
            (AiKind::ClaudeCode, "mcp__selancar__"),
            (AiKind::OpenCode, "selancar_"),
            (AiKind::GrokBuild, "custom-user-tools-"),
            (AiKind::Antigravity, "mcp_selancar_"),
            (AiKind::Muse, "mcp__selancar__"),
        ] {
            assert!(is_slip(kind, "read_page") && is_slip(kind, &format!("{form}open_the_page")), "{kind:?}");
            for other in ["Bash", "shell", "run_command", "open_the_page", "mcp__other__read_page", "", form, &format!("{form}read_page")] {
                assert!(!is_slip(kind, other), "{kind:?} {other}");
            }
        }
    }

    #[test]
    fn each_app_has_its_own_form_of_our_tools() {
        for (kind, name) in [
            (AiKind::ClaudeCode, "mcp__selancar__read_page"),
            (AiKind::Codex, "read_page"),
            (AiKind::OpenCode, "selancar_read_page"),
            (AiKind::GrokBuild, "custom-user-tools-read_page"),
            (AiKind::Antigravity, "mcp_selancar_read_page"),
            (AiKind::Muse, "mcp__selancar__read_page"),
        ] {
            assert!(is_ours(kind, name), "{kind:?}");
            for other in ["Bash", "selancar__shell", "mcp__other__read_page", "other__read_page", "mcp_other_read_page", ""] {
                assert!(!is_ours(kind, other), "{kind:?} {other}");
            }
        }
    }

    #[test]
    fn names_plan_windows() {
        assert_eq!(window_name("seven_day_opus"), "Week, Opus");
        assert_eq!(uuid().len(), 36);
    }
}
