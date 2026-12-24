//! Antigravity, over the Agent Client Protocol: `agy acp`.
//!
//! One program is started for a chat and stays open for the next messages. We say that we offer it neither files nor a
//! terminal, and our actions come from the private tool server. Whether its own tools are really gone is shown only by
//! the check in `probe.rs`, and without it the program is not used.

use super::mcp::ToolServer;
use super::own::Home;
use super::pipe::{Pipe, answer, not_signed_in, too_old, unsafe_tool};
use super::process;
use super::{Launch, ModelInfo, SERVER, is_ours, is_slip};
use crate::backend::*;
use crate::chat::*;
use crate::pictures;
use crate::say::say;
use crate::store::private_dir;
use serde_json::{Value, json};
use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::sync::atomic::Ordering;

const KIND: AiKind = AiKind::Antigravity;

/// Tools of its own that stay whatever is set. The owner allowed exactly these, for Antigravity alone, because
/// `antigravity_proof.rs` shows for each version that they reach nothing.
pub(super) const HARMLESS: [&str; 3] = ["manage_task", "list_resources", "read_resource"];

/// The agent we define. Without its standard parts it has no tools for files, commands and the web.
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

/// The agent for a picture. Its own picture tool, the three small ones, and nothing of ours.
const PAINTER: &str = "\
---
name: selancar
description: Makes one picture
excludeDefaultComponents: true
mainAgent: true
subagent: false
inheritMcp: false
tools:
  - generate_image
---
";

pub(super) const PICTURE_TOOL: &str = "generate_image";

/// What the program is started for.
#[derive(Clone, Copy, PartialEq)]
pub(super) enum Purpose {
    Chat,
    /// Its picture tool sends any picture of the computer whose path it is given, without asking. So here the system
    /// itself keeps the files of the person away from the program.
    Picture,
}

/// Reads and writes nothing of the person but the Keychain, which only gives the program its own sign-in.
fn walls(program: &Path, home: &Path) -> String {
    let quoted = |p: &Path| json!(p.to_string_lossy()).to_string();
    let keys = std::env::var("HOME").map(|h| format!(" (subpath {})", quoted(&Path::new(&h).join("Library/Keychains")))).unwrap_or_default();
    let all = "(subpath \"/Users\") (subpath \"/Volumes\") (subpath \"/private/var/folders\") (subpath \"/private/tmp\")";
    let (own, program) = (quoted(home), quoted(program));
    format!(
        "(version 1)(allow default)(deny file-read-data {all})(deny file-write* {all})\
        (allow file-read-data (subpath {own}) (literal {program}){keys})(allow file-write* (subpath {own}){keys})"
    )
}

/// How the program is started.
struct Start {
    program: PathBuf,
    arguments: Vec<String>,
    environment: Vec<(String, String)>,
    /// An empty folder for its settings and chats. It goes with the chat.
    home: Home,
}

/// Its login lies in the Keychain, where the program keeps it itself. Without this it does not look there.
const WITH_GOOGLE: &str = r#"{"auth":{"type":"oauth-personal"}}"#;

/// - `service`: the pretend service of the check, with a made-up key.
fn start(launch: &Launch, purpose: Purpose, service: Option<&str>) -> Result<Start, Problem> {
    let mut environment = process::environment();
    let home = Home::make()?;
    let place = home.path().join("config/agents");
    private_dir(&place)
        .and_then(|()| std::fs::write(place.join("selancar.md"), if purpose == Purpose::Chat { AGENT } else { PAINTER }))
        .map_err(|_| Problem::new(ProblemKind::Other, say!("The folder for this AI could not be made.")))?;
    if service.is_none() {
        let own = home.path().join("antigravity-cli");
        private_dir(&own)
            .and_then(|()| std::fs::write(own.join("settings.json"), WITH_GOOGLE))
            .map_err(|_| Problem::new(ProblemKind::Other, say!("The folder for this AI could not be made.")))?;
    }
    // One that works is never replaced under a chat.
    environment.push(("AGY_CLI_DISABLE_AUTO_UPDATE".into(), "1".into()));
    let folder = home.path().to_string_lossy().into_owned();
    let mut arguments: Vec<String> =
        ["acp", "--gemini-dir", &folder, "--agent", SERVER, "--include-default-customizations=false", "--disable-telemetry"].map(str::to_owned).into();
    if let Some(service) = service {
        environment.extend([("GEMINI_API_KEY".into(), "pretend".into()), ("GOOGLE_GEMINI_BASE_URL".into(), service.into())]);
        arguments.extend(["--cloud_code_endpoint".into(), service.into()]);
    }
    let mut program = launch.program.clone();
    if purpose == Purpose::Picture {
        let real = |p: &Path| std::fs::canonicalize(p).map_err(|_| Problem::new(ProblemKind::NotInstalled, say!("Antigravity is not installed.")));
        let app = real(&launch.program)?;
        let walls = walls(&app, &real(home.path())?);
        arguments.splice(0..0, ["-p".to_owned(), walls, app.to_string_lossy().into_owned()]);
        program = "/usr/bin/sandbox-exec".into();
    }
    Ok(Start { program, arguments, environment, home })
}

