//! OpenCode 2, through its own local server (`opencode serve`).
//!
//! Rules in its configuration are not enough: a person's own rules for an agent win over them. Rules given
//! to the session come last and cannot be overruled, so both are set and the check in `probe.rs` runs with
//! the person's real configuration.

use super::mcp::ToolServer;
use super::own::{self, Home, OwnModel};
use super::process::{self, Running};
use super::{Launch, ModelInfo, SERVER, is_slip};
use crate::backend::*;
use crate::chat::*;
use crate::say::say;
use crate::store::Leftover;
use crate::tools;
use serde_json::{Value, json};
use std::collections::VecDeque;
use std::path::Path;
use std::sync::atomic::Ordering;
use std::time::Duration;

pub const AGENT: &str = crate::old_name::FOR_AIS;

/// Deny everything, then allow our tools. The last rule that fits decides.
pub fn rules() -> Value {
    json!([{"action": "*", "resource": "*", "effect": "deny"}, {"action": format!("{SERVER}_*"), "resource": "*", "effect": "allow"}])
}

pub fn is_ours(tool: &str) -> bool {
    tool.starts_with(&format!("{SERVER}_"))
}

/// Added to the person's own configuration through the environment. Nothing is written to their files.
pub fn configuration(tools: Option<(&str, &str)>, system: &str) -> Value {
    let mut config = json!({
        "permissions": rules(),
        "agents": {AGENT: {"description": "Nua", "mode": "primary", "system": system, "permissions": rules()}},
        "default_agent": AGENT,
        "share": "disabled",
        "update": false,
        "snapshots": false,
    });
    if let Some((url, secret)) = tools {
        config["mcp"] = json!({"servers": {SERVER: {"type": "remote", "url": url, "headers": {"Authorization": format!("Bearer {secret}")}, "oauth": false, "codemode": false,
            "timeout": {"execution": 86_400_000}}}});
    }
    config
}

/// Providers that run another AI app inside OpenCode. They are left out until they were checked as well.
fn is_nested(provider: &str) -> bool {
    provider.contains("claude-agent") || provider.contains("codex-agent")
}

pub struct Connection {
    app: Running,
    base: String,
    secret: String,
    http: reqwest::Client,
    folder: String,
}

impl Connection {
    pub async fn open(program: &Path, configuration: &Value, login: Option<&str>, folder: &Path, started: impl FnOnce(u32)) -> Result<Self, Problem> {
        let mut env = process::environment();
        if let Some(login) = login {
            env.retain(|(k, _)| k != "XDG_DATA_HOME");
            env.push(("XDG_DATA_HOME".into(), login.into()));
        }
        Self::open_in(env, program, configuration, folder, started).await
    }

    /// The same in an empty home, for a model of ours.
    pub async fn open_own(own: &OwnModel, home: &Home, configuration: &Value, started: impl FnOnce(u32)) -> Result<Self, Problem> {
        Self::open_in(own.environment(home.path()), &own.program, configuration, &home.work(), started).await
    }

    async fn open_in(mut env: Vec<(String, String)>, program: &Path, configuration: &Value, folder: &Path, started: impl FnOnce(u32)) -> Result<Self, Problem> {
        let secret = crate::random_id(32);
        env.push(("OPENCODE_SERVER_PASSWORD".into(), secret.clone()));
        env.push(("OPENCODE_CONFIG_CONTENT".into(), configuration.to_string()));
        let args = ["serve", "--hostname", "127.0.0.1", "--port", "0"].map(str::to_owned);
        let mut app = process::start(program, &args, &env, folder)?;
        started(app.pid);
        let address = async {
            loop {
                let line = app.line().await?;
                if let Some(at) = line.find("http://127.0.0.1:") {
                    return Ok::<_, Problem>(line[at..].split_whitespace().next().unwrap_or_default().trim_end_matches('/').to_owned());
                }
            }
        };
        // It says at once when it ends. This is only for one that hangs: on a busy Mac a good start took over 20 seconds.
        let base = tokio::time::timeout(Duration::from_secs(90), address)
            .await
            .map_err(|_| Problem::new(ProblemKind::AppEnded, say!("OpenCode did not start in time.")))??;
        let http = reqwest::Client::builder()
            .no_proxy()
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .map_err(|_| Problem::new(ProblemKind::Other, say!("The network could not be started.")))?;
        Ok(Self { app, base, secret, http, folder: folder.to_string_lossy().into_owned() })
    }

