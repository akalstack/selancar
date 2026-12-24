//! Claude Code, through its documented programmatic mode (`claude -p` with streaming JSON).

use super::key::is_allowed;
use super::mcp::ToolServer;
use super::process::{self, Running};
use super::{Launch, ModelInfo, SERVER, allowed, is_slip, window_name};
use crate::backend::*;
use crate::broker::Stop;
use crate::chat::*;
use crate::say::say;
use serde_json::{Value, json};
use std::sync::atomic::Ordering;
use std::time::Duration;

/// A whole day, because a question to the person may stay open that long.
const WAIT: u64 = 86_400_000;

/// The options that take everything away but our tools. Used in the same form by the check in `probe.rs`.
pub fn arguments(url: &str, system: &str, ai: &AiChoice) -> Vec<String> {
    let servers = json!({"mcpServers": {SERVER: {"type": "http", "url": url, "headers": {"Authorization": "Bearer ${SELANCAR_SECRET}"}, "timeout": WAIT}}});
    let settings = json!({"disableAllHooks": true, "autoMemoryEnabled": false, "disableClaudeAiConnectors": true, "fastMode": ai.fast});
    let mut args: Vec<String> = [
        "-p",
        "--input-format",
        "stream-json",
        "--output-format",
        "stream-json",
        "--verbose",
        "--include-partial-messages",
        "--replay-user-messages",
        // No built-in tool at all, no server but ours, no settings, commands, hooks or plugins of the person.
        "--tools",
        "",
        "--strict-mcp-config",
        "--setting-sources",
        "",
        "--disable-slash-commands",
        "--no-chrome",
        // Whatever is not allowed here is refused without asking.
        "--permission-mode",
        "dontAsk",
        "--allowedTools",
        &format!("mcp__{SERVER}__*"),
        // Selancar keeps the chat, so Claude Code writes none to disk.
        "--no-session-persistence",
    ]
    .map(str::to_owned)
    .into();
    args.extend(["--mcp-config".into(), servers.to_string(), "--settings".into(), settings.to_string(), "--system-prompt".into(), system.into()]);
    if let Some(model) = &ai.model {
        args.extend(["--model".into(), model.clone()]);
    }
    if let Some(effort) = &ai.effort {
        args.extend(["--effort".into(), effort.clone()]);
    }
    args
}

pub fn environment(secret: &str, launch: &Launch) -> Vec<(String, String)> {
    let mut env = process::environment();
    for (k, v) in [
        ("SELANCAR_SECRET", secret),
        ("CLAUDE_CODE_DISABLE_CLAUDE_MDS", "1"),
        ("CLAUDE_CODE_DISABLE_AUTO_MEMORY", "1"),
        ("ENABLE_CLAUDEAI_MCP_SERVERS", "false"),
        ("DISABLE_AUTOUPDATER", "1"),
        ("CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC", "1"),
        ("MCP_TOOL_TIMEOUT", "86400000"),
        ("CLAUDE_CODE_MCP_TOOL_IDLE_TIMEOUT", "0"),
    ] {
        env.push((k.into(), v.into()));
    }
    if let Some(key) = &launch.key {
        env.push(("ANTHROPIC_API_KEY".into(), key.text.clone()));
        env.push(("ANTHROPIC_BASE_URL".into(), key.service.clone()));
    }
    if let Some(folder) = &launch.login {
        env.retain(|(k, _)| k != "CLAUDE_CONFIG_DIR");
        env.push(("CLAUDE_CONFIG_DIR".into(), folder.clone()));
    }
    env
}

pub fn is_ours(tool: &str) -> bool {
    tool.starts_with(&format!("mcp__{SERVER}__"))
}

pub struct Claude {
    launch: Launch,
    run: Option<(Running, ToolServer)>,
}

impl Claude {
    pub fn new(launch: Launch) -> Self {
        Self { launch, run: None }
    }

    async fn end(&mut self) {
        if let Some((app, _server)) = self.run.take() {
            app.end().await;
        }
    }
}

fn person(text: &str, files: &[File], id: &str, work: &Work) -> Value {
    let mut content = vec![];
    for file in files {
        if file.is_picture() {
            content.push(json!({"type": "image", "source": {"type": "base64", "media_type": file.mime, "data": file.base64()}}));
        } else if file.mime == "application/pdf" {
            content.push(json!({"type": "document", "source": {"type": "base64", "media_type": "application/pdf", "data": file.base64()}}));
        } else if file.is_text() {
            content.push(json!({"type": "text", "text": file.marked_text(200_000)}));
        } else {
            work.chat.add_part(MessagePart::Notice { notice: Notice::NotReadable { name: file.name.clone() } });
        }
    }
    content.push(json!({"type": "text", "text": text}));
    json!({"type": "user", "message": {"role": "user", "content": content}, "parent_tool_use_id": null, "session_id": "", "uuid": id})
}

