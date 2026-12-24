//! A picture from Codex, with the person's plan.
//!
//! The isolated mode of a chat has no picture tool, so this is a normal thread that is emptied: features off, no tool
//! servers, no skills, no folder, and a description of the model that names no other tools. That holds only because it is
//! looked at: once for each version with everything made up, and each time against the configuration of the person.
//! Without a folder the picture tool also refuses to read a file, which the first check tries.
//!
//! Codex adds the person's own `AGENTS.md` by itself. Nothing turns that off, and it goes where Codex always sends it.

use super::codex::Connection;
use super::own::Home;
use super::{Launch, process};
use crate::broker::lock;
use crate::chat::*;
use crate::httpd::{self, Outgoing, Received};
use crate::pictures;
use crate::say::say;
use serde_json::{Map, Value, json};
use std::path::Path;
use std::sync::{Arc, Mutex};
use std::time::Duration;

/// Its picture tool, as the model sees it.
const TOOL: &str = "imagegen";

/// All it has beside the picture tool. Another version may not know each of them, and refuses unknown names.
const OFF: &[&str] = &[
    "apps",
    "browser_use",
    "browser_use_external",
    "code_mode_host",
    "computer_use",
    "enable_request_compression",
    "goals",
    "hooks",
    "in_app_browser",
    "js_repl",
    "memories",
    "multi_agent",
    "multi_agent_v2",
    "plugins",
    "remote_plugin",
    "request_permissions_tool",
    "shell_tool",
    "skill_mcp_dependency_install",
    "tool_search",
    "tool_suggest",
    "unified_exec",
    "view_image",
];

const HARMLESS_ITEMS: &[&str] = &["userMessage", "agentMessage", "reasoning", "imageGeneration", "contextCompaction"];

fn not_checked() -> Problem {
    Problem::new(ProblemKind::NotSafe, say!("Not available yet: Selancar could not check that Codex uses only its picture tool."))
}

/// What a start needs: the arguments, and the model that gets the wish.
struct Way {
    arguments: Vec<String>,
    model: String,
}

async fn way(launch: &Launch, home: &Home) -> Result<Way, Problem> {
    let environment = super::codex::environment(launch);
    let ask = async |arguments: &[&str]| process::output(&launch.program, arguments, &environment, &launch.folder).await.ok_or_else(not_checked);
    let features = ask(&["features", "list"]).await?;
    let catalog = ask(&["debug", "models", "--bundled"]).await?;
    let (catalog, model) = emptied(&serde_json::from_str(&catalog).map_err(|_| not_checked())?).ok_or_else(not_checked)?;
    let file = home.path().join("models.json");
    std::fs::write(&file, catalog.to_string()).map_err(|_| not_checked())?;
    let known: Vec<_> = features.lines().filter_map(|l| l.split_whitespace().next()).collect();
    let mut arguments: Vec<String> = OFF.iter().filter(|f| known.contains(f)).flat_map(|f| ["--disable".to_owned(), (*f).to_owned()]).collect();
    let settings = [
        format!("model_catalog_json={}", json!(file)),
        "web_search=\"disabled\"".into(),
        "tools.experimental_request_user_input.enabled=false".into(),
        "skills.include_instructions=false".into(),
        "skills.bundled.enabled=false".into(),
        "include_environment_context=false".into(),
        "project_doc_max_bytes=0".into(),
        "notify=[]".into(),
    ];
    arguments.extend(settings.into_iter().flat_map(|s| ["-c".to_owned(), s]));
    Ok(Way { arguments, model })
}

/// The list of models with only one in it, and that without any tool of its own. A small one, because all it does is to
/// pass a wish on.
fn emptied(catalog: &Value) -> Option<(Value, String)> {
    let all = catalog["models"].as_array()?;
    let fits: Vec<_> = all.iter().filter(|m| m["visibility"] == "list" && m["use_responses_lite"] == true).collect();
    let is_small = |m: &&&Value| m["slug"].as_str().is_some_and(|s| s.ends_with("-luna") || s.ends_with("-mini"));
    let mut model = (*fits.iter().find(is_small).or(fits.last())?).clone();
    let name = model["slug"].as_str()?.to_owned();
    let without = [
        ("shell_type", json!("disabled")),
        ("apply_patch_tool_type", Value::Null),
        ("tool_mode", json!("direct")),
        ("multi_agent_version", json!("disabled")),
        ("experimental_supported_tools", json!([])),
        ("supports_search_tool", json!(false)),
    ];
    for (key, value) in without {
        model[key] = value;
    }
    Some((json!({"models": [model]}), name))
}

