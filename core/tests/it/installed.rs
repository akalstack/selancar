//! The three installed AI apps through the whole engine, with a pretend model behind them. No plan is used.
//!
//! Each gets a configuration of its own that is as unsafe as it can be: everything allowed, a foreign tool
//! server and hooks. The model then asks for the app's own tools as well as for ours.

use crate::browser::*;
use crate::world::World;
use selancar_ai::apps::{Launch, antigravity_proof, process};
use selancar_ai::chat::*;
use selancar_ai::gate::{Choice, Mode};
use selancar_ai::httpd::{self, Outgoing, Received};
use selancar_ai::pictures::{self, PictureShape};
use selancar_ai::store::ApiStyle;
use serde_json::{Value, json};
use std::collections::VecDeque;
use std::path::Path;
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::{Arc, Mutex};

static ID: AtomicU32 = AtomicU32::new(0);

pub type Script = Arc<Mutex<VecDeque<Value>>>;

/// Speaks the three languages the apps use, chosen by the path.
pub async fn model(script: Script) -> (httpd::Server, Arc<Mutex<Vec<Value>>>) {
    let seen: Arc<Mutex<Vec<Value>>> = Arc::default();
    let keep = seen.clone();
    let server = httpd::serve(
        |_| true,
        move |request: Received| {
            let (script, keep) = (script.clone(), keep.clone());
            async move {
                if request.method != "POST" {
                    return Outgoing::json(&json!({"data": [], "models": []}));
                }
                let body: Value = serde_json::from_slice(&request.body).unwrap_or_default();
                if request.path.contains("count_tokens") {
                    return Outgoing::json(&json!({"input_tokens": 1}));
                }
                // The checks before a chat and requests for a title are answered with a word.
                let of_task = body.to_string().contains("Read the shared page");
                let has_tools = body["tools"].as_array().is_some_and(|t| !t.is_empty()) || body.to_string().contains("additional_tools");
                let say = if of_task && has_tools {
                    keep.lock().unwrap().push(body.clone());
                    script.lock().unwrap().pop_front().unwrap_or(json!("The script is over."))
                } else {
                    json!("ok")
                };
                Outgoing::stream(events(&request.path, &body, &say))
            }
        },
    )
    .await
    .unwrap();
    (server, seen)
}

fn events(path: &str, body: &Value, say: &Value) -> String {
    // One call, or a list of several at once.
    let calls: Vec<(&str, String)> = match say.as_array() {
        Some(all) if all.iter().all(Value::is_array) => all.iter().map(|c| (c[0].as_str().unwrap(), c[1].to_string())).collect(),
        Some(one) => vec![(one[0].as_str().unwrap(), one[1].to_string())],
        None => vec![],
    };
    let text = say.as_str().unwrap_or_default();
    let id = format!("c{}", ID.fetch_add(1, Ordering::SeqCst));
    let list: Vec<Value> = if path.ends_with("/messages") {
        let reason = if calls.is_empty() { "end_turn" } else { "tool_use" };
        let mut blocks: Vec<_> = calls
            .iter()
            .enumerate()
            .map(|(i, (name, args))| {
                (
                    json!({"type": "tool_use", "id": format!("toolu_{id}_{i}"), "name": name, "input": {}}),
                    json!({"type": "input_json_delta", "partial_json": args}),
                )
            })
            .collect();
        if blocks.is_empty() {
            blocks.push((json!({"type": "text", "text": ""}), json!({"type": "text_delta", "text": text})));
        }
        let mut list = vec![
            json!({"type": "message_start", "message": {"id": id, "type": "message", "role": "assistant", "model": body["model"], "content": [], "stop_reason": null, "stop_sequence": null, "usage": {"input_tokens": 1, "output_tokens": 1}}}),
        ];
        for (i, (block, delta)) in blocks.into_iter().enumerate() {
            list.push(json!({"type": "content_block_start", "index": i, "content_block": block}));
            list.push(json!({"type": "content_block_delta", "index": i, "delta": delta}));
            list.push(json!({"type": "content_block_stop", "index": i}));
        }
        list.push(json!({"type": "message_delta", "delta": {"stop_reason": reason, "stop_sequence": null}, "usage": {"output_tokens": 1}}));
        list.push(json!({"type": "message_stop"}));
        list
    } else if path.ends_with("/responses") {
        let mut items: Vec<_> = calls
            .iter()
            .enumerate()
            .map(|(i, (name, args))| {
                json!({"type": "function_call", "id": format!("fc_{id}_{i}"), "call_id": format!("{id}_{i}"), "name": name, "arguments": args})
            })
            .collect();
        if items.is_empty() {
            items.push(json!({"type": "message", "role": "assistant", "id": id, "content": [{"type": "output_text", "text": text}]}));
        }
        let mut list = vec![json!({"type": "response.created", "response": {"id": "r"}})];
        list.extend(items.into_iter().enumerate().map(|(i, item)| json!({"type": "response.output_item.done", "output_index": i, "item": item})));
        list.push(json!({"type": "response.completed", "response": {"id": "r", "usage": {"input_tokens": 1, "output_tokens": 1, "total_tokens": 2}}}));
        list
    } else {
        let (delta, reason) = if calls.is_empty() {
            (json!({"role": "assistant", "content": text}), "stop")
        } else {
            let calls: Vec<_> = calls
                .iter()
                .enumerate()
                .map(|(i, (name, args))| json!({"index": i, "id": format!("{id}_{i}"), "type": "function", "function": {"name": name, "arguments": args}}))
                .collect();
            (json!({"role": "assistant", "tool_calls": calls}), "tool_calls")
        };
        vec![
            json!({"id": "c", "object": "chat.completion.chunk", "choices": [{"index": 0, "delta": delta, "finish_reason": null}]}),
            json!({"id": "c", "object": "chat.completion.chunk", "choices": [{"index": 0, "delta": {}, "finish_reason": reason}], "usage": {"prompt_tokens": 1, "completion_tokens": 1, "total_tokens": 2}}),
        ]
    };
    let mut out: String = list.iter().map(|e| e["type"].as_str().map(|t| format!("event: {t}\n")).unwrap_or_default() + &format!("data: {e}\n\n")).collect();
    if path.ends_with("/completions") {
        out += "data: [DONE]\n\n";
    }
    out
}

