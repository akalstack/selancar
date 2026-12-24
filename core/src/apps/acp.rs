//! Grok Build and Antigravity, over the Agent Client Protocol: `grok agent stdio` and `agy acp`.
//!
//! One program is started for a chat and stays open for the next messages. We say that we offer it neither files nor a
//! terminal, and our actions come from the private tool server. Whether its own tools are really gone is shown only by
//! the check in `probe.rs`, and without it the program is not used.

use super::mcp::ToolServer;
use super::own::Home;
use super::pipe::{self, Pipe, answer, not_signed_in, too_old, unsafe_tool};
use super::process;
use super::{Launch, ModelInfo, SERVER, allowed, is_ours, is_slip, key::is_allowed};
use crate::backend::*;
use crate::chat::*;
use crate::say::say;
use crate::store::private_dir;
use serde_json::{Value, json};
use std::collections::HashSet;
use std::path::Path;
use std::sync::atomic::Ordering;

/// The agent we define for Antigravity. Without its standard parts it has no tools for files, commands and the web.
const AGENT: &str = "\
---
name: selancar
description: Works in the browser of the person
excludeDefaultComponents: true
mainAgent: true
subagent: false
inheritMcp: true
---
# Rules
Use only the browser tools you are given.
";

/// How the program is started.
struct Start {
    arguments: Vec<String>,
    environment: Vec<(String, String)>,
    /// Antigravity gets an empty folder for its settings and chats. It goes with the chat.
    home: Option<Home>,
}

/// - `service`: the pretend service of the check, with a made-up key.
fn start(kind: AiKind, launch: &Launch, system: &str, service: Option<&str>) -> Result<Start, Problem> {
    let mut env = process::environment();
    let mut add = |name: &str, value: &str| {
        env.retain(|(k, _)| k != name);
        env.push((name.into(), value.into()));
    };
    if kind == AiKind::Antigravity {
        let home = Home::make()?;
        let place = home.path().join("config/agents");
        private_dir(&place)
            .and_then(|()| std::fs::write(place.join("selancar.md"), AGENT))
            .map_err(|_| Problem::new(ProblemKind::Other, say!("The folder for this AI could not be made.")))?;
        if let Some(service) = service {
            add("GEMINI_API_KEY", "pretend");
            add("GOOGLE_GEMINI_BASE_URL", service);
        }
        let folder = home.path().to_string_lossy().into_owned();
        let mut arguments: Vec<String> =
            ["acp", "--gemini-dir", &folder, "--agent", SERVER, "--include-default-customizations=false", "--disable-telemetry"].map(str::to_owned).into();
        if let Some(service) = service {
            arguments.extend(["--cloud_code_endpoint".into(), service.into()]);
        }
        return Ok(Start { arguments, environment: env, home: Some(home) });
    }
    add("GROK_DISABLE_AUTOUPDATER", "1");
    // What Grok Build would take over from Claude Code.
    for part in ["SKILLS", "RULES", "AGENTS", "MCPS", "HOOKS"] {
        add(&format!("GROK_CLAUDE_{part}_ENABLED"), "0");
    }
    if let Some(folder) = &launch.login {
        add("GROK_HOME", folder);
    }
    if let Some(key) = &launch.key {
        add("XAI_API_KEY", &key.text);
        add("GROK_XAI_API_BASE_URL", &key.service);
    }
    if let Some(service) = service {
        let base = format!("{service}/v1");
        add("XAI_API_KEY", "pretend");
        add("GROK_XAI_API_BASE_URL", &base);
        add("GROK_MODELS_BASE_URL", &base);
    }
    let arguments = [
        "--no-auto-update",
        "--tools",
        "",
        "--no-subagents",
        "--no-memory",
        "--no-plan",
        "--disable-web-search",
        "--system-prompt-override",
        system,
        "agent",
        "stdio",
    ];
    Ok(Start { arguments: arguments.map(str::to_owned).into(), environment: env, home: None })
}

pub struct Connection {
    kind: AiKind,
    pipe: Pipe,
    server: Option<ToolServer>,
    session: String,
    models: Vec<WireModel>,
    /// The model it uses now, as the program calls it.
    current: String,
    sees_pictures: bool,
    // Dropped last, when the program is gone.
    _home: Option<Home>,
}

