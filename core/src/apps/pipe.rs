//! JSON-RPC, one message in each line, with a program that stays open. Grok Build, Antigravity and Muse Code speak it.

use super::process::Running;
use crate::chat::*;
use crate::say::say;
use crate::tools;
use serde_json::{Value, json};
use std::time::Duration;

/// "Authentication required" in the Agent Client Protocol.
const NEEDS_SIGN_IN: i64 = -32000;

pub struct Pipe {
    pub app: Running,
    kind: AiKind,
    next: u64,
}

impl Pipe {
    pub fn new(app: Running, kind: AiKind) -> Self {
        Self { app, kind, next: 0 }
    }

    /// Asks, and gives the number the answer will have.
    pub async fn post(&mut self, method: &str, params: Value) -> Result<u64, Problem> {
        self.next += 1;
        self.app.send(&json!({"jsonrpc": "2.0", "id": self.next, "method": method, "params": params})).await?;
        Ok(self.next)
    }

    pub async fn tell(&mut self, method: &str, params: Value) -> Result<(), Problem> {
        self.app.send(&json!({"jsonrpc": "2.0", "method": method, "params": params})).await
    }

    pub async fn reply(&mut self, id: &Value, result: Value) -> Result<(), Problem> {
        self.app.send(&json!({"jsonrpc": "2.0", "id": id, "result": result})).await
    }

    /// Asks and waits. Only for the quiet moments before and between answers.
    pub async fn request(&mut self, method: &str, params: Value) -> Result<Value, Problem> {
        let id = self.post(method, params).await?;
        let kind = self.kind;
        let wait = async {
            loop {
                let message = self.read().await?;
                if message.get("method").is_none() && message["id"] == id {
                    return answer(kind, &message);
                }
            }
        };
        tokio::time::timeout(Duration::from_secs(30), wait)
            .await
            .unwrap_or_else(|_| Err(Problem::new(ProblemKind::AppEnded, say!("{name} did not answer in time.", name = super::display_name(kind)))))
    }

    pub async fn read(&mut self) -> Result<Value, Problem> {
        loop {
            // Some also write lines for people between the messages.
            if let Ok(value @ Value::Object(_)) = serde_json::from_str(&self.app.line().await?) {
                return Ok(value);
            }
        }
    }
}

/// The result in an answer, or what went wrong in our words.
pub fn answer(kind: AiKind, message: &Value) -> Result<Value, Problem> {
    let Some(error) = message.get("error").filter(|e| !e.is_null()) else { return Ok(message["result"].clone()) };
    let said = error["message"].as_str().unwrap_or_default();
    if error["code"] == NEEDS_SIGN_IN {
        return Err(not_signed_in(kind));
    }
    Err(problem(kind, said))
}

pub fn not_signed_in(kind: AiKind) -> Problem {
    let command = match kind {
        AiKind::GrokBuild => "grok login",
        // Its login belongs to the program. Selancar neither reads nor copies it.
        AiKind::Antigravity => "agy acp --login",
        _ => super::program_name(kind).unwrap_or_default(),
    };
    Problem::new(
        ProblemKind::NotSignedIn,
        say!("{name} is not signed in. Open Terminal, run {command} and sign in there.", name = super::display_name(kind), command),
    )
}

/// An error these programs only tell in words.
pub fn problem(kind: AiKind, said: &str) -> Problem {
    let small = said.to_lowercase();
    let has = |words: &[&str]| words.iter().any(|w| small.contains(w));
    let known = if has(&["quota", "rate limit", "usage limit", "resource_exhausted"]) {
        ProblemKind::LimitReached
    } else if has(&["authentication required", "unauthenticated", "not logged in", "not signed in", "invalid api key", "incorrect api key"]) {
        return not_signed_in(kind);
    } else {
        ProblemKind::Other
    };
    let said = tools::clip(&tools::visible(said), 300);
    Problem::new(known, if said.is_empty() { say!("{name} could not answer.", name = super::display_name(kind)) } else { said })
}

/// Said when a program wants more than our tools.
pub fn unsafe_tool(kind: AiKind, tool: &str) -> Problem {
    Problem::new(
        ProblemKind::NotSafe,
        say!(
            "{name} wanted to use its own tool “{tool}”, so Selancar stopped it.",
            name = super::display_name(kind),
            tool = tools::clip(&tools::visible(tool), 60)
        ),
    )
}

pub fn too_old(kind: AiKind) -> Problem {
    Problem::new(ProblemKind::NotSafe, say!("This version of {name} is too old for Selancar. Update it.", name = super::display_name(kind)))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn errors_get_the_right_kind() {
        let of = |code: i64, text: &str| answer(AiKind::GrokBuild, &json!({"id": 1, "error": {"code": code, "message": text}})).unwrap_err();
        assert_eq!(of(-32000, "x").kind, ProblemKind::NotSignedIn);
        assert!(of(-32000, "x").text.contains("grok login"));
        assert_eq!(of(-32603, "You reached your usage limit.").kind, ProblemKind::LimitReached);
        assert_eq!(of(-32603, "Broken").text, "Broken");
        assert_eq!(answer(AiKind::Muse, &json!({"id": 1, "result": 3})), Ok(json!(3)));
    }
}
