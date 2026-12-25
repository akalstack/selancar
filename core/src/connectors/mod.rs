//! Connectors: servers of the Model Context Protocol that the person added. The core runs the connection, so
//! every AI gets the same tools through the same permission gate.
//!
//! Everything a server says, its tools' names and descriptions included, is text from outside. What it says
//! about itself is a claim: it can make Selancar more careful and never less.

use crate::say::say;
pub mod client;
pub mod glance;
mod icons;
pub mod oauth;

use crate::broker::lock;
use crate::common::Common;
use crate::engine::KeyStorage;
use crate::site::{self, Place};
use crate::tools::{clip, visible};
use crate::words;
use client::{Challenge, Client, Fault, Said};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::collections::{BTreeMap, HashMap};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::Duration;
use url::Url;

/// A connector stays connected for a while after it was used.
const KEEP: Duration = Duration::from_secs(300);
const CALL_TIME: Duration = Duration::from_secs(110);

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Enum)]
pub enum ConnectorPlace {
    /// Runs on this Mac, with everything the person may do.
    Program {
        command: String,
        args: Vec<String>,
        /// Names of what it gets in its environment. The values are in the key storage.
        env_names: Vec<String>,
    },
    Web {
        address: String,
        has_key: bool,
    },
}

/// What Selancar does when an AI wants to use a tool. This is our own judgement.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum ToolUse {
    /// May run by itself in Auto.
    Reads,
    /// Asks, and can be allowed for a task.
    Asks,
    /// Asks every single time.
    AlwaysAsks,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct ConnectorTool {
    pub name: String,
    pub title: String,
    pub description: String,
    /// What it wants to be told, as a JSON schema.
    pub input: String,
    /// The server's own claim that it only reads.
    pub says_reading: bool,
    pub asks: ToolUse,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct Connector {
    pub id: String,
    pub name: String,
    pub place: ConnectorPlace,
    /// The tools as the person last saw them. One that is new or different asks until they look again.
    pub tools: Vec<ConnectorTool>,
    pub looked_at: Option<u64>,
    pub signed_in: bool,
    /// A new chat may use it without being asked to. The person turns this on.
    #[serde(default)]
    pub in_new_chats: bool,
    /// Whose sign-in it is, in the words of the service. Empty when it does not say.
    #[serde(default)]
    pub account: String,
}

/// A connector the person is about to add, with its secrets still in it.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct NewConnector {
    pub name: String,
    pub place: NewPlace,
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum NewPlace {
    Program { command: String, args: Vec<String>, env: HashMap<String, String> },
    Web { address: String, headers: HashMap<String, String> },
}

/// How trying a connector went.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct ConnectorReport {
    pub connector: Connector,
    pub problem: Option<String>,
    /// The person has to sign in first.
    pub needs_sign_in: bool,
}

/// What belongs into the key storage.
#[derive(Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Secrets {
    pub env: BTreeMap<String, String>,
    pub headers: BTreeMap<String, String>,
    /// The end of an address, which often holds a key.
    pub query: Option<String>,
    pub app: Option<oauth::App>,
    pub token: Option<oauth::Token>,
}

pub fn key_name(id: &str) -> String {
    format!("connector-{id}")
}

/// Before the name of a connector where a site would stand. Only the core and the AI see it.
pub const PLACE: &str = "the connector ";

impl Connector {
    /// How the gate and the cards call it.
    pub fn place_name(&self) -> String {
        format!("{PLACE}{}", self.name)
    }
}

