//! Grok Build, through the SDK its maker publishes for building it into other products.
//!
//! The SDK is JavaScript and may not be passed on, so Selancar gets it from the maker's package after a click, together
//! with the Node in it (see `get.rs`). `grok.mjs` runs it, once for each chat, and talks to us over lines of JSON. Our
//! tools go over the same lines, so there is no server for them and no other program can see them. What the SDK could do
//! beside them is closed in `grok.mjs` and by Node itself, and `grok_proof.rs` tries it out.

use super::own::Home;
use super::pipe::{Pipe, answer, not_signed_in, unsafe_tool};
use super::{Launch, ModelInfo, is_ours, is_slip, process};
use crate::backend::*;
use crate::broker::Reply;
use crate::chat::*;
use crate::say::say;
use crate::tools::{self, Tool};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::path::Path;

const KIND: AiKind = AiKind::GrokBuild;
const HELPER: &str = include_str!("grok.mjs");
/// The name the SDK gives the server of tools that a program adds.
pub const SERVER: &str = "custom-user-tools";
/// A plan with nothing to choose has this model only.
const ONLY_AUTO: &str = "default";
/// The model that picks one by itself.
const AUTO: &str = "auto-smart";

/// Node lets the helper read the SDK and its own empty home, write there, and start nothing.
fn arguments(sdk: &Path, home: &Path) -> Vec<String> {
    vec![
        "--permission".into(),
        format!("--allow-fs-read={}", sdk.display()),
        format!("--allow-fs-read={}", home.display()),
        format!("--allow-fs-write={}", home.display()),
        "--input-type=module".into(),
        "-e".into(),
        HELPER.into(),
    ]
}

/// - `service`: the pretend one of the check, as "127.0.0.1:1234".
fn environment(sdk: &Path, home: &Path, key: &str, service: Option<&str>) -> Vec<(String, String)> {
    let home = home.display().to_string();
    let mut env = vec![
        ("PATH".to_owned(), "/usr/bin:/bin".to_owned()),
        ("HOME".into(), home.clone()),
        ("TMPDIR".into(), home),
        ("SELANCAR_SDK".into(), sdk.join("node_modules/@cursor/sdk/dist/esm/index.js").display().to_string()),
        ("SELANCAR_KEY".into(), key.to_owned()),
    ];
    if let Some(service) = service {
        env.push(("SELANCAR_SERVICE".into(), service.into()));
        env.extend(["CURSOR_BACKEND_URL", "CURSOR_API_BASE_URL", "CURSOR_WEBSITE_URL"].map(|k| (k.to_owned(), format!("http://{service}"))));
    }
    env
}

pub(super) struct Connection {
    pub pipe: Pipe,
    /// Goes away with the program.
    _home: Home,
}

impl Connection {
    pub async fn open(launch: &Launch, key: &str, service: Option<&str>) -> Result<Self, Problem> {
        let not_there = |_| Problem::new(ProblemKind::NotInstalled, say!("{name} could not be started.", name = super::display_name(KIND)));
        // Node compares real paths.
        let program = std::fs::canonicalize(&launch.program).map_err(not_there)?;
        let sdk = program.parent().and_then(Path::parent).unwrap_or(Path::new("/nowhere")).to_owned();
        let home = Home::make()?;
        let place = std::fs::canonicalize(home.path()).map_err(not_there)?;
        let app = process::start(&program, &arguments(&sdk, &place), &environment(&sdk, &place, key, service), &place)?;
        Ok(Self { pipe: Pipe::new(app, KIND), _home: home })
    }

    pub async fn start(&mut self, tools: &[Tool], model: Value) -> Result<(), Problem> {
        let mut options = model;
        options["tools"] = tools.iter().map(|t| json!({"name": t.name, "description": t.description, "schema": t.schema})).collect();
        self.pipe.request("start", options).await?;
        Ok(())
    }

    pub async fn give_back(&mut self, id: &Value, reply: Reply) -> Result<(), Problem> {
        let mut result = json!({"text": reply.text, "isError": reply.is_error});
        if let Some(picture) = reply.picture {
            let data = base64::Engine::encode(&base64::engine::general_purpose::STANDARD, picture);
            result["picture"] = json!({"mime": crate::api::wire::picture_mime(&data), "data": data});
        }
        self.pipe.reply(id, result).await
    }

    pub async fn end(self) {
        self.pipe.app.end().await;
    }
}

/// The sign-in as it lies in the Keychain. The key was made for Selancar alone.
#[derive(Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SignedIn {
    pub key: String,
    /// In seconds since 1970. None for a key the person made themselves.
    pub expires_at: Option<u64>,
}

impl SignedIn {
    pub fn is_over(&self, now: u64) -> bool {
        self.expires_at.is_some_and(|end| end <= now)
    }
}