pub struct Connection {
    pipe: Pipe,
    server: Option<ToolServer>,
    session: String,
    models: Vec<WireModel>,
    /// The model it uses now, as the program calls it.
    current: String,
    sees_pictures: bool,
    // Dropped last, when the program is gone.
    pub(super) home: Home,
}

impl Connection {
    /// Starts the program and one session in it. Without a tool server it is only asked about itself.
    pub(super) async fn open(launch: &Launch, purpose: Purpose, system: &str, server: Option<ToolServer>, service: Option<&str>) -> Result<Self, Problem> {
        let Start { program, arguments, environment, home } = start(launch, purpose, service)?;
        let folder = home.work();
        let app = process::start(&program, &arguments, &environment, &folder)?;
        if let Some(server) = &server {
            server.app.store(app.pid, Ordering::SeqCst);
        }
        let mut pipe = Pipe::new(app, KIND);
        let hello = json!({
            "protocolVersion": 1,
            "clientCapabilities": {"fs": {"readTextFile": false, "writeTextFile": false}, "terminal": false},
            "clientInfo": {"name": SERVER, "title": "Selancar", "version": env!("CARGO_PKG_VERSION")},
        });
        let about = pipe.request("initialize", hello).await?;
        if about["protocolVersion"] != 1 {
            return Err(too_old(KIND));
        }
        if service.is_some() {
            use_pretend_key(&mut pipe, &about).await?;
        }
        let created = pipe.request("session/new", new_session(&folder, system, server.as_ref())).await?;
        let session = created["sessionId"].as_str().ok_or_else(|| too_old(KIND))?.to_owned();
        Ok(Self {
            pipe,
            server,
            session,
            models: wire_models(&created["models"]),
            current: created["models"]["currentModelId"].as_str().unwrap_or_default().into(),
            sees_pictures: about["agentCapabilities"]["promptCapabilities"]["image"] == true,
            home,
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
                return answer(KIND, &message).map(|_| ());
            }
        }
    }
}

/// In a chat it finds its own login by itself, and says so when there is none. The check has a made-up key.
async fn use_pretend_key(pipe: &mut Pipe, about: &Value) -> Result<(), Problem> {
    let method = "gemini-api-key";
    if !about["authMethods"].as_array().is_some_and(|all| all.iter().any(|m| m["id"] == method)) {
        return Err(not_signed_in(KIND));
    }
    pipe.request("authenticate", json!({"methodId": method, "_meta": {"headless": true}})).await.map(|_| ())
}