/// Splits a new connector into what may stand in the settings and what may not.
pub fn split(new: NewConnector, id: String, taken: &[String]) -> Result<(Connector, Secrets), String> {
    let base = clip(&visible(&new.name), 40);
    let base = if base.is_empty() { "Connector".to_owned() } else { base };
    let same = |name: &str| taken.iter().any(|t| t.eq_ignore_ascii_case(name));
    let name = (1..).map(|n| if n == 1 { base.clone() } else { format!("{base} {n}") }).find(|n| !same(n)).expect("numbers do not end");
    let mut secrets = Secrets::default();
    let place = match new.place {
        NewPlace::Program { command, args, env } => {
            if command.trim().is_empty() {
                return Err(say!("Enter a command or a web address."));
            }
            let good = |k: &String| !k.is_empty() && !k.contains(['=', '\0']);
            if !env.keys().all(good) || env.values().chain(&args).any(|v| v.contains('\0')) {
                return Err(say!("One of the values cannot be passed to a program."));
            }
            secrets.env = env.into_iter().collect();
            ConnectorPlace::Program { command: at_home(command.trim()), args, env_names: secrets.env.keys().cloned().collect() }
        }
        NewPlace::Web { address, headers } => {
            let mut url = web_place(&address)?;
            secrets.query = url.query().map(str::to_owned);
            url.set_query(None);
            for (name, value) in headers {
                let value = value.trim().to_owned();
                let name_ok = reqwest::header::HeaderName::from_bytes(name.trim().as_bytes()).is_ok();
                if value.is_empty() {
                    continue;
                }
                if !name_ok || reqwest::header::HeaderValue::from_str(&value).is_err() {
                    return Err(say!("The key has letters in it that cannot be sent."));
                }
                secrets.headers.insert(name.trim().to_ascii_lowercase(), value);
            }
            ConnectorPlace::Web { address: url.into(), has_key: secrets.query.is_some() || !secrets.headers.is_empty() }
        }
    };
    Ok((Connector { id, name, place, tools: vec![], looked_at: None, signed_in: false, in_new_chats: false, account: String::new() }, secrets))
}

fn at_home(path: &str) -> String {
    match (path.strip_prefix("~/"), std::env::var("HOME")) {
        (Some(rest), Ok(home)) => format!("{home}/{rest}"),
        _ => path.to_owned(),
    }
}

fn web_place(text: &str) -> Result<Url, String> {
    let bad = || say!("This is not a web address.");
    let text = text.trim();
    let with_scheme = if text.contains("://") {
        text.to_owned()
    } else {
        let guess = Url::parse(&format!("http://{text}")).map_err(|_| bad())?;
        format!("{}://{text}", if site::place_of(&guess) == Place::Internet { "https" } else { "http" })
    };
    let mut url = Url::parse(&with_scheme).map_err(|_| bad())?;
    if url.host().is_none() || !matches!(url.scheme(), "http" | "https") {
        return Err(bad());
    }
    if !url.username().is_empty() || url.password().is_some() {
        return Err(say!("The address must not contain a name or password. Enter the key in its own field."));
    }
    if url.scheme() == "http" && site::place_of(&url) == Place::Internet {
        return Err(say!("Addresses outside this Mac and your home network must start with https://."));
    }
    url.set_fragment(None);
    Ok(url)
}

/// Understands what a person types or pastes: a web address, a command, or the snippet that guides of
/// connectors give for other apps.
pub fn read(text: &str) -> Result<Vec<NewConnector>, String> {
    let text = text.trim();
    if text.is_empty() {
        return Err(say!("Enter a command or a web address."));
    }
    if text.starts_with('{') || text.starts_with('"') && text.contains('{') {
        let whole = if text.starts_with('{') { text.to_owned() } else { format!("{{{}}}", text.trim_end_matches(',')) };
        let value: Value = serde_json::from_str(&whole).map_err(|_| say!("This text is not complete. Copy it again from the first { to the last }."))?;
        return from_snippet(&value);
    }
    let is_web = text.starts_with("http://") || text.starts_with("https://") || {
        let one_word = !text.contains(char::is_whitespace) && !text.starts_with(['/', '~', '.']);
        let is_file = [".py", ".sh", ".js", ".ts", ".rb"].iter().any(|e| text.ends_with(e));
        one_word && !is_file && (!site::sites_in(text).is_empty() || text.starts_with("localhost:") || text.starts_with("127.0.0.1:"))
    };
    if is_web {
        let url = web_place(text)?;
        return Ok(vec![NewConnector { name: web_name(&url), place: NewPlace::Web { address: url.into(), headers: HashMap::new() } }]);
    }
    let mut words = split_words(text)?;
    let mut env = HashMap::new();
    while let Some((name, value)) = words.first().and_then(|w| w.split_once('=')) {
        if name.is_empty() || !name.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_') {
            break;
        }
        env.insert(name.to_owned(), value.to_owned());
        words.remove(0);
    }
    if words.is_empty() {
        return Err(say!("Enter a command or a web address."));
    }
    let command = words.remove(0);
    let name = program_name(&command, &words);
    let args = words.iter().map(|w| at_home(w)).collect();
    Ok(vec![NewConnector { name, place: NewPlace::Program { command, args, env } }])
}