/// Only the maker's own pages may ask for a sign-in.
fn is_page_of_maker(address: &str) -> bool {
    reqwest::Url::parse(address).is_ok_and(|url| url.scheme() == "https" && url.host_str().is_some_and(|h| h == "cursor.com" || h.ends_with(".cursor.com")))
}

/// The person signs in on a page of the maker, which `open` shows them. Waits until that is over.
pub async fn sign_in(launch: &Launch, open: impl Fn(String)) -> Result<SignedIn, Problem> {
    let name = super::display_name(KIND);
    let failed = || Problem::new(ProblemKind::NotSignedIn, say!("The sign-in to {name} did not work. Try again.", name));
    let mut grok = Connection::open(launch, "", None).await?;
    let result = async {
        let asked = grok.pipe.post("signIn", json!({})).await?;
        loop {
            let message = grok.pipe.read().await?;
            if message["method"] == "signIn" {
                let page = message["params"]["url"].as_str().filter(|a| is_page_of_maker(a)).ok_or_else(failed)?;
                open(page.to_owned());
            } else if message.get("method").is_none() && message["id"] == asked {
                let signed: SignedIn = serde_json::from_value(answer(KIND, &message)?).map_err(|_| failed())?;
                return if signed.key.is_empty() { Err(failed()) } else { Ok(signed) };
            }
        }
    };
    let result = tokio::time::timeout(super::SIGN_IN_LASTS, result).await;
    grok.end().await;
    result.unwrap_or_else(|_| Err(Problem::new(ProblemKind::NotSignedIn, say!("The sign-in to {name} took too long. Try again.", name))))
}

pub struct About {
    pub signed_in: bool,
    pub models: Vec<ModelInfo>,
}

/// Asks the maker which models the sign-in may use. Sends no message to a model.
pub async fn about(launch: &Launch) -> Result<About, Problem> {
    let Some(key) = &launch.key else { return Ok(About { signed_in: false, models: vec![] }) };
    let mut grok = Connection::open(launch, &key.text, None).await?;
    let list = grok.pipe.request("models", json!({})).await;
    grok.end().await;
    match list {
        Err(problem) if problem.kind == ProblemKind::NotSignedIn => Ok(About { signed_in: false, models: vec![] }),
        Err(problem) => Err(problem),
        Ok(list) => Ok(About { signed_in: true, models: models(&list) }),
    }
}

/// `Null` when the plan has only Auto.
fn models(list: &Value) -> Vec<ModelInfo> {
    let auto = |id: &str| ModelInfo {
        id: id.into(),
        name: say!("Auto"),
        efforts: vec![],
        default_effort: None,
        fast: false,
        reads_pictures: true,
        can_act: true,
        is_default: true,
        is_older: false,
    };
    let Some(list) = list.as_array().filter(|l| !l.is_empty()) else { return vec![auto(ONLY_AUTO)] };
    let one = |m: &Value| {
        let id = m["id"].as_str().filter(|id| !id.is_empty())?;
        if id == AUTO {
            return Some(auto(AUTO));
        }
        let parameters = || m["parameters"].as_array().into_iter().flatten();
        let thinks = parameters().find(|p| p["id"] == "effort" || p["id"] == "reasoning").cloned().unwrap_or_default();
        let efforts: Vec<String> = thinks["values"].as_array().into_iter().flatten().filter_map(|v| v["value"].as_str().map(str::to_owned)).collect();
        let usual = m["variants"].as_array().into_iter().flatten().find(|v| v["isDefault"] == true);
        let usual = usual.and_then(|v| v["params"].as_array()?.iter().find(|p| p["id"] == thinks["id"])?["value"].as_str().map(str::to_owned));
        Some(ModelInfo {
            id: id.into(),
            name: tools::clip(&tools::visible(m["displayName"].as_str().unwrap_or(id)), 60),
            default_effort: usual.filter(|e| efforts.contains(e)),
            efforts,
            fast: parameters().any(|p| p["id"] == "fast"),
            is_default: false,
            ..auto(id)
        })
    };
    super::in_order(list.iter().filter_map(one).collect())
}

fn choice(ai: &AiChoice) -> Value {
    json!({"model": ai.model, "effort": ai.effort, "fast": ai.fast})
}

/// Grok Build in one chat.
pub struct Grok {
    launch: Launch,
    run: Option<Connection>,
}

impl Grok {
    pub fn new(launch: Launch) -> Self {
        Self { launch, run: None }
    }

    async fn end(&mut self) {
        if let Some(connection) = self.run.take() {
            connection.end().await;
        }
    }
}

