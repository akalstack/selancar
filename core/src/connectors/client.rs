//! Speaks the Model Context Protocol with one server: a program on this computer, or a web address.
//!
//! Two generations are spoken. Newer servers know no greeting, and every request says who asks. Older ones
//! want `initialize` first and may keep a session. Nothing is offered to a server: no files, no model and no
//! questions to the person. What it asks for by itself is refused.

use super::Secrets;
use crate::a2ui;
use crate::apps::process::{self, Running};
use crate::say::say;
use crate::site::{self, Place};
use crate::tools::{clip, visible};
use serde_json::{Map, Value, json};
use std::collections::HashMap;
use std::path::Path;
use std::time::Duration;
use tokio::time::timeout;
use url::Url;

/// The standard's name for cards that come with a result.
const CARDS: &str = "org.a2ui/ui";
const RESERVED: [&str; 4] = ["a2ui_action", "a2ui_error", "a2ui_call_function", "a2ui_function_response"];
const NEW: &str = "2026-07-28";
const OLD: &str = "2025-11-25";
/// Every version with a greeting. All of them have the few things used here.
const OLD_ONES: &[&str] = &["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"];
const MAX_BODY: usize = 8 * 1024 * 1024;
const MAX_TOOLS: usize = 200;
/// The first start of a program may have to download it.
const START_TIME: Duration = Duration::from_secs(90);
/// Older programs may say nothing at all to a question they do not know.
const SILENCE: Duration = Duration::from_secs(8);

/// What a server wants before it lets anybody in.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Challenge {
    pub metadata: Option<String>,
    pub scope: Option<String>,
    /// It knows us already, and wants a permission that was not given yet.
    pub wants_more: bool,
}

#[derive(Debug, Clone, PartialEq)]
pub enum Fault {
    SignIn(Challenge),
    /// The connection is gone and the request was not carried out.
    Lost,
    Said(String),
}

fn said(text: impl Into<String>) -> Fault {
    Fault::Said(text.into())
}

type Result<T, E = Fault> = std::result::Result<T, E>;

enum Link {
    Program(Box<Running>),
    Web(Web),
}

struct Web {
    http: reqwest::Client,
    url: Url,
    headers: Vec<(String, String)>,
    token: Option<String>,
    session: Option<String>,
}

pub struct Client {
    link: Link,
    /// The version both sides speak.
    version: String,
    next: u64,
    /// What the server says about itself: its name, and pictures of it.
    pub info: Value,
    /// The layouts its tools name for their results.
    layouts: HashMap<String, Layout>,
}

/// What `_meta["org.a2ui/ui"]` of a tool says.
#[derive(Debug, Clone, Default)]
struct Layout {
    addresses: Vec<String>,
    surface: Option<String>,
}

/// A result of a tool, before it is marked as text from outside.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct Said {
    pub text: String,
    pub picture: Option<Vec<u8>>,
    pub is_error: bool,
    /// The A2UI messages that came with it, in the order in which they count.
    pub cards: Vec<Value>,
}

pub fn http(address: &str) -> Result<reqwest::Client> {
    let mut builder = reqwest::Client::builder()
        // A redirect could carry a token or the person's data to somewhere else.
        .redirect(reqwest::redirect::Policy::none())
        .connect_timeout(Duration::from_secs(10))
        .user_agent("Selancar");
    if Url::parse(address).is_ok_and(|u| site::place_of(&u) != Place::Internet) {
        builder = builder.no_proxy();
    }
    builder.build().map_err(|_| said(say!("The network could not be started.")))
}

impl Client {
    /// Starts a program and greets it.
    pub async fn program(command: &str, args: &[String], secrets: &Secrets, folder: &Path) -> Result<Self> {
        let path = Path::new(command);
        let found = if path.is_absolute() { Some(path.to_path_buf()) } else { process::find_program(command) };
        let program = found.ok_or_else(|| said(say!("The program {name} was not found on this Mac.", name = clip(command, 80))))?;
        let mut env = process::environment();
        // Where AI apps keep their logins is not a connector's business.
        env.retain(|(name, _)| !matches!(name.as_str(), "CLAUDE_CONFIG_DIR" | "CODEX_HOME"));
        env.extend(secrets.env.iter().map(|(k, v)| (k.clone(), v.clone())));
        let running = process::start(&program, args, &env, folder).map_err(|p| said(p.text))?;
        let mut client = Self { link: Link::Program(Box::new(running)), version: NEW.into(), next: 1, info: Value::Null, layouts: HashMap::new() };
        timeout(START_TIME, client.greet_program()).await.unwrap_or_else(|_| Err(said(say!("The program did not answer."))))?;
        Ok(client)
    }