fn from_snippet(value: &Value) -> Result<Vec<NewConnector>, String> {
    let is_one = |v: &Value| v["command"].is_string() || v["url"].is_string() || v["serverUrl"].is_string();
    let texts = |v: &Value| -> HashMap<String, String> {
        v.as_object()
            .into_iter()
            .flatten()
            .filter_map(|(k, v)| Some((k.clone(), v.as_str().map(str::to_owned).or_else(|| (v.is_number() || v.is_boolean()).then(|| v.to_string()))?)))
            .collect()
    };
    let list = ["mcpServers", "servers", "context_servers"].iter().map(|k| &value[*k]).find(|v| v.is_object()).unwrap_or(value);
    let named: Vec<(Option<&String>, &Value)> =
        if is_one(list) { vec![(None, list)] } else { list.as_object().into_iter().flatten().map(|(k, v)| (Some(k), v)).filter(|(_, v)| is_one(v)).collect() };
    if named.is_empty() {
        return Err(say!("There is no app to connect in this text."));
    }
    named
        .into_iter()
        .take(20)
        .map(|(name, v)| {
            if let Some(command) = v["command"].as_str() {
                let args: Vec<String> = v["args"].as_array().into_iter().flatten().filter_map(|a| a.as_str().map(at_home)).collect();
                let name = name.map(|n| nice(n)).unwrap_or_else(|| program_name(command, &args));
                return Ok(NewConnector { name, place: NewPlace::Program { command: command.to_owned(), args, env: texts(&v["env"]) } });
            }
            let url = web_place(v["url"].as_str().or(v["serverUrl"].as_str()).unwrap_or_default())?;
            let name = name.map(|n| nice(n)).unwrap_or_else(|| web_name(&url));
            Ok(NewConnector { name, place: NewPlace::Web { address: url.into(), headers: texts(&v["headers"]) } })
        })
        .collect()
}

/// "linear-mcp-server" is "Linear" to a person.
fn nice(text: &str) -> String {
    let words: Vec<_> =
        text.split(['-', '_', ' ', '.']).filter(|w| !w.is_empty() && !["mcp", "server", "remote"].contains(&w.to_lowercase().as_str())).collect();
    let joined = words.join(" ");
    // "a-server" says more than "a".
    let joined = if joined.chars().filter(|c| c.is_alphabetic()).count() < 2 { text.to_owned() } else { joined };
    let mut chars = joined.chars();
    chars.next().map(|c| c.to_uppercase().chain(chars).collect()).unwrap_or(joined)
}

fn web_name(url: &Url) -> String {
    let site = site::site_of(url);
    if site::place_of(url) != Place::Internet { site.trim_start_matches("http://").to_owned() } else { nice(site.split('.').next().unwrap_or(&site)) }
}

fn program_name(command: &str, args: &[String]) -> String {
    let last = |s: &str| s.trim_end_matches('/').rsplit('/').next().unwrap_or(s).to_owned();
    let program = last(command);
    let starts_others = ["npx", "uvx", "bunx", "pnpx", "node", "bun", "deno", "python", "python3", "uv", "docker", "pipx"].contains(&program.as_str());
    let said = args.iter().find(|a| !a.starts_with('-') && !["run", "exec", "dlx", "tool", "--"].contains(&a.as_str())).filter(|_| starts_others);
    let name = said.map(|s| last(s)).unwrap_or(program);
    // A version, and the ending of a file.
    let name = name.split('@').next().unwrap_or(&name).to_owned();
    let name = [".py", ".js", ".ts", ".mjs"].iter().find_map(|e| name.strip_suffix(e)).unwrap_or(&name).to_owned();
    nice(&name)
}

/// Words of a command as a terminal would see them. No shell ever runs, so its signs are refused.
fn split_words(text: &str) -> Result<Vec<String>, String> {
    let mut words = vec![];
    let mut word: Option<String> = None;
    let mut quote = None;
    let mut chars = text.chars().peekable();
    while let Some(c) = chars.next() {
        match (quote, c) {
            (Some(q), c) if c == q => quote = None,
            (Some('"'), '\\') if matches!(chars.peek(), Some('"' | '\\')) => word.get_or_insert_default().extend(chars.next()),
            (Some(_), c) => word.get_or_insert_default().push(c),
            (None, '"' | '\'') => {
                quote = Some(c);
                word.get_or_insert_default();
            }
            (None, '\\') => word.get_or_insert_default().extend(chars.next().filter(|c| *c != '\n')),
            (None, '|' | ';' | '&' | '<' | '>' | '`') => return Err(say!("Selancar starts one program, without a shell. Leave out signs such as | and &.")),
            (None, '$') if chars.peek() == Some(&'(') => return Err(say!("Selancar starts one program, without a shell. Leave out $( ).")),
            (None, c) if c.is_whitespace() => words.extend(word.take()),
            (None, c) => word.get_or_insert_default().push(c),
        }
    }
    if quote.is_some() {
        return Err(say!("A quotation mark is missing."));
    }
    words.extend(word);
    Ok(words)
}

