//! Codex, through `codex app-server`, the interface OpenAI documents for building it into other products.
//!
//! Its isolated mode offers a model only the tools we name and carries the calls through the app's own pipe,
//! so no other program can even see them. A normal thread with an added tool server keeps Codex's shell and
//! file tools, which is why that way is not used (see docs/ai-core.md).

use super::key::is_allowed;
use super::process::{self, Running};
use super::{Launch, ModelInfo, allowed};
use crate::backend::*;
use crate::chat::*;
use crate::say::{count, say};
use crate::tools;
use serde_json::{Value, json};
use std::path::Path;
use std::time::Duration;

/// The variable that carries the key. Codex reads it from there and writes it nowhere.
const KEY: &str = "SELANCAR_OPENAI_KEY";

pub fn environment(launch: &Launch) -> Vec<(String, String)> {
    let mut env = process::environment();
    if let Some(key) = &launch.key {
        env.push((KEY.into(), key.text.clone()));
    }
    if let Some(folder) = &launch.login {
        env.retain(|(k, _)| k != "CODEX_HOME");
        env.push(("CODEX_HOME".into(), folder.clone()));
    }
    env
}

/// With a key Codex asks the service itself, without a login. The rest it would fetch into its new folder first.
fn key_arguments(launch: &Launch) -> Vec<String> {
    let Some(key) = &launch.key else { return vec![] };
    let provider = format!(
        "model_providers.selancar={{name=\"OpenAI\",base_url=\"{}\",env_key=\"{KEY}\",wire_api=\"responses\",requires_openai_auth=false}}",
        key.service
    );
    [&provider, "model_provider=\"selancar\"", "features.plugins=false", "features.apps=false", "features.memories=false"]
        .into_iter()
        .flat_map(|c| ["-c".to_owned(), c.to_owned()])
        .collect()
}

/// The thread that takes everything away but our tools. Used in the same form by the check in `probe.rs`.
pub fn thread(folder: &Path, system: &str, model: Option<&str>, fast: bool, tools: &[tools::Tool]) -> Value {
    json!({
        "isolatedDynamicTools": true,
        "ephemeral": true,
        "environments": [],
        "cwd": folder,
        "approvalPolicy": "never",
        "sandbox": "read-only",
        "baseInstructions": system,
        "developerInstructions": "Use only the browser tools you are given.",
        "dynamicTools": tools.iter().map(|t| json!({"type": "function", "name": t.name, "description": t.description, "inputSchema": t.schema})).collect::<Vec<_>>(),
        "model": model,
        "serviceTier": if fast { Value::from("fast") } else { Value::Null },
    })
}

/// Anything Codex does that is not talking, thinking or one of our tools.
const HARMLESS_ITEMS: &[&str] = &["userMessage", "agentMessage", "reasoning", "plan", "dynamicToolCall", "contextCompaction"];

pub struct Connection {
    app: Running,
    next: u64,
}

impl Connection {
    pub async fn open(launch: &Launch, extra: &[String]) -> Result<Self, Problem> {
        let mut args = vec!["app-server".to_owned()];
        args.extend(key_arguments(launch));
        args.extend_from_slice(extra);
        let mut this = Self { app: process::start(&launch.program, &args, &environment(launch), &launch.folder)?, next: 0 };
        let hello =
            json!({"clientInfo": {"name": "selancar", "title": "Selancar", "version": env!("CARGO_PKG_VERSION")}, "capabilities": {"experimentalApi": true}});
        this.request("initialize", hello).await?;
        this.app.send(&json!({"method": "initialized"})).await?;
        Ok(this)
    }

    pub async fn end(self) {
        self.app.end().await;
    }

    async fn post(&mut self, method: &str, params: Value) -> Result<u64, Problem> {
        self.next += 1;
        self.app.send(&json!({"id": self.next, "method": method, "params": params})).await?;
        Ok(self.next)
    }