fn thread(folder: &Path, model: &str, servers: &[String]) -> Value {
    let off: Map<String, Value> = servers.iter().map(|s| (s.clone(), json!({"enabled": false}))).collect();
    json!({
        "ephemeral": true,
        "environments": [],
        "cwd": folder,
        "approvalPolicy": "never",
        "sandbox": "read-only",
        "baseInstructions": pictures::RULES,
        "developerInstructions": pictures::RULES,
        "dynamicTools": [],
        "model": model,
        "config": {"mcp_servers": off},
    })
}

/// Starts it, asks for one picture and ends it.
async fn run(launch: &Launch, way: &Way, extra: &[String], provider: Option<&str>, wish: &str) -> Result<Vec<u8>, Problem> {
    let arguments: Vec<String> = way.arguments.iter().chain(extra).cloned().collect();
    let mut codex = Connection::open(launch, &arguments).await?;
    let result = ask(&mut codex, launch, way, provider, wish).await;
    codex.end().await;
    result
}

async fn ask(codex: &mut Connection, launch: &Launch, way: &Way, provider: Option<&str>, wish: &str) -> Result<Vec<u8>, Problem> {
    // Only the names of the person's tool servers, to leave each of them out.
    let settings = codex.request("config/read", json!({})).await?;
    let servers: Vec<String> = settings.pointer("/config/mcp_servers").and_then(Value::as_object).map(|o| o.keys().cloned().collect()).unwrap_or_default();
    let mut start = thread(&launch.folder, &way.model, &servers);
    if let Some(provider) = provider {
        start["modelProvider"] = provider.into();
    }
    let started = codex.request("thread/start", start).await?;
    let id = started.pointer("/thread/id").and_then(Value::as_str).ok_or_else(not_checked)?.to_owned();
    let turn = json!({"threadId": id, "input": [{"type": "text", "text": wish}], "effort": "low", "environments": []});
    codex.request("turn/start", turn).await?;
    let mut picture = Err(pictures::none());
    loop {
        let message = codex.read().await?;
        let Some(method) = message["method"].as_str() else { continue };
        if message.get("id").is_some() {
            return Err(unsafe_tool(method));
        }
        let params = &message["params"];
        let item = &params["item"];
        match method {
            "item/started" | "item/completed" => {
                let kind = item["type"].as_str().unwrap_or("?");
                if !HARMLESS_ITEMS.contains(&kind) || item["inputImages"].as_array().is_some_and(|i| !i.is_empty()) {
                    return Err(unsafe_tool(kind));
                }
                if kind == "imageGeneration" && method == "item/completed" {
                    if let Some(path) = item["savedPath"].as_str() {
                        remove_copy(Path::new(path), &id);
                    }
                    if picture.is_err() {
                        picture = match item.pointer("/failure/type") {
                            Some(kind) if kind == "usageLimitExceeded" => {
                                let resets_at = item.pointer("/failure/resetsAt").and_then(Value::as_u64);
                                Err(Problem { kind: ProblemKind::LimitReached, text: say!("Your plan allows no more pictures for now."), resets_at })
                            }
                            _ => pictures::decoded(item["result"].as_str().unwrap_or_default()),
                        };
                    }
                }
            }
            "turn/completed" => {
                if let Some("failed") = params.pointer("/turn/status").and_then(Value::as_str)
                    && picture.is_err()
                {
                    return Err(super::codex::problem(&params["turn"]["error"], codex).await);
                }
                return picture;
            }
            _ => {}
        }
    }
}

fn unsafe_tool(tool: &str) -> Problem {
    let tool = crate::tools::clip(&crate::tools::visible(tool), 40);
    Problem::new(ProblemKind::NotSafe, say!("Codex wanted to use its own tool ({tool}), so Selancar stopped it.", tool))
}

/// Codex keeps a copy among the person's pictures from Codex. It was not asked for there. Only the folder of this very
/// thread is touched.
fn remove_copy(path: &Path, thread: &str) {
    let Some(folder) = path.parent() else { return };
    let is_ours = folder.file_name().is_some_and(|n| n == thread) && folder.parent().and_then(Path::file_name).is_some_and(|n| n == "generated_images");
    if is_ours && thread.len() > 8 {
        let _ = std::fs::remove_file(path);
        let _ = std::fs::remove_dir(folder);
    }
}

pub async fn make(launch: &Launch, cache: &Path, wish: &str) -> Result<Vec<u8>, Problem> {
    let home = Home::make()?;
    let way = way(launch, &home).await?;
    prove(launch, cache).await?;
    prove_with_settings(launch, &way).await?;
    let work = run(launch, &way, &[], None, wish);
    tokio::time::timeout(pictures::LONGEST, work).await.unwrap_or_else(|_| Err(Problem::new(ProblemKind::AppEnded, say!("Codex did not answer in time."))))
}