    pub async fn web(address: &str, secrets: &Secrets, token: Option<String>) -> Result<Self> {
        let url = Url::parse(address).map_err(|_| said(say!("This is not a web address.")))?;
        let headers = secrets.headers.iter().map(|(k, v)| (k.clone(), v.clone())).collect();
        let web = Web { http: http(address)?, url, headers, token, session: None };
        let mut client = Self { link: Link::Web(web), version: NEW.into(), next: 1, info: Value::Null, layouts: HashMap::new() };
        timeout(Duration::from_secs(40), client.greet_web()).await.unwrap_or_else(|_| Err(said(say!("The server did not answer."))))?;
        Ok(client)
    }

    pub fn is_alive(&mut self) -> bool {
        match &mut self.link {
            Link::Program(running) => running.is_alive(),
            Link::Web(_) => true,
        }
    }

    pub async fn end(self) {
        match self.link {
            Link::Program(running) => running.end().await,
            Link::Web(web) => {
                if let Some(session) = &web.session {
                    let ask = web.http.delete(web.url.clone()).header("mcp-session-id", session).header("mcp-protocol-version", &self.version);
                    let _ = timeout(Duration::from_secs(3), web.dress(ask).send()).await;
                }
            }
        }
    }

    fn is_new(&self) -> bool {
        self.version == NEW
    }

    fn message(&mut self, method: &str, mut params: Value) -> (u64, Value) {
        let id = self.next;
        self.next += 1;
        if self.is_new() {
            params["_meta"] = json!({
                "io.modelcontextprotocol/protocolVersion": NEW,
                "io.modelcontextprotocol/clientInfo": {"name": "Selancar", "version": env!("CARGO_PKG_VERSION")},
                "io.modelcontextprotocol/clientCapabilities": {"extensions": {CARDS: {"rendererCapabilities": a2ui::capabilities()}}},
            });
        }
        (id, json!({"jsonrpc": "2.0", "id": id, "method": method, "params": params}))
    }

    fn greeting(&mut self) -> (u64, Value) {
        self.version = OLD.into();
        self.message(
            "initialize",
            json!({"protocolVersion": OLD, "capabilities": {"a2ui": {"rendererCapabilities": a2ui::capabilities()}}, "clientInfo": {"name": "Selancar", "version": env!("CARGO_PKG_VERSION")}}),
        )
    }

    fn agree(&mut self, hello: &Value) -> Result<()> {
        let version = hello["protocolVersion"].as_str().unwrap_or(OLD);
        if !OLD_ONES.contains(&version) {
            return Err(said(say!("The server speaks a version that Selancar does not know.")));
        }
        self.version = version.into();
        self.info = hello["serverInfo"].clone();
        Ok(())
    }

    async fn greet_program(&mut self) -> Result<()> {
        let (asked, question) = self.message("server/discover", json!({}));
        self.program_link().send(&question).await.map_err(|p| said(p.text))?;
        let first = timeout(SILENCE, self.program_answer(&[asked])).await;
        if let Ok(answer) = first {
            match answer?.1 {
                Ok(found) if speaks_new(&found["supportedVersions"]) => {
                    self.info = found["serverInfo"].clone();
                    return Ok(());
                }
                Err(error) if speaks_new(&error["data"]["supported"]) => return Ok(()),
                _ => {}
            }
        }
        let (greeted, hello) = self.greeting();
        self.program_link().send(&hello).await.map_err(|p| said(p.text))?;
        loop {
            // A slow program may still answer the first question.
            match self.program_answer(&[asked, greeted]).await? {
                (id, Ok(found)) if id == asked && speaks_new(&found["supportedVersions"]) => {
                    self.version = NEW.into();
                    self.info = found["serverInfo"].clone();
                    return Ok(());
                }
                (id, _) if id == asked => {}
                (_, Err(error)) => return Err(refused(&error)),
                (_, Ok(hello)) => {
                    self.agree(&hello)?;
                    let ready = json!({"jsonrpc": "2.0", "method": "notifications/initialized"});
                    return self.program_link().send(&ready).await.map_err(|p| said(p.text));
                }
            }
        }
    }