    pub async fn end(self) {
        self.app.end().await;
    }

    pub async fn call(&self, method: reqwest::Method, path: &str, body: Option<&Value>) -> Result<Value, Problem> {
        let mut request = self.http.request(method, format!("{}{path}", self.base)).basic_auth("opencode", Some(&self.secret)).timeout(Duration::from_secs(60));
        if let Some(body) = body {
            request = request.json(body);
        }
        let failed = |text: String| Problem::new(ProblemKind::AppEnded, text);
        let response = request.send().await.map_err(|_| self.app.ended())?;
        let status = response.status();
        let text = response.text().await.map_err(|_| self.app.ended())?;
        if !status.is_success() {
            let said = serde_json::from_str::<Value>(&text).ok().and_then(|v| v["message"].as_str().map(str::to_owned)).unwrap_or_default();
            return Err(failed(say!("OpenCode refused ({status}). {said}", status = status.as_u16(), said = tools::clip(&tools::visible(&said), 200))));
        }
        let value: Value = serde_json::from_str(&text).unwrap_or(Value::Null);
        Ok(value.get("data").cloned().unwrap_or(value))
    }

    fn located(&self, path: &str) -> String {
        let folder: String = url::form_urlencoded::byte_serialize(self.folder.as_bytes()).collect();
        format!("{path}?location%5Bdirectory%5D={folder}")
    }

    /// Starts a session with our rules, and checks that OpenCode really took them.
    pub async fn session(&self, model: Option<(&str, &str)>, effort: Option<&str>) -> Result<String, Problem> {
        let mut body = json!({"title": "Nua", "agent": AGENT, "permissions": rules(), "location": {"directory": self.folder}});
        if let Some((provider, model)) = model {
            body["model"] = json!({"providerID": provider, "id": model});
            if let Some(effort) = effort {
                body["model"]["variant"] = effort.into();
            }
        }
        let session = self.call(reqwest::Method::POST, "/api/session", Some(&body)).await?;
        let id = session["id"].as_str().unwrap_or_default().to_owned();
        if id.is_empty() || session["permissions"] != rules() {
            return Err(Problem::new(
                ProblemKind::NotSafe,
                say!("This version of OpenCode did not accept the rules that turn its own tools off. Update OpenCode."),
            ));
        }
        Ok(id)
    }

    /// Its models. The list is empty in the first second or two after a start, so this waits a little.
    pub async fn models(&self) -> Result<Value, Problem> {
        let mut tries = 0;
        loop {
            let models = self.call(reqwest::Method::GET, &self.located("/api/model"), None).await?;
            tries += 1;
            if tries == 40 || models.as_array().is_some_and(|m| !m.is_empty()) {
                return Ok(models);
            }
            tokio::time::sleep(Duration::from_millis(250)).await;
        }
    }

    pub async fn delete(&self, session: &str) -> bool {
        self.call(reqwest::Method::DELETE, &format!("/api/session/{session}"), None).await.is_ok()
    }

    pub async fn say(&self, session: &str, text: &str, files: &Value, steer: bool) -> Result<(), Problem> {
        let body = json!({"text": text, "files": files, "delivery": if steer { "steer" } else { "queue" }});
        self.call(reqwest::Method::POST, &format!("/api/session/{session}/prompt"), Some(&body)).await.map(drop)
    }

    pub async fn events(&self) -> Result<Events, Problem> {
        let sent = self.http.get(format!("{}/api/event", self.base)).basic_auth("opencode", Some(&self.secret)).send().await;
        let response = sent.ok().filter(|r| r.status().is_success()).ok_or_else(|| self.app.ended())?;
        Ok(Events { response, buffer: vec![] })
    }