fn new_session(folder: &Path, system: &str, server: Option<&ToolServer>) -> Value {
    let servers: Vec<_> = server
        .iter()
        .map(|s| {
            let secret = format!("Bearer {}", s.secret);
            json!({"type": "http", "name": SERVER, "url": s.url(), "headers": [{"name": "Authorization", "value": secret}]})
        })
        .collect();
    // Without `eagerMcpServers` the model gets our tools only through one of the program's own.
    let more = json!({"antigravity": {"eagerMcpServers": [SERVER], "systemPrompt": {"append": system}}});
    json!({"cwd": folder, "mcpServers": servers, "_meta": more})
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

fn offered(models: &[WireModel], current: &str, reads_pictures: bool) -> Vec<ModelInfo> {
    let mut infos: Vec<ModelInfo> = vec![];
    for one in models {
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
pub async fn about(launch: &Launch) -> Result<About, Problem> {
    match Connection::open(launch, Purpose::Chat, "", None, None).await {
        Err(problem) if problem.kind == ProblemKind::NotSignedIn => Ok(About { signed_in: false, models: vec![] }),
        Err(problem) => Err(problem),
        Ok(connection) => {
            let models = offered(&connection.models, &connection.current, connection.sees_pictures);
            connection.end().await;
            Ok(About { signed_in: true, models })
        }
    }
}

/// One picture, outside of any chat.
pub async fn make_picture(launch: &Launch, cache: &Path, wish: &str) -> Result<Vec<u8>, Problem> {
    super::antigravity_proof::prove_pictures(launch, cache).await?;
    let work = async {
        let mut connection = Connection::open(launch, Purpose::Picture, pictures::RULES, None, None).await?;
        let result = connection.draw(wish).await;
        connection.end().await;
        result
    };
    let late = || Problem::new(ProblemKind::AppEnded, say!("Antigravity did not answer in time."));
    tokio::time::timeout(pictures::LONGEST, work).await.unwrap_or_else(|_| Err(late())).map_err(|p| launch.problem(p))
}

impl Connection {
    pub(super) async fn draw(&mut self, wish: &str) -> Result<Vec<u8>, Problem> {
        let prompt = json!({"sessionId": self.session, "prompt": [{"type": "text", "text": wish}]});
        let asked = self.pipe.post("session/prompt", prompt).await?;
        let mut calls: HashSet<String> = HashSet::new();
        loop {
            let message = self.pipe.read().await?;
            let Some(method) = message["method"].as_str() else {
                if message["id"] != asked {
                    continue;
                }
                answer(KIND, &message)?;
                return made(&self.home.path().join("antigravity-cli/brain"), 3).map_or_else(|| Err(pictures::none()), pictures::check);
            };
            let params = &message["params"];
            let call = if message.get("id").is_some() { &params["toolCall"] } else { &params["update"] };
            let id = call["toolCallId"].as_str().unwrap_or_default().to_owned();
            let is_fine = [PICTURE_TOOL].iter().chain(&HARMLESS).any(|t| *t == tool_of(call)) || calls.contains(&id);
            if let Some(id) = message.get("id") {
                if method != "session/request_permission" || !is_fine {
                    return Err(unsafe_tool(KIND, if method == "session/request_permission" { tool_of(call) } else { method }));
                }
                let once = params["options"].as_array().and_then(|o| o.iter().find(|o| o["kind"] == "allow_once")).map(|o| o["optionId"].clone());
                let outcome = once.map_or(json!({"outcome": "cancelled"}), |option| json!({"outcome": "selected", "optionId": option}));
                self.pipe.reply(id, json!({"outcome": outcome})).await?;
            } else if matches!(call["sessionUpdate"].as_str(), Some("tool_call" | "tool_call_update")) {
                if !is_fine {
                    return Err(unsafe_tool(KIND, tool_of(call)));
                }
                calls.insert(id);
            }
        }
    }
}

/// The newest picture in the folder where the program puts them.
fn made(folder: &Path, depth: usize) -> Option<Vec<u8>> {
    fn look(folder: &Path, depth: usize, found: &mut Vec<(std::time::SystemTime, PathBuf)>) {
        for entry in std::fs::read_dir(folder).into_iter().flatten().flatten() {
            let (path, Ok(meta)) = (entry.path(), std::fs::symlink_metadata(entry.path())) else { continue };
            let is_picture = path.extension().and_then(|e| e.to_str()).is_some_and(|e| ["png", "jpg", "jpeg", "webp"].contains(&e));
            if meta.is_dir() && depth > 0 {
                look(&path, depth - 1, found);
            } else if meta.is_file() && is_picture {
                found.push((meta.modified().unwrap_or(std::time::UNIX_EPOCH), path));
            }
        }
    }
    let mut found = vec![];
    look(folder, depth, &mut found);
    found.sort();
    std::fs::read(found.pop()?.1).ok()
}

/// Antigravity in one chat.
pub struct Acp {
    launch: Launch,
    run: Option<Connection>,
}

impl Acp {
    pub fn new(launch: Launch) -> Self {
        Self { launch, run: None }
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
            let opened = Connection::open(&self.launch, Purpose::Chat, &input.system, Some(server), None);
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
    let Connection { pipe, session, sees_pictures, .. } = connection;
    let prompt = |content: Value| json!({"sessionId": session.as_str(), "prompt": content});
    let mut asked = pipe.post("session/prompt", prompt(person(text, &input.files, *sees_pictures, work))).await?;
    // Calls that were seen to be ours. Later news about them only have their number.
    let mut calls: HashSet<String> = HashSet::new();
    // Those that got the name of one of our tools wrong, or are one of the three. They are never allowed anything.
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
            match answer(KIND, &message)?["stopReason"].as_str().unwrap_or_default() {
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
                return Err(unsafe_tool(KIND, method));
            }
            if HARMLESS.contains(&tool_of(call)) {
                pipe.reply(id, json!({"outcome": {"outcome": "cancelled"}})).await?;
                continue;
            }
            if !is_known && !is_ours(KIND, tool_of(call)) {
                return Err(unsafe_tool(KIND, tool_of(call)));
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
                    if is_ours(KIND, tool_of(update)) {
                        calls.insert(id.into());
                    } else if is_slip(KIND, tool_of(update)) || HARMLESS.contains(&tool_of(update)) {
                        slips.insert(id.into());
                    } else if !slips.contains(id) {
                        return Err(unsafe_tool(KIND, tool_of(update)));
                    }
                }
                paragraph = None;
            }
            _ => {}
        }
    }
}

/// The page of Google that the program names for a sign-in.
fn is_page_of_google(line: &str) -> bool {
    reqwest::Url::parse(line).is_ok_and(|url| url.scheme() == "https" && url.host_str() == Some("accounts.google.com") && url.path().starts_with("/o/oauth2/"))
}

/// What the person copies from Google's page: the code, or the address of that page.
pub fn is_code(text: &str) -> bool {
    let is_plain = |c: char| c.is_ascii_alphanumeric() || "-._~/".contains(c);
    let is_address = text.starts_with("https://antigravity.google/oauth-callback?") && !text.contains(|c: char| c.is_whitespace() || c.is_control());
    !text.is_empty() && text.len() < 4096 && (text.chars().all(is_plain) || is_address)
}

/// The program's own sign-in. It names a page of Google, which `show` opens, and waits for the code from there. It keeps
/// the login itself, and Selancar neither reads nor copies it.
pub async fn sign_in(launch: &Launch, show: impl Fn(String), code: tokio::sync::oneshot::Receiver<String>) -> Result<(), Problem> {
    let name = super::display_name(KIND);
    let failed = || Problem::new(ProblemKind::NotSignedIn, say!("The sign-in to {name} did not work. Try again.", name));
    let home = Home::make()?;
    let mut environment = process::environment();
    // It would open the page in another browser too. Without programs around it, it only says where it is.
    environment.retain(|(k, _)| k != "PATH");
    environment.extend([("PATH".into(), home.work().display().to_string()), ("AGY_CLI_DISABLE_AUTO_UPDATE".into(), "1".into())]);
    let arguments = ["acp", "--login", "--gemini-dir", &home.path().to_string_lossy()].map(str::to_owned);
    let mut app = process::start(&launch.program, &arguments, &environment, &home.work())?;
    let work = async {
        loop {
            let line = app.line().await?;
            if is_page_of_google(line.trim()) {
                show(line.trim().to_owned());
                break;
            }
        }
        let code = code.await.map_err(|_| failed())?;
        app.write_line(&code).await?;
        if app.finished().await { Ok(()) } else { Err(failed()) }
    };
    tokio::time::timeout(super::SIGN_IN_LASTS, work)
        .await
        .unwrap_or_else(|_| Err(Problem::new(ProblemKind::NotSignedIn, say!("The sign-in to {name} took too long. Try again.", name))))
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
        let models = offered(&list(), "ombak-4-high", true);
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
    fn only_a_code_from_google_goes_to_the_program() {
        assert!(is_code("4/0AbC-d_e") && is_code("https://antigravity.google/oauth-callback?state=x&code=4%2F0A"));
        for other in ["", "two words", "4/0A\n4/0B", "https://evil.test/?code=1", "https://antigravity.google/oauth-callback?a\nb"] {
            assert!(!is_code(other), "{other}");
        }
        assert!(is_page_of_google("https://accounts.google.com/o/oauth2/auth?x=1"));
        for other in ["https://accounts.google.com.evil.test/o/oauth2/auth", "http://accounts.google.com/o/oauth2/auth", "https://accounts.google.com/other"] {
            assert!(!is_page_of_google(other), "{other}");
        }
    }
}
