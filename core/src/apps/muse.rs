//! Muse, through Muse Code: `muse serve`, whose session protocol Meta publishes with an SDK under MIT.
//!
//! The preset "empty" starts a session without any tool of its own, and ours come from the private tool server. As with
//! the others, only the check in `probe.rs` decides whether that is true for the program on this Mac.

use super::mcp::ToolServer;
use super::pipe::{self, Pipe, answer, not_signed_in, too_old, unsafe_tool};
use super::process;
use super::{Launch, ModelInfo, SERVER, allowed, is_ours, is_slip, key::is_allowed};
use crate::backend::*;
use crate::chat::*;
use crate::say::say;
use serde_json::{Value, json};
use std::collections::{HashMap, HashSet};
use std::path::Path;
use std::sync::atomic::Ordering;

const KIND: AiKind = AiKind::Muse;

/// - `service`: the pretend service of the check.
fn arguments(service: Option<&str>) -> Vec<String> {
    // Selancar keeps the chat, so Muse Code writes none to disk.
    let mut args: Vec<String> = ["serve", "--preset", "empty", "--disable-shell", "--disable-write", "--no-session-log"].map(str::to_owned).into();
    if let Some(service) = service {
        args.extend(["--base-url".into(), format!("{service}/v1")]);
    }
    args
}

/// `META_API_KEY` wins over a login there. So it is only set when the person chose a key in Selancar.
fn environment(launch: &Launch, is_check: bool) -> Vec<(String, String)> {
    let mut env = process::environment();
    env.push(("MUSE_ENABLE_WEB_TOOLS".into(), "0".into()));
    if let Some(folder) = &launch.login {
        env.retain(|(k, _)| k != "XDG_CONFIG_HOME" && k != "XDG_DATA_HOME");
        env.extend(["XDG_CONFIG_HOME", "XDG_DATA_HOME"].map(|k| (k.to_owned(), folder.clone())));
    }
    if is_check {
        env.push(("META_API_KEY".into(), "pretend".into()));
    } else if let Some(key) = &launch.key {
        env.push(("META_API_KEY".into(), key.text.clone()));
    }
    env
}

fn new_session(folder: &Path, system: &str, model: Option<&str>, server: &ToolServer) -> Value {
    let mut session = json!({
        "commandId": super::uuid(),
        "workspaceRoot": folder,
        // Asked before each call, so one that is not ours is noticed before it runs.
        "approvalMode": "promptUnmatched",
        "config": {
            "developerPrompt": system,
            "mcpServers": {SERVER: {
                "transport": "streamableHttp",
                "mode": "required",
                "url": server.url(),
                "headers": {"Authorization": format!("Bearer {}", server.secret)},
            }},
        },
    });
    if let Some(model) = model {
        session["modelId"] = model.into();
    }
    session
}

struct Connection {
    pipe: Pipe,
    server: Option<ToolServer>,
    session: String,
}

impl Connection {
    /// Starts the program, without a session.
    async fn open(launch: &Launch, server: Option<ToolServer>, service: Option<&str>) -> Result<Self, Problem> {
        let app = process::start(&launch.program, &arguments(service), &environment(launch, service.is_some()), &launch.folder)?;
        if let Some(server) = &server {
            server.app.store(app.pid, Ordering::SeqCst);
        }
        let mut pipe = Pipe::new(app, KIND);
        let hello = json!({
            "clientInfo": {"name": SERVER, "title": "Selancar", "version": env!("CARGO_PKG_VERSION")},
            "capabilities": {"requestedCapabilities": ["sessionMcp"]},
        });
        let about = pipe.request("initialize", hello).await?;
        if !about["grantedCapabilities"].as_array().is_some_and(|all| all.iter().any(|c| c == "sessionMcp")) {
            return Err(too_old(KIND));
        }
        pipe.tell("initialized", json!({})).await?;
        Ok(Self { pipe, server, session: String::new() })
    }

    async fn start_session(&mut self, launch: &Launch, system: &str, model: Option<&str>) -> Result<(), Problem> {
        let server = self.server.as_ref().ok_or_else(|| too_old(KIND))?;
        let created = self.pipe.request("session/start", new_session(&launch.folder, system, model, server)).await?;
        self.session = created["session"]["sessionId"].as_str().ok_or_else(|| too_old(KIND))?.to_owned();
        Ok(())
    }

    async fn say(&mut self, input: Value, effort: Option<&str>) -> Result<u64, Problem> {
        // During an answer it goes to the answer that is being written.
        let mut turn = json!({"commandId": super::uuid(), "sessionId": self.session, "input": input, "ifBusy": "steer"});
        if let Some(effort) = effort {
            turn["reasoningEffort"] = effort.into();
        }
        self.pipe.post("turn/start", turn).await
    }