    /// Waits until our tools are connected, because a message sent earlier would go without them.
    pub async fn tools_ready(&self) -> Result<(), Problem> {
        for _ in 0..100 {
            let servers = self.call(reqwest::Method::GET, &self.located("/api/mcp"), None).await?;
            let ours =
                servers.as_array().and_then(|s| s.iter().find(|s| s["name"] == SERVER)).map(|s| s["status"]["status"].as_str().unwrap_or_default().to_owned());
            match ours.as_deref() {
                Some("connected") => return Ok(()),
                Some("failed" | "needs_auth" | "disabled") => break,
                _ => tokio::time::sleep(Duration::from_millis(100)).await,
            }
        }
        Err(Problem::new(ProblemKind::AppEnded, say!("OpenCode could not reach the browser tools.")))
    }
}

pub struct Events {
    response: reqwest::Response,
    buffer: Vec<u8>,
}

impl Events {
    /// The next event. Safe to give up on and call again, because what was read stays in the buffer.
    pub async fn next(&mut self) -> Option<Value> {
        loop {
            while let Some(end) = self.buffer.iter().position(|b| *b == b'\n') {
                let line: Vec<u8> = self.buffer.drain(..=end).collect();
                if let Some(data) = String::from_utf8_lossy(&line).trim().strip_prefix("data:")
                    && let Ok(event) = serde_json::from_str(data.trim())
                {
                    return Some(event);
                }
            }
            match self.response.chunk().await {
                Ok(Some(chunk)) => self.buffer.extend_from_slice(&chunk),
                _ => return None,
            }
        }
    }
}

struct Run {
    connection: Connection,
    /// None for a model without tools.
    server: Option<ToolServer>,
    /// Removed when the run ends, after the connection.
    _home: Option<Home>,
    session: String,
    events: Events,
}

pub struct OpenCode {
    launch: Launch,
    run: Option<Run>,
    chat: Option<std::sync::Arc<crate::broker::ChatState>>,
    /// A model of ours, instead of what the person set up in OpenCode.
    own: Option<OwnModel>,
}

impl OpenCode {
    pub fn new(launch: Launch) -> Self {
        Self { launch, run: None, chat: None, own: None }
    }

    pub fn of_own(own: OwnModel) -> Self {
        let launch = Launch { program: own.program.clone(), login: None, key: None, folder: Default::default() };
        Self { launch, run: None, chat: None, own: Some(own) }
    }

    async fn start_own(own: &OwnModel, input: &Input, work: &Work) -> Result<Run, Problem> {
        let home = Home::make()?;
        work.chat.no_pictures.store(own.model.reads_pictures == Some(false), Ordering::Relaxed);
        if !own.can_act() {
            let connection = Connection::open_own(own, &home, &own.configuration(None, &(input.system.clone() + ONLY_READS)), |_| {}).await?;
            let (events, session) = (connection.events().await?, connection.session(Some((own::PROVIDER, &own.model.id)), None).await?);
            return Ok(Run { connection, server: None, _home: Some(home), session, events });
        }
        let server =
            ToolServer::start(work.chat.clone()).await.map_err(|_| Problem::new(ProblemKind::Other, say!("The browser tools could not be started.")))?;
        let configuration = own.configuration(Some((&server.url(), &server.secret)), &input.system);
        let allow = |pid| server.app.store(pid, Ordering::SeqCst);
        let connection = Connection::open_own(own, &home, &configuration, allow).await?;
        connection.models().await?;
        connection.tools_ready().await?;
        let events = connection.events().await?;
        let session = connection.session(Some((own::PROVIDER, &own.model.id)), input.ai.effort.as_deref()).await?;
        Ok(Run { connection, server: Some(server), _home: Some(home), session, events })
    }

    /// About three characters for each token, less what the instructions and tools take.
    fn room(own: &OwnModel, input: &Input) -> usize {
        ((own.context.saturating_sub(own.longest())) as usize * 3).saturating_sub(input.system.len() + 20_000).max(8_000)
    }

    /// OpenCode keeps chats in its own storage, so ours is removed there when the connection ends.
    async fn end(&mut self) {
        let Some(run) = self.run.take() else { return };
        let _ = run.connection.call(reqwest::Method::POST, &format!("/api/session/{}/interrupt", run.session), Some(&json!({}))).await;
        if run.connection.delete(&run.session).await
            && let Some(chat) = &self.chat
        {
            chat.shared.common.change(|s| s.leftovers.retain(|l| l.session != run.session));
        }
        run.connection.end().await;
    }
}

