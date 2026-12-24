//! A key of the person for an AI app, instead of the login that app has on this computer.
//!
//! The app gets it in the environment of its own process, because everybody on the computer can read the arguments
//! of a program. It also gets an empty folder of its own for its settings, so the normal login takes no part and is
//! never changed.

use super::Launch;
use crate::api::Endpoint;
use crate::chat::*;
use crate::say::say;
use crate::store::{ApiStyle, private_dir};
use std::path::PathBuf;
use std::time::Duration;

#[derive(Clone)]
pub struct Key {
    pub text: String,
    /// Where the service of this AI is.
    pub service: String,
}

// Whoever prints a start must not print the key with it.
impl std::fmt::Debug for Key {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "Key for {}", self.service)
    }
}

/// Which service the keys of an app are for. None when it takes no key from us.
pub fn service(kind: AiKind) -> Option<&'static str> {
    match kind {
        AiKind::ClaudeCode => Some("https://api.anthropic.com"),
        AiKind::Codex => Some("https://api.openai.com/v1"),
        // Its sign-ins live in OpenCode itself.
        AiKind::OpenCode | AiKind::Api => None,
    }
}

impl Key {
    /// The models this key may use. Asking for them is free, and shows whether the key is right.
    pub async fn models(&self, kind: AiKind) -> Result<Vec<String>, Problem> {
        // Anthropic's list comes in pages of 20.
        let (style, path) = if kind == AiKind::ClaudeCode { (ApiStyle::Anthropic, "/models?limit=1000") } else { (ApiStyle::OpenAi, "/models") };
        let list = Endpoint::new(style, &self.service, Some(self.text.clone()))?.get(path, Duration::from_secs(15)).await?;
        let list = list["data"].as_array().ok_or_else(|| Problem::new(ProblemKind::BadAnswer, say!("The address answered, but gave no list of models.")))?;
        Ok(list.iter().filter_map(|m| m["id"].as_str().map(str::to_owned)).collect())
    }

    /// What an app says about a key, in words that fit a key. The key itself never gets into them.
    pub fn problem(&self, problem: Problem) -> Problem {
        match problem.kind {
            ProblemKind::NotSignedIn => Problem::new(ProblemKind::KeyRefused, say!("The key was not accepted. Enter it again in Settings.")),
            _ => Problem { text: problem.text.replace(&self.text, "(key)"), ..problem },
        }
    }
}

impl Launch {
    /// The same start with a key instead of a login. `home` is made for the app and holds nothing of the person.
    pub fn with_key(self, key: Key, home: PathBuf) -> Result<Self, Problem> {
        private_dir(&home).map_err(|_| Problem::new(ProblemKind::Other, say!("The folder for this AI could not be made.")))?;
        Ok(Self { login: Some(home.to_string_lossy().into_owned()), key: Some(key), ..self })
    }

    /// In words that fit how the app was started.
    pub fn problem(&self, problem: Problem) -> Problem {
        match &self.key {
            Some(key) => key.problem(problem),
            None => problem,
        }
    }
}

/// Whether a model an app names is one of those the key may use. One of the two names can end in a date.
pub fn is_allowed(model: &str, allowed: &[String]) -> bool {
    let model = model.strip_suffix("[1m]").unwrap_or(model);
    let same = |a: &str, b: &str| {
        a.strip_prefix(b).is_some_and(|rest| rest.is_empty() || rest.strip_prefix('-').is_some_and(|d| d.len() == 8 && d.parse::<u32>().is_ok()))
    };
    allowed.iter().any(|a| same(a, model) || same(model, a))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_model_is_found_with_and_without_its_date() {
        let allowed = ["claude-ombak-5-6-20260901".to_owned(), "claude-pasir-5".to_owned()];
        for model in ["claude-ombak-5-6", "claude-ombak-5-6[1m]", "claude-ombak-5-6-20260901", "claude-pasir-5-20260101"] {
            assert!(is_allowed(model, &allowed), "{model}");
        }
        for model in ["claude-ombak-5", "claude-pasir-5-6", "claude-pasir"] {
            assert!(!is_allowed(model, &allowed), "{model}");
        }
    }

    #[test]
    fn the_key_is_in_no_words() {
        let key = Key { text: "pretend-key-1234".into(), service: "https://ai.test".into() };
        assert!(!format!("{key:?}").contains("pretend"));
        let said = key.problem(Problem::new(ProblemKind::Other, "Wrong key pretend-key-1234 given"));
        assert_eq!(said.text, "Wrong key (key) given");
        assert_eq!(key.problem(Problem::new(ProblemKind::NotSignedIn, "Run codex login")).kind, ProblemKind::KeyRefused);
    }
}
