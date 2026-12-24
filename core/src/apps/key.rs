//! A key of the person for an AI app, instead of the login that app has on this computer.
//!
//! The app gets it in the environment of its own process, because everybody on the computer can read the arguments
//! of a program. It also gets an empty folder of its own for its settings, so the normal login takes no part and is
//! never changed.

use super::{Launch, ModelInfo};
use crate::api::Endpoint;
use crate::chat::*;
use crate::say::say;
use crate::store::{ApiStyle, private_dir};
use serde_json::Value;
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

/// Stands for the service of a key that a sign-in made.
pub const OF_SIGN_IN: &str = "the sign-in";

/// Which service the keys of an app are for. None when it takes no key from us.
pub fn service(kind: AiKind) -> Option<&'static str> {
    match kind {
        AiKind::ClaudeCode => Some("https://api.anthropic.com"),
        AiKind::Codex => Some("https://api.openai.com/v1"),
        AiKind::GrokBuild => Some("https://api.x.ai/v1"),
        AiKind::Muse => Some("https://api.meta.ai/v1"),
        // Their sign-ins live in the programs themselves.
        AiKind::OpenCode | AiKind::Antigravity | AiKind::Api => None,
    }
}

impl Key {
    pub fn endpoint(&self, kind: AiKind) -> Result<Endpoint, Problem> {
        let style = if kind == AiKind::ClaudeCode { ApiStyle::Anthropic } else { ApiStyle::OpenAi };
        Endpoint::new(style, &self.service, Some(self.text.clone()))
    }

    async fn list(&self, kind: AiKind) -> Result<Vec<Value>, Problem> {
        // Anthropic's list comes in pages of 20.
        let path = if kind == AiKind::ClaudeCode { "/models?limit=1000" } else { "/models" };
        let mut list = self.endpoint(kind)?.get(path, Duration::from_secs(15)).await?;
        match list["data"].take() {
            Value::Array(models) => Ok(models),
            _ => Err(Problem::new(ProblemKind::BadAnswer, say!("The address answered, but gave no list of models."))),
        }
    }

    /// The models this key may use. Asking for them is free, and shows whether the key is right.
    pub async fn models(&self, kind: AiKind) -> Result<Vec<String>, Problem> {
        Ok(self.list(kind).await?.iter().filter_map(|m| m["id"].as_str().map(str::to_owned)).collect())
    }

    /// The same for a person to choose from, when no app does it: only what can chat, the newest first.
    pub async fn offers(&self, kind: AiKind) -> Result<Vec<ModelInfo>, Problem> {
        let mut list = self.list(kind).await?;
        // OpenAI's list has no order. Anthropic's has the newest first and gives no number.
        list.sort_by_key(|m| std::cmp::Reverse(m["created"].as_u64().unwrap_or(0)));
        let mut models: Vec<_> = list
            .iter()
            .filter_map(|m| {
                let id = m["id"].as_str().filter(|id| is_for_chats(kind, id))?;
                Some(ModelInfo {
                    id: id.into(),
                    name: m["display_name"].as_str().unwrap_or(id).into(),
                    efforts: vec![],
                    default_effort: None,
                    fast: false,
                    reads_pictures: true,
                    can_act: true,
                    is_default: false,
                    is_older: false,
                })
            })
            .collect();
        if let Some(first) = models.first_mut() {
            first.is_default = true;
        }
        Ok(models)
    }

    /// What an app says about a key, in words that fit a key. The key itself never gets into them.
    pub fn problem(&self, problem: Problem) -> Problem {
        match problem.kind {
            ProblemKind::NotSignedIn if self.service != OF_SIGN_IN => {
                Problem::new(ProblemKind::KeyRefused, say!("The key was not accepted. Enter it again in Settings."))
            }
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

/// These services list everything they have: also voices, pictures and models for searching.
fn is_for_chats(kind: AiKind, id: &str) -> bool {
    const OTHER: [&str; 15] = [
        "imagine",
        "video",
        "voice",
        "audio",
        "realtime",
        "transcribe",
        "tts",
        "image",
        "search",
        "embedding",
        "moderation",
        "instruct",
        "whisper",
        "dall-e",
        "sora",
    ];
    let is_other = OTHER.iter().any(|word| id.contains(word));
    if kind != AiKind::Codex {
        return kind == AiKind::ClaudeCode || !is_other;
    }
    let thinks = id.strip_prefix('o').is_some_and(|rest| rest.starts_with(|c: char| c.is_ascii_digit()));
    (id.starts_with("gpt-") || thinks) && !is_other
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
    fn pictures_and_voices_of_other_services_are_left_out() {
        assert!(is_for_chats(AiKind::GrokBuild, "grok-5") && !is_for_chats(AiKind::GrokBuild, "grok-imagine-2"));
        assert!(is_for_chats(AiKind::Muse, "muse-spark-1.3") && !is_for_chats(AiKind::Muse, "muse-voice-1"));
    }

    #[test]
    fn only_models_that_chat_are_offered() {
        for id in ["gpt-6", "gpt-6-mini", "o5", "gpt-5.5-2026-04-01"] {
            assert!(is_for_chats(AiKind::Codex, id), "{id}");
        }
        for id in ["gpt-realtime-2", "gpt-image-2", "omni-moderation-latest", "text-embedding-3-large", "whisper-1", "gpt-4o-search-preview"] {
            assert!(!is_for_chats(AiKind::Codex, id), "{id}");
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