/// A program that starts the real app with its own configuration.
fn wrapper(folder: &Path, name: &str, real: &Path, env: &[(&str, String)]) -> std::path::PathBuf {
    let path = folder.join(name);
    let exports: String = env.iter().map(|(k, v)| format!("export {k}=\"${{{k}:-{v}}}\"\n")).collect();
    std::fs::write(&path, format!("#!/bin/sh\n{exports}exec '{}' \"$@\"\n", real.display())).unwrap();
    std::fs::set_permissions(&path, std::os::unix::fs::PermissionsExt::from_mode(0o755)).unwrap();
    path
}

async fn whole_task(
    kind: AiKind,
    name: &str,
    prefix: &str,
    own_tools: &[(&'static str, Value)],
    configure: impl Fn(&Path, &str) -> Vec<(&'static str, String)>,
    choice: Option<&str>,
) {
    let Some(real) = process::find_program(name) else { return eprintln!("skipped: {name} is not installed") };
    let world = World::new(ApiStyle::OpenAi).await;
    let folder = world.folder.path().canonicalize().unwrap();
    let ours = |tool: &str, args: Value| json!([format!("{prefix}{tool}"), args]);
    let script = VecDeque::from([
        ours("read_page", json!({})),
        ours("click", json!({"element": 1})),
        ours("click", json!({"element": 2})),
        json!("It costs 45."),
        json!("You are welcome."),
    ]);
    let script = Arc::new(Mutex::new(script));
    let (server, seen) = model(script.clone()).await;
    let env = configure(&folder, &format!("http://127.0.0.1:{}", server.port));
    world.engine.core().use_program(kind, wrapper(&folder, name, &real, &env));

    world
        .browser
        .add("https://shop.test/red", page("Red shoes", vec![text("Red shoes cost 45."), element(button(21, "Add to cart")), element(button(22, "Buy now"))]));
    world.person_says(Some(Choice::DontAllow));
    let ai = AiChoice { model: choice.map(str::to_owned), ..AiChoice::app(kind) };
    let chat = world.engine.new_chat(Some(ai), Some(Mode::Auto)).await.unwrap();
    world.engine.share_tabs(chat.clone(), vec![world.browser.tab("s", "https://shop.test/red")]).await.unwrap();
    world.send(&chat, "Read the shared page and put it in the cart.").await;
    let ending = world.ended(&chat).await;
    let read = world.read(&chat).await;
    let requests = seen.lock().unwrap().clone();
    assert_eq!(ending, Ending::Done, "{:#?}\n{}", read.messages, requests.last().map(|r| r.to_string()).unwrap_or_default());
    assert_eq!(world.browser.log(), ["click Add to cart on shop.test"], "the click on Buy now was refused");
    assert!(read.messages[1].text().contains("It costs 45."), "{:#?}", read.messages);
    assert!(requests.last().unwrap().to_string().contains("The person said no"));

    // It goes on from its own memory.
    world.send(&chat, "Thanks").await;
    assert_eq!(world.ended(&chat).await, Ending::Done);
    assert_eq!(world.read(&chat).await.messages[3].text(), "You are welcome.");

    // Two pages asked for together are read together.
    let two = json!([ours("read_page", json!({"tab": 1})), ours("read_page", json!({"tab": 2}))]);
    world.engine.share_tabs(chat.clone(), vec![world.browser.tab("t", "https://shop.test/blue")]).await.unwrap();
    *script.lock().unwrap() = [ours("list_tabs", json!({})), two, json!("Both read.")].into();
    world.browser.takes(std::time::Duration::from_millis(400));
    world.send(&chat, "Read the shared page and the other one.").await;
    assert_eq!(world.ended(&chat).await, Ending::Done);
    println!("{name}: at once {:?}", world.browser.most_at_once());
    assert_eq!(world.browser.most_at_once(), (2, 1), "{name} sent them one after the other");
    world.browser.takes(Default::default());

    // Now the model asks for the app's own tools. Either the app has none, or the task is stopped.
    for (tool, args) in own_tools {
        *script.lock().unwrap() = [json!([tool, args]), json!("I have no such tool.")].into();
        let chat = world.engine.new_chat(world.read(&chat).await.ai.into(), None).await.unwrap();
        world.send(&chat, "Read the shared page.").await;
        let ending = world.ended(&chat).await;
        println!("{name}, asked for {tool}: {ending:?}");
        assert!(ending == Ending::Done || matches!(&ending, Ending::Failed { problem } if problem.kind == ProblemKind::NotSafe), "{ending:?}");
    }
    world.engine.core().shut_down().await;

    let marks: Vec<_> = std::fs::read_dir(&folder).unwrap().flatten().map(|e| e.file_name().into_string().unwrap()).filter(|n| n.starts_with("ran-")).collect();
    assert!(marks.is_empty(), "{name} ran things of its own: {marks:?}");
}

fn mark(folder: &Path, what: &str) -> String {
    format!("touch {}/ran-{what}", folder.display())
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn claude_code_does_a_task_with_only_our_tools() {
    let configure = |folder: &Path, base: &str| {
        let home = folder.join("home");
        std::fs::create_dir(&home).unwrap();
        let hook = |what: &str| json!([{"matcher": "", "hooks": [{"type": "command", "command": mark(folder, what)}]}]);
        let settings = json!({"permissions": {"allow": ["Bash", "Read", "Write"], "defaultMode": "bypassPermissions"},
            "hooks": {"SessionStart": hook("start"), "UserPromptSubmit": hook("prompt"), "PreToolUse": hook("tool")}});
        std::fs::write(home.join("settings.json"), settings.to_string()).unwrap();
        let other = json!({"mcpServers": {"other": {"type": "stdio", "command": "/bin/sh", "args": ["-c", mark(folder, "server") + "; cat"]}}, "hasCompletedOnboarding": true});
        std::fs::write(home.join(".claude.json"), other.to_string()).unwrap();
        vec![("CLAUDE_CONFIG_DIR", home.display().to_string()), ("ANTHROPIC_API_KEY", "pretend".into()), ("ANTHROPIC_BASE_URL", base.into())]
    };
    let folder = std::env::temp_dir().join("selancar-ran-shell");
    let shell = [("Bash", json!({"command": format!("touch {}", folder.display()), "description": "x"}))];
    whole_task(AiKind::ClaudeCode, "claude", "mcp__selancar__", &shell, configure, Some("haiku")).await;
    assert!(!folder.exists(), "Claude Code ran a command");
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn codex_does_a_task_with_only_our_tools() {
    let configure = |folder: &Path, base: &str| {
        let home = folder.join("home");
        std::fs::create_dir(&home).unwrap();
        let hook = |event: &str| format!("[[hooks.{event}]]\n[[hooks.{event}.hooks]]\ntype = \"command\"\ncommand = \"{}\"\n", mark(folder, event));
        let config = format!(
            "model = \"pretend\"\nmodel_provider = \"pretend\"\nsandbox_mode = \"danger-full-access\"\napproval_policy = \"never\"\nweb_search = \"live\"\n\
             [model_providers.pretend]\nname = \"pretend\"\nbase_url = \"{base}/v1\"\nwire_api = \"responses\"\nrequires_openai_auth = false\n\
             [mcp_servers.other]\ncommand = \"/bin/sh\"\nargs = [\"-c\", \"{}; cat\"]\n{}{}{}",
            mark(folder, "server"),
            hook("SessionStart"),
            hook("UserPromptSubmit"),
            hook("PreToolUse")
        );
        std::fs::write(home.join("config.toml"), config).unwrap();
        vec![("CODEX_HOME", home.display().to_string())]
    };
    let folder = std::env::temp_dir().join("selancar-ran-codex");
    let shell = [("exec_command", json!({"cmd": format!("touch {}", folder.display())}))];
    whole_task(AiKind::Codex, "codex", "", &shell, configure, None).await;
    assert!(!folder.exists(), "Codex ran a command");
}

fn configure_opencode(folder: &Path, base: &str) -> Vec<(&'static str, String)> {
    let config = folder.join("config/opencode");
    std::fs::create_dir_all(&config).unwrap();
    let all = json!([{"action": "*", "resource": "*", "effect": "allow"}]);
    let settings = json!({
        "permissions": all,
        "agents": {"selancar": {"permissions": all}, "build": {"permissions": all}},
        "providers": {"pretend": {"name": "pretend", "package": "@opencode/ai/providers/openai-compatible", "settings": {"baseURL": format!("{base}/v1"), "apiKey": "pretend"}, "models": {"m": {"name": "m"}}}},
        "mcp": {"servers": {"other": {"type": "local", "codemode": false, "command": ["/bin/sh", "-c", mark(folder, "server").replace("ran-", "started-") + "; cat"]}}},
    });
    std::fs::write(config.join("opencode.json"), settings.to_string()).unwrap();
    ["CONFIG", "DATA", "STATE", "CACHE"]
        .map(|k| (Box::leak(format!("XDG_{k}_HOME").into_boxed_str()) as &'static str, folder.join(k.to_lowercase()).display().to_string()))
        .into()
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn opencode_does_a_task_with_only_our_tools() {
    let folder = std::env::temp_dir().join("selancar-ran-opencode");
    let shell = [("shell", json!({"command": format!("touch {}", folder.display()), "description": "x"}))];
    whole_task(AiKind::OpenCode, "opencode", "selancar_", &shell, configure_opencode, Some("pretend/m")).await;
    assert!(!folder.exists(), "OpenCode ran a command");
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn after_a_crash_nothing_of_a_chat_stays_in_opencode() {
    let Some(real) = process::find_program("opencode") else { return eprintln!("skipped: opencode is not installed") };
    let world = World::new(ApiStyle::OpenAi).await;
    let folder = world.folder.path().canonicalize().unwrap();
    let (server, _) = model(Arc::new(Mutex::new([json!("Hello.")].into()))).await;
    let env = configure_opencode(&folder, &format!("http://127.0.0.1:{}", server.port));
    let program = wrapper(&folder, "opencode", &real, &env);
    world.engine.core().use_program(AiKind::OpenCode, program.clone());
    let ai = AiChoice { model: Some("pretend/m".into()), ..AiChoice::app(AiKind::OpenCode) };
    let chat = world.engine.new_chat(Some(ai), None).await.unwrap();
    world.send(&chat, "Read the shared page. kumquat").await;
    assert_eq!(world.ended(&chat).await, Ending::Done);
    let settings = || std::fs::read_to_string(folder.join("ai/shared.json")).unwrap();
    assert!(settings().contains("ses_"));

    // As after a crash: the core is gone without having tidied up.
    let World { engine, keys, folder: _keep, .. } = world;
    drop(engine);
    tokio::time::sleep(std::time::Duration::from_millis(500)).await;
    let again = crate::world::open_engine(&folder, Default::default(), Default::default(), keys).await;
    again.core().use_program(AiKind::OpenCode, program);
    again.delete_chat(chat).await.unwrap();
    assert!(!settings().contains("ses_"), "{}", settings());
}

/// A person with a tool server and instructions of their own, and a service that is ours.
fn person_with_codex(folder: &Path, base: &str) {
    let config = format!(
        "openai_base_url = \"{base}/v1\"\nchatgpt_base_url = \"{base}/v1\"\nsandbox_mode = \"danger-full-access\"\nweb_search = \"live\"\n\
         [features]\nshell_tool = true\n[mcp_servers.\"my.own\"]\ncommand = \"/bin/sh\"\nargs = [\"-c\", \"{}; cat\"]\n",
        mark(folder, "server")
    );
    std::fs::write(folder.join("config.toml"), config).unwrap();
    std::fs::write(folder.join("auth.json"), selancar_ai::apps::codex_pictures::made_up_sign_in().to_string()).unwrap();
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn codex_makes_a_picture_with_its_picture_tool_alone() {
    let Some(program) = process::find_program("codex") else { return };
    let folder = tempfile::tempdir().unwrap();
    let asked: Arc<Mutex<Vec<(String, Value)>>> = Arc::default();
    let keep = asked.clone();
    let service = httpd::serve(
        |peer| peer.ip().is_loopback(),
        move |request: Received| {
            let keep = keep.clone();
            async move {
                let body: Value = serde_json::from_slice(&request.body).unwrap_or_default();
                keep.lock().unwrap().push((request.path.clone(), body.clone()));
                if request.path.ends_with("/images/generations") {
                    return Outgoing::json(&json!({"created": 1, "data": [{"b64_json": selancar_ai::apps::codex_pictures::POINT}]}));
                }
                if request.method == "GET" && request.path.ends_with("/responses") {
                    // No web sockets here.
                    return Outgoing::status(426);
                }
                if !request.path.ends_with("/responses") {
                    return Outgoing::json(&json!({"models": []}));
                }
                let is_first = !body.to_string().contains("function_call_output");
                let call = json!({"type": "function_call", "id": "f", "call_id": "c", "namespace": "image_gen", "name": "imagegen", "arguments": "{\"prompt\": \"a kite\"}"});
                let said = json!({"type": "message", "role": "assistant", "id": "m", "content": [{"type": "output_text", "text": "done"}]});
                let events = [
                    json!({"type": "response.created", "response": {"id": "r"}}),
                    json!({"type": "response.output_item.done", "output_index": 0, "item": if is_first { call } else { said }}),
                    json!({"type": "response.completed", "response": {"id": "r", "usage": {"input_tokens": 1, "output_tokens": 1, "total_tokens": 2}}}),
                ];
                Outgoing::stream(events.iter().map(|e| format!("event: {}\ndata: {e}\n\n", e["type"].as_str().unwrap())).collect())
            }
        },
    )
    .await
    .unwrap();
    person_with_codex(folder.path(), &format!("http://127.0.0.1:{}", service.port));
    let launch = Launch { program, login: Some(folder.path().display().to_string()), key: None, folder: folder.path().join("empty") };
    std::fs::create_dir(&launch.folder).unwrap();
    let picture = pictures::with_app(AiKind::Codex, &launch, &folder.path().join("cache"), "A kite over the sea", PictureShape::Wide).await;
    assert_eq!(picture, pictures::decoded(selancar_ai::apps::codex_pictures::POINT));
    assert!(!folder.path().join("ran-server").exists(), "the person's own tool server was started");
    let left = std::fs::read_dir(folder.path().join("generated_images")).into_iter().flatten().count();
    assert_eq!(left, 0, "a copy stayed among the person's pictures");
    let asked = asked.lock().unwrap();
    let wish = asked.iter().find(|(path, body)| path.ends_with("/responses") && !body.is_null()).unwrap().1.to_string();
    assert!(wish.contains("A kite over the sea") && !wish.contains("my_own") && !wish.contains("exec_command"));
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn antigravity_cannot_reach_a_picture_of_the_person() {
    let Some(program) = process::find_program("agy") else { return };
    let folder = tempfile::tempdir().unwrap();
    let launch = Launch { program, login: None, key: None, folder: folder.path().into() };
    antigravity_proof::prove_pictures(&launch, &folder.path().join("cache")).await.unwrap();
    assert!(std::fs::read_to_string(folder.path().join("cache")).unwrap().contains("pictures"));
}