/// Removes chats that stayed behind when Nua ended suddenly.
pub async fn clean_up(program: &Path, folder: &Path, leftovers: &[Leftover]) -> Vec<Leftover> {
    let mut left = vec![];
    let mut logins: Vec<_> = leftovers.iter().map(|l| l.login.clone()).collect();
    logins.dedup();
    for login in logins {
        let connection = Connection::open(program, &configuration(None, ""), login.as_deref(), folder, |_| {}).await;
        for leftover in leftovers.iter().filter(|l| l.login == login) {
            let gone = match &connection {
                Ok(c) => c.delete(&leftover.session).await || c.call(reqwest::Method::GET, &format!("/api/session/{}", leftover.session), None).await.is_err(),
                Err(_) => false,
            };
            if !gone {
                left.push(leftover.clone());
            }
        }
        if let Ok(connection) = connection {
            connection.end().await;
        }
    }
    left
}

#[async_trait::async_trait]
impl Backend for OpenCode {
    fn is_alive(&mut self) -> bool {
        self.run.as_mut().is_none_or(|r| r.connection.app.is_alive())
    }

    async fn close(&mut self) {
        self.end().await;
    }

    async fn answer(&mut self, input: &Input, work: &mut Work) -> Result<Ending, Problem> {
        let mut text = input.text.clone();
        self.chat = Some(work.chat.clone());
        let room = self.own.as_ref().map(|own| Self::room(own, input));
        if let (Some(room), Some(own)) = (room, &self.own) {
            work.chat.part_chars.store((room / 3).clamp(1_500, 24_000) as u64, Ordering::Relaxed);
            if self.run.is_none() {
                self.run = Some(Self::start_own(own, input, work).await.map_err(|p| own.clean(p))?);
                text = with_history(work, &text, (room / 3).min(60_000));
            }
            if !own.can_act() {
                text = format!("{}\n\n{text}", shared_pages(work, room / 2).await);
            }
        }
        if self.run.is_none() {
            let model = input.ai.model.as_deref().and_then(|m| m.split_once('/'));
            if model.is_some_and(|(provider, _)| is_nested(provider)) {
                return Err(Problem::new(ProblemKind::NotSafe, say!("Choose Claude Code directly instead of through OpenCode.")));
            }
            let server =
                ToolServer::start(work.chat.clone()).await.map_err(|_| Problem::new(ProblemKind::Other, say!("The browser tools could not be started.")))?;
            let configuration = configuration(Some((&server.url(), &server.secret)), &input.system);
            let allow = |pid| server.app.store(pid, Ordering::SeqCst);
            let connection = Connection::open(&self.launch.program, &configuration, self.launch.login.as_deref(), &self.launch.folder, allow).await?;
            connection.models().await?;
            if model.is_none() {
                let default = connection.call(reqwest::Method::GET, &connection.located("/api/model/default"), None).await?;
                // Without an answer it is not known what would run, so that is a no as well.
                if default["providerID"].as_str().is_none_or(is_nested) {
                    connection.end().await;
                    return Err(Problem::new(ProblemKind::NotSafe, say!("Choose a model of OpenCode that is not Claude Agent.")));
                }
            }
            connection.tools_ready().await?;
            let events = connection.events().await?;
            let session = connection.session(model, input.ai.effort.as_deref()).await?;
            work.chat.shared.common.change(|s| s.leftovers.push(Leftover { login: self.launch.login.clone(), session: session.clone() }));
            text = with_history(work, &text, 60_000);
            self.run = Some(Run { connection, server: Some(server), _home: None, session, events });
        }
        let run = self.run.as_mut().unwrap();
        if let Some(server) = &run.server {
            server.open(work.stop.clone());
        }
        let result = talk(run, input, &text, work, self.own.as_ref()).await;
        if let Some(server) = &run.server {
            server.close();
        }
        if work.stop.is_stopped() {
            self.end().await;
            return Ok(Ending::Stopped);
        }
        if result.is_err() {
            self.end().await;
        }
        match &self.own {
            Some(own) => result.map_err(|p| own.clean(p)),
            None => result,
        }
    }
}