    /// Asks and waits. Only for the quiet moments before and between answers.
    pub async fn request(&mut self, method: &str, params: Value) -> Result<Value, Problem> {
        let id = self.post(method, params).await?;
        let wait = async {
            loop {
                let message = self.read().await?;
                if message["id"] == id && message.get("method").is_none() {
                    return match message.get("error") {
                        Some(error) => Err(Problem::new(
                            ProblemKind::Other,
                            tools::clip(&tools::visible(error["message"].as_str().unwrap_or(&say!("Codex refused."))), 300),
                        )),
                        None => Ok(message["result"].clone()),
                    };
                }
            }
        };
        tokio::time::timeout(Duration::from_secs(30), wait)
            .await
            .unwrap_or_else(|_| Err(Problem::new(ProblemKind::AppEnded, say!("Codex did not answer in time."))))
    }

    pub async fn read(&mut self) -> Result<Value, Problem> {
        loop {
            if let Ok(value) = serde_json::from_str(&self.app.line().await?) {
                return Ok(value);
            }
        }
    }

    /// Starts an isolated thread. Older versions ignore the request, and then Codex is not used.
    pub async fn start_thread(&mut self, params: Value) -> Result<String, Problem> {
        let started = self.request("thread/start", params).await?;
        let id = started.pointer("/thread/id").and_then(Value::as_str).unwrap_or_default().to_owned();
        if started["isolatedDynamicTools"] != true || id.is_empty() {
            return Err(Problem::new(ProblemKind::NotSafe, say!("This version of Codex cannot turn its own tools off. Update Codex.")));
        }
        Ok(id)
    }
}

pub struct Codex {
    launch: Launch,
    run: Option<(Connection, String)>,
}

impl Codex {
    pub fn new(launch: Launch) -> Self {
        Self { launch, run: None }
    }

    async fn end(&mut self) {
        if let Some((connection, _)) = self.run.take() {
            connection.end().await;
        }
    }
}