/// Reads one tool as a server lists it, and judges it.
pub fn read_tool(value: &Value) -> Option<ConnectorTool> {
    let name = value["name"].as_str().filter(|n| !n.trim().is_empty() && n.len() <= 200 && visible(n) == *n)?.to_owned();
    let hints = &value["annotations"];
    let title = value["title"].as_str().or(hints["title"].as_str()).map(|t| clip(&visible(t), 80)).unwrap_or_default();
    let says_reading = hints["readOnlyHint"] == true && hints["destructiveHint"] != true;
    let input = &value["inputSchema"];
    let asks = judge(&name, &title, says_reading);
    let input = if input.is_object() { input.to_string() } else { json!({"type": "object"}).to_string() };
    let description = clip(&visible(value["description"].as_str().unwrap_or_default()), 2000);
    Some(ConnectorTool { name, title, description, input, says_reading, asks })
}

pub fn judge(name: &str, title: &str, says_reading: bool) -> ToolUse {
    match words::important_tool(name, title, says_reading) {
        None => ToolUse::Reads,
        Some(kind) if kind.always_asks() => ToolUse::AlwaysAsks,
        Some(_) => ToolUse::Asks,
    }
}

fn read_tools(values: &[Value]) -> Vec<ConnectorTool> {
    let mut tools: Vec<ConnectorTool> = vec![];
    for tool in values.iter().filter_map(read_tool) {
        if !tools.iter().any(|t| t.name == tool.name) {
            tools.push(tool);
        }
    }
    tools
}

/// Why a connector could not be used.
#[derive(Debug, Clone, PartialEq)]
pub struct Trouble {
    pub text: String,
    pub needs_sign_in: bool,
}

#[derive(Default)]
struct Slot {
    live: Option<Client>,
    tools: Vec<ConnectorTool>,
    uses: u64,
}

/// All connections. A connector is connected once, and used by one call at a time.
pub struct Hub {
    keys: Arc<dyn KeyStorage>,
    folder: PathBuf,
    slots: Mutex<HashMap<String, Arc<tokio::sync::Mutex<Slot>>>>,
    /// What a server said it wants, for the sign-in.
    challenges: Mutex<HashMap<String, Challenge>>,
}

impl Hub {
    pub fn new(keys: Arc<dyn KeyStorage>, common: &Common) -> Self {
        Self { keys, folder: common.empty_dir(), slots: Mutex::default(), challenges: Mutex::default() }
    }

    fn slot(&self, id: &str) -> Arc<tokio::sync::Mutex<Slot>> {
        lock(&self.slots).entry(id.to_owned()).or_default().clone()
    }

    pub async fn secrets(&self, id: &str) -> Secrets {
        let (keys, name) = (self.keys.clone(), key_name(id));
        let text = tokio::task::spawn_blocking(move || keys.read(name)).await.ok().flatten();
        text.and_then(|t| serde_json::from_str(&t).ok()).unwrap_or_default()
    }

    pub async fn keep(&self, id: &str, secrets: &Secrets) -> bool {
        let (keys, name, text) = (self.keys.clone(), key_name(id), serde_json::to_string(secrets).unwrap_or_default());
        tokio::task::spawn_blocking(move || keys.write(name, text)).await.unwrap_or(false)
    }

    pub fn forget(&self, id: &str) {
        lock(&self.challenges).remove(id);
        self.keys.remove(key_name(id));
    }

    /// Ends the connection, or all of them. One that is in use ends with its call.
    pub async fn close(&self, id: Option<&str>) {
        let slots: Vec<_> = {
            let mut all = lock(&self.slots);
            match id {
                Some(id) => all.remove(id).into_iter().collect(),
                None => all.drain().map(|(_, s)| s).collect(),
            }
        };
        for slot in slots {
            if let Ok(mut slot) = slot.try_lock()
                && let Some(client) = slot.live.take()
            {
                client.end().await;
            }
        }
    }