/// More steps than this and the person is asked. The apps' own models get more, they know better when to stop.
const OWN_STEPS: u32 = 60;
/// The same step with the same result, this often, means that it goes in circles.
const OWN_REPEATS: u32 = 3;

/// The files as OpenCode takes them, and those with text in front of the words.
fn with_files(files: &[File], work: &Work) -> (Value, String) {
    let mut found = vec![];
    let mut text = String::new();
    for file in files {
        if file.is_text() {
            text += &file.marked_text(200_000);
            text += "\n\n";
        } else if file.is_picture() || file.mime == "application/pdf" {
            found.push(json!({"uri": format!("data:{};base64,{}", file.mime, file.base64()), "name": file.name, "source": {"type": "inline"}}));
        } else {
            work.chat.add_part(MessagePart::Notice { notice: Notice::NotReadable { name: file.name.clone() } });
        }
    }
    (found.into(), text)
}

async fn talk(run: &mut Run, input: &Input, text: &str, work: &mut Work, own: Option<&OwnModel>) -> Result<Ending, Problem> {
    let (files, all) = with_files(&input.files, work);
    run.connection.say(&run.session, &(all + text), &files, false).await?;
    let stop = work.stop.clone();
    let mut open = 1;
    let mut added: VecDeque<String> = VecDeque::new();
    let mut steps = 0;
    loop {
        if own.is_some() && work.chat.repeats() >= OWN_REPEATS {
            return Ok(Ending::Stuck { reason: say!("The AI did the same step again and again without getting further.") });
        }
        let event = tokio::select! {
            _ = stop.stopped() => return Ok(Ending::Stopped),
            Some(more) = work.steer.recv() => {
                let (files, text) = with_files(&more.files, work);
                run.connection.say(&run.session, &(text + &more.text), &files, true).await?;
                added.push_back(more.id);
                open += 1;
                continue;
            }
            event = run.events.next() => event.ok_or_else(|| run.connection.app.ended())?,
        };
        let data = &event["data"];
        if data["sessionID"].as_str().is_some_and(|s| s != run.session) {
            continue;
        }
        match event["type"].as_str().unwrap_or_default() {
            // In the order they were sent, and the question itself comes first.
            "session.inbox.delivered" => {
                open -= 1;
                if open < added.len() as i32
                    && let Some(id) = added.pop_front()
                {
                    work.chat.taken(&id);
                }
            }
            "session.step.started" if own.is_some() => {
                steps += 1;
                if steps > OWN_STEPS {
                    return Ok(Ending::StepLimit);
                }
            }
            // OpenCode would try for minutes, and the person would only see that nothing happens.
            "session.retry.scheduled" if own.is_some() && data["attempt"].as_u64().is_some_and(|n| n > 2) => return Err(failed(&data["error"], own)),
            "session.text.started" => {
                work.chat.new_paragraph();
                work.chat.status(Status::Writing);
            }
            "session.text.delta" => work.chat.write(data["delta"].as_str().unwrap_or_default()),
            "session.reasoning.started" => work.chat.status(Status::Thinking),
            "session.tool.input.started" | "session.tool.called" => {
                let name = data["name"].as_str().or(data["tool"].as_str()).unwrap_or_default();
                if !name.is_empty() && !is_ours(name) && !is_slip(AiKind::OpenCode, name) {
                    return Err(Problem::new(
                        ProblemKind::NotSafe,
                        say!("OpenCode wanted to use its own tool ({tool}), so Nua stopped it.", tool = tools::clip(name, 40)),
                    ));
                }
            }
            // Our rules never ask, so something else wants a permission.
            "permission.asked" | "session.shell.started" => {
                return Err(Problem::new(ProblemKind::NotSafe, say!("OpenCode wanted to use something other than the browser tools, so Nua stopped it.")));
            }
            "session.compaction.ended" => work.chat.add_part(MessagePart::Notice { notice: Notice::Shortened }),
            "session.execution.failed" => return Err(failed(&data["error"], own)),
            "session.execution.interrupted" => return Ok(Ending::Stopped),
            "session.execution.succeeded" if open <= 0 && work.steer.is_empty() => return Ok(Ending::Done),
            _ => {}
        }
    }
}