fn person(text: &str, files: &[File], work: &Work) -> Value {
    let mut content = vec![];
    for file in files {
        if file.is_picture() {
            content.push(json!({"type": "image", "url": format!("data:{};base64,{}", file.mime, file.base64())}));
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
impl Backend for Codex {
    fn is_alive(&mut self) -> bool {
        self.run.as_mut().is_none_or(|(c, _)| c.app.is_alive())
    }

    async fn close(&mut self) {
        self.end().await;
    }

    async fn answer(&mut self, input: &Input, work: &mut Work) -> Result<Ending, Problem> {
        let mut text = input.text.clone();
        if self.run.is_none() {
            let mut connection = Connection::open(&self.launch, &[]).await?;
            let tools = tools::tools(work.chat.tool_set());
            let id = connection.start_thread(thread(&self.launch.folder, &input.system, input.ai.model.as_deref(), input.ai.fast, &tools)).await?;
            text = with_history(work, &text, 60_000);
            self.run = Some((connection, id));
        }
        let (connection, thread) = self.run.as_mut().unwrap();
        let result = talk(connection, thread, input, &text, work).await;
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

async fn talk(codex: &mut Connection, thread: &str, input: &Input, text: &str, work: &mut Work) -> Result<Ending, Problem> {
    // Without a choice, "medium": the person's own setting is made for writing code and can use up a plan fast.
    let effort = input.ai.effort.as_deref().unwrap_or("medium");
    let start = |input: Value| json!({"threadId": thread, "input": input, "effort": effort, "environments": []});
    let mut started = codex.post("turn/start", start(person(text, &input.files, work))).await?;
    let mut turn = String::new();
    let mut steering: Vec<(u64, Added)> = vec![];
    // Codex has them, and says so once more when the AI reads them.
    let mut unread: Vec<(String, String)> = vec![];
    // Tool calls run beside the reading, so Stop and new messages keep working while a card is open.
    let mut calls: tokio::task::JoinSet<(Value, crate::broker::Reply)> = tokio::task::JoinSet::new();
    let stop = work.stop.clone();
    let mut came_in_parts = false;
    loop {
        let message = tokio::select! {
            _ = stop.stopped() => return Ok(Ending::Stopped),
            Some(done) = calls.join_next() => {
                let (id, reply) = done.map_err(|_| Problem::new(ProblemKind::Other, say!("A browser action failed unexpectedly.")))?;
                let mut items = vec![json!({"type": "inputText", "text": reply.text})];
                if let Some(picture) = reply.picture {
                    let data = base64::Engine::encode(&base64::engine::general_purpose::STANDARD, picture);
                    items.push(json!({"type": "inputImage", "imageUrl": format!("data:{};base64,{data}", crate::api::wire::picture_mime(&data))}));
                }
                codex.app.send(&json!({"id": id, "result": {"contentItems": items, "success": !reply.is_error}})).await?;
                continue;
            }
            Some(more) = work.steer.recv(), if !turn.is_empty() => {
                let id = codex.post("turn/steer", json!({"threadId": thread, "expectedTurnId": turn, "input": person(&more.text, &more.files, work)})).await?;
                steering.push((id, more));
                continue;
            }
            message = codex.read() => message?,
        };
        let params = &message["params"];
        let Some(method) = message["method"].as_str() else {
            // An answer to one of our requests.
            if let Some(i) = steering.iter().position(|(id, _)| message["id"] == *id) {
                let (_, more) = steering.remove(i);
                if message.get("error").is_some() {
                    // The turn was over already. The message then starts the next one.
                    turn.clear();
                    started = codex.post("turn/start", start(person(&more.text, &more.files, work))).await?;
                    work.chat.taken(&more.id);
                } else {
                    work.chat.accepted(&more.id);
                    unread.push((more.id, more.text));
                }
            } else if message["id"] == started
                && let Some(error) = message.get("error")
            {
                return Err(Problem::new(ProblemKind::Other, tools::clip(&tools::visible(error["message"].as_str().unwrap_or(&say!("Codex refused."))), 300)));
            }
            continue;
        };
        if let Some(id) = message.get("id") {
            // Codex asks us for something. Only our own tools get an answer.
            if method == "item/tool/call" {
                let (chat, stop, id) = (work.chat.clone(), stop.clone(), id.clone());
                let name = params["tool"].as_str().unwrap_or_default().to_owned();
                let args = match &params["arguments"] {
                    Value::String(text) => serde_json::from_str(text).unwrap_or(Value::Null),
                    other => other.clone(),
                };
                calls.spawn(async move { (id, chat.call(&name, &args, &stop).await) });
                continue;
            }
            return Err(Problem::new(ProblemKind::NotSafe, say!("Codex wanted to use something other than the browser tools, so Selancar stopped it.")));
        }
        if params["threadId"].as_str().is_some_and(|t| t != thread) {
            continue;
        }
        match method {
            "turn/started" => turn = params.pointer("/turn/id").and_then(Value::as_str).unwrap_or_default().to_owned(),
            "item/started" => match params.pointer("/item/type").and_then(Value::as_str).unwrap_or_default() {
                "agentMessage" => {
                    came_in_parts = false;
                    work.chat.new_paragraph();
                    work.chat.status(Status::Writing);
                }
                "userMessage" => {
                    let says = |text: &str| params.pointer("/item/content").and_then(Value::as_array).is_some_and(|c| c.iter().any(|c| c["text"] == text));
                    if let Some(at) = unread.iter().position(|(_, text)| says(text)) {
                        work.chat.taken(&unread.remove(at).0);
                    }
                }
                "reasoning" => work.chat.status(Status::Thinking),
                kind if !HARMLESS_ITEMS.contains(&kind) => {
                    return Err(Problem::new(
                        ProblemKind::NotSafe,
                        say!("Codex wanted to use its own tool ({tool}), so Selancar stopped it.", tool = tools::clip(kind, 40)),
                    ));
                }
                _ => {}
            },
            "item/agentMessage/delta" => {
                came_in_parts = true;
                work.chat.write(params["delta"].as_str().unwrap_or_default());
            }
            // Some services send an answer in one piece.
            "item/completed" if params.pointer("/item/type").is_some_and(|t| t == "agentMessage") => {
                if !std::mem::take(&mut came_in_parts) {
                    work.chat.write(params.pointer("/item/text").and_then(Value::as_str).unwrap_or_default());
                }
            }
            "item/completed" if params.pointer("/item/type").is_some_and(|t| t == "contextCompaction") => {
                work.chat.add_part(MessagePart::Notice { notice: Notice::Shortened });
            }
            "account/rateLimits/updated" => {
                if let Some(usage) = usage(&params["rateLimits"]) {
                    work.chat.emit(ChatEvent::Usage { usage });
                }
            }
            "turn/completed" => {
                match params.pointer("/turn/status").and_then(Value::as_str) {
                    Some("failed") => return Err(problem(&params["turn"]["error"], codex).await),
                    Some("interrupted") => return Ok(Ending::Stopped),
                    _ => {}
                }
                turn.clear();
                if let Ok(more) = work.steer.try_recv() {
                    started = codex.post("turn/start", start(person(&more.text, &more.files, work))).await?;
                    work.chat.taken(&more.id);
                } else if steering.is_empty() {
                    return Ok(Ending::Done);
                }
            }
            _ => {}
        }
    }
}

pub(super) async fn problem(error: &Value, codex: &mut Connection) -> Problem {
    let info = &error["codexErrorInfo"];
    let kind = info.as_str().map(str::to_owned).or_else(|| info.as_object().and_then(|o| o.keys().next().cloned())).unwrap_or_default();
    let said = tools::clip(&tools::visible(error["message"].as_str().unwrap_or(&say!("Codex could not answer."))), 300);
    match kind.as_str() {
        "usageLimitExceeded" | "rateLimitExceeded" | "sessionBudgetExceeded" => {
            let limits = codex.request("account/rateLimits/read", Value::Null).await.unwrap_or_default();
            let full = usage(&limits["rateLimits"]).into_iter().flat_map(|u| u.windows).filter(|w| w.used_percent >= 100.0).filter_map(|w| w.resets_at).max();
            Problem { kind: ProblemKind::LimitReached, text: said, resets_at: full }
        }
        "unauthorized" => Problem::new(ProblemKind::NotSignedIn, say!("Codex is not signed in. Open Terminal, run codex login and sign in there.")),
        "modelNotFound" => Problem::new(ProblemKind::ModelMissing, said),
        "serverOverloaded" | "internalServerError" => Problem::new(ProblemKind::NotReachable, said),
        _ => Problem::new(ProblemKind::Other, said),
    }
}

/// "5 hours" or "Week", for the time a limit counts.
pub fn length_name(minutes: Option<u64>) -> String {
    match minutes {
        Some(m) if m % 10_080 == 0 => count!(m / 10_080, "Week", "{n} weeks"),
        Some(m) if m % 1_440 == 0 => count!(m / 1_440, "Day", "{n} days"),
        Some(m) if m % 60 == 0 => count!(m / 60, "1 hour", "{n} hours"),
        Some(m) => count!(m, "1 minute", "{n} minutes"),
        None => say!("Plan"),
    }
}

pub fn usage(limits: &Value) -> Option<PlanUsage> {
    let windows: Vec<_> = ["primary", "secondary"]
        .iter()
        .filter_map(|k| {
            let w = &limits[*k];
            let name = length_name(w["windowDurationMins"].as_u64());
            Some(UsageWindow { name, used_percent: w["usedPercent"].as_f64()?.clamp(0.0, 100.0), resets_at: w["resetsAt"].as_u64() })
        })
        .collect();
    let limit_reached = !limits["rateLimitReachedType"].is_null();
    (limit_reached || !windows.is_empty()).then_some(PlanUsage { windows, limit_reached })
}

pub struct About {
    pub signed_in: bool,
    pub models: Vec<ModelInfo>,
    pub usage: Option<PlanUsage>,
}

/// Asks Codex about its models, whether it is signed in, and the plan. Sends no message to a model.
pub async fn about(launch: &Launch) -> Result<About, Problem> {
    let allowed = allowed(AiKind::Codex, launch).await?;
    let mut codex = Connection::open(launch, &[]).await?;
    let account = codex.request("account/read", json!({"refreshToken": false})).await?;
    // Only whether there is a login. Name and address are not looked at.
    let signed_in = !account["account"].is_null() || account["requiresOpenaiAuth"] == false;
    let list = codex.request("model/list", json!({})).await.unwrap_or_default();
    let models = models(&list["data"], allowed.as_deref());
    let limits = if signed_in && launch.key.is_none() { codex.request("account/rateLimits/read", Value::Null).await.unwrap_or_default() } else { Value::Null };
    codex.end().await;
    Ok(About { signed_in, models, usage: usage(&limits["rateLimits"]) })
}

fn models(list: &Value, allowed: Option<&[String]>) -> Vec<ModelInfo> {
    let works = |m: &ModelInfo| allowed.is_none_or(|all| is_allowed(&m.id, all));
    super::in_order(list.as_array().into_iter().flatten().filter(|m| m["hidden"] != true).filter_map(model).filter(works).collect())
}

fn model(value: &Value) -> Option<ModelInfo> {
    Some(ModelInfo {
        id: value["model"].as_str().or(value["id"].as_str())?.into(),
        name: value["displayName"].as_str()?.into(),
        efforts: value["supportedReasoningEfforts"].as_array().into_iter().flatten().filter_map(|e| e["reasoningEffort"].as_str().map(str::to_owned)).collect(),
        fast: value["serviceTiers"].as_array().is_some_and(|t| t.iter().any(|t| t["id"] == "fast" || t["id"] == "priority")),
        // Older versions do not say it, and then the models read pictures.
        reads_pictures: value["inputModalities"].as_array().is_none_or(|m| m.iter().any(|m| m == "image")),
        can_act: true,
        default_effort: value["defaultReasoningEffort"].as_str().map(str::to_owned),
        is_default: value["isDefault"] == true,
        is_older: false,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_default_of_the_login_comes_first() {
        let list = |default: Option<&str>| {
            let entry =
                |id: &str| json!({"model": id, "displayName": id.to_uppercase(), "isDefault": default.map(|d| d == id), "defaultReasoningEffort": "medium"});
            models(&json!([entry("ombak"), entry("pasir")]), None).into_iter().map(|m| (m.id, m.is_default)).collect::<Vec<_>>()
        };
        assert_eq!(list(Some("pasir")), [("pasir".to_owned(), true), ("ombak".to_owned(), false)]);
        assert_eq!(list(None), [("ombak".to_owned(), true), ("pasir".to_owned(), false)], "an older version does not say it");
    }

    #[test]
    fn plan_windows_get_plain_names() {
        let limits = json!({"primary": {"usedPercent": 12, "windowDurationMins": 300, "resetsAt": 5}, "secondary": {"usedPercent": 40.0, "windowDurationMins": 10080, "resetsAt": null}, "rateLimitReachedType": null});
        let usage = usage(&limits).unwrap();
        assert_eq!(usage.windows.iter().map(|w| w.name.as_str()).collect::<Vec<_>>(), ["5 hours", "Week"]);
        assert!(!usage.limit_reached);
        assert_eq!(super::usage(&json!({"primary": null, "secondary": null, "rateLimitReachedType": null})), None);
    }
}