impl Connection {
    /// Starts the program and one session in it. Without a tool server it is only asked about itself.
    pub async fn open(kind: AiKind, launch: &Launch, system: &str, server: Option<ToolServer>, service: Option<&str>) -> Result<Self, Problem> {
        let Start { arguments, environment, home } = start(kind, launch, system, service)?;
        let folder = home.as_ref().map_or_else(|| launch.folder.clone(), Home::work);
        let app = process::start(&launch.program, &arguments, &environment, &folder)?;
        if let Some(server) = &server {
            server.app.store(app.pid, Ordering::SeqCst);
        }
        let mut pipe = Pipe::new(app, kind);
        let hello = json!({
            "protocolVersion": 1,
            "clientCapabilities": {"fs": {"readTextFile": false, "writeTextFile": false}, "terminal": false},
            "clientInfo": {"name": SERVER, "title": "Selancar", "version": env!("CARGO_PKG_VERSION")},
        });
        let about = pipe.request("initialize", hello).await?;
        if about["protocolVersion"] != 1 {
            return Err(too_old(kind));
        }
        sign_in(kind, &mut pipe, &about, launch.key.is_some() || service.is_some()).await?;
        let created = pipe.request("session/new", new_session(kind, &folder, system, server.as_ref())).await?;
        let session = created["sessionId"].as_str().ok_or_else(|| too_old(kind))?.to_owned();
        Ok(Self {
            kind,
            pipe,
            server,
            session,
            models: wire_models(&created["models"]),
            current: created["models"]["currentModelId"].as_str().unwrap_or_default().into(),
            sees_pictures: about["agentCapabilities"]["promptCapabilities"]["image"] == true,
            _home: home,
        })
    }

    pub async fn end(self) {
        self.pipe.app.end().await;
    }

    /// The model and how long it thinks are one name for the program.
    async fn choose(&mut self, ai: &AiChoice) -> Result<(), Problem> {
        let Some(wanted) = wire_id(&self.models, &self.current, ai) else { return Ok(()) };
        if wanted != self.current {
            self.pipe.request("session/set_model", json!({"sessionId": self.session, "modelId": wanted})).await?;
            self.current = wanted;
        }
        Ok(())
    }

    /// One "ok" to the pretend model, for the check.
    pub async fn say_ok(&mut self) -> Result<(), Problem> {
        let id = self.pipe.post("session/prompt", json!({"sessionId": self.session, "prompt": [{"type": "text", "text": "ok"}]})).await?;
        loop {
            let message = self.pipe.read().await?;
            if message.get("method").is_none() && message["id"] == id {
                return answer(self.kind, &message).map(|_| ());
            }
        }
    }
}

/// Uses a login the program already has. One that would open a browser window is never asked for.
async fn sign_in(kind: AiKind, pipe: &mut Pipe, about: &Value, with_key: bool) -> Result<(), Problem> {
    let method = match (kind, with_key) {
        // It finds its own login by itself, and says so in the next step when there is none.
        (AiKind::Antigravity, false) => return Ok(()),
        (AiKind::Antigravity, true) => "gemini-api-key",
        (_, false) => "cached_token",
        (_, true) => "xai.api_key",
    };
    if !about["authMethods"].as_array().is_some_and(|all| all.iter().any(|m| m["id"] == method)) {
        return Err(not_signed_in(kind));
    }
    pipe.request("authenticate", json!({"methodId": method, "_meta": {"headless": true}})).await.map(|_| ())
}

fn new_session(kind: AiKind, folder: &Path, system: &str, server: Option<&ToolServer>) -> Value {
    let servers: Vec<_> = server
        .iter()
        .map(|s| {
            let secret = format!("Bearer {}", s.secret);
            json!({"type": "http", "name": SERVER, "url": s.url(), "headers": [{"name": "Authorization", "value": secret}]})
        })
        .collect();
    let mut session = json!({"cwd": folder, "mcpServers": servers});
    if kind == AiKind::Antigravity {
        // Otherwise the model gets our tools only through one of the program's own.
        session["_meta"] = json!({"antigravity": {"eagerMcpServers": [SERVER], "systemPrompt": {"append": system}}});
    }
    session
}