fn unsafe_tool(name: &str) -> Problem {
    Problem::new(ProblemKind::NotSafe, say!("Claude Code offered its own tool “{tool}”, so Selancar stopped it.", tool = crate::tools::clip(name, 60)))
}

/// The kinds of errors Claude Code names, in our words.
fn problem(kind: &str, text: &str, resets_at: Option<u64>) -> Problem {
    let said = crate::tools::clip(&crate::tools::visible(text), 300);
    match kind {
        "authentication_failed" | "oauth_org_not_allowed" | "account_on_hold" => {
            Problem::new(ProblemKind::NotSignedIn, say!("Claude Code is not signed in. Open Terminal, run claude and sign in there."))
        }
        "rate_limit" | "billing_error" => {
            Problem { kind: ProblemKind::LimitReached, text: if said.is_empty() { say!("The limit of the Claude plan is reached.") } else { said }, resets_at }
        }
        "model_not_found" => Problem::new(ProblemKind::ModelMissing, say!("This Claude model is not available for this login.")),
        "overloaded" | "server_error" => Problem::new(ProblemKind::NotReachable, say!("Claude is overloaded at the moment. Try again shortly.")),
        _ => Problem::new(ProblemKind::Other, if said.is_empty() { say!("Claude Code could not answer.") } else { said }),
    }
}

#[async_trait::async_trait]
impl Backend for Claude {
    fn is_alive(&mut self) -> bool {
        self.run.as_mut().is_none_or(|(app, _)| app.is_alive())
    }

    async fn close(&mut self) {
        self.end().await;
    }

