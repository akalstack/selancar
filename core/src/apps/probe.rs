//! Proves that an app's own tools are off, instead of trusting its options.
//!
//! The installed app is started exactly as for a chat, but talks to a pretend AI service on this computer
//! that we run. The request it sends there lists every tool its model would get. Only when that list holds
//! our tools and nothing else is the app used. This needs no login, sends nothing out and costs nothing.
//! It runs once for each version of an app, and again after an update.

use super::key::Key;
use super::own::{Home, OwnModel};
use super::process::{self};
use super::{Launch, claude, codex, display_name, is_ours, muse, opencode};
use crate::broker::lock;
use crate::chat::*;
use crate::httpd::{self, Outgoing, Received, Server};
use crate::say::say;
use crate::store::ApiModel;
use crate::tools::{self, ToolSet};
use serde_json::{Value, json};
use std::path::Path;
use std::sync::{Arc, Mutex};
use std::time::{Duration, UNIX_EPOCH};

/// Raise it when the way an app is started changes, so the check runs again.
const CHECK: u32 = 3;

/// Tools an app may list although they are not ours, because they do nothing.
const EMPTY_TOOLS: &[&str] = &["DeferredToolPlaceholder"];

pub async fn prove(kind: AiKind, launch: &Launch, cache: &Path) -> Result<(), Problem> {
    let Some(mark) = fingerprint(kind, launch) else {
        return Err(Problem::new(ProblemKind::NotInstalled, format!("{} is not installed.", display_name(kind))));
    };
    let mut known: Vec<String> = crate::store::read_json(cache).unwrap_or_default();
    // Here our start meets the person's configuration, which can change at any time.
    let of_person = kind == AiKind::OpenCode || launch.key.is_none() && kind == AiKind::Muse;
    if !of_person && known.contains(&mark) {
        return Ok(());
    }
    let offered = offered_tools(kind, launch).await.map_err(|p| match (kind, p.kind) {
        // It does not know how we start it, or ended for another reason. Either way nothing is proven.
        (AiKind::GrokBuild | AiKind::Antigravity | AiKind::Muse, ProblemKind::AppEnded | ProblemKind::Other) => not_checked(kind),
        _ => p,
    })?;
    judge(kind, &offered)?;
    known.push(mark);
    let extra = known.len().saturating_sub(20);
    known.drain(..extra);
    let _ = crate::store::write_json(cache, &known);
    Ok(())
}

/// The same for OpenCode with a model of ours. Nothing of the person takes part there, so once for each version is enough.
pub async fn prove_own(own: &OwnModel, cache: &Path) -> Result<(), Problem> {
    let launch = Launch { program: own.program.clone(), login: None, key: None, folder: Default::default() };
    let not_there = || Problem::new(ProblemKind::NeedsOpenCode, say!("This AI needs the free program OpenCode."));
    let mark = format!("{} own {}", fingerprint(AiKind::OpenCode, &launch).ok_or_else(not_there)?, own.way);
    let mut known: Vec<String> = crate::store::read_json(cache).unwrap_or_default();
    if known.contains(&mark) {
        return Ok(());
    }
    judge(AiKind::OpenCode, &offered_tools_own(own).await?)?;
    known.push(mark);
    let extra = known.len().saturating_sub(20);
    known.drain(..extra);
    let _ = crate::store::write_json(cache, &known);
    Ok(())
}

/// Starts OpenCode as for a model of ours, against the pretend service.
pub async fn offered_tools_own(own: &OwnModel) -> Result<Vec<String>, Problem> {
    let failed = || Problem::new(ProblemKind::Other, say!("The check of the app could not be started."));
    let pretend = pretend(json!([])).await.map_err(|_| failed())?;
    let model = ApiModel { can_act: Some(true), ..own.model.clone() };
    let own = OwnModel { address: format!("http://127.0.0.1:{}/v1", pretend.server.port), key: Some("pretend".into()), model, ..own.clone() };
    let chat = nobody()?;
    let run = async {
        let server = super::mcp::ToolServer::start(chat).await.map_err(|_| failed())?;
        let home = Home::make()?;
        let allow = |pid| server.app.store(pid, std::sync::atomic::Ordering::SeqCst);
        let connection = opencode::Connection::open_own(&own, &home, &own.configuration(Some((&server.url(), &server.secret)), "Check."), allow).await?;
        let result = say_ok_to_opencode(&connection, (super::own::PROVIDER, &own.model.id)).await;
        connection.end().await;
        result
    };
    let result = tokio::time::timeout(Duration::from_secs(60), run).await;
    let seen = lock(&pretend.seen).clone();
    match result {
        Ok(Err(problem)) if seen.is_empty() => Err(problem),
        _ => Ok(seen),
    }
}