/// The words and pictures of a message. Text files stand before the words.
fn person(text: &str, files: &[File], work: &Work) -> (String, Vec<Value>) {
    let (mut before, mut pictures) = (String::new(), vec![]);
    for file in files {
        if file.is_picture() {
            pictures.push(json!({"data": file.base64(), "mimeType": file.mime}));
        } else if file.is_text() {
            before += &file.marked_text(200_000);
            before += "\n\n";
        } else {
            work.chat.add_part(MessagePart::Notice { notice: Notice::NotReadable { name: file.name.clone() } });
        }
    }
    (before + text, pictures)
}

/// Only accounts the maker chose can have rules of their own, so ours go in with the first words. That is weaker, and
/// nothing that has to be safe relies on them.
fn with_rules(system: &str, text: &str) -> String {
    format!("<rules_of_the_browser>\n{system}\nUse only the browser tools you are given.\n</rules_of_the_browser>\n\n{text}")
}

#[async_trait::async_trait]
impl Backend for Grok {
    fn is_alive(&mut self) -> bool {
        self.run.as_mut().is_none_or(|c| c.pipe.app.is_alive())
    }

    async fn close(&mut self) {
        self.end().await;
    }

    async fn answer(&mut self, input: &Input, work: &mut Work) -> Result<Ending, Problem> {
        let mut text = input.text.clone();
        if self.run.is_none() {
            let key = self.launch.key.as_ref().ok_or_else(|| not_signed_in(KIND))?.text.clone();
            let tools = tools::tools(work.chat.tool_set());
            let opened = async {
                let mut grok = Connection::open(&self.launch, &key, None).await?;
                grok.start(&tools, choice(&input.ai)).await?;
                Ok(grok)
            };
            let stop = work.stop.clone();
            let connection = tokio::select! {
                _ = stop.stopped() => return Ok(Ending::Stopped),
                opened = opened => opened.map_err(|p: Problem| self.launch.problem(p))?,
            };
            text = with_rules(&input.system, &with_history(work, &text, 60_000));
            self.run = Some(connection);
        }
        let connection = self.run.as_mut().expect("just made");
        let result = talk(connection, input, &text, work).await;
        if work.stop.is_stopped() {
            self.end().await;
            return Ok(Ending::Stopped);
        }
        if result.is_err() {
            self.end().await;
        }
        result.map_err(|p| self.launch.problem(p))
    }

    fn takes_files_meanwhile(&self) -> bool {
        false
    }
}

async fn talk(grok: &mut Connection, input: &Input, text: &str, work: &mut Work) -> Result<Ending, Problem> {
    let say = |(text, images): (String, Vec<Value>)| {
        let mut message = choice(&input.ai);
        (message["text"], message["images"]) = (text.into(), images.into());
        message
    };
    let mut asked = grok.pipe.post("say", say(person(text, &input.files, work))).await?;
    // Handed on, and not known yet whether the AI gets them by that.
    let mut steering: Vec<(u64, Added)> = vec![];
    // Those that came too late for this answer start the next one.
    let mut next: Vec<Added> = vec![];
    let mut is_over = false;
    let mut writes = false;
    // Tool calls run beside the reading, so Stop and new messages keep working while a card is open.
    let mut calls: tokio::task::JoinSet<(Value, Reply)> = tokio::task::JoinSet::new();
    let stop = work.stop.clone();
    loop {
        if is_over && steering.is_empty() {
            if next.is_empty() {
                next.extend(work.steer.try_recv());
            }
            if next.is_empty() {
                return Ok(Ending::Done);
            }
            let more = next.remove(0);
            asked = grok.pipe.post("say", say(person(&more.text, &more.files, work))).await?;
            work.chat.taken(&more.id);
            (is_over, writes) = (false, false);
        }
        let message = tokio::select! {
            _ = stop.stopped() => return Ok(Ending::Stopped),
            Some(done) = calls.join_next() => {
                let (id, reply) = done.map_err(|_| Problem::new(ProblemKind::Other, say!("A browser action failed unexpectedly.")))?;
                grok.give_back(&id, reply).await?;
                continue;
            }
            Some(more) = work.steer.recv() => {
                // Only words can go into an answer that is being written.
                if more.files.is_empty() {
                    steering.push((grok.pipe.post("steer", json!({"text": more.text})).await?, more));
                } else {
                    next.push(more);
                }
                continue;
            }
            message = grok.pipe.read() => message?,
        };
        let params = &message["params"];
        let Some(method) = message["method"].as_str() else {
            if let Some(at) = steering.iter().position(|(id, _)| message["id"] == *id) {
                let (_, more) = steering.remove(at);
                if message["result"]["taken"] == true { work.chat.taken(&more.id) } else { next.push(more) }
            } else if message["id"] == asked {
                if answer(KIND, &message)?["status"] == "cancelled" {
                    return Ok(Ending::Stopped);
                }
                is_over = true;
            }
            continue;
        };
        match method {
            "text" => {
                if !std::mem::replace(&mut writes, true) {
                    work.chat.new_paragraph();
                    work.chat.status(Status::Writing);
                }
                work.chat.write(params["text"].as_str().unwrap_or_default());
            }
            "thinking" => {
                writes = false;
                work.chat.status(Status::Thinking);
            }
            "call" => {
                writes = false;
                if let Some(other) = foreign(params) {
                    return Err(unsafe_tool(KIND, &other));
                }
            }
            "shortened" => work.chat.add_part(MessagePart::Notice { notice: Notice::Shortened }),
            "tool" => {
                writes = false;
                let (chat, stop, id) = (work.chat.clone(), stop.clone(), message["id"].clone());
                let (name, args) = (params["name"].as_str().unwrap_or_default().to_owned(), params["args"].clone());
                calls.spawn(async move { (id, chat.call(&name, &args, &stop).await) });
            }
            _ => {}
        }
    }
}

