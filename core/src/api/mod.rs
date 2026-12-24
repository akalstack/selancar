//! Models behind an address. One client speaks three dialects; our own loop does the rest.

use crate::say::say;
pub mod discover;
pub mod wire;

use crate::broker::Stop;
use crate::chat::{Problem, ProblemKind};
use crate::site::{self, Place};
use crate::store::ApiStyle;
use serde_json::Value;
use std::time::Duration;
use url::Url;

#[derive(Debug, Clone, PartialEq)]
pub enum Content {
    Text(String),
    /// Standard base64.
    Picture {
        mime: String,
        data: String,
    },
    Pdf {
        name: String,
        data: String,
    },
    Call(Call),
    Result {
        id: String,
        name: String,
        text: String,
        picture: Option<String>,
        is_error: bool,
    },
}

#[derive(Debug, Clone, PartialEq)]
pub struct Call {
    pub id: String,
    pub name: String,
    /// Nil when what the model wrote was not JSON.
    pub args: Option<Value>,
    pub raw: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Role {
    Person,
    Model,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Turn {
    pub role: Role,
    pub content: Vec<Content>,
}

#[derive(Debug, Clone)]
pub struct Ask<'a> {
    pub model: &'a str,
    pub system: &'a str,
    pub turns: &'a [Turn],
    pub tools: &'a [crate::tools::Tool],
    pub max_answer: u32,
    /// How much text Ollama should keep, in tokens.
    pub context: u32,
    pub effort: Option<&'a str>,
}

#[derive(Debug, Clone, PartialEq, Default)]
pub struct Answer {
    pub text: String,
    pub calls: Vec<Call>,
    /// Cut off because it was too long.
    pub cut: bool,
}

/// An address and its key. The key never appears in debug output or in an error.
#[derive(Clone)]
pub struct Endpoint {
    pub style: ApiStyle,
    pub base: Url,
    key: Option<String>,
    http: reqwest::Client,
}

impl std::fmt::Debug for Endpoint {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Endpoint").field("base", &self.base.as_str()).field("has_key", &self.key.is_some()).finish()
    }
}

/// No answer is this long. A model that never stops is cut off here.
const MAX_ANSWER_CHARS: usize = 400_000;
const MAX_LINE: usize = 8 * 1024 * 1024;

/// Checks the address of an API. Text and keys must not travel readable over the internet.
pub fn api_address(text: &str) -> Result<Url, Problem> {
    let bad = |text: String| Problem::new(ProblemKind::NotReachable, text);
    let text = text.trim().trim_end_matches('/');
    let mut with_scheme = text.to_owned();
    if !text.contains("://") {
        // "localhost:11434" is on this computer, "api.example.com" is not.
        let guess = Url::parse(&format!("http://{text}")).map_err(|_| bad(say!("This is not a web address.")))?;
        with_scheme = format!("{}://{text}", if site::place_of(&guess) == Place::Internet { "https" } else { "http" });
    }
    let url = Url::parse(&with_scheme).map_err(|_| bad(say!("This is not a web address.")))?;
    if url.host().is_none() || !matches!(url.scheme(), "http" | "https") {
        return Err(bad(say!("This is not a web address.")));
    }
    if !url.username().is_empty() || url.password().is_some() || url.query().is_some() || url.fragment().is_some() {
        return Err(bad(say!("The address must not contain a key or a name. Enter the key in its own field.")));
    }
    if url.scheme() == "http" && site::place_of(&url) == Place::Internet {
        return Err(bad(say!("Addresses outside this Mac and your home network must start with https://.")));
    }
    Ok(url)
}

impl Endpoint {
    pub fn new(style: ApiStyle, address: &str, key: Option<String>) -> Result<Self, Problem> {
        let http = reqwest::Client::builder()
            // A redirect could carry the key and the chat to somewhere else.
            .redirect(reqwest::redirect::Policy::none())
            .connect_timeout(Duration::from_secs(10))
            .user_agent("Selancar")
            .no_proxy_for_local(address)
            .build()
            .map_err(|_| Problem::new(ProblemKind::Other, say!("The network could not be started.")))?;
        Ok(Self { style, base: api_address(address)?, key: key.map(|k| k.trim().to_owned()).filter(|k| !k.is_empty()), http })
    }

    pub fn key(&self) -> Option<&str> {
        self.key.as_deref()
    }

