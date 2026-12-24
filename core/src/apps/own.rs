//! OpenCode as the agent for a model behind an address, or for a key whose own app is not here.
//!
//! It is the same program as the person's own OpenCode, but it runs in an empty home folder that is made for one chat
//! and removed with it. So nothing of the person's settings, plugins, tool servers or sign-ins takes part, and nothing
//! of the chat stays behind.

use super::opencode::{self, AGENT};
use crate::api::Endpoint;
use crate::chat::*;
use crate::say::say;
use crate::store::{ApiModel, ApiStyle, private_dir};
use serde_json::{Value, json};
use std::path::{Path, PathBuf};

/// The name of our one provider inside OpenCode.
pub const PROVIDER: &str = "selancar-model";
/// The variable with the key. The configuration only names it.
const KEY: &str = "SELANCAR_MODEL_KEY";

#[derive(Clone)]
pub struct OwnModel {
    pub program: PathBuf,
    /// One of OpenCode's built-in ways to talk to a service.
    pub way: &'static str,
    pub address: String,
    pub key: Option<String>,
    pub model: ApiModel,
    /// How many tokens it holds.
    pub context: u32,
}

impl OwnModel {
    pub fn new(program: PathBuf, endpoint: &Endpoint, model: ApiModel, context: u32) -> Self {
        let way = match endpoint.style {
            ApiStyle::Anthropic => "anthropic-compatible",
            // OpenAI's own newer models only think and use tools together this way.
            _ if endpoint.base.host_str() == Some("api.openai.com") => "openai-compatible-responses",
            _ => "openai-compatible",
        };
        Self { program, way, address: endpoint.url(""), key: endpoint.key().map(str::to_owned), model, context }
    }

    pub fn can_act(&self) -> bool {
        self.model.can_act != Some(false)
    }

    /// The longest answer, in tokens.
    pub fn longest(&self) -> u32 {
        (self.context / 4).clamp(512, 32_000)
    }

    pub fn configuration(&self, tools: Option<(&str, &str)>, system: &str) -> Value {
        let mut input = vec!["text"];
        if self.model.reads_pictures == Some(true) {
            input.push("image");
        }
        if self.way == "anthropic-compatible" {
            input.push("pdf");
        }
        let mut settings = json!({"baseURL": self.address});
        if self.key.is_some() {
            settings["apiKey"] = format!("{{env:{KEY}}}").into();
        }
        let mut config = opencode::configuration(tools, system);
        config["enabled_providers"] = json!([PROVIDER]);
        config["model"] = format!("{PROVIDER}/{}", self.model.id).into();
        config["providers"] = json!({PROVIDER: {
            "name": PROVIDER,
            "package": format!("@opencode/ai/providers/{}", self.way),
            "settings": settings,
            "models": {&self.model.id: {
                "name": self.model.id,
                "limit": {"context": self.context, "output": self.longest()},
                "capabilities": {"tools": self.can_act(), "input": input, "output": ["text"]},
            }},
        }});
        debug_assert_eq!(config["default_agent"], AGENT);
        config
    }

    /// Only this process gets the key.
    pub fn environment(&self, home: &Path) -> Vec<(String, String)> {
        let mut env = super::process::environment();
        env.retain(|(k, _)| !k.starts_with("XDG_") && !["HOME", "TMPDIR", "CLAUDE_CONFIG_DIR", "CODEX_HOME"].contains(&k.as_str()));
        let home = home.to_string_lossy().into_owned();
        env.extend([("HOME".into(), home.clone()), ("TMPDIR".into(), home)]);
        // Its list of other people's models, its free models and its updates are nothing this chat needs.
        for name in ["OPENCODE_DISABLE_MODELS_FETCH", "OPENCODE_DISABLE_FREE_MODELS", "OPENCODE_DISABLE_AUTOUPDATE", "OPENCODE_DISABLE_CLAUDE_CODE"] {
            env.push((name.into(), "1".into()));
        }
        if let Some(key) = &self.key {
            env.push((KEY.into(), key.clone()));
        }
        env
    }