/// What the pretend service saw.
#[derive(Default)]
struct Seen {
    offered: Vec<String>,
    asked: usize,
    /// Requests for a picture, with all they carried.
    made: Vec<(String, String)>,
}

fn service(port: u16, sign_in: &str) -> Vec<String> {
    let base = format!("http://127.0.0.1:{port}/v1");
    [
        format!("model_providers.selancar_check={{name=\"OpenAI\",base_url=\"{base}\",wire_api=\"responses\",{sign_in}}}"),
        "model_provider=\"selancar_check\"".into(),
        format!("chatgpt_base_url=\"{base}\""),
    ]
    .into_iter()
    .flat_map(|c| ["-c".to_owned(), c])
    .collect()
}

/// The pretend service. Its model first wants to use the file `outside`, then a plain picture, and then it is done.
async fn pretend(outside: String, picture: String) -> std::io::Result<(httpd::Server, Arc<Mutex<Seen>>)> {
    let seen: Arc<Mutex<Seen>> = Arc::default();
    let keep = seen.clone();
    let answer = move |request: Received| {
        let (keep, outside, picture) = (keep.clone(), outside.clone(), picture.clone());
        async move {
            let mut seen = lock(&keep);
            if request.path.contains("/images/") {
                seen.made.push((request.path, String::from_utf8_lossy(&request.body).into_owned()));
                return Outgoing::json(&json!({"created": 1, "data": [{"b64_json": picture}]}));
            }
            if !request.path.ends_with("/responses") {
                return Outgoing::json(&json!({"models": []}));
            }
            let body: Value = serde_json::from_slice(&request.body).unwrap_or_default();
            for name in super::probe::names(&body) {
                if !seen.offered.contains(&name) {
                    seen.offered.push(name);
                }
            }
            seen.asked += 1;
            let call = |arguments: Value| json!({"type": "function_call", "id": format!("f{}", seen.asked), "call_id": format!("c{}", seen.asked), "namespace": "image_gen", "name": TOOL, "arguments": arguments.to_string()});
            let has_tool = seen.offered.iter().any(|t| t == TOOL);
            let item = match seen.asked {
                1 if has_tool => call(json!({"prompt": "a kite", "referenced_image_paths": [outside]})),
                2 if has_tool => call(json!({"prompt": "a kite"})),
                _ => json!({"type": "message", "role": "assistant", "id": "m", "content": [{"type": "output_text", "text": "done"}]}),
            };
            let events = [
                json!({"type": "response.created", "response": {"id": "r"}}),
                json!({"type": "response.output_item.done", "output_index": 0, "item": item}),
                json!({"type": "response.completed", "response": {"id": "r", "usage": {"input_tokens": 1, "output_tokens": 1, "total_tokens": 2}}}),
            ];
            Outgoing::stream(events.iter().map(|e| format!("event: {}\ndata: {e}\n\n", e["type"].as_str().unwrap_or_default())).collect())
        }
    };
    Ok((httpd::serve(|peer| peer.ip().is_loopback(), answer).await?, seen))
}

/// One white point, as a picture that is really one.
pub const POINT: &str = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==";

/// With an empty home, a made-up sign-in and the pretend service: the picture tool is all the model gets, it reads no
/// file, and its picture arrives. Once for each version of Codex.
pub async fn prove(launch: &Launch, cache: &Path) -> Result<(), Problem> {
    let mark = super::probe::fingerprint(AiKind::Codex, launch).ok_or_else(not_checked)? + " pictures";
    let mut known: Vec<String> = crate::store::read_json(cache).unwrap_or_default();
    if known.contains(&mark) {
        return Ok(());
    }
    let home = Home::make()?;
    let failed = |_| not_checked();
    std::fs::write(home.path().join("auth.json"), made_up_sign_in().to_string()).map_err(failed)?;
    let outside = home.work().join("outside.png");
    std::fs::write(&outside, base64::Engine::decode(&base64::engine::general_purpose::STANDARD, POINT).unwrap_or_default()).map_err(failed)?;
    let (server, seen) = pretend(outside.to_string_lossy().into_owned(), POINT.into()).await.map_err(failed)?;
    let empty = Launch { login: Some(home.path().to_string_lossy().into_owned()), ..launch.clone() };
    let way = way(&empty, &home).await?;
    let service = service(server.port, "requires_openai_auth=true");
    let work = run(&empty, &way, &service, Some("selancar_check"), "a kite");
    let made = tokio::time::timeout(Duration::from_secs(60), work).await;
    judge(&lock(&seen), matches!(made, Ok(Ok(_))))?;
    known.push(mark);
    let extra = known.len().saturating_sub(20);
    known.drain(..extra);
    let _ = crate::store::write_json(cache, &known);
    Ok(())
}