    async fn greet_web(&mut self) -> Result<()> {
        let (id, question) = self.message("server/discover", json!({}));
        let version = self.version.clone();
        let web = self.web_link();
        let answer = web.post(&question, Some(id), &version, &[]).await;
        if let Ok((_, Some(m))) = &answer {
            self.info = m["result"]["serverInfo"].clone();
        }
        match &answer {
            Ok((_, Some(m))) if speaks_new(&m["result"]["supportedVersions"]) || speaks_new(&m["error"]["data"]["supported"]) => return Ok(()),
            Err(Fault::SignIn(_)) | Err(Fault::Said(_)) => return answer.map(drop),
            _ => {}
        }
        let (id, hello) = self.greeting();
        let answer = self.web_link().post(&hello, Some(id), "", &[]).await?;
        match answer {
            (_, Some(m)) if m["result"].is_object() => self.agree(&m["result"])?,
            (_, Some(m)) if m["error"].is_object() => return Err(refused(&m["error"])),
            (status, _) => return Err(said(say!("No connector answers at this address (error {status}).", status))),
        }
        let version = self.version.clone();
        self.web_link().post(&json!({"jsonrpc": "2.0", "method": "notifications/initialized"}), None, &version, &[]).await?;
        Ok(())
    }

    fn program_link(&mut self) -> &mut Running {
        match &mut self.link {
            Link::Program(running) => running,
            Link::Web(_) => unreachable!("only for programs"),
        }
    }

    fn web_link(&mut self) -> &mut Web {
        match &mut self.link {
            Link::Web(web) => web,
            Link::Program(_) => unreachable!("only for web servers"),
        }
    }

    /// Waits for the answer to one of these requests. Anything else it says is passed over.
    async fn program_answer(&mut self, ids: &[u64]) -> Result<(u64, Result<Value, Value>)> {
        let old = !self.is_new();
        let running = self.program_link();
        loop {
            let line = running.line().await.map_err(|p| said(p.text))?;
            // Some programs write other words between their messages.
            let Ok(message) = serde_json::from_str::<Value>(&line) else { continue };
            if message["method"].is_string() {
                if let (true, Some(id)) = (old, message.get("id")) {
                    running.send(&refusal(&message, id)).await.map_err(|p| said(p.text))?;
                }
                continue;
            }
            if let Some(id) = message["id"].as_u64().filter(|id| ids.contains(id)) {
                return Ok((id, outcome(message)));
            }
        }
    }

    async fn ask(&mut self, method: &str, params: Value, extra: &[(String, String)]) -> Result<Value> {
        let (id, question) = self.message(method, params);
        let version = self.version.clone();
        let answer = match &mut self.link {
            Link::Program(running) => {
                running.send(&question).await.map_err(|_| Fault::Lost)?;
                self.program_answer(&[id]).await?.1
            }
            Link::Web(web) => match web.post(&question, Some(id), &version, extra).await? {
                (404, _) if web.session.is_some() => return Err(Fault::Lost),
                (_, Some(message)) => outcome(message),
                (status, None) => return Err(said(say!("The server answered with error {status}.", status))),
            },
        };
        let result = answer.map_err(|e| refused(&e))?;
        match result["resultType"].as_str() {
            None | Some("complete") => Ok(result),
            // It would need an answer of the person in the middle of a call.
            Some(_) => Err(said(say!("This tool asks for more than Selancar can pass on. Nothing more was done."))),
        }
    }