/// The name of a tool that is not ours. The proof has shown that there is none, so this is the second guard.
fn foreign(call: &Value) -> Option<String> {
    let name = call["name"].as_str().unwrap_or("?");
    if name != "mcp" {
        return Some(name.to_owned());
    }
    // It is told more than once, and the first time without all of it.
    let (Some(server), Some(tool)) = (call["server"].as_str(), call["tool"].as_str()) else { return None };
    let form = format!("{SERVER}-");
    let tool = tool.strip_prefix(&form).unwrap_or(tool);
    let ours = format!("{form}{tool}");
    (server != SERVER || !is_ours(KIND, &ours) && !is_slip(KIND, &ours)).then(|| tool.to_owned())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_plan_without_a_choice_has_auto() {
        let all = models(&Value::Null);
        assert_eq!(all.iter().map(|m| (m.id.as_str(), m.is_default)).collect::<Vec<_>>(), [("default", true)]);
    }

    #[test]
    fn the_list_says_how_long_each_can_think() {
        let list = json!([
            {"id": "ombak", "displayName": "Ombak", "parameters": [{"id": "reasoning", "values": [{"value": "low"}, {"value": "high"}]}, {"id": "fast", "values": [{"value": "true"}]}],
             "variants": [{"params": [{"id": "reasoning", "value": "high"}], "displayName": "x", "isDefault": true}]},
            {"id": "auto-smart", "displayName": "Auto"},
        ]);
        let all = models(&list);
        assert_eq!(all[0].id, "auto-smart", "it is the default and comes first");
        assert!(all[0].is_default && !all[1].is_default);
        assert_eq!((all[1].efforts.join(" ").as_str(), all[1].default_effort.as_deref(), all[1].fast), ("low high", Some("high"), true));
    }

    #[test]
    fn only_calls_to_our_server_go_on() {
        let call = |name: &str, server: Option<&str>, tool: Option<&str>| foreign(&json!({"name": name, "server": server, "tool": tool}));
        assert_eq!(call("mcp", Some(SERVER), Some("read_page")), None);
        assert_eq!(call("mcp", Some(SERVER), Some("custom-user-tools-read_page")), None);
        assert_eq!(call("mcp", Some(SERVER), Some("open_the_page")), None, "a wrong name of ours does nothing");
        assert_eq!(call("mcp", None, None), None, "the rest is still coming");
        assert_eq!(call("mcp", Some("other"), Some("read_page")).as_deref(), Some("read_page"));
        for own in ["shell", "write", "read", "task", "computerUse", "unknown"] {
            assert_eq!(call(own, None, None).as_deref(), Some(own));
        }
    }

    #[test]
    fn a_sign_in_ends_and_opens_only_the_page_of_the_maker() {
        let signed = SignedIn { key: "pretend".into(), expires_at: Some(100) };
        assert!(!signed.is_over(99) && signed.is_over(100));
        assert!(!SignedIn { expires_at: None, ..signed }.is_over(u64::MAX));
        assert!(is_page_of_maker("https://cursor.com/loginDeepControl?x=1") && is_page_of_maker("https://authenticator.cursor.com/"));
        for other in ["http://cursor.com/", "https://cursor.com.evil.test/", "https://evil.test/cursor.com", "file:///etc/hosts", "javascript:1"] {
            assert!(!is_page_of_maker(other), "{other}");
        }
    }

    #[test]
    fn the_key_is_in_no_argument() {
        let (sdk, home) = (Path::new("/sdk"), Path::new("/home-of-nobody"));
        assert!(!arguments(sdk, home).iter().any(|a| a.contains("pretend-4711")));
        assert!(!arguments(sdk, home).iter().any(|a| a.contains("--allow-child-process") || a.contains("--allow-addons") || a.contains("--allow-worker")));
        let env = environment(sdk, home, "pretend-4711", None);
        assert_eq!(env.iter().filter(|(_, v)| v.contains("pretend-4711")).count(), 1);
        assert!(!env.iter().any(|(k, _)| k == "SELANCAR_SERVICE"), "only the check may name another service");
    }
}