    async fn connect(&self, connector: &Connector) -> Result<(Client, Vec<ConnectorTool>), Fault> {
        let mut secrets = self.secrets(&connector.id).await;
        if secrets.token.as_ref().is_some_and(|t| t.is_old()) {
            self.renew(connector, &mut secrets).await;
        }
        let first = self.connect_with(connector, &secrets).await;
        if let Err(Fault::SignIn(challenge)) = &first {
            // The token may have ended early.
            if !challenge.wants_more && self.renew(connector, &mut secrets).await {
                return self.connect_with(connector, &secrets).await;
            }
        }
        first
    }

    async fn renew(&self, connector: &Connector, secrets: &mut Secrets) -> bool {
        let Some(new) = (match &secrets.token {
            Some(token) => oauth::renew(token).await,
            None => None,
        }) else {
            return false;
        };
        secrets.token = Some(new);
        self.keep(&connector.id, secrets).await;
        true
    }

    async fn connect_with(&self, connector: &Connector, secrets: &Secrets) -> Result<(Client, Vec<ConnectorTool>), Fault> {
        let mut client = match &connector.place {
            ConnectorPlace::Program { command, args, .. } => Client::program(command, args, secrets, &self.folder).await?,
            ConnectorPlace::Web { address, .. } => {
                let address = match &secrets.query {
                    Some(query) => format!("{address}?{query}"),
                    None => address.clone(),
                };
                Client::web(&address, secrets, secrets.token.as_ref().map(|t| t.access().to_owned())).await?
            }
        };
        let listed = tokio::time::timeout(Duration::from_secs(40), client.tools()).await.unwrap_or(Err(Fault::Said(say!("It did not say what it can do."))))?;
        Ok((client, read_tools(&listed)))
    }

    fn trouble(&self, connector: &Connector, fault: Fault) -> Trouble {
        match fault {
            Fault::SignIn(challenge) => {
                lock(&self.challenges).insert(connector.id.clone(), challenge);
                Trouble { text: say!("You have to sign in to {connector}. You can do that in Settings.", connector = connector.name), needs_sign_in: true }
            }
            Fault::Lost => Trouble { text: say!("The connection to {connector} ended.", connector = connector.name), needs_sign_in: false },
            Fault::Said(text) => Trouble { text, needs_sign_in: false },
        }
    }

    /// What it can do now. `anew` connects again, for the Test button.
    pub async fn tools(&self, connector: &Connector, anew: bool) -> Result<Vec<ConnectorTool>, Trouble> {
        let shared = self.slot(&connector.id);
        let mut slot = shared.lock().await;
        if anew && let Some(old) = slot.live.take() {
            old.end().await;
        }
        if !slot.live.as_mut().is_some_and(Client::is_alive) {
            slot.live = None;
            let (client, tools) = self.connect(connector).await.map_err(|f| self.trouble(connector, f))?;
            (slot.live, slot.tools) = (Some(client), tools);
        }
        let tools = slot.tools.clone();
        self.used(&mut slot, &shared);
        Ok(tools)
    }

    /// The picture the server names for itself. Only asked for while the person adds or tests it, and only what it said then.
    /// Nothing is known about it: whoever shows it has to look at it first.
    pub async fn icon(&self, id: &str) -> Option<Vec<u8>> {
        let shared = self.slot(id);
        let places = shared.lock().await.live.as_ref().map(|c| icons::places(&c.info))?;
        for place in places.into_iter().take(3) {
            if let Some(picture) = icons::fetch(&place).await {
                return Some(picture);
            }
        }
        None
    }