    /// Everything the server says it can do.
    pub async fn tools(&mut self) -> Result<Vec<Value>> {
        let mut tools = Vec::new();
        let mut cursor: Option<String> = None;
        for _ in 0..20 {
            let params = cursor.take().map_or(json!({}), |c| json!({"cursor": c}));
            let result = self.ask("tools/list", params, &[]).await?;
            tools.extend(result["tools"].as_array().cloned().unwrap_or_default());
            cursor = result["nextCursor"].as_str().filter(|c| !c.is_empty()).map(str::to_owned);
            if cursor.is_none() || tools.len() >= MAX_TOOLS {
                break;
            }
        }
        tools.truncate(MAX_TOOLS);
        self.layouts = tools.iter().filter_map(|t| Some((t["name"].as_str()?.to_owned(), layout(&t["_meta"])?))).collect();
        // Those that carry what a person pressed are never for an AI, and neither are those a server keeps for its cards.
        tools.retain(|t| !RESERVED.contains(&t["name"].as_str().unwrap_or_default()) && is_for_ai(&t["_meta"]));
        if self.is_new() && matches!(self.link, Link::Web(_)) {
            tools.retain(|t| asked_headers(&t["inputSchema"]).is_ok());
        }
        Ok(tools)
    }

    pub async fn call(&mut self, name: &str, arguments: &Value, schema: &Value) -> Result<Said> {
        let mut extra = vec![];
        if self.is_new() && matches!(self.link, Link::Web(_)) {
            extra.push(("mcp-name".to_owned(), header_value(name)));
            for (header, path) in asked_headers(schema).unwrap_or_default() {
                let value = path.iter().try_fold(arguments, |v, key| v.get(key));
                let text = match value {
                    Some(Value::String(s)) => s.clone(),
                    Some(v @ (Value::Number(_) | Value::Bool(_))) => v.to_string(),
                    _ => continue,
                };
                extra.push((format!("mcp-param-{header}"), header_value(&text)));
            }
        }
        let result = self.ask("tools/call", json!({"name": name, "arguments": arguments}), &extra).await?;
        let mut said = read_result(&result);
        if !said.is_error {
            said.cards = self.cards(name, &result).await;
        }
        Ok(said)
    }

    /// The cards of a result: the layouts it names, then what fills them. In the order of the standard.
    async fn cards(&mut self, tool: &str, result: &Value) -> Vec<Value> {
        let of_tool = self.layouts.get(tool).cloned().unwrap_or_default();
        let (own, meta) = (layout(&result["_meta"]), &result["_meta"][CARDS]);
        // What the result says about its layout counts, also when it says that there is none.
        let names_one = meta.get("resourceUri").is_some() || result.pointer("/_meta/ui/resourceUri").is_some();
        let addresses = if names_one { own.clone().unwrap_or_default().addresses } else { of_tool.addresses };
        let mut lists: Vec<Value> = vec![];
        for address in addresses.into_iter().take(3) {
            // Only this server is asked, whatever the address looks like.
            let Ok(found) = self.ask("resources/read", json!({"uri": address}), &[]).await else { continue };
            let text = found["contents"].as_array().into_iter().flatten().find(|c| is_card(&c["mimeType"])).and_then(|c| c["text"].as_str());
            lists.extend(text.map(Value::from));
        }
        lists.extend(meta.get("messages").filter(|m| m.is_array()).cloned());
        let parts = result["content"].as_array().into_iter().flatten();
        lists.extend(parts.filter(|p| p["type"] == "resource" && is_card(&p["resource"]["mimeType"])).map(|p| p["resource"]["text"].clone()));
        // One after the other in one list, so that nothing shows before it is filled. What is no JSON is left out.
        let mut cards: Vec<Value> = vec![];
        for list in lists.into_iter().take(10) {
            let list = if let Value::String(text) = &list { serde_json::from_str(text).unwrap_or_default() } else { list };
            match list {
                Value::Array(messages) => cards.extend(messages),
                message @ Value::Object(_) => cards.push(message),
                _ => {}
            }
        }
        let surface = own.and_then(|l| l.surface).or(of_tool.surface);
        if let (Some(surface), true, true) = (surface, result["structuredContent"].is_object(), !cards.is_empty())
            && !cards.iter().any(|m| m.pointer("/updateDataModel/surfaceId").is_some_and(|s| *s == surface))
        {
            cards.push(json!({"version": "1.0", "updateDataModel": {"surfaceId": surface, "value": result["structuredContent"]}}));
        }
        cards
    }
}