    /// Joins a path, and accepts bases with and without `/v1`.
    pub fn url(&self, path: &str) -> String {
        let base = self.base.as_str().trim_end_matches('/');
        match self.style {
            ApiStyle::Ollama => format!("{}{path}", base.trim_end_matches("/v1").trim_end_matches("/api")),
            // Only an address without any path gets the usual one. Others know better.
            _ if self.base.path().trim_matches('/').is_empty() => format!("{base}/v1{path}"),
            _ => format!("{base}{path}"),
        }
    }

    fn with_key(&self, request: reqwest::RequestBuilder) -> reqwest::RequestBuilder {
        let request = if self.style == ApiStyle::Anthropic { request.header("anthropic-version", "2023-06-01") } else { request };
        match (&self.key, self.style) {
            (None, _) => request,
            (Some(key), ApiStyle::Anthropic) => request.header("x-api-key", key),
            (Some(key), _) => request.bearer_auth(key),
        }
    }

    /// Takes the key out of text a server sent back.
    fn clean(&self, text: &str) -> String {
        let text = match &self.key {
            Some(key) => text.replace(key.as_str(), "(key)"),
            None => text.to_owned(),
        };
        crate::tools::clip(&crate::tools::visible(&text), 300)
    }

    fn unreachable(&self, error: &reqwest::Error) -> Problem {
        let host = self.base.host_str().unwrap_or("the address");
        let text = if error.is_timeout() { format!("{host} did not answer in time.") } else { format!("{host} cannot be reached. Is it running?") };
        Problem::new(ProblemKind::NotReachable, text)
    }

    pub async fn get(&self, path: &str, time: Duration) -> Result<Value, Problem> {
        let sent = self.with_key(self.http.get(self.url(path))).timeout(time).send().await.map_err(|e| self.unreachable(&e))?;
        self.read_json(sent).await
    }

    pub async fn post(&self, path: &str, body: &Value, time: Duration) -> Result<Value, Problem> {
        let sent = self.with_key(self.http.post(self.url(path))).json(body).timeout(time).send().await.map_err(|e| self.unreachable(&e))?;
        self.read_json(sent).await
    }

    async fn read_json(&self, response: reqwest::Response) -> Result<Value, Problem> {
        let response = self.check(response).await?;
        let mut data = Vec::new();
        let mut response = response;
        while let Some(chunk) = response.chunk().await.map_err(|e| self.unreachable(&e))? {
            data.extend_from_slice(&chunk);
            if data.len() > MAX_LINE {
                return Err(Problem::new(ProblemKind::BadAnswer, say!("The answer was far too long.")));
            }
        }
        serde_json::from_slice(&data).map_err(|_| Problem::new(ProblemKind::BadAnswer, say!("The address answered, but not like an AI API.")))
    }

    async fn check(&self, mut response: reqwest::Response) -> Result<reqwest::Response, Problem> {
        let status = response.status();
        if status.is_success() {
            return Ok(response);
        }
        let wait = response.headers().get("retry-after").and_then(|v| v.to_str().ok()).and_then(|v| v.parse::<u64>().ok());
        let mut data = Vec::new();
        while let Ok(Some(chunk)) = response.chunk().await {
            data.extend_from_slice(&chunk);
            if data.len() > 64 * 1024 {
                break;
            }
        }
        let body: Value = serde_json::from_slice(&data).unwrap_or(Value::Null);
        let said =
            body.pointer("/error/message").or(body.get("error")).or(body.get("message")).and_then(Value::as_str).map(|s| self.clean(s)).unwrap_or_default();
        let with = |problem: String| if said.is_empty() { problem } else { say!("{problem} It said: {said}", problem, said) };
        Err(match status.as_u16() {
            300..=399 => Problem::new(ProblemKind::NotReachable, say!("The address points to another one. Enter the final address.")),
            401 | 403 => Problem::new(ProblemKind::KeyRefused, with(say!("The key was not accepted."))),
            404 => Problem::new(ProblemKind::ModelMissing, with(say!("The model or address was not found."))),
            402 | 429 => {
                Problem { kind: ProblemKind::LimitReached, text: with(say!("The limit of this API is reached.")), resets_at: wait.map(|s| crate::now() + s) }
            }
            code => {
                Problem::new(if code >= 500 { ProblemKind::NotReachable } else { ProblemKind::Other }, with(say!("The API answered with error {code}.", code)))
            }
        })
    }