/// Decides by the tools the model was offered.
pub fn judge(kind: AiKind, offered: &[String]) -> Result<(), Problem> {
    let name = display_name(kind);
    if let Some(other) = offered.iter().find(|t| !is_ours(kind, t) && !EMPTY_TOOLS.contains(&t.as_str())) {
        return Err(Problem::new(
            ProblemKind::NotSafe,
            say!("Not available yet: {name} keeps its own tool “{tool}”, and Selancar cannot turn it off.", name, tool = tools::clip(other, 60)),
        ));
    }
    // An empty list would also pass the test above, but then the check itself did not work.
    if !offered.iter().any(|t| is_ours(kind, t)) {
        return Err(not_checked(kind));
    }
    Ok(())
}

fn not_checked(kind: AiKind) -> Problem {
    Problem::new(ProblemKind::NotSafe, say!("Not available yet: Selancar could not check which tools {name} uses.", name = display_name(kind)))
}

/// How a checked program is remembered. A new version of it, or of Selancar, is checked again.
pub fn fingerprint(kind: AiKind, launch: &Launch) -> Option<String> {
    let real = std::fs::canonicalize(&launch.program).ok()?;
    let meta = std::fs::metadata(&real).ok()?;
    let changed = meta.modified().ok()?.duration_since(UNIX_EPOCH).ok()?.as_secs();
    // With a key it starts in another way, which is checked by itself.
    let way = if launch.key.is_some() && kind != AiKind::GrokBuild { " key" } else { "" };
    Some(format!("{CHECK} {} {kind:?} {} {} {changed}{way}", env!("CARGO_PKG_VERSION"), real.display(), meta.len()))
}

/// Every tool name in a request, in all forms the apps use.
pub(super) fn names(body: &Value) -> Vec<String> {
    fn add(tools: &Value, found: &mut Vec<String>) {
        for tool in tools.as_array().into_iter().flatten() {
            // Google's form: many in one.
            if tool["functionDeclarations"].is_array() {
                add(&tool["functionDeclarations"], found);
                continue;
            }
            if tool["type"] == "namespace" {
                add(&tool["tools"], found);
                continue;
            }
            // A tool the service itself runs, such as web search, has a type and no name.
            let name = tool["name"].as_str().or(tool["function"]["name"].as_str()).or(tool["type"].as_str());
            found.push(name.map(str::to_owned).unwrap_or_else(|| tool.to_string()));
        }
    }
    let mut found = vec![];
    add(&body["tools"], &mut found);
    for item in body["input"].as_array().into_iter().flatten() {
        add(&item["tools"], &mut found);
    }
    // Things a service can do beside the tools.
    for key in ["mcp_servers", "container", "web_search_options"] {
        if body.get(key).is_some_and(|v| !v.is_null() && v != &json!([])) {
            found.push(key.into());
        }
    }
    found
}

struct Pretend {
    server: Server,
    seen: Arc<Mutex<Vec<String>>>,
}

/// Answers "ok" to every message and remembers the tools that were offered.
async fn pretend(models: Value) -> std::io::Result<Pretend> {
    let seen: Arc<Mutex<Vec<String>>> = Arc::default();
    let keep = seen.clone();
    let server = httpd::serve(
        |peer| peer.ip().is_loopback(),
        move |request: Received| {
            let (keep, models) = (keep.clone(), models.clone());
            async move {
                if request.method != "POST" {
                    return Outgoing::json(&json!({"data": models, "models": []}));
                }
                let body: Value = serde_json::from_slice(&request.body).unwrap_or_default();
                if request.path.contains("count_tokens") {
                    return Outgoing::json(&json!({"input_tokens": 1}));
                }
                lock(&keep).extend(names(&body));
                Outgoing::stream(said_ok(&request.path, &body))
            }
        },
    )
    .await?;
    Ok(Pretend { server, seen })
}