    async fn answer(&mut self, input: &Input, work: &mut Work) -> Result<Ending, Problem> {
        let mut text = input.text.clone();
        if self.run.is_none() {
            let server =
                ToolServer::start(work.chat.clone()).await.map_err(|_| Problem::new(ProblemKind::Other, say!("The browser tools could not be started.")))?;
            let app = process::start(
                &self.launch.program,
                &arguments(&server.url(), &input.system, &input.ai),
                &environment(&server.secret, &self.launch),
                &self.launch.folder,
            )?;
            server.app.store(app.pid, Ordering::SeqCst);
            text = with_history(work, &text, 60_000);
            self.run = Some((app, server));
        }
        let (app, server) = self.run.as_mut().unwrap();
        server.open(work.stop.clone());
        let result = talk(app, input, &text, work).await;
        server.close();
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

async fn talk(app: &mut Running, input: &Input, text: &str, work: &mut Work) -> Result<Ending, Problem> {
    let first = super::uuid();
    app.send(&person(text, &input.files, &first, work)).await?;
    // Messages Claude Code has not taken up yet. While there are any, the end of a turn is not the end.
    let mut open = vec![first];
    let mut added: Vec<(String, String)> = vec![];
    let mut resets_at = None;
    let mut failed: Option<Problem> = None;
    let stop: Stop = work.stop.clone();
    loop {
        let line = tokio::select! {
            _ = stop.stopped() => return Ok(Ending::Stopped),
            Some(more) = work.steer.recv() => {
                let id = super::uuid();
                app.send(&person(&more.text, &more.files, &id, work)).await?;
                added.push((id.clone(), more.id));
                open.push(id);
                continue;
            }
            line = app.line() => line?,
        };
        let Ok(event) = serde_json::from_str::<Value>(&line) else { continue };
        match event["type"].as_str().unwrap_or_default() {
            "system" if event["subtype"] == "init" => {
                for tool in event["tools"].as_array().into_iter().flatten().filter_map(Value::as_str) {
                    if !is_ours(tool) {
                        return Err(unsafe_tool(tool));
                    }
                }
                let connected = event["mcp_servers"].as_array().is_some_and(|s| s.iter().any(|s| s["name"] == SERVER && s["status"] != "failed"));
                if !connected {
                    return Err(Problem::new(ProblemKind::AppEnded, say!("Claude Code could not reach the browser tools.")));
                }
            }
            "system" if event["subtype"] == "compact_boundary" => work.chat.add_part(MessagePart::Notice { notice: Notice::Shortened }),
            "user" => {
                if let Some(id) = event["uuid"].as_str() {
                    open.retain(|o| o != id);
                    if let Some(at) = added.iter().position(|(ours, _)| ours == id) {
                        work.chat.taken(&added.remove(at).1);
                    }
                }
            }
            "stream_event" if event["parent_tool_use_id"].is_null() => {
                let event = &event["event"];
                match event["type"].as_str().unwrap_or_default() {
                    "content_block_start" => match event["content_block"]["type"].as_str().unwrap_or_default() {
                        "text" => {
                            work.chat.new_paragraph();
                            work.chat.status(Status::Writing);
                        }
                        "tool_use" | "server_tool_use" => {
                            let name = event["content_block"]["name"].as_str().unwrap_or_default();
                            if !is_ours(name) && !is_slip(AiKind::ClaudeCode, name) {
                                return Err(unsafe_tool(name));
                            }
                        }
                        _ => work.chat.status(Status::Thinking),
                    },
                    "content_block_delta" => work.chat.write(event["delta"]["text"].as_str().unwrap_or_default()),
                    _ => {}
                }
            }
            "assistant" => {
                if let Some(kind) = event["error"].as_str() {
                    let text = event.pointer("/message/content/0/text").and_then(Value::as_str).unwrap_or_default();
                    failed = Some(problem(kind, text, resets_at));
                }
            }
            "rate_limit_event" => {
                let info = &event["rate_limit_info"];
                if let Some(usage) = usage_from_event(info) {
                    work.chat.emit(ChatEvent::Usage { usage });
                }
                if info["status"] == "rejected" {
                    resets_at = info["resetsAt"].as_u64();
                }
            }
            "result" => {
                if event["is_error"] == true || event["subtype"] != "success" {
                    return Err(failed.unwrap_or_else(|| problem("", event["result"].as_str().unwrap_or_default(), resets_at)));
                }
                if let Some(problem) = failed.take() {
                    return Err(problem);
                }
                if open.is_empty() && work.steer.is_empty() {
                    return Ok(Ending::Done);
                }
            }
            _ => {}
        }
    }
}

fn usage_from_event(info: &Value) -> Option<PlanUsage> {
    // Newer versions send all windows at once, older ones a single number.
    let mut windows: Vec<UsageWindow> = info["unifiedWindows"].as_object().into_iter().flatten().filter_map(|(k, v)| window(k, v, 100.0)).collect();
    if windows.is_empty() {
        windows.extend(window(info["rateLimitType"].as_str().unwrap_or("plan"), info, 100.0));
    }
    let limit_reached = info["status"] == "rejected";
    (limit_reached || !windows.is_empty()).then_some(PlanUsage { windows, limit_reached })
}

fn window(name: &str, value: &Value, times: f64) -> Option<UsageWindow> {
    Some(UsageWindow {
        name: window_name(name),
        used_percent: (value["utilization"].as_f64()? * times).clamp(0.0, 100.0),
        resets_at: value["resetsAt"].as_u64().or_else(|| super::seconds_of(value["resets_at"].as_str()?)),
    })
}

pub struct About {
    pub signed_in: bool,
    pub models: Vec<ModelInfo>,
    pub usage: Option<PlanUsage>,
}

/// Asks Claude Code about its models, whether it is signed in, and the plan. Sends no message to a model.
pub async fn about(launch: &Launch) -> Result<About, Problem> {
    let args = arguments("http://127.0.0.1:1/mcp", "", &AiChoice::app(AiKind::ClaudeCode));
    // Without the tool server, since nothing is asked of it here.
    let args: Vec<String> = {
        let at = args.iter().position(|a| a == "--mcp-config").unwrap();
        args.into_iter().enumerate().filter(|(i, _)| *i != at && *i != at + 1).map(|(_, a)| a).collect()
    };
    // The service knows best what a key may use, and says so when it is wrong.
    let allowed = allowed(AiKind::ClaudeCode, launch).await?;
    let mut app = process::start(&launch.program, &args, &environment("", launch), &launch.folder)?;
    app.send(&json!({"type": "control_request", "request_id": "about", "request": {"subtype": "initialize"}})).await?;
    app.send(&json!({"type": "control_request", "request_id": "usage", "request": {"subtype": "get_usage"}})).await?;
    let mut about = About { signed_in: false, models: vec![], usage: None };
    let mut left = 2;
    let reading = async {
        while left > 0 {
            let Ok(event) = serde_json::from_str::<Value>(&app.line().await?) else { continue };
            if event["type"] != "control_response" {
                continue;
            }
            left -= 1;
            let response = &event["response"];
            let body = &response["response"];
            if response["request_id"] == "about" {
                // Only whether there is a login. Name and address are not looked at.
                let account = &body["account"];
                about.signed_in =
                    ["subscriptionType", "tokenSource", "apiKeySource"].iter().any(|k| account[*k].as_str().is_some_and(|v| !v.is_empty() && v != "none"));
                about.models = models(&body["models"], allowed.as_deref());
            } else if let (Some(limits), None) = (body["rate_limits"].as_object(), &launch.key) {
                let windows: Vec<_> = limits.iter().filter_map(|(k, v)| window(k, v, 1.0)).collect();
                about.usage = (!windows.is_empty()).then(|| PlanUsage { limit_reached: windows.iter().any(|w| w.used_percent >= 100.0), windows });
            }
        }
        Ok::<_, Problem>(())
    };
    // The plan comes from the network and may fail. The models are enough.
    let result = tokio::time::timeout(Duration::from_secs(20), reading).await;
    app.end().await;
    match result {
        Ok(Err(problem)) if about.models.is_empty() => Err(problem),
        _ => Ok(about),
    }
}

/// Claude Code lists its default as a model called "default" and says which one that is. The person sees the real one.
///
/// `allowed` are the ones a key may use, when there is a key.
fn models(list: &Value, allowed: Option<&[String]>) -> Vec<ModelInfo> {
    let works = |m: &&Value| allowed.is_none_or(|all| m["resolvedModel"].as_str().is_none_or(|id| is_allowed(id, all)));
    let list: Vec<&Value> = list.as_array().into_iter().flatten().filter(works).collect();
    let default = list.iter().copied().find(|m| m["value"] == DEFAULT);
    let real = default.and_then(|m| m["resolvedModel"].as_str());
    let named = |m: &&&Value| m["value"] != DEFAULT && real.is_some() && m["resolvedModel"].as_str() == real;
    let chosen = list.iter().filter(named).min_by_key(|m| m["overflow"] == true).map(|m| m["value"].clone());
    let mut all: Vec<ModelInfo> = vec![];
    // Nothing else in the list is this model, so it stands there by its own name.
    if let (None, Some(value), Some(real)) = (&chosen, default, real) {
        all.extend(model(value).map(|m| ModelInfo { id: real.into(), name: readable(real), is_default: true, ..m }));
    }
    all.extend(list.iter().filter(|m| m["value"] != DEFAULT).filter_map(|m| {
        let is_default = chosen.as_ref() == Some(&m["value"]);
        model(m).map(|model| ModelInfo { is_default, ..model })
    }));
    super::in_order(all)
}

/// What Claude Code calls the entry for its default.
pub const DEFAULT: &str = "default";

/// "claude-opus-5-6-20260901" is "Opus 5.6".
fn readable(id: &str) -> String {
    let (id, long) = id.strip_suffix("[1m]").map_or((id, ""), |id| (id, " (1M)"));
    let mut name = String::new();
    let mut was_number = false;
    for part in id.trim_start_matches("claude-").split('-').filter(|p| !(p.len() == 8 && p.parse::<u32>().is_ok())) {
        let is_number = part.parse::<u32>().is_ok();
        if !name.is_empty() {
            name.push(if is_number && was_number { '.' } else { ' ' });
        }
        name += &super::capital(part);
        was_number = is_number;
    }
    name + long
}

fn model(value: &Value) -> Option<ModelInfo> {
    let name = value["displayName"].as_str()?;
    // Without its extra traffic Claude Code only says "Opus". Which one that is stands beside it.
    let full = value["resolvedModel"].as_str().map(readable).filter(|full| full.strip_prefix(name).is_some_and(|rest| rest.starts_with(' ')));
    Some(ModelInfo {
        id: value["value"].as_str()?.into(),
        name: full.unwrap_or_else(|| name.into()),
        efforts: value["supportedEffortLevels"].as_array().into_iter().flatten().filter_map(|v| v.as_str().map(str::to_owned)).collect(),
        default_effort: value["defaultEffortLevel"].as_str().map(str::to_owned),
        fast: value["supportsFastMode"] == true,
        reads_pictures: true,
        can_act: true,
        is_default: false,
        is_older: value["overflow"] == true,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn entry(value: &str, resolved: &str, name: &str, overflow: bool) -> Value {
        json!({"value": value, "resolvedModel": resolved, "displayName": name, "overflow": overflow})
    }

    fn shown(list: Value) -> Vec<(String, String, bool)> {
        models(&list, None).into_iter().map(|m| (m.id, m.name, m.is_default)).collect()
    }

    fn row(id: &str, name: &str, is_default: bool) -> (String, String, bool) {
        (id.into(), name.into(), is_default)
    }

    #[test]
    fn the_default_is_the_real_model_of_this_plan() {
        let opus = entry("opus", "claude-opus-5-6", "Opus 5.6", false);
        let sonnet = entry("sonnet", "claude-sonnet-5-6", "Sonnet 5.6", false);
        let default = |of: &str| entry("default", of, "Default (recommended)", false);
        assert_eq!(shown(json!([default("claude-opus-5-6"), opus, sonnet])), [row("opus", "Opus 5.6", true), row("sonnet", "Sonnet 5.6", false)]);
        assert_eq!(shown(json!([default("claude-sonnet-5-6"), opus, sonnet])), [row("sonnet", "Sonnet 5.6", true), row("opus", "Opus 5.6", false)]);
        // An older entry of the same model does not win.
        let old = entry("claude-opus-5-6", "claude-opus-5-6", "Opus 5.6 old", true);
        assert_eq!(shown(json!([default("claude-opus-5-6"), old, opus]))[0], row("opus", "Opus 5.6", true));
    }

    #[test]
    fn only_models_the_key_may_use_are_there() {
        let list = json!([
            entry("default", "claude-opus-5-6", "Default", false),
            entry("opus", "claude-opus-5-6", "Opus 5.6", false),
            entry("sonnet", "claude-sonnet-5-6", "Sonnet 5.6", false)
        ]);
        let ids = |allowed: &[&str]| {
            models(&list, Some(&allowed.iter().map(|a| (*a).to_owned()).collect::<Vec<_>>())).into_iter().map(|m| (m.id, m.is_default)).collect::<Vec<_>>()
        };
        assert_eq!(ids(&["claude-opus-5-6", "claude-sonnet-5-6"]), [("opus".to_owned(), true), ("sonnet".to_owned(), false)]);
        assert_eq!(ids(&["claude-sonnet-5-6"]), [("sonnet".to_owned(), true)], "the default is another one then");
    }

    #[test]
    fn a_default_that_no_other_entry_has_is_named_by_itself() {
        let list =
            json!([entry("default", "claude-opus-6-1-20270101", "Default (recommended)", false), entry("haiku", "claude-haiku-5-5", "Haiku 5.5", false)]);
        assert_eq!(shown(list), [row("claude-opus-6-1-20270101", "Opus 6.1", true), row("haiku", "Haiku 5.5", false)]);
        assert_eq!(readable("claude-sonnet-5-6[1m]"), "Sonnet 5.6 (1M)");
    }

    #[test]
    fn a_name_without_its_version_gets_it() {
        let list = json!([entry("default", "claude-opus-5-6", "Default (recommended)", false), entry("opus", "claude-opus-5-6", "Opus", false)]);
        assert_eq!(shown(list), [row("opus", "Opus 5.6", true)]);
        assert_eq!(shown(json!([entry("own", "claude-opus-5-6", "My model", false)])), [row("own", "My model", true)]);
    }

    #[test]
    fn a_list_without_a_default_begins_with_it() {
        let list =
            json!([{"value": "default", "displayName": "Default"}, {"value": "opus", "displayName": "Opus"}, {"value": "haiku", "displayName": "Haiku"}]);
        assert_eq!(shown(list), [row("opus", "Opus", true), row("haiku", "Haiku", false)]);
        assert!(models(&Value::Null, None).is_empty());
    }

    #[test]
    fn usage_is_read_in_both_forms() {
        let new = json!({"status": "allowed", "unifiedWindows": {"five_hour": {"utilization": 0.25, "resetsAt": 5}, "seven_day": {"utilization": 0.5, "resetsAt": 9}}});
        let usage = usage_from_event(&new).unwrap();
        assert_eq!(usage.windows[0], UsageWindow { name: "5 hours".into(), used_percent: 25.0, resets_at: Some(5) });
        let old = json!({"status": "rejected", "utilization": 1.0, "resetsAt": 7, "rateLimitType": "seven_day"});
        assert!(usage_from_event(&old).unwrap().limit_reached);
    }
}
