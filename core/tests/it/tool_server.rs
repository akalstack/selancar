//! The private tool server lets only the app in that the core started.

use crate::world::World;
use selancar_ai::apps::mcp::ToolServer;
use selancar_ai::broker::{ChatState, Shared, Stop};
use selancar_ai::chat::{AiChoice, AiKind};
use selancar_ai::common::Common;
use selancar_ai::connectors::Hub;
use selancar_ai::gate::Mode;
use selancar_ai::store::{ApiStyle, Record};
use serde_json::{Value, json};
use std::process::Command;
use std::sync::Arc;
use std::sync::atomic::Ordering;

/// A chat without an engine, for the parts below it.
pub fn chat(folder: &std::path::Path, browser: Arc<crate::browser::Pretend>, mode: Mode) -> Arc<ChatState> {
    let (events, received) = tokio::sync::mpsc::unbounded_channel();
    std::mem::forget(received);
    let keys = Arc::new(crate::world::Keys::default());
    let common = Arc::new(Common::open(folder.join("below"), "first", &*keys).unwrap());
    let store = common.store("first").unwrap();
    let connectors = Hub::new(keys, &common);
    let (news, _) = tokio::sync::mpsc::unbounded_channel();
    let clock = Arc::new(selancar_ai::routines::time::SystemClock::default());
    let routines = selancar_ai::routines::Routines::open(store.routines_file(), clock, Default::default(), news);
    let shared =
        Shared { profile: "first".into(), common, browser, store, settings: Default::default(), events, connectors, routines, notes: Default::default() };
    let record = Record {
        id: "chat".into(),
        title: String::new(),
        created_at: 0,
        updated_at: 0,
        ai: AiChoice::app(AiKind::ClaudeCode),
        mode,
        messages: vec![],
        memory: Default::default(),
        summary: None,
        undo: Default::default(),
        connectors: vec![],
        routine: None,
        outside: None,
        waiting: vec![],
    };
    ChatState::new(Arc::new(shared), record)
}

fn list() -> Value {
    json!({"jsonrpc": "2.0", "id": 1, "method": "tools/list"})
}

/// The status, or 0 when the connection was closed without an answer.
async fn ask(url: &str, secret: &str, extra: &[(&str, &str)], body: &Value) -> (u16, Value) {
    let mut request = reqwest::Client::builder().no_proxy().build().unwrap().post(url).bearer_auth(secret).json(body);
    for (name, value) in extra {
        request = request.header(*name, *value);
    }
    match request.send().await {
        Ok(r) => (r.status().as_u16(), r.json().await.unwrap_or_default()),
        Err(_) => (0, Value::Null),
    }
}

#[tokio::test]
async fn only_the_started_app_gets_in() {
    let folder = tempfile::tempdir().unwrap();
    let server = ToolServer::start(chat(folder.path(), Default::default(), Mode::Auto)).await.unwrap();
    let (url, secret) = (server.url(), server.secret.clone());

    // Nobody was started yet, so nobody gets in, not even with the secret.
    assert_eq!(ask(&url, &secret, &[], &list()).await.0, 0);

    // Another program knows the secret, but it is not the app.
    let mut other = Command::new("/bin/sleep").arg("30").spawn().unwrap();
    server.app.store(other.id(), Ordering::SeqCst);
    assert_eq!(ask(&url, &secret, &[], &list()).await.0, 0);
    other.kill().unwrap();
    other.wait().unwrap();

    // The app itself, with everything right.
    server.app.store(std::process::id(), Ordering::SeqCst);
    let (status, body) = ask(&url, &secret, &[], &list()).await;
    assert_eq!(status, 200);
    assert!(body["result"]["tools"].as_array().unwrap().iter().any(|t| t["name"] == "read_page"));
    // The secret still counts, and a web page is noticed.
    assert_eq!(ask(&url, "wrong", &[], &list()).await.0, 403);
    assert_eq!(ask(&url, &secret, &[("origin", "https://evil.test")], &list()).await.0, 403);
    assert_eq!(ask(&url, &secret, &[("host", "evil.test")], &list()).await.0, 403);

    // Helpers of the app belong to it. The secret comes by the environment, as in real use.
    let script = format!(
        "curl -s -o /dev/null -w '%{{http_code}}' --noproxy '*' -H \"Authorization: Bearer $S\" -H 'content-type: application/json' -d '{}' {url}",
        list()
    );
    let out = tokio::process::Command::new("/bin/sh").args(["-c", &script]).env("S", &secret).output().await.unwrap();
    assert_eq!(String::from_utf8_lossy(&out.stdout), "200");
}

#[tokio::test]
async fn calls_only_work_during_an_answer_and_pass_the_gate() {
    let world = World::new(ApiStyle::OpenAi).await;
    let chat = chat(world.folder.path(), world.browser.clone(), Mode::ReadOnly);
    let server = ToolServer::start(chat).await.unwrap();
    server.app.store(std::process::id(), Ordering::SeqCst);
    let (url, secret) = (server.url(), server.secret.clone());
    let open = json!({"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "open_page", "arguments": {"url": "https://a.test/"}}});

    let (_, body) = ask(&url, &secret, &[], &open).await;
    assert!(body["result"]["isError"] == true && body.to_string().contains("No task is running"));
    server.open(Stop::default());
    let (_, body) = ask(&url, &secret, &[], &open).await;
    assert!(body["result"]["isError"] == true && body.to_string().contains("Read only"), "{body}");
    assert!(world.browser.log().is_empty());
    // Nothing else is there to be found.
    let (_, body) = ask(&url, &secret, &[], &json!({"jsonrpc": "2.0", "id": 1, "method": "resources/list"})).await;
    assert!(body["error"].is_object());
}