    /// The key never gets into words the person sees or a file keeps.
    pub fn clean(&self, problem: Problem) -> Problem {
        match &self.key {
            Some(key) => Problem { text: problem.text.replace(key.as_str(), "(key)"), ..problem },
            None => problem,
        }
    }
}

/// An empty home for one start. It lies with the temporary files of the Mac, because OpenCode tells the model where it
/// runs, and the path to Selancar's own folder has the name of the person in it.
pub struct Home(PathBuf);

const PREFIX: &str = "selancar-opencode-";

impl Home {
    pub fn make() -> Result<Self, Problem> {
        let home = std::env::temp_dir().join(format!("{PREFIX}{}-{}", std::process::id(), crate::random_id(8)));
        private_dir(&home.join("work")).map_err(|_| Problem::new(ProblemKind::Other, say!("The folder for this AI could not be made.")))?;
        Ok(Self(home))
    }

    pub fn path(&self) -> &Path {
        &self.0
    }

    pub fn work(&self) -> PathBuf {
        self.0.join("work")
    }
}

impl Drop for Home {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

/// Homes of a Selancar that ended suddenly.
pub fn sweep() {
    for entry in std::fs::read_dir(std::env::temp_dir()).into_iter().flatten().flatten() {
        let name = entry.file_name().to_string_lossy().into_owned();
        let Some(pid) = name.strip_prefix(PREFIX).and_then(|rest| rest.split('-').next()?.parse::<i32>().ok()) else { continue };
        #[cfg(unix)]
        // SAFETY: signal 0 only asks whether the process is there.
        let is_running = unsafe { libc::kill(pid, 0) } == 0;
        #[cfg(not(unix))]
        let is_running = pid == std::process::id() as i32;
        if !is_running {
            let _ = std::fs::remove_dir_all(entry.path());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn own(style: ApiStyle, address: &str, reads_pictures: bool) -> OwnModel {
        let endpoint = Endpoint::new(style, address, Some("pretend-4711".into())).unwrap();
        let model = ApiModel { id: "ombak".into(), can_act: None, reads_pictures: Some(reads_pictures), context: Some(100_000) };
        OwnModel::new("/nowhere/opencode".into(), &endpoint, model, 100_000)
    }

    #[test]
    fn the_configuration_names_the_key_but_does_not_have_it() {
        let own = own(ApiStyle::OpenAi, "https://ai.test", true);
        let config = own.configuration(None, "Be brief.");
        assert!(!config.to_string().contains("4711"));
        let provider = &config["providers"][PROVIDER];
        assert_eq!(provider["settings"], json!({"baseURL": "https://ai.test/v1", "apiKey": "{env:SELANCAR_MODEL_KEY}"}));
        assert_eq!(provider["models"]["ombak"]["limit"], json!({"context": 100_000, "output": 25_000}));
        assert_eq!(config["permissions"], opencode::rules());
        assert_eq!(own.clean(Problem::new(ProblemKind::Other, "no pretend-4711")).text, "no (key)");
    }

    #[test]
    fn nothing_of_the_person_takes_part() {
        let home = Home::make().unwrap();
        let env = own(ApiStyle::Anthropic, "https://ai.test", false).environment(home.path());
        let path = home.path().to_string_lossy().into_owned();
        assert_eq!(env.iter().filter(|(k, _)| k == "HOME" || k.starts_with("XDG_")).map(|(_, v)| v).collect::<Vec<_>>(), [&path]);
        let kept = home.path().to_owned();
        drop(home);
        assert!(!kept.exists());
    }

    #[test]
    fn each_kind_of_service_has_its_way() {
        assert_eq!(own(ApiStyle::OpenAi, "http://127.0.0.1:1234", false).way, "openai-compatible");
        assert_eq!(own(ApiStyle::OpenAi, "https://api.openai.com/v1", false).way, "openai-compatible-responses");
        assert_eq!(own(ApiStyle::Anthropic, "https://api.anthropic.com", false).way, "anthropic-compatible");
    }
}