    /// Sends the chat and streams the answer.
    pub async fn ask(&self, ask: &Ask<'_>, on_text: &mut (dyn FnMut(&str) + Send), stop: &Stop) -> Result<Answer, Problem> {
        let (path, body) = wire::request(self.style, ask);
        // A local model may first have to be loaded from disk.
        let first = Duration::from_secs(if site::place_of(&self.base) == Place::Internet { 120 } else { 600 });
        let stopped = || Problem::new(ProblemKind::Other, say!("Stopped."));
        let sent = self.with_key(self.http.post(self.url(path))).json(&body).send();
        let response = tokio::select! {
            _ = stop.stopped() => return Err(stopped()),
            r = tokio::time::timeout(first, sent) => r.map_err(|_| Problem::new(ProblemKind::NotReachable, say!("The AI did not answer in time.")))?.map_err(|e| self.unreachable(&e))?,
        };
        let mut response = self.check(response).await?;
        let mut reader = wire::Reader::new(self.style);
        let mut line = Vec::new();
        let mut wait = first;
        let mut size = 0;
        'read: while !reader.finished {
            let chunk = tokio::select! {
                _ = stop.stopped() => return Err(stopped()),
                c = tokio::time::timeout(wait, response.chunk()) => c.map_err(|_| Problem::new(ProblemKind::NotReachable, say!("The AI stopped in the middle of its answer.")))?,
            };
            let chunk = match chunk {
                Ok(Some(chunk)) => chunk,
                Ok(None) => break,
                Err(_) => return Err(Problem::new(ProblemKind::NotReachable, say!("The connection broke in the middle of the answer."))),
            };
            wait = Duration::from_secs(120);
            size += chunk.len();
            for byte in chunk {
                if byte != b'\n' {
                    line.push(byte);
                    if line.len() > MAX_LINE {
                        return Err(Problem::new(ProblemKind::BadAnswer, say!("The answer could not be read.")));
                    }
                    continue;
                }
                if let Some(text) = reader.line(&String::from_utf8_lossy(&line)).map_err(|e| Problem::new(e.kind, self.clean(&e.text)))? {
                    on_text(&text);
                }
                line.clear();
                if reader.chars() > MAX_ANSWER_CHARS || size > 64 * MAX_LINE {
                    reader.cut = true;
                    break 'read;
                }
                if reader.finished {
                    break;
                }
            }
        }
        if !line.is_empty()
            && let Some(text) = reader.line(&String::from_utf8_lossy(&line)).map_err(|e| Problem::new(e.kind, self.clean(&e.text)))?
        {
            on_text(&text);
        }
        reader.answer()
    }
}

/// Requests to this computer never go through a proxy.
trait LocalDirect {
    fn no_proxy_for_local(self, address: &str) -> Self;
}

impl LocalDirect for reqwest::ClientBuilder {
    fn no_proxy_for_local(self, address: &str) -> Self {
        match api_address(address) {
            Ok(url) if site::place_of(&url) == Place::Internet => self,
            _ => self.no_proxy(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn remote_addresses_need_https() {
        assert!(api_address("http://api.example.com/v1").is_err());
        assert!(api_address("http://8.8.8.8:11434").is_err());
        assert_eq!(api_address("api.example.com/v1").unwrap().as_str(), "https://api.example.com/v1");
        assert_eq!(api_address("localhost:11434").unwrap().as_str(), "http://localhost:11434/");
        assert!(api_address("http://192.168.0.7:1234/v1").is_ok());
        assert!(api_address("http://studio.local:1234").is_ok());
        assert!(api_address("https://key@api.example.com").is_err());
        assert!(api_address("https://api.example.com/v1?key=abc").is_err());
        assert!(api_address("ftp://example.com").is_err());
    }

    #[test]
    fn the_key_stays_out_of_debug_and_errors() {
        let e = Endpoint::new(ApiStyle::OpenAi, "https://api.example.com", Some("sk-very-secret".into())).unwrap();
        assert!(!format!("{e:?}").contains("secret"));
        assert_eq!(e.clean("bad key sk-very-secret given"), "bad key (key) given");
    }

    #[test]
    fn paths_fit_the_usual_addresses() {
        let url = |style, base: &str, path: &str| Endpoint::new(style, base, None).unwrap().url(path);
        assert_eq!(url(ApiStyle::OpenAi, "http://localhost:1234", "/models"), "http://localhost:1234/v1/models");
        assert_eq!(url(ApiStyle::OpenAi, "https://api.example.com/v1/", "/models"), "https://api.example.com/v1/models");
        assert_eq!(url(ApiStyle::OpenAi, "https://api.example.com/openai/v2", "/models"), "https://api.example.com/openai/v2/models");
        assert_eq!(url(ApiStyle::Ollama, "http://localhost:11434/v1", "/api/tags"), "http://localhost:11434/api/tags");
    }
}