fn said_ok(path: &str, body: &Value) -> String {
    let events: Vec<Value> = if path.ends_with("/messages") {
        vec![
            json!({"type": "message_start", "message": {"id": "m", "type": "message", "role": "assistant", "model": body["model"], "content": [], "stop_reason": null, "stop_sequence": null, "usage": {"input_tokens": 1, "output_tokens": 1}}}),
            json!({"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}}),
            json!({"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": "ok"}}),
            json!({"type": "content_block_stop", "index": 0}),
            json!({"type": "message_delta", "delta": {"stop_reason": "end_turn", "stop_sequence": null}, "usage": {"output_tokens": 1}}),
            json!({"type": "message_stop"}),
        ]
    } else if path.ends_with("/responses") {
        vec![
            json!({"type": "response.created", "response": {"id": "r"}}),
            json!({"type": "response.output_item.done", "output_index": 0, "item": {"type": "message", "role": "assistant", "id": "m", "content": [{"type": "output_text", "text": "ok"}]}}),
            json!({"type": "response.completed", "response": {"id": "r", "usage": {"input_tokens": 1, "output_tokens": 1, "total_tokens": 2}}}),
        ]
    } else {
        vec![
            json!({"id": "c", "object": "chat.completion.chunk", "choices": [{"index": 0, "delta": {"role": "assistant", "content": "ok"}, "finish_reason": null}]}),
            json!({"id": "c", "object": "chat.completion.chunk", "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}], "usage": {"prompt_tokens": 1, "completion_tokens": 1, "total_tokens": 2}}),
        ]
    };
    let mut text = String::new();
    for event in events {
        if let Some(kind) = event["type"].as_str() {
            text += &format!("event: {kind}\n");
        }
        text += &format!("data: {event}\n\n");
    }
    if !path.ends_with("/messages") && !path.ends_with("/responses") {
        text += "data: [DONE]\n\n";
    }
    text
}

/// Starts the app against the pretend service and returns the tools it offered.
pub async fn offered_tools(kind: AiKind, launch: &Launch) -> Result<Vec<String>, Problem> {
    match kind {
        AiKind::GrokBuild => return super::grok_proof::offered_tools(launch).await,
        AiKind::Antigravity => return super::antigravity_proof::offered_tools(launch).await,
        _ => {}
    }
    let failed = || Problem::new(ProblemKind::Other, say!("The check of the app could not be started."));
    // It lists the models of a service first and wants to find one there.
    let models = if kind == AiKind::Muse { json!([{"id": "check", "object": "model"}]) } else { json!([]) };
    let pretend = pretend(models).await.map_err(|_| failed())?;
    let base = format!("http://127.0.0.1:{}", pretend.server.port);
    let chat = nobody()?;
    let run = async {
        match kind {
            AiKind::ClaudeCode => check_claude(launch, &base, chat).await,
            AiKind::Codex => check_codex(launch, &base).await,
            AiKind::OpenCode => check_opencode(launch, &base, chat).await,
            AiKind::Muse => {
                let server = super::mcp::ToolServer::start(chat).await.map_err(|_| failed())?;
                muse::check(launch, &base, server).await
            }
            AiKind::GrokBuild | AiKind::Antigravity | AiKind::Api => Err(failed()),
        }
    };
    let result = tokio::time::timeout(Duration::from_secs(60), run).await;
    let seen = lock(&pretend.seen).clone();
    match result {
        // What was seen counts more than how the app ended.
        _ if !seen.is_empty() => Ok(seen),
        Ok(Err(problem)) => Err(problem),
        _ => Ok(seen),
    }
}

/// A chat without a browser behind it, only so that the tool server has something to serve.
pub(super) fn nobody() -> Result<Arc<crate::broker::ChatState>, Problem> {
    struct NoBrowser;
    #[async_trait::async_trait]
    impl crate::actions::Browser for NoBrowser {
        async fn facts(&self, _: String, _: crate::actions::BrowserAction) -> Result<crate::actions::Facts, crate::actions::BrowserError> {
            Err(crate::actions::BrowserError::TabIsClosed)
        }
        async fn perform(
            &self,
            _: String,
            _: Option<String>,
            _: crate::actions::BrowserAction,
            _: crate::actions::Facts,
        ) -> Result<crate::actions::Outcome, crate::actions::BrowserError> {
            Err(crate::actions::BrowserError::TabIsClosed)
        }
        async fn undo(&self, _: String) -> Result<(), crate::actions::BrowserError> {
            Err(crate::actions::BrowserError::TabIsClosed)
        }
        async fn sign_in(&self, _: String, _: String, _: bool, _: bool) -> Result<crate::actions::SignInAnswer, crate::actions::BrowserError> {
            Err(crate::actions::BrowserError::TabIsClosed)
        }
        async fn check_page(&self, _: String, _: String) -> Result<crate::actions::PageLook, crate::actions::BrowserError> {
            Err(crate::actions::BrowserError::TabIsClosed)
        }
        async fn run_macro(&self, _: String, _: crate::routines::RoutineMacro, _: Vec<String>) -> Result<String, crate::actions::BrowserError> {
            Err(crate::actions::BrowserError::TabIsClosed)
        }
    }
    struct NoKeys;
    impl crate::engine::KeyStorage for NoKeys {
        fn read(&self, _: String) -> Option<String> {
            None
        }
        fn write(&self, _: String, _: String) -> bool {
            false
        }
        fn remove(&self, _: String) {}
    }
    let folder = std::env::temp_dir().join(format!("selancar-check-{}", crate::random_id(8)));
    let common = Arc::new(crate::common::Common::nowhere());
    let store =
        crate::store::Store::open(folder.clone(), None).map_err(|_| Problem::new(ProblemKind::Other, say!("The check of the app could not be started.")))?;
    let _ = std::fs::remove_dir_all(folder);
    let (events, _) = tokio::sync::mpsc::unbounded_channel();
    let connectors = crate::connectors::Hub::new(Arc::new(NoKeys), &common);
    let (news, _) = tokio::sync::mpsc::unbounded_channel();
    let clock = Arc::new(crate::routines::time::SystemClock::default());
    let routines = crate::routines::Routines::open(store.routines_file(), clock, Default::default(), news);
    let shared = crate::broker::Shared {
        profile: String::new(),
        common,
        browser: Arc::new(NoBrowser),
        store,
        settings: Mutex::default(),
        events,
        connectors,
        routines,
        notes: Default::default(),
    };
    let record = crate::store::Record {
        id: "check".into(),
        title: String::new(),
        created_at: 0,
        updated_at: 0,
        ai: AiChoice::app(AiKind::ClaudeCode),
        mode: Default::default(),
        messages: vec![],
        memory: Default::default(),
        summary: None,
        undo: Default::default(),
        connectors: vec![],
        routine: None,
        outside: None,
        waiting: vec![],
    };
    let chat = crate::broker::ChatState::new(Arc::new(shared), record);
    chat.deleted.store(true, std::sync::atomic::Ordering::SeqCst);
    Ok(chat)
}

async fn check_claude(launch: &Launch, base: &str, chat: Arc<crate::broker::ChatState>) -> Result<(), Problem> {
    let server = super::mcp::ToolServer::start(chat).await.map_err(|_| Problem::new(ProblemKind::Other, say!("The browser tools could not be started.")))?;
    // Its own empty login folder and a made-up key, so the real login is not even near.
    let login = std::env::temp_dir().join(format!("selancar-check-{}", crate::random_id(8)));
    let pretend = launch.clone().with_key(Key { text: "pretend".into(), service: base.into() }, login.clone())?;
    let env = claude::environment(&server.secret, &pretend);
    let result = async {
        let mut app = process::start(&launch.program, &claude::arguments(&server.url(), "Check.", &AiChoice::app(AiKind::ClaudeCode)), &env, &launch.folder)?;
        server.app.store(app.pid, std::sync::atomic::Ordering::SeqCst);
        app.send(&json!({"type": "user", "message": {"role": "user", "content": "ok"}, "parent_tool_use_id": null, "session_id": "", "uuid": super::uuid()}))
            .await?;
        loop {
            let line = app.line().await?;
            if serde_json::from_str::<Value>(&line).is_ok_and(|e| e["type"] == "result") {
                app.end().await;
                return Ok(());
            }
        }
    }
    .await;
    let _ = std::fs::remove_dir_all(login);
    result
}

async fn check_codex(launch: &Launch, base: &str) -> Result<(), Problem> {
    if launch.key.is_some() {
        // Exactly the start with a key, in a folder that is thrown away.
        let home = std::env::temp_dir().join(format!("selancar-check-{}", crate::random_id(8)));
        let pretend = launch.clone().with_key(Key { text: "pretend".into(), service: format!("{base}/v1") }, home.clone())?;
        let result = say_ok_to_codex(&pretend, &[], None).await;
        let _ = std::fs::remove_dir_all(home);
        return result;
    }
    // The person's real configuration takes part, but the service is ours and gets no login.
    let extra = [
        "-c",
        &format!("model_providers.selancar_check={{name=\"check\",base_url=\"{base}/v1\",wire_api=\"responses\",requires_openai_auth=false}}"),
        "-c",
        "model_provider=\"selancar_check\"",
    ]
    .map(str::to_owned);
    say_ok_to_codex(launch, &extra, Some("selancar_check")).await
}

async fn say_ok_to_codex(launch: &Launch, extra: &[String], provider: Option<&str>) -> Result<(), Problem> {
    let mut connection = codex::Connection::open(launch, extra).await?;
    let mut thread = codex::thread(&launch.folder, "Check.", None, false, &tools::tools(ToolSet::ALL));
    if let Some(provider) = provider {
        thread["modelProvider"] = provider.into();
    }
    let id = connection.start_thread(thread).await?;
    connection.request("turn/start", json!({"threadId": id, "input": [{"type": "text", "text": "ok"}], "effort": "low", "environments": []})).await?;
    loop {
        if connection.read().await?["method"] == "turn/completed" {
            connection.end().await;
            return Ok(());
        }
    }
}

async fn check_opencode(launch: &Launch, base: &str, chat: Arc<crate::broker::ChatState>) -> Result<(), Problem> {
    let server = super::mcp::ToolServer::start(chat).await.map_err(|_| Problem::new(ProblemKind::Other, say!("The browser tools could not be started.")))?;
    let mut configuration = opencode::configuration(Some((&server.url(), &server.secret)), "Check.");
    configuration["providers"] = json!({"selancar-check": {"name": "check", "package": "@opencode/ai/providers/openai-compatible", "settings": {"baseURL": format!("{base}/v1"), "apiKey": "pretend"}, "models": {"check": {"name": "check"}}}});
    let allow = |pid| server.app.store(pid, std::sync::atomic::Ordering::SeqCst);
    let connection = opencode::Connection::open(&launch.program, &configuration, launch.login.as_deref(), &launch.folder, allow).await?;
    let result = say_ok_to_opencode(&connection, ("selancar-check", "check")).await;
    connection.end().await;
    result
}

async fn say_ok_to_opencode(connection: &opencode::Connection, model: (&str, &str)) -> Result<(), Problem> {
    connection.tools_ready().await?;
    let mut events = connection.events().await?;
    let session = connection.session(Some(model), None).await?;
    connection.say(&session, "ok", &json!([]), false).await?;
    while let Some(event) = events.next().await {
        if event["data"]["sessionID"] == session.as_str() && matches!(event["type"].as_str(), Some("session.execution.succeeded" | "session.execution.failed"))
        {
            break;
        }
    }
    connection.delete(&session).await;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn one_foreign_tool_is_enough_to_refuse() {
        let ok = |k, t: &[&str]| judge(k, &t.iter().map(|t| (*t).to_owned()).collect::<Vec<_>>()).is_ok();
        assert!(ok(AiKind::ClaudeCode, &["DeferredToolPlaceholder", "mcp__selancar__read_page"]));
        assert!(!ok(AiKind::ClaudeCode, &["mcp__selancar__read_page", "Bash"]));
        assert!(!ok(AiKind::ClaudeCode, &["mcp__other__read_page", "mcp__selancar__read_page"]));
        assert!(ok(AiKind::Codex, &["read_page"]));
        assert!(!ok(AiKind::Codex, &["read_page", "exec_command"]));
        assert!(!ok(AiKind::OpenCode, &["selancar_read_page", "shell"]));
        assert!(!ok(AiKind::OpenCode, &[]));
        assert!(ok(AiKind::Antigravity, &["mcp_selancar_read_page"]));
        assert!(!ok(AiKind::Antigravity, &["mcp_selancar_read_page", "manage_task"]));
        assert!(!ok(AiKind::GrokBuild, &["custom-user-tools-read_page", "web_search"]));
        assert!(!ok(AiKind::Muse, &["bash"]));
    }

    #[test]
    fn all_forms_of_tools_are_found() {
        let body = json!({"tools": [{"name": "a"}, {"type": "function", "function": {"name": "b"}}, {"type": "web_search_preview"}, {"type": "namespace", "name": "n", "tools": [{"name": "c"}]}],
            "input": [{"type": "additional_tools", "tools": [{"name": "d"}]}], "mcp_servers": [{"name": "x"}]});
        assert_eq!(names(&body), ["a", "b", "web_search_preview", "c", "d", "mcp_servers"]);
        let google = json!({"tools": [{"functionDeclarations": [{"name": "e"}, {"name": "f"}]}, {"googleSearch": {}}]});
        assert_eq!(names(&google), ["e", "f", "{\"googleSearch\":{}}"]);
    }
}