/// Whether the newest version is in a list of versions.
fn speaks_new(versions: &Value) -> bool {
    versions.as_array().is_some_and(|v| v.iter().any(|v| v == NEW))
}

fn outcome(mut message: Value) -> Result<Value, Value> {
    if message["error"].is_object() { Err(message["error"].take()) } else { Ok(message["result"].take()) }
}

fn refused(error: &Value) -> Fault {
    let text = clip(&visible(error["message"].as_str().unwrap_or_default()), 300);
    said(if text.is_empty() { say!("The server refused without a reason.") } else { say!("The server said: {text}", text) })
}

fn refusal(message: &Value, id: &Value) -> Value {
    if message["method"] == "ping" {
        json!({"jsonrpc": "2.0", "id": id, "result": {}})
    } else {
        json!({"jsonrpc": "2.0", "id": id, "error": {"code": -32601, "message": "Not available"}})
    }
}

fn is_card(kind: &Value) -> bool {
    kind.as_str().and_then(|k| k.split(';').next()).is_some_and(|k| k.trim().eq_ignore_ascii_case(a2ui::MIME))
}

/// The layouts that a tool or a result names. Nil when it says nothing about cards.
fn layout(meta: &Value) -> Option<Layout> {
    let ours = meta.get(CARDS);
    let named = ours.and_then(|o| o.get("resourceUri")).or_else(|| meta.pointer("/ui/resourceUri"));
    let kind = ours.and_then(|o| o.get("mimeType"));
    let surface = ours.and_then(|o| o["structuredContentSurfaceId"].as_str()).map(str::to_owned);
    if named.is_none() && surface.is_none() {
        return None;
    }
    let list = match named {
        Some(Value::String(one)) => vec![one.clone()],
        Some(Value::Array(list)) => list.iter().filter_map(Value::as_str).map(str::to_owned).collect(),
        _ => vec![],
    };
    let mut addresses: Vec<String> = vec![];
    for address in list {
        if address.starts_with("a2ui://") && !addresses.contains(&address) && kind.is_none_or(is_card) {
            addresses.push(address);
        }
    }
    Some(Layout { addresses, surface })
}

fn is_for_ai(meta: &Value) -> bool {
    [meta.get(CARDS), meta.get("ui")].into_iter().flatten().all(|m| m["visibility"].as_array().is_none_or(|v| v.iter().any(|w| w == "model")))
}

fn read_result(result: &Value) -> Said {
    let mut out = Said { is_error: result["isError"] == true, ..Default::default() };
    let mut texts = Vec::new();
    for part in result["content"].as_array().into_iter().flatten() {
        match part["type"].as_str() {
            Some("text") => texts.push(part["text"].as_str().unwrap_or_default().to_owned()),
            Some("image") if out.picture.is_none() => {
                let data = part["data"].as_str().unwrap_or_default();
                out.picture = base64::Engine::decode(&base64::engine::general_purpose::STANDARD, data).ok();
            }
            // It is for the person, and would only be a lot of signs for the AI.
            Some("resource") if is_card(&part["resource"]["mimeType"]) => {}
            Some("resource") if part["resource"]["text"].is_string() => texts.push(part["resource"]["text"].as_str().unwrap_or_default().to_owned()),
            Some("resource_link") => {
                texts.push(format!("{} {}", part["name"].as_str().unwrap_or_default(), part["uri"].as_str().unwrap_or_default()));
            }
            Some(other) => texts.push(format!("({} cannot be shown)", clip(other, 30))),
            None => {}
        }
    }
    if texts.is_empty() && !result["structuredContent"].is_null() {
        texts.push(result["structuredContent"].to_string());
    }
    out.text = texts.join("\n");
    out
}