    async fn end(self) {
        self.pipe.app.end().await;
    }
}

/// The start as the check does it, against the pretend service.
pub async fn check(launch: &Launch, service: &str, server: ToolServer) -> Result<(), Problem> {
    let mut muse = Connection::open(launch, Some(server), Some(service)).await?;
    let result = async {
        muse.start_session(launch, "Check.", None).await?;
        let asked = muse.say(json!([{"type": "text", "text": "ok"}]), None).await?;
        loop {
            let message = muse.pipe.read().await?;
            if message.get("method").is_none() && message["id"] == asked {
                answer(KIND, &message)?;
            }
            if message["method"] == "turn/completed" {
                return Ok(());
            }
        }
    }
    .await;
    muse.end().await;
    result
}

pub struct About {
    pub signed_in: bool,
    pub models: Vec<ModelInfo>,
    pub usage: Option<PlanUsage>,
}

/// Asks Muse Code about its models, whether it is signed in, and the plan. Sends no message to a model.
pub async fn about(launch: &Launch) -> Result<About, Problem> {
    let allowed = allowed(KIND, launch).await?;
    let mut muse = Connection::open(launch, None, None).await?;
    let list = muse.pipe.request("model/list", json!({})).await;
    let usage = if launch.key.is_none() { muse.pipe.request("usage/read", json!({})).await.unwrap_or_default() } else { Value::Null };
    muse.end().await;
    let list = match list {
        Err(problem) if problem.kind == ProblemKind::NotSignedIn => return Ok(About { signed_in: false, models: vec![], usage: None }),
        list => list?,
    };
    let usage = self::usage(&usage["usage"]);
    // Without a login the service cannot be asked, and the list is the one that came with the program.
    let signed_in = launch.key.is_some() || usage.is_some() || list["source"] == "providerCatalog";
    Ok(About { signed_in, models: models(&list, allowed.as_deref()), usage })
}

fn models(list: &Value, allowed: Option<&[String]>) -> Vec<ModelInfo> {
    let one = |m: &Value| {
        let efforts = m["reasoningEffortVariants"].as_array().map(|v| v.iter().filter_map(|e| e["tier"].as_str()).collect::<Vec<_>>());
        let efforts = efforts.or_else(|| m["variants"].as_array().map(|v| v.iter().filter_map(Value::as_str).collect())).unwrap_or_default();
        let name = m["displayLabel"].as_str()?;
        Some(ModelInfo {
            id: m["modelId"].as_str()?.into(),
            // The row above it says "Muse" already.
            name: name.strip_prefix("Muse ").unwrap_or(name).into(),
            efforts: efforts.into_iter().map(str::to_owned).collect(),
            default_effort: m["defaultReasoningEffort"].as_str().map(str::to_owned),
            fast: false,
            reads_pictures: true,
            can_act: true,
            is_default: m["isDefault"] == true,
            is_older: false,
        })
    };
    let works = |m: &ModelInfo| allowed.is_none_or(|all| is_allowed(&m.id, all));
    super::in_order(list["models"].as_array().into_iter().flatten().filter_map(one).filter(works).collect())
}

fn usage(plan: &Value) -> Option<PlanUsage> {
    let window = |name: String, w: &Value| {
        Some(UsageWindow { name, used_percent: w["usedPercent"].as_f64()?.clamp(0.0, 100.0), resets_at: w["resetsAtMs"].as_u64().map(|ms| ms / 1000) })
    };
    let short = &plan["window"];
    let windows: Vec<_> =
        [window(super::codex::length_name(short["windowDurationMins"].as_u64()), short), window(say!("Week"), &plan["weekly"])].into_iter().flatten().collect();
    (!windows.is_empty()).then(|| PlanUsage { limit_reached: windows.iter().any(|w| w.used_percent >= 100.0), windows })
}

/// Muse in one chat.
pub struct Muse {
    launch: Launch,
    run: Option<Connection>,
}

impl Muse {
    pub fn new(launch: Launch) -> Self {
        Self { launch, run: None }
    }

    async fn end(&mut self) {
        if let Some(connection) = self.run.take() {
            connection.end().await;
        }
    }
}

fn person(text: &str, files: &[File], work: &Work) -> Value {
    let mut content = vec![];
    for file in files {
        if file.is_picture() {
            content.push(json!({"type": "image", "mediaType": file.mime, "base64Data": file.base64()}));
        } else if file.is_text() {
            content.push(json!({"type": "text", "text": file.marked_text(200_000)}));
        } else {
            work.chat.add_part(MessagePart::Notice { notice: Notice::NotReadable { name: file.name.clone() } });
        }
    }
    content.push(json!({"type": "text", "text": text}));
    content.into()
}