fn failed(error: &Value, own: Option<&OwnModel>) -> Problem {
    let said = tools::clip(&tools::visible(error["message"].as_str().unwrap_or(&say!("OpenCode could not answer."))), 300);
    let status = error["status"].as_u64();
    if own.is_some() {
        return match (status, error["type"].as_str().unwrap_or_default()) {
            (Some(401 | 403), _) => Problem::new(ProblemKind::KeyRefused, say!("The key was not accepted. It said: {said}", said)),
            (Some(402 | 429), _) => Problem::new(ProblemKind::LimitReached, said),
            (Some(404), _) => Problem::new(ProblemKind::ModelMissing, say!("The model or address was not found. It said: {said}", said)),
            (Some(500..), _) => Problem::new(ProblemKind::NotReachable, said),
            (_, "provider.transport") => Problem::new(ProblemKind::NotReachable, say!("The address cannot be reached. Is it running?")),
            (_, "compaction.failed") => {
                Problem::new(ProblemKind::BadAnswer, say!("The task became too long for this model. Start a new chat, or choose a larger model."))
            }
            _ => Problem::new(ProblemKind::Other, said),
        };
    }
    match status {
        Some(401 | 403) => Problem::new(ProblemKind::NotSignedIn, say!("OpenCode is not signed in for this model. Open Terminal and run opencode auth login.")),
        Some(402 | 429) => Problem::new(ProblemKind::LimitReached, said),
        _ => Problem::new(ProblemKind::Other, said),
    }
}

/// The models the person set up in OpenCode. It reports no plan usage.
pub async fn about(program: &Path, login: Option<&str>, folder: &Path) -> Result<Vec<ModelInfo>, Problem> {
    let connection = Connection::open(program, &configuration(None, ""), login, folder, |_| {}).await?;
    let models = connection.models().await;
    let default = connection.call(reqwest::Method::GET, &connection.located("/api/model/default"), None).await.unwrap_or_default();
    connection.end().await;
    Ok(in_order(&models?, &default))
}

fn in_order(models: &Value, default: &Value) -> Vec<ModelInfo> {
    let id = |m: &Value| Some(format!("{}/{}", m["providerID"].as_str()?, m["id"].as_str().or(m["modelID"].as_str())?));
    let default = id(default);
    super::in_order(models.as_array().into_iter().flatten().filter_map(model).map(|m| ModelInfo { is_default: Some(&m.id) == default.as_ref(), ..m }).collect())
}

fn model(value: &Value) -> Option<ModelInfo> {
    let provider = value["providerID"].as_str()?;
    let kind = value["type"].as_str().unwrap_or("chat");
    if is_nested(provider) || kind != "chat" || value["enabled"] == false {
        return None;
    }
    let inputs = value.pointer("/capabilities/input");
    Some(ModelInfo {
        id: format!("{provider}/{}", value["id"].as_str()?),
        name: value["name"].as_str().or(value["id"].as_str())?.into(),
        efforts: value["variants"].as_array().into_iter().flatten().filter_map(|v| v["id"].as_str().map(str::to_owned)).collect(),
        default_effort: None,
        is_default: false,
        is_older: false,
        fast: false,
        reads_pictures: inputs.and_then(Value::as_array).is_some_and(|i| i.iter().any(|i| i == "image")),
        can_act: value.pointer("/capabilities/tools") != Some(&Value::Bool(false)),
    })
}

/// Leftovers of a login, for tests and the settings page.
pub fn leftovers(shared: &crate::broker::Shared) -> usize {
    shared.common.settings().leftovers.len()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_default_of_the_person_comes_first() {
        let models = json!([{"providerID": "laut", "id": "ombak", "name": "Ombak"}, {"providerID": "laut", "id": "pasir", "name": "Pasir"}]);
        let shown = |default: Value| in_order(&models, &default).into_iter().map(|m| (m.id, m.is_default)).collect::<Vec<_>>();
        assert_eq!(shown(json!({"providerID": "laut", "id": "pasir"})), [("laut/pasir".to_owned(), true), ("laut/ombak".to_owned(), false)]);
        assert_eq!(shown(Value::Null)[0], ("laut/ombak".to_owned(), true), "without an answer the first one");
    }
}