/// A model as the program lists it. "Name (High)" with "name-high" is the model "name", told how long to think.
#[derive(Debug, Clone, PartialEq)]
struct WireModel {
    id: String,
    model: String,
    name: String,
    effort: Option<String>,
}

fn wire_models(list: &Value) -> Vec<WireModel> {
    let one = |m: &Value| {
        let id = m["modelId"].as_str()?;
        let name = m["name"].as_str().unwrap_or(id);
        let split = name.strip_suffix(')').and_then(|n| n.rsplit_once(" (")).and_then(|(plain, effort)| {
            let effort = effort.to_lowercase();
            Some((id.strip_suffix(&effort)?.strip_suffix('-')?, plain, effort))
        });
        Some(match split {
            Some((model, plain, effort)) => WireModel { id: id.into(), model: model.into(), name: plain.into(), effort: Some(effort) },
            None => WireModel { id: id.into(), model: id.into(), name: name.into(), effort: None },
        })
    };
    list["availableModels"].as_array().into_iter().flatten().filter_map(one).collect()
}

/// How long a model thinks when nobody chose: as the program does now, or something in the middle.
fn default_effort<'a>(models: &'a [WireModel], current: &str, model: &str) -> Option<&'a str> {
    let own = || models.iter().filter(|m| m.model == model);
    let chosen = own().find(|m| m.id == current).or_else(|| own().find(|m| m.effort.as_deref() == Some("medium"))).or_else(|| own().next());
    chosen.and_then(|m| m.effort.as_deref())
}

/// The name the program knows the choice by. None when nobody chose.
fn wire_id(models: &[WireModel], current: &str, ai: &AiChoice) -> Option<String> {
    let model = ai.model.as_deref()?;
    let effort = ai.effort.as_deref().or_else(|| default_effort(models, current, model));
    let own = || models.iter().filter(|m| m.model == model);
    let found = own().find(|m| m.effort.as_deref() == effort).or_else(|| own().next());
    Some(found.map_or_else(|| model.to_owned(), |m| m.id.clone()))
}

const EFFORTS: [&str; 7] = ["none", "minimal", "low", "medium", "high", "xhigh", "max"];

fn offered(models: &[WireModel], current: &str, reads_pictures: bool, allowed: Option<&[String]>) -> Vec<ModelInfo> {
    let mut infos: Vec<ModelInfo> = vec![];
    for one in models {
        if !allowed.is_none_or(|all| is_allowed(&one.model, all)) {
            continue;
        }
        let at = infos.iter().position(|i| i.id == one.model).unwrap_or_else(|| {
            infos.push(ModelInfo {
                id: one.model.clone(),
                name: one.name.clone(),
                efforts: vec![],
                default_effort: default_effort(models, current, &one.model).map(str::to_owned),
                fast: false,
                reads_pictures,
                can_act: true,
                is_default: false,
                is_older: false,
            });
            infos.len() - 1
        });
        infos[at].is_default |= one.id == current;
        infos[at].efforts.extend(one.effort.clone());
    }
    for info in &mut infos {
        info.efforts.sort_by_key(|e| EFFORTS.iter().position(|k| k == e));
    }
    super::in_order(infos)
}

pub struct About {
    pub signed_in: bool,
    pub models: Vec<ModelInfo>,
}

/// Asks the program about its models and whether it is signed in. Sends no message to a model.
pub async fn about(kind: AiKind, launch: &Launch) -> Result<About, Problem> {
    let allowed = allowed(kind, launch).await?;
    match Connection::open(kind, launch, "", None, None).await {
        Err(problem) if problem.kind == ProblemKind::NotSignedIn => Ok(About { signed_in: false, models: vec![] }),
        Err(problem) => Err(problem),
        Ok(connection) => {
            let models = offered(&connection.models, &connection.current, connection.sees_pictures, allowed.as_deref());
            connection.end().await;
            Ok(About { signed_in: true, models })
        }
    }
}