#[async_trait::async_trait]
impl Backend for Muse {
    fn is_alive(&mut self) -> bool {
        self.run.as_mut().is_none_or(|c| c.pipe.app.is_alive())
    }

    async fn close(&mut self) {
        self.end().await;
    }

    async fn answer(&mut self, input: &Input, work: &mut Work) -> Result<Ending, Problem> {
        let mut text = input.text.clone();
        if self.run.is_none() {
            let server =
                ToolServer::start(work.chat.clone()).await.map_err(|_| Problem::new(ProblemKind::Other, say!("The browser tools could not be started.")))?;
            let opened = async {
                let mut muse = Connection::open(&self.launch, Some(server), None).await?;
                muse.start_session(&self.launch, &input.system, input.ai.model.as_deref()).await?;
                Ok(muse)
            };
            let stop = work.stop.clone();
            let connection = tokio::select! {
                _ = stop.stopped() => return Ok(Ending::Stopped),
                opened = opened => opened.map_err(|p: Problem| self.launch.problem(p))?,
            };
            text = with_history(work, &text, 60_000);
            self.run = Some(connection);
        }
        let connection = self.run.as_mut().expect("just made");
        if let Some(server) = &connection.server {
            server.open(work.stop.clone());
        }
        let result = talk(connection, input, &text, work).await;
        if let Some(server) = &connection.server {
            server.close();
        }
        if work.stop.is_stopped() {
            self.end().await;
            return Ok(Ending::Stopped);
        }
        if result.is_err() {
            self.end().await;
        }
        result.map_err(|p| self.launch.problem(p))
    }
}

/// Things in a session that are not a tool. All others end the answer, also those a later version adds.
const HARMLESS_ITEMS: &[&str] = &["userMessage", "agentMessage", "reasoning", "compaction", "systemNotice", "earlierHistory", "bodyCompletion", "damagedRange"];

async fn talk(muse: &mut Connection, input: &Input, text: &str, work: &mut Work) -> Result<Ending, Problem> {
    let effort = input.ai.effort.as_deref();
    // Our messages it has not taken yet, and the turns that still run.
    let mut asked = HashSet::from([muse.say(person(text, &input.files, work), effort).await?]);
    let mut turns: HashSet<String> = HashSet::new();
    let mut over: HashSet<String> = HashSet::new();
    // Pieces of thinking come in the same way as pieces of an answer. The value says whether any piece came.
    let mut written: HashMap<String, bool> = HashMap::new();
    let stop = work.stop.clone();
    loop {
        let message = tokio::select! {
            _ = stop.stopped() => return Ok(Ending::Stopped),
            Some(more) = work.steer.recv() => {
                asked.insert(muse.say(person(&more.text, &more.files, work), effort).await?);
                // Muse Code never says when the AI reads it.
                work.chat.accepted(&more.id);
                continue;
            }
            message = muse.pipe.read() => message?,
        };
        let params = &message["params"];
        let Some(method) = message["method"].as_str() else {
            if message["id"].as_u64().is_some_and(|id| asked.remove(&id)) {
                let turn = answer(KIND, &message)?["turnId"].as_str().unwrap_or_default().to_owned();
                if !over.contains(&turn) {
                    turns.insert(turn);
                } else if turns.is_empty() && asked.is_empty() {
                    return Ok(Ending::Done);
                }
            }
            continue;
        };
        if params["sessionId"].as_str().is_some_and(|s| s != muse.session) {
            continue;
        }
        let item = &params["item"];
        let id = item["itemId"].as_str().or(params["itemId"].as_str()).unwrap_or_default();
        match method {
            "item/started" | "item/completed" => match item["kind"].as_str().unwrap_or_default() {
                "agentMessage" => {
                    if !written.contains_key(id) {
                        work.chat.new_paragraph();
                        work.chat.status(Status::Writing);
                        written.insert(id.into(), false);
                    }
                    if method == "item/completed" && written.get(id) == Some(&false) {
                        work.chat.write(item["text"].as_str().unwrap_or_default());
                        written.insert(id.into(), true);
                    }
                }
                "reasoning" => work.chat.status(Status::Thinking),
                "toolCall" => {
                    let tool = item["tool"].as_str().unwrap_or("?");
                    if !is_ours(KIND, tool) && !is_slip(KIND, tool) {
                        return Err(unsafe_tool(KIND, tool));
                    }
                }
                "compaction" if method == "item/completed" => work.chat.add_part(MessagePart::Notice { notice: Notice::Shortened }),
                kind if !HARMLESS_ITEMS.contains(&kind) => return Err(unsafe_tool(KIND, kind)),
                _ => {}
            },
            "item/delta" => {
                if let Some(any) = written.get_mut(id) {
                    *any = true;
                    work.chat.write(params["delta"].as_str().unwrap_or_default());
                }
            }
            "approval/requested" => {
                let tool = params["toolName"].as_str().unwrap_or("?");
                if !is_ours(KIND, tool) {
                    return Err(unsafe_tool(KIND, tool));
                }
                // Our own tools ask the person themselves.
                let choices = params["availableChoices"].as_array().into_iter().flatten();
                let once = choices.filter(|c| c["decision"] == "approved" && c["scope"] == "once").map(|c| c["choiceId"].clone()).next();
                let choice = once.ok_or_else(|| too_old(KIND))?;
                let decision = json!({
                    "commandId": super::uuid(), "sessionId": muse.session, "approvalId": params["approvalId"],
                    "requirementId": params["currentRequirementId"], "choiceId": choice,
                });
                muse.pipe.post("approval/decide", decision).await?;
            }
            "userInput/requested" => return Err(unsafe_tool(KIND, params["toolName"].as_str().unwrap_or("?"))),
            "turn/completed" => {
                match params["terminal"].as_str() {
                    Some("failed") => return Err(problem(&params["error"])),
                    Some("cancelled") => return Ok(Ending::Stopped),
                    _ => {}
                }
                let turn = params["turnId"].as_str().unwrap_or_default();
                turns.remove(turn);
                over.insert(turn.into());
                if turns.is_empty() && asked.is_empty() && work.steer.is_empty() {
                    return Ok(Ending::Done);
                }
            }
            _ => {}
        }
    }
}