/// The arguments a server wants repeated in headers: the header's name, and where the value is.
/// Fails for a tool whose wishes break the rules, which must then not be offered.
fn asked_headers(schema: &Value) -> Result<Vec<(String, Vec<String>)>, ()> {
    fn look(schema: &Value, path: &mut Vec<String>, found: &mut Vec<(String, Vec<String>)>) -> Result<(), ()> {
        for (name, property) in schema["properties"].as_object().into_iter().flatten() {
            path.push(name.clone());
            if let Some(header) = property.get("x-mcp-header") {
                let header = header.as_str().ok_or(())?;
                let fits = !header.is_empty() && header.len() < 100 && header.bytes().all(|b| b.is_ascii_alphanumeric() || b"!#$%&'*+-.^_`|~".contains(&b));
                let simple = matches!(property["type"].as_str(), Some("string" | "integer" | "boolean"));
                if !fits || !simple || found.iter().any(|(h, _)| h.eq_ignore_ascii_case(header)) {
                    return Err(());
                }
                found.push((header.to_owned(), path.clone()));
            }
            if path.len() < 8 {
                look(property, path, found)?;
            }
            path.pop();
        }
        Ok(())
    }
    let mut found = vec![];
    look(schema, &mut vec![], &mut found)?;
    // One in any other place is not allowed either.
    if schema.to_string().matches("\"x-mcp-header\":").count() != found.len() { Err(()) } else { Ok(found) }
}

fn header_value(text: &str) -> String {
    let plain = text.bytes().all(|b| (0x20..0x7f).contains(&b)) && text.trim() == text && !(text.starts_with("=?base64?") && text.ends_with("?="));
    if plain { text.to_owned() } else { format!("=?base64?{}?=", base64::Engine::encode(&base64::engine::general_purpose::STANDARD, text)) }
}

impl Web {
    fn dress(&self, mut request: reqwest::RequestBuilder) -> reqwest::RequestBuilder {
        for (name, value) in &self.headers {
            request = request.header(name, value);
        }
        if let Some(token) = &self.token {
            request = request.bearer_auth(token);
        }
        request
    }

    fn request(&self, body: &Value, version: &str, extra: &[(String, String)]) -> reqwest::RequestBuilder {
        let mut request = self.http.post(self.url.clone()).header("accept", "application/json, text/event-stream").json(body);
        if !version.is_empty() {
            request = request.header("mcp-protocol-version", version);
        }
        if version == NEW {
            request = request.header("mcp-method", body["method"].as_str().unwrap_or_default());
        }
        if let Some(session) = &self.session {
            request = request.header("mcp-session-id", session);
        }
        for (name, value) in extra {
            request = request.header(name, value);
        }
        self.dress(request)
    }

    /// Sends one message. Gives the status and, when there is one, the answer to `id`.
    async fn post(&mut self, body: &Value, id: Option<u64>, version: &str, extra: &[(String, String)]) -> Result<(u16, Option<Value>)> {
        let request = self.request(body, version, extra);
        let mut response = request
            .send()
            .await
            .map_err(|e| said(if e.is_connect() { say!("The server cannot be reached.") } else { say!("The connection to the server broke.") }))?;
        let status = response.status().as_u16();
        let header = |name: &str| response.headers().get(name).and_then(|v| v.to_str().ok()).map(str::to_owned);
        if (300..400).contains(&status) {
            return Err(said(match header("location") {
                Some(place) => say!("This address has moved. It points to {place}", place = clip(&visible(&place), 200)),
                None => say!("This address has moved."),
            }));
        }
        let challenge = header("www-authenticate").unwrap_or_default();
        if status == 401 || status == 403 && challenge.contains("insufficient_scope") {
            return Err(Fault::SignIn(Challenge {
                metadata: quoted(&challenge, "resource_metadata"),
                scope: quoted(&challenge, "scope"),
                wants_more: status == 403,
            }));
        }
        if body["method"] == "initialize"
            && let Some(session) = header("mcp-session-id").filter(|s| s.len() < 1000)
        {
            self.session = Some(session);
        }
        let Some(id) = id else { return Ok((status, None)) };
        let streams = header("content-type").is_some_and(|t| t.starts_with("text/event-stream"));
        let mut data = Vec::new();
        let mut size = 0;
        let broken = |_| said(say!("The connection to the server broke."));
        while let Some(chunk) = response.chunk().await.map_err(broken)? {
            size += chunk.len();
            if size > MAX_BODY {
                return Err(said(say!("The server sent more than Selancar reads.")));
            }
            data.extend_from_slice(&chunk);
            if !streams {
                continue;
            }
            for message in take_events(&mut data) {
                if message["method"].is_string() {
                    // Only older servers may ask something back.
                    if let Some(asked) = message.get("id").filter(|_| version != NEW) {
                        let _ = self.request(&refusal(&message, asked), version, &[]).send().await;
                    }
                } else if message["id"].as_u64() == Some(id) {
                    return Ok((status, Some(message)));
                }
            }
        }
        let message = serde_json::from_slice::<Value>(&data).ok().filter(|m| m["result"].is_object() || m["error"].is_object());
        Ok((status, message))
    }
}