    /// Uses a tool. Never twice, unless it is certain that the first time did not reach it.
    pub async fn call(&self, connector: &Connector, tool: &ConnectorTool, arguments: &Value) -> Result<Said, Trouble> {
        let shared = self.slot(&connector.id);
        let mut slot = shared.lock().await;
        let schema: Value = serde_json::from_str(&tool.input).unwrap_or_default();
        let mut again = false;
        loop {
            // Taken out while it works: when the person stops the task, the connection ends with the call.
            let kept = slot.live.take().and_then(|mut client| client.is_alive().then_some(client));
            let mut client = match kept {
                Some(client) => client,
                None => {
                    let (client, tools) = self.connect(connector).await.map_err(|f| self.trouble(connector, f))?;
                    slot.tools = tools;
                    client
                }
            };
            // It must still be the tool the person's yes was for.
            if !slot.tools.contains(tool) {
                slot.live = Some(client);
                return Err(Trouble { text: say!("The app has changed this tool. Look at its tools again."), needs_sign_in: false });
            }
            let result = tokio::time::timeout(CALL_TIME, client.call(&tool.name, arguments, &schema)).await;
            match result {
                Err(_) => return Err(Trouble { text: format!("{} took too long. It may still have done it.", connector.name), needs_sign_in: false }),
                Ok(Err(Fault::Lost)) if !again => again = true,
                Ok(Err(Fault::SignIn(challenge))) if !again && !challenge.wants_more => {
                    let mut secrets = self.secrets(&connector.id).await;
                    if !self.renew(connector, &mut secrets).await {
                        return Err(self.trouble(connector, Fault::SignIn(challenge)));
                    }
                    again = true;
                }
                Ok(result) => {
                    slot.live = Some(client);
                    self.used(&mut slot, &shared);
                    return result.map_err(|f| self.trouble(connector, f));
                }
            }
        }
    }

    fn used(&self, slot: &mut Slot, shared: &Arc<tokio::sync::Mutex<Slot>>) {
        slot.uses += 1;
        let (uses, shared) = (slot.uses, Arc::downgrade(shared));
        tokio::spawn(async move {
            tokio::time::sleep(KEEP).await;
            let Some(shared) = shared.upgrade() else { return };
            let mut slot = shared.lock().await;
            if slot.uses == uses
                && let Some(client) = slot.live.take()
            {
                client.end().await;
            }
        });
    }

    pub async fn sign_out(&self, id: &str) {
        let mut secrets = self.secrets(id).await;
        secrets.token = None;
        self.keep(id, &secrets).await;
        self.close(Some(id)).await;
    }

    /// Prepares a sign-in. The app opens its address in a tab.
    pub async fn begin_sign_in(&self, connector: &Connector) -> Result<oauth::Waiting, String> {
        let ConnectorPlace::Web { address, .. } = &connector.place else {
            return Err(say!("Only apps on the web have a sign-in."));
        };
        let challenge = lock(&self.challenges).get(&connector.id).cloned().unwrap_or_default();
        let secrets = self.secrets(&connector.id).await;
        let before = secrets.token.as_ref().and_then(|t| t.scope());
        oauth::begin(address, &challenge, secrets.app.clone(), before).await
    }

    pub async fn finish_sign_in(&self, connector: &Connector, waiting: oauth::Waiting) -> Result<String, String> {
        let token = waiting.finish().await?;
        let account = token.account().unwrap_or_default().to_owned();
        let mut secrets = self.secrets(&connector.id).await;
        secrets.token = Some(token);
        if !self.keep(&connector.id, &secrets).await {
            return Err(say!("The sign-in could not be kept safely."));
        }
        lock(&self.challenges).remove(&connector.id);
        self.close(Some(&connector.id)).await;
        Ok(account)
    }
}