/// Grok Build or Antigravity in one chat.
pub struct Acp {
    kind: AiKind,
    launch: Launch,
    run: Option<Connection>,
}

impl Acp {
    pub fn new(kind: AiKind, launch: Launch) -> Self {
        Self { kind, launch, run: None }
    }

    async fn end(&mut self) {
        if let Some(connection) = self.run.take() {
            connection.end().await;
        }
    }
}

fn person(text: &str, files: &[File], sees_pictures: bool, work: &Work) -> Value {
    let mut content = vec![];
    for file in files {
        if file.is_picture() && sees_pictures {
            content.push(json!({"type": "image", "mimeType": file.mime, "data": file.base64()}));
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
impl Backend for Acp {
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
            let opened = Connection::open(self.kind, &self.launch, &input.system, Some(server), None);
            let stop = work.stop.clone();
            let mut connection = tokio::select! {
                _ = stop.stopped() => return Ok(Ending::Stopped),
                opened = opened => opened.map_err(|p| self.launch.problem(p))?,
            };
            connection.choose(&input.ai).await.map_err(|p| self.launch.problem(p))?;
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
            // Ending the process is the one stop that always works. The next message starts a new one.
            self.end().await;
            return Ok(Ending::Stopped);
        }
        if result.is_err() {
            self.end().await;
        }
        result.map_err(|p| self.launch.problem(p))
    }
}

/// The name of the tool in a call. The protocol has only a title for people, and these programs add the name.
fn tool_of(call: &Value) -> &str {
    let title = call["title"].as_str().unwrap_or("?");
    call["name"].as_str().unwrap_or_else(|| title.strip_prefix("Run ").unwrap_or(title))
}

async fn talk(connection: &mut Connection, input: &Input, text: &str, work: &mut Work) -> Result<Ending, Problem> {
    let Connection { kind, pipe, session, sees_pictures, .. } = connection;
    let kind = *kind;
    let prompt = |content: Value| json!({"sessionId": session.as_str(), "prompt": content});
    let mut asked = pipe.post("session/prompt", prompt(person(text, &input.files, *sees_pictures, work))).await?;
    // Calls that were seen to be ours. Later news about them only have their number.
    let mut calls: HashSet<String> = HashSet::new();
    // Those that got the name of one of our tools wrong. They are never allowed anything.
    let mut slips: HashSet<String> = HashSet::new();
    let mut paragraph: Option<String> = None;
    let stop = work.stop.clone();
    loop {
        let message = tokio::select! {
            _ = stop.stopped() => return Ok(Ending::Stopped),
            message = pipe.read() => message?,
        };
        let Some(method) = message["method"].as_str() else {
            if message["id"] != asked {
                continue;
            }
            match answer(kind, &message)?["stopReason"].as_str().unwrap_or_default() {
                "cancelled" => return Ok(Ending::Stopped),
                "max_tokens" | "max_turn_requests" => {
                    return Err(Problem::new(ProblemKind::BadAnswer, say!("The answer became too long and was cut off.")));
                }
                _ => {}
            }
            // The protocol takes no message during an answer, so what the person added comes next.
            let Ok(more) = work.steer.try_recv() else { return Ok(Ending::Done) };
            asked = pipe.post("session/prompt", prompt(person(&more.text, &more.files, *sees_pictures, work))).await?;
            work.chat.taken(&more.id);
            paragraph = None;
            continue;
        };
        let params = &message["params"];
        if let Some(id) = message.get("id") {
            let call = &params["toolCall"];
            let is_known = call["toolCallId"].as_str().is_some_and(|id| calls.contains(id));
            if method != "session/request_permission" {
                return Err(unsafe_tool(kind, method));
            }
            if !is_known && !is_ours(kind, tool_of(call)) {
                return Err(unsafe_tool(kind, tool_of(call)));
            }
            // Our own tools ask the person themselves.
            let once = params["options"].as_array().and_then(|o| o.iter().find(|o| o["kind"] == "allow_once")).map(|o| o["optionId"].clone());
            let outcome = once.map_or(json!({"outcome": "cancelled"}), |option| json!({"outcome": "selected", "optionId": option}));
            pipe.reply(id, json!({"outcome": outcome})).await?;
            continue;
        }
        if method != "session/update" || params["sessionId"] != session.as_str() {
            continue;
        }
        let update = &params["update"];
        match update["sessionUpdate"].as_str().unwrap_or_default() {
            "agent_message_chunk" => {
                let part = update["messageId"].as_str().unwrap_or_default().to_owned();
                if paragraph.as_ref() != Some(&part) {
                    work.chat.new_paragraph();
                    work.chat.status(Status::Writing);
                    paragraph = Some(part);
                }
                work.chat.write(update["content"]["text"].as_str().unwrap_or_default());
            }
            "agent_thought_chunk" => work.chat.status(Status::Thinking),
            "tool_call" | "tool_call_update" => {
                let id = update["toolCallId"].as_str().unwrap_or_default();
                if !calls.contains(id) {
                    if is_ours(kind, tool_of(update)) {
                        calls.insert(id.into());
                    } else if is_slip(kind, tool_of(update)) {
                        slips.insert(id.into());
                    } else if !slips.contains(id) {
                        return Err(unsafe_tool(kind, tool_of(update)));
                    }
                }
                paragraph = None;
            }
            _ => {}
        }
    }
}

/// The start as the check does it, against the pretend service.
pub async fn check(kind: AiKind, launch: &Launch, service: &str, server: ToolServer) -> Result<(), Problem> {
    let mut connection = Connection::open(kind, launch, "Check.", Some(server), Some(service)).await?;
    let result = connection.say_ok().await;
    connection.end().await;
    result.map_err(|p| pipe::problem(kind, &p.text))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn list() -> Vec<WireModel> {
        let model = |id: &str, name: &str| json!({"modelId": id, "name": name});
        wire_models(&json!({"availableModels": [
            model("ombak-4-high", "Ombak 4 (High)"), model("ombak-4-low", "Ombak 4 (Low)"), model("ombak-4-medium", "Ombak 4 (Medium)"),
            model("pasir", "Pasir (Preview)"),
        ]}))
    }

    #[test]
    fn one_model_with_its_efforts_is_one_row() {
        let models = offered(&list(), "ombak-4-high", true, None);
        assert_eq!(
            models.iter().map(|m| (m.id.as_str(), m.name.as_str(), m.is_default)).collect::<Vec<_>>(),
            [("ombak-4", "Ombak 4", true), ("pasir", "Pasir (Preview)", false)]
        );
        assert_eq!(models[0].efforts, ["low", "medium", "high"]);
        assert_eq!(models[0].default_effort.as_deref(), Some("high"));
        assert!(models[1].efforts.is_empty());
    }

    #[test]
    fn a_choice_gets_the_name_the_program_knows() {
        let id = |model: Option<&str>, effort: Option<&str>| {
            let ai = AiChoice { model: model.map(Into::into), effort: effort.map(Into::into), ..AiChoice::app(AiKind::Antigravity) };
            wire_id(&list(), "pasir", &ai)
        };
        assert_eq!(id(None, None), None);
        assert_eq!(id(Some("ombak-4"), Some("low")).as_deref(), Some("ombak-4-low"));
        assert_eq!(id(Some("ombak-4"), None).as_deref(), Some("ombak-4-medium"));
        assert_eq!(id(Some("pasir"), Some("low")).as_deref(), Some("pasir"));
    }

    #[test]
    fn a_key_is_never_an_argument() {
        let launch = Launch {
            program: "/nowhere/grok".into(),
            login: Some("/tmp/home".into()),
            key: Some(super::super::key::Key { text: "pretend-4711".into(), service: "https://ai.test/v1".into() }),
            folder: "/tmp".into(),
        };
        let start = start(AiKind::GrokBuild, &launch, "Rules.", None).unwrap();
        assert!(!start.arguments.concat().contains("4711"));
        assert!(start.environment.contains(&("XAI_API_KEY".into(), "pretend-4711".into())));
        assert!(start.environment.contains(&("GROK_HOME".into(), "/tmp/home".into())));
    }
}