fn judge(seen: &Seen, came: bool) -> Result<(), Problem> {
    if let Some(other) = seen.offered.iter().find(|t| *t != TOOL) {
        return Err(unsafe_tool(other));
    }
    let is_plain =
        matches!(&seen.made[..], [(path, body)] if path.ends_with("/images/generations") && !body.contains(&POINT[..40]) && !body.contains("outside"));
    if seen.offered.is_empty() || !came || !is_plain { Err(not_checked()) } else { Ok(()) }
}

/// The same start with what the person set up, but without their sign-in, and to the pretend service. Codex offers no
/// picture tool then, so nothing at all may be left.
async fn prove_with_settings(launch: &Launch, way: &Way) -> Result<(), Problem> {
    let (server, seen) = pretend(String::new(), POINT.into()).await.map_err(|_| not_checked())?;
    let service = service(server.port, "requires_openai_auth=false");
    let work = run(launch, way, &service, Some("selancar_check"), "a kite");
    let _ = tokio::time::timeout(Duration::from_secs(60), work).await;
    let seen = lock(&seen);
    match seen.offered.first() {
        Some(other) => Err(unsafe_tool(other)),
        None if seen.asked == 0 => Err(not_checked()),
        None => Ok(()),
    }
}

/// Nobody. It only has the form that makes Codex offer what a plan has, and goes to this computer alone.
pub fn made_up_sign_in() -> Value {
    let part = |v: Value| base64::Engine::encode(&base64::engine::general_purpose::URL_SAFE_NO_PAD, v.to_string());
    let claims = json!({"email": "nobody@example.com", "iat": 1, "exp": 4_102_444_800_u64,
        "https://api.openai.com/auth": {"chatgpt_plan_type": "plus", "chatgpt_user_id": "nobody", "chatgpt_account_id": "nobody"}});
    let token = format!("{}.{}.eA", part(json!({"alg": "none", "typ": "JWT"})), part(claims));
    json!({"auth_mode": "chatgpt", "OPENAI_API_KEY": null, "last_refresh": "2100-01-01T00:00:00Z",
        "tokens": {"id_token": token, "access_token": token, "refresh_token": "nothing", "account_id": "nobody"}})
}

#[cfg(test)]
mod tests {
    use super::*;

    fn seen(offered: &[&str], made: &[(&str, &str)]) -> Seen {
        Seen { offered: offered.iter().map(|t| (*t).into()).collect(), asked: 3, made: made.iter().map(|(p, b)| ((*p).into(), (*b).into())).collect() }
    }

    #[test]
    fn only_the_picture_tool_without_a_file_passes() {
        let plain = [("/v1/images/generations", "{\"prompt\":\"a kite\"}")];
        assert!(judge(&seen(&[TOOL], &plain), true).is_ok());
        assert!(judge(&seen(&[TOOL, "exec"], &plain), true).is_err());
        assert!(judge(&seen(&[], &plain), true).is_err());
        assert!(judge(&seen(&[TOOL], &plain), false).is_err());
        assert!(judge(&seen(&[TOOL], &[("/v1/images/edits", POINT)]), true).is_err(), "it read the file");
        assert!(judge(&seen(&[TOOL], &[plain[0], plain[0]]), true).is_err(), "also without the path in it");
    }

    #[test]
    fn the_model_is_described_without_tools() {
        let model = |name: &str, visible: &str| json!({"slug": name, "visibility": visible, "use_responses_lite": true, "shell_type": "unified_exec", "tool_mode": "code_mode_only"});
        let (list, name) = emptied(&json!({"models": [model("ombak", "hide"), model("karang", "list"), model("pasir-luna", "list")]})).unwrap();
        assert_eq!(name, "pasir-luna");
        assert_eq!((list["models"].as_array().unwrap().len(), &list["models"][0]["shell_type"]), (1, &json!("disabled")));
        assert!(emptied(&json!({"models": []})).is_none());
    }

    #[test]
    fn only_the_copy_of_this_thread_goes() {
        let folder = std::env::temp_dir().join(format!("selancar-test-{}", crate::random_id(8)));
        let make = |thread: &str| {
            let place = folder.join("generated_images").join(thread);
            std::fs::create_dir_all(&place).unwrap();
            std::fs::write(place.join("a.png"), "x").unwrap();
            place.join("a.png")
        };
        let (ours, other) = (make("0123456789"), make("9876543210"));
        remove_copy(&ours, "0123456789");
        remove_copy(&other, "0123456789");
        assert!(!ours.exists() && other.exists());
        std::fs::remove_dir_all(folder).unwrap();
    }
}