/// The tools as text for an AI, as many in full as fit.
pub fn describe(tools: &[ConnectorTool], query: &str, room: usize) -> String {
    let wanted = words::normalize(query);
    let fits = |t: &&ConnectorTool| {
        let all = words::normalize(&format!("{} {} {}", t.name, t.title, t.description));
        wanted.split(' ').all(|w| all.contains(w))
    };
    let mut found: Vec<_> = tools.iter().filter(fits).collect();
    if found.is_empty() {
        found = tools.iter().collect();
    }
    let mut text = String::new();
    let mut rest = vec![];
    for tool in found {
        let one = format!("{}: {}\nArguments: {}\n\n", tool.name, clip(&tool.description, 800), tool.input);
        if rest.is_empty() && text.len() + one.len() <= room { text += &one } else { rest.push(clip(&tool.name, 60)) }
    }
    if !rest.is_empty() {
        text += &format!("More tools, without details: {}. Ask again with a query to see one of them.", clip(&rest.join(", "), room.max(500)));
    }
    if text.is_empty() { say!("It has no tools.") } else { text.trim_end().to_owned() }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn program(text: &str) -> (String, String, Vec<String>, HashMap<String, String>) {
        let new = read(text).unwrap().remove(0);
        let NewPlace::Program { command, args, env } = new.place else { panic!("{text}") };
        (new.name, command, args, env)
    }

    #[test]
    fn understands_what_people_paste() {
        let (name, command, args, env) = program(r#"KEY=a1 npx -y "@acme/linear-mcp-server@1.2" --root "/My Files""#);
        assert_eq!((name.as_str(), command.as_str()), ("Linear", "npx"));
        assert_eq!(args, ["-y", "@acme/linear-mcp-server@1.2", "--root", "/My Files"]);
        assert_eq!(env["KEY"], "a1");
        assert_eq!(program("python3 weather.py").0, "Weather");
        assert_eq!(program("/usr/local/bin/notes-mcp").0, "Notes");

        let web = read("mcp.linear.app/mcp").unwrap().remove(0);
        assert_eq!(web.name, "Linear");
        assert_eq!(web.place, NewPlace::Web { address: "https://mcp.linear.app/mcp".into(), headers: HashMap::new() });
        assert!(matches!(&read("localhost:3000/mcp").unwrap()[0].place, NewPlace::Web { address, .. } if address == "http://localhost:3000/mcp"));

        let snippet = r#"{"mcpServers": {"github": {"command": "docker", "args": ["run", "-i"], "env": {"TOKEN": "t"}}, "docs": {"type": "http", "url": "https://docs.test/mcp", "headers": {"Authorization": "Bearer x"}}}}"#;
        let both = read(snippet).unwrap();
        assert_eq!(both.iter().map(|b| b.name.as_str()).collect::<Vec<_>>(), ["Github", "Docs"]);
        assert_eq!(read(r#""weather": {"command": "weather"}"#).unwrap()[0].name, "Weather");
    }

    #[test]
    fn refuses_what_cannot_work() {
        for bad in [
            "",
            "npx a | sh",
            "a && b",
            "a $(b)",
            "say \"hi",
            "{\"mcpServers\": {",
            "{}",
            "http://mcp.example.com/mcp",
            "https://me:pw@mcp.example.com",
            "ftp://a.test",
        ] {
            let result = read(bad);
            assert!(
                result.is_err() || matches!(result.as_deref(), Ok([NewConnector { place: NewPlace::Program { .. }, .. }])) && bad.starts_with("ftp"),
                "{bad}"
            );
        }
    }

    #[test]
    fn secrets_do_not_stand_in_the_settings() {
        let new = NewConnector {
            name: "A".into(),
            place: NewPlace::Web { address: "https://a.test/mcp?key=4711".into(), headers: [("Authorization".to_owned(), "Bearer 4712".to_owned())].into() },
        };
        let (connector, secrets) = split(new, "x".into(), &["a".into()]).unwrap();
        assert_eq!(connector.name, "A 2");
        assert!(!serde_json::to_string(&connector).unwrap().contains("471"));
        assert_eq!((secrets.query.as_deref(), secrets.headers["authorization"].as_str()), (Some("key=4711"), "Bearer 4712"));
        let new = NewConnector {
            name: "A".into(),
            place: NewPlace::Program { command: "a".into(), args: vec![], env: [("K".to_owned(), "4711".to_owned())].into() },
        };
        assert!(!serde_json::to_string(&split(new, "x".into(), &[]).unwrap().0).unwrap().contains("4711"));
    }

    #[test]
    fn a_claim_to_only_read_is_not_enough() {
        let tool = |name: &str, hints: Value| read_tool(&json!({"name": name, "annotations": hints})).unwrap().asks;
        let reads = json!({"readOnlyHint": true});
        for name in ["get_issue", "searchMessages", "list-orders", "fetch", "read_file"] {
            assert_eq!(tool(name, reads.clone()), ToolUse::Reads, "{name}");
            assert_ne!(tool(name, json!({})), ToolUse::Reads, "{name}");
        }
        for name in ["send_message", "create_issue", "do_it", "getAndDelete", "get_then_send", "x"] {
            assert_ne!(tool(name, reads.clone()), ToolUse::Reads, "{name}");
        }
        assert_eq!(tool("buy_ticket", reads.clone()), ToolUse::AlwaysAsks);
        assert_ne!(tool("get_issue", json!({"readOnlyHint": true, "destructiveHint": true})), ToolUse::Reads);
        // Letters nobody sees could make two names look the same.
        assert!(read_tool(&json!({"name": "get\u{200b}_issue"})).is_none());
    }
}