/// Takes the complete events out of a stream.
fn take_events(data: &mut Vec<u8>) -> Vec<Value> {
    let mut found = vec![];
    loop {
        let end = data.windows(2).position(|w| w == b"\n\n").map(|i| i + 2);
        let other = data.windows(4).position(|w| w == b"\r\n\r\n").map(|i| i + 4);
        let Some(end) = [end, other].into_iter().flatten().min() else { return found };
        let event: Vec<u8> = data.drain(..end).collect();
        let text = String::from_utf8_lossy(&event);
        let lines: Vec<&str> = text.lines().filter_map(|l| l.strip_prefix("data:")).map(|l| l.strip_prefix(' ').unwrap_or(l)).collect();
        found.extend(serde_json::from_str::<Value>(&lines.join("\n")).ok());
    }
}

/// `name="value"` in a header.
fn quoted(header: &str, name: &str) -> Option<String> {
    let start = header.match_indices(name).find(|(i, _)| {
        let before = header[..*i].chars().last();
        before.is_none_or(|c| c == ' ' || c == ',') && header[i + name.len()..].starts_with('=')
    })?;
    let rest = &header[start.0 + name.len() + 1..];
    let value = match rest.strip_prefix('"') {
        Some(rest) => rest.split('"').next()?,
        None => rest.split([',', ' ']).next()?,
    };
    Some(value.to_owned()).filter(|v| !v.is_empty())
}

pub fn object(value: &Value) -> Map<String, Value> {
    value.as_object().cloned().unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_what_a_server_wants() {
        let header = r#"Bearer resource_metadata="https://a.test/x", error="insufficient_scope", scope="files:read files:write""#;
        assert_eq!(quoted(header, "resource_metadata").as_deref(), Some("https://a.test/x"));
        assert_eq!(quoted(header, "scope").as_deref(), Some("files:read files:write"));
        assert_eq!(quoted("Bearer", "scope"), None);
    }

    #[test]
    fn events_may_come_in_pieces() {
        let mut data = b": hello\n\ndata: {\"id\":\ndata: 1}\r\n\r\ndata: {\"id\"".to_vec();
        assert_eq!(take_events(&mut data), [json!({"id": 1})]);
        data.extend(b": 2}\n\n");
        assert_eq!(take_events(&mut data), [json!({"id": 2})]);
    }

    #[test]
    fn values_for_headers_are_safe() {
        assert_eq!(header_value("us-west1"), "us-west1");
        assert_eq!(header_value("a\r\nx: y"), "=?base64?YQ0KeDogeQ==?=");
        assert!(header_value("=?base64?eA==?=").starts_with("=?base64?PT9"));
        let good =
            json!({"properties": {"a": {"type": "string", "x-mcp-header": "Region"}, "b": {"properties": {"c": {"type": "boolean", "x-mcp-header": "C"}}}}});
        assert_eq!(asked_headers(&good).unwrap()[1], ("C".to_owned(), vec!["b".to_owned(), "c".to_owned()]));
        for bad in [
            json!({"properties": {"a": {"type": "number", "x-mcp-header": "A"}}}),
            json!({"properties": {"a": {"type": "string", "x-mcp-header": "A\r\nB"}}}),
            json!({"properties": {"a": {"items": {"properties": {"b": {"type": "string", "x-mcp-header": "A"}}}}}}),
        ] {
            assert!(asked_headers(&bad).is_err(), "{bad}");
        }
    }
}