fn problem(error: &Value) -> Problem {
    let said = error["message"].as_str().unwrap_or_default();
    if error["kind"] == "authRequired" {
        return not_signed_in(KIND);
    }
    if let Some(at) = error["quota"]["resetsAtMs"].as_u64() {
        return Problem { kind: ProblemKind::LimitReached, resets_at: Some(at / 1000), ..pipe::problem(KIND, said) };
    }
    pipe::problem(KIND, said)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_key_in_the_environment_is_only_the_one_chosen_here() {
        let launch = Launch { program: "/nowhere/muse".into(), login: None, key: None, folder: "/tmp".into() };
        assert!(!environment(&launch, false).iter().any(|(k, _)| k == "META_API_KEY"));
        let key = super::super::key::Key { text: "pretend-4711".into(), service: "https://ai.test/v1".into() };
        let launch = Launch { key: Some(key), login: Some("/tmp/home".into()), ..launch };
        let env = environment(&launch, false);
        assert!(env.contains(&("META_API_KEY".into(), "pretend-4711".into())));
        assert_eq!(env.iter().filter(|(k, v)| k.starts_with("XDG_") && v == "/tmp/home").count(), 2);
        assert!(!arguments(None).concat().contains("4711"));
    }

    #[test]
    fn models_and_the_plan_are_read() {
        let list = json!({"models": [
            {"modelId": "muse-pasir", "displayLabel": "Muse Pasir 1", "isDefault": false, "variants": ["low", "high"]},
            {"modelId": "muse-ombak", "displayLabel": "Muse Ombak 2", "isDefault": true, "defaultReasoningEffort": "medium", "variants": "unknown"},
        ]});
        let models = models(&list, None);
        assert_eq!(models.iter().map(|m| (m.name.as_str(), m.is_default, m.efforts.len())).collect::<Vec<_>>(), [("Ombak 2", true, 0), ("Pasir 1", false, 2)]);
        let plan = json!({"tier": "x", "window": {"usedPercent": 100, "resetsAtMs": 5000, "windowDurationMins": 300}, "weekly": {"usedPercent": 40, "resetsAtMs": 9000}});
        let usage = usage(&plan).unwrap();
        assert_eq!(usage.windows.iter().map(|w| (w.name.as_str(), w.resets_at)).collect::<Vec<_>>(), [("5 hours", Some(5)), ("Week", Some(9))]);
        assert!(usage.limit_reached && super::usage(&Value::Null).is_none());
    }

    #[test]
    fn a_used_up_plan_says_when_it_starts_again() {
        let problem = problem(&json!({"kind": "modelError", "message": "Limit", "retryable": false, "quota": {"limitKind": "tierLimit", "resetsAtMs": 7000}}));
        assert_eq!((problem.kind, problem.resets_at), (ProblemKind::LimitReached, Some(7)));
    }
}
