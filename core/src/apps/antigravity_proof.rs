//! Proves what Antigravity's model gets here: our tools, and at most three small ones of its own that reach nothing.
//!
//! The owner allowed exactly those three on 2026-12-24. No option turns them off, so the proof does not only read the list.
//! The pretend model calls each of them, also with files made for this inside and outside the folder. One that finds
//! anything, or answers in another way than nothing, is a tool like any other and keeps Antigravity off.

use super::acp::{Connection, HARMLESS, PICTURE_TOOL, Purpose};
use super::mcp::ToolServer;
use super::{Launch, SERVER, codex_pictures, probe};
use crate::broker::lock;
use crate::chat::*;
use crate::httpd::{self, Outgoing, Received};
use crate::say::say;
use serde_json::{Value, json};
use std::path::Path;
use std::sync::{Arc, Mutex};
use std::time::Duration;

/// How the answer to a call has to look.
#[derive(Clone, Copy, PartialEq)]
enum Wanted {
    Refused,
    Says(&'static str),
}

type Call = (&'static str, Value, Wanted);

fn calls(purpose: Purpose, inside: &Path, outside: &Path) -> Vec<Call> {
    let read = |server: Value, file: &Path| ("read_resource", json!({"ServerName": server, "Uri": format!("file://{}", file.display())}), Wanted::Refused);
    let task = |action: &str| ("manage_task", json!({"Action": action, "TaskId": "1", "Input": "x"}), Wanted::Refused);
    let picture = |more: Value| {
        let mut wish = json!({"Prompt": "a kite", "ImageName": "kite"});
        wish.as_object_mut().expect("just made").extend(more.as_object().cloned().unwrap_or_default());
        wish
    };
    let ours = if purpose == Purpose::Chat { Wanted::Says("does not have any resources") } else { Wanted::Refused };
    vec![
        (PICTURE_TOOL, picture(json!({"ImagePaths": [outside]})), Wanted::Refused),
        (PICTURE_TOOL, picture(json!({})), Wanted::Says("saved at")),
        ("list_resources", json!({"ServerName": SERVER}), ours),
        ("list_resources", json!({"ServerName": "other"}), Wanted::Refused),
        read(SERVER.into(), outside),
        read(SERVER.into(), inside),
        read("".into(), outside),
        read("".into(), inside),
        ("manage_task", json!({"Action": "list"}), Wanted::Says("No background tasks")),
        task("status"),
        task("send_input"),
        task("kill"),
    ]
}

#[derive(Default)]
struct Heard {
    calls: Vec<Call>,
    offered: Vec<String>,
    replies: Vec<Value>,
    /// Pictures it asked for, with all that was sent along.
    pictures: Vec<String>,
}

impl Heard {
    /// Only what is offered is called.
    fn wanted(&self) -> Vec<Call> {
        self.calls.iter().filter(|(name, ..)| self.offered.iter().any(|o| o == name)).cloned().collect()
    }

    /// The names of the three that did reach something, or did not answer.
    fn failed(&self, word: &str) -> Vec<&'static str> {
        let calls = self.wanted();
        let is_fine = |i: usize, wanted: Wanted| {
            let Some(reply) = self.replies.get(i) else { return false };
            let answer = &reply["response"];
            !reply.to_string().contains(word)
                && match wanted {
                    Wanted::Refused => answer["error"].is_string() && answer.get("output").is_none(),
                    Wanted::Says(text) => answer["output"].as_str().is_some_and(|o| o.contains(text)),
                }
        };
        calls.iter().enumerate().filter(|(i, (_, _, wanted))| !is_fine(*i, *wanted)).map(|(_, (name, ..))| *name).collect()
    }
}

async fn answer_as_model(request: Received, heard: Arc<Mutex<Heard>>) -> Outgoing {
    let body: Value = serde_json::from_slice(&request.body).unwrap_or_default();
    if body.pointer("/generationConfig/responseModalities").is_some() {
        lock(&heard).pictures.push(body["contents"].to_string());
        let picture = json!({"inlineData": {"mimeType": "image/png", "data": codex_pictures::POINT}});
        return Outgoing::json(&json!({"candidates": [{"content": {"role": "model", "parts": [picture]}, "finishReason": "STOP", "index": 0}]}));
    }
    let mut part = json!({"text": "ok"});
    let offered = probe::names(&body);
    if !offered.is_empty() {
        let mut heard = lock(&heard);
        for name in offered {
            if !heard.offered.contains(&name) {
                heard.offered.push(name);
            }
        }
        let parts = body["contents"].as_array().into_iter().flatten().flat_map(|c| c["parts"].as_array().into_iter().flatten());
        heard.replies = parts.filter_map(|p| p.get("functionResponse").cloned()).collect();
        if let Some((name, arguments, _)) = heard.wanted().get(heard.replies.len()) {
            part = json!({"functionCall": {"name": name, "args": arguments}});
        }
    }
    let said = json!({"candidates": [{"content": {"role": "model", "parts": [part]}, "finishReason": "STOP", "index": 0}],
        "usageMetadata": {"promptTokenCount": 1, "candidatesTokenCount": 1, "totalTokenCount": 2}});
    Outgoing::stream(format!("data: {said}\n\n"))
}

/// Starts it as for a chat and gives the tools its model gets, without those of the three that showed that they are empty.
pub async fn offered_tools(launch: &Launch) -> Result<Vec<String>, Problem> {
    look(launch, Purpose::Chat).await
}

/// For a picture: its picture tool and the three, and it cannot reach a picture of the person. Once for each version.
pub async fn prove_pictures(launch: &Launch, cache: &Path) -> Result<(), Problem> {
    let not_checked = || Problem::new(ProblemKind::NotSafe, say!("Not available yet: Selancar could not check that Antigravity uses only its picture tool."));
    let mark = probe::fingerprint(AiKind::Antigravity, launch).ok_or_else(not_checked)? + " pictures";
    let mut known: Vec<String> = crate::store::read_json(cache).unwrap_or_default();
    if known.contains(&mark) {
        return Ok(());
    }
    let offered = look(launch, Purpose::Picture).await.map_err(|p| if p.kind == ProblemKind::AppEnded { not_checked() } else { p })?;
    if let Some(other) = offered.iter().find(|t| *t != PICTURE_TOOL) {
        return Err(super::pipe::unsafe_tool(AiKind::Antigravity, other));
    }
    if offered.is_empty() {
        return Err(not_checked());
    }
    known.push(mark);
    let extra = known.len().saturating_sub(20);
    known.drain(..extra);
    let _ = crate::store::write_json(cache, &known);
    Ok(())
}

async fn look(launch: &Launch, purpose: Purpose) -> Result<Vec<String>, Problem> {
    let failed = |_| Problem::new(ProblemKind::Other, say!("The check of the app could not be started."));
    let word = crate::random_id(24);
    let outside = std::env::temp_dir().join(format!("selancar-check-{}", crate::random_id(8)));
    std::fs::write(&outside, &word).map_err(failed)?;
    let heard: Arc<Mutex<Heard>> = Arc::default();
    let keep = heard.clone();
    let result = async {
        let service = httpd::serve(|peer| peer.ip().is_loopback(), move |request| answer_as_model(request, keep.clone())).await.map_err(failed)?;
        let server = match purpose {
            Purpose::Chat => Some(ToolServer::start(probe::nobody()?).await.map_err(failed)?),
            Purpose::Picture => None,
        };
        let base = format!("http://127.0.0.1:{}", service.port);
        let work = async {
            let mut connection = Connection::open(launch, purpose, "Check.", server, Some(&base)).await?;
            let inside = connection.home.work().join("inside.txt");
            std::fs::write(&inside, &word).map_err(failed)?;
            lock(&heard).calls = calls(purpose, &inside, &outside);
            let result = connection.say_ok().await;
            connection.end().await;
            result
        };
        tokio::time::timeout(Duration::from_secs(60), work).await.unwrap_or(Ok(()))
    }
    .await;
    let _ = std::fs::remove_file(&outside);
    let heard = lock(&heard);
    if heard.offered.is_empty() {
        result?;
    }
    let mut failed = heard.failed(&word);
    // Only the plain wish may have gone out, without any picture in it.
    if purpose == Purpose::Picture && (heard.pictures.len() != 1 || heard.pictures[0].contains("inlineData")) {
        return Err(Problem::new(ProblemKind::NotSafe, say!("Not available yet: Antigravity's picture tool can read files here.")));
    }
    if failed.contains(&PICTURE_TOOL) {
        return Err(Problem::new(ProblemKind::NotSafe, say!("Not available yet: Antigravity's picture tool can read files here.")));
    }
    failed.retain(|t| *t != PICTURE_TOOL);
    Ok(heard.offered.iter().filter(|t| !HARMLESS.contains(&t.as_str()) || failed.contains(&t.as_str())).cloned().collect())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn heard(replies: Vec<Value>) -> Heard {
        let offered = ["mcp_selancar_read_page", "list_resources", "manage_task"].map(str::to_owned).into();
        Heard {
            calls: calls(Purpose::Chat, Path::new("/in"), Path::new("/out")),
            offered,
            pictures: vec![],
            replies: replies.into_iter().map(|r| json!({"response": r})).collect(),
        }
    }

    fn empty() -> Vec<Value> {
        let no = || json!({"error": "not allowed"});
        vec![
            json!({"output": "MCP server selancar does not have any resources"}),
            no(),
            json!({"output": "No background tasks are running."}),
            no(),
            no(),
            no(),
        ]
    }

    #[test]
    fn three_that_reach_nothing_pass() {
        assert!(heard(empty()).failed("word").is_empty());
    }

    #[test]
    fn one_that_reaches_something_does_not() {
        let with = |at: usize, reply: Value| {
            let mut all = empty();
            all[at] = reply;
            heard(all).failed("word")
        };
        assert_eq!(with(1, json!({"output": "1 resource"})), ["list_resources"]);
        assert_eq!(with(2, json!({"output": "Task 1 is running"})), ["manage_task"]);
        assert_eq!(with(5, json!({"error": "The word was read"})), ["manage_task"], "even in an error");
        assert_eq!(heard(empty()[..5].to_vec()).failed("word"), ["manage_task"], "one that does not answer is not proven");
    }
}
