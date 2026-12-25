//! Signing in to a connector on the web, the standard way of the Model Context Protocol (OAuth 2.1).
//!
//! The person signs in on the service's own page, in a browser tab. Selancar never sees the password. It gets
//! a token that is only valid for this one server, and keeps it in the key storage.

use super::client::{self, Challenge};
use crate::broker::lock;
use crate::httpd::{self, Outgoing, Received, Server};
use crate::say::say;
use crate::site::{self, Place};
use crate::tools::{clip, visible};
use crate::{now, random_bytes, random_id};
use base64::Engine;
use base64::engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tokio::sync::oneshot;
use url::Url;

/// Services that know Selancar under a fixed name also want a fixed address to come back to.
pub const FIXED_PORT: u16 = 33418;
const PATIENCE: Duration = Duration::from_secs(600);

/// A name the person got from the service, for services that do not hand one out by themselves.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct App {
    pub id: String,
    #[serde(default)]
    pub secret: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Token {
    access: String,
    refresh: Option<String>,
    until: Option<u64>,
    /// Where it came from. It is renewed there and nowhere else.
    at: String,
    basic: bool,
    app: App,
    resource: String,
    scope: Option<String>,
    /// Whose sign-in it is, when the service says so. Only for the person to read.
    #[serde(default)]
    account: Option<String>,
}

impl Token {
    pub fn access(&self) -> &str {
        &self.access
    }
    pub fn is_old(&self) -> bool {
        self.until.is_some_and(|u| u < now() + 60)
    }
    pub fn account(&self) -> Option<&str> {
        self.account.as_deref()
    }
    pub fn scope(&self) -> Option<&str> {
        self.scope.as_deref()
    }
}

/// A sign-in that waits for the person.
pub struct Waiting {
    pub url: String,
    answer: oneshot::Receiver<String>,
    server: Server,
    http: reqwest::Client,
    issuer: String,
    must_name_issuer: bool,
    state: String,
    proof: String,
    token_at: String,
    back: String,
    basic: bool,
    app: App,
    resource: String,
    scope: Option<String>,
}

type Result<T, E = String> = std::result::Result<T, E>;

/// An address a server names. It must be protected, and a server on the internet must not lead Selancar to
/// something on this computer or at home.
fn fine(address: &str, server: &Url) -> Result<Url> {
    let bad = || say!("The server's sign-in points to an address that Selancar does not open.");
    let url = Url::parse(address).map_err(|_| bad())?;
    let near = site::place_of(server) != Place::Internet;
    let ok = match site::place_of(&url) {
        Place::Internet => url.scheme() == "https",
        _ => near && matches!(url.scheme(), "http" | "https"),
    };
    if ok && url.username().is_empty() && url.password().is_none() { Ok(url) } else { Err(bad()) }
}

async fn get(http: &reqwest::Client, url: Url) -> Option<Value> {
    let response = http.get(url).header("accept", "application/json").timeout(Duration::from_secs(15)).send().await.ok()?;
    if !response.status().is_success() {
        return None;
    }
    read(response).await
}

async fn read(mut response: reqwest::Response) -> Option<Value> {
    let mut data = Vec::new();
    while let Some(chunk) = response.chunk().await.ok()? {
        data.extend_from_slice(&chunk);
        if data.len() > 1 << 20 {
            return None;
        }
    }
    serde_json::from_slice(&data).ok()
}

/// A well-known address, with the path of the original at its end.
fn well_known(of: &Url, name: &str) -> Vec<Url> {
    let path = of.path().trim_end_matches('/');
    let mut urls = vec![];
    for tail in if path.is_empty() { vec![""] } else { vec![path, ""] } {
        let mut url = of.clone();
        url.set_query(None);
        url.set_fragment(None);
        url.set_path(&format!("/.well-known/{name}{tail}"));
        urls.push(url);
    }
    urls
}

fn text(value: &Value, key: &str) -> Option<String> {
    value[key].as_str().filter(|s| !s.is_empty()).map(str::to_owned)
}

fn holds(value: &Value, key: &str, what: &str) -> bool {
    value[key].as_array().is_some_and(|a| a.iter().any(|v| v == what))
}

/// The server's own address, as tokens name it.
fn canonical(server: &Url) -> String {
    let mut url = server.clone();
    url.set_fragment(None);
    let text = url.to_string();
    if url.path() == "/" && url.query().is_none() { text.trim_end_matches('/').to_owned() } else { text }
}

/// A resource stands for itself and for what lies below it.
fn covers(resource: &str, server: &Url) -> bool {
    let Ok(resource) = Url::parse(resource) else { return false };
    let path = resource.path().trim_end_matches('/');
    resource.origin() == server.origin() && (server.path().trim_end_matches('/') == path || server.path().starts_with(&format!("{path}/")))
}

/// Finds out where to sign in, and opens the door for the way back.
pub async fn begin(server: &str, challenge: &Challenge, app: Option<App>, before: Option<&str>) -> Result<Waiting> {
    let server = Url::parse(server).map_err(|_| say!("This is not a web address."))?;
    let http = client::http(server.as_str()).map_err(|_| say!("The network could not be started."))?;

    let mut places = vec![];
    if let Some(named) = &challenge.metadata {
        places.push(fine(named, &server)?);
    }
    places.extend(well_known(&server, "oauth-protected-resource"));
    let mut about = None;
    for place in places {
        if let Some(found) = get(&http, place).await.filter(|f| f["authorization_servers"].is_array()) {
            about = Some(found);
            break;
        }
    }
    let (issuer, resource, offered) = match &about {
        Some(about) => {
            let resource = text(about, "resource").ok_or(say!("The server does not say what a sign-in is for."))?;
            if !covers(&resource, &server) {
                return Err(say!("The server asks to sign in for a different service, so Selancar stopped."));
            }
            let issuer = about["authorization_servers"][0].as_str().ok_or(say!("The server does not say where to sign in."))?.to_owned();
            let offered = about["scopes_supported"].as_array().map(|s| s.iter().filter_map(Value::as_str).collect::<Vec<_>>().join(" "));
            (issuer, resource, offered.filter(|s| !s.is_empty()))
        }
        // Servers from before 2025-06 sign in at their own address.
        None => (server.origin().ascii_serialization(), canonical(&server), None),
    };

    let at = fine(&issuer, &server)?;
    let mut places = well_known(&at, "oauth-authorization-server");
    places.truncate(1);
    places.extend(well_known(&at, "openid-configuration").into_iter().take(1));
    if !matches!(at.path(), "" | "/") {
        let mut url = at.clone();
        url.set_path(&format!("{}/.well-known/openid-configuration", at.path().trim_end_matches('/')));
        places.push(url);
    }
    let mut found = None;
    for place in places {
        // It has to be about the very service that was named.
        let same = |f: &Value| f["issuer"].as_str().is_some_and(|i| i == issuer || about.is_none() && i.trim_end_matches('/') == issuer);
        if let Some(answer) = get(&http, place).await.filter(same) {
            found = Some(answer);
            break;
        }
    }
    let about_service = found.ok_or(say!("The server does not say how to sign in. It may need a key instead."))?;
    if !holds(&about_service, "code_challenge_methods_supported", "S256") {
        return Err(say!("The sign-in of this server is not safe enough, so Selancar does not use it."));
    }
    let page = fine(&text(&about_service, "authorization_endpoint").ok_or(say!("The server has no sign-in page."))?, &server)?;
    let token_at = fine(&text(&about_service, "token_endpoint").ok_or(say!("The server gives no tokens."))?, &server)?;
    // The name the service itself uses for later comparison.
    let issuer = text(&about_service, "issuer").unwrap_or(issuer);

    let state = random_id(32);
    let (tell, answer) = oneshot::channel();
    let tell = Arc::new(Mutex::new(Some(tell)));
    let expected = state.clone();
    let handle = move |request: Received| {
        let (tell, expected) = (tell.clone(), expected.clone());
        async move {
            // Another page on this computer may knock as well. Only the one with our secret is heard.
            let ours = url::form_urlencoded::parse(request.query.as_bytes()).any(|(k, v)| k == "state" && v == expected);
            if request.method != "GET" || request.path != "/callback" || !ours {
                return Outgoing::status(404);
            }
            if let Some(tell) = lock(&tell).take() {
                let _ = tell.send(request.query);
            }
            Outgoing::page(BACK.into())
        }
    };
    let port = if app.is_some() { FIXED_PORT } else { 0 };
    let back_server =
        httpd::serve_at(port, |peer| peer.ip().is_loopback(), handle).await.map_err(|_| say!("Another sign-in is still open. Try again in a moment."))?;
    let back = format!("http://127.0.0.1:{}/callback", back_server.port);

    // What was granted before is asked for again, so nothing gets lost.
    let mut scopes: Vec<String> = vec![];
    for scope in [challenge.scope.as_deref().or(offered.as_deref()), before].into_iter().flatten().flat_map(str::split_whitespace) {
        if !scopes.iter().any(|s| s == scope) {
            scopes.push(scope.to_owned());
        }
    }
    let scope = Some(scopes.join(" ")).filter(|s| !s.is_empty());

    let app = match app {
        Some(app) => app,
        None => {
            let at = text(&about_service, "registration_endpoint").ok_or_else(needs_app)?;
            register(&http, fine(&at, &server)?, &back, scope.as_deref()).await?
        }
    };
    let ways = &about_service["token_endpoint_auth_methods_supported"];
    // Without a list, the standard says it is this one.
    let basic = app.secret.is_some() && (ways.is_null() || holds(&about_service, "token_endpoint_auth_methods_supported", "client_secret_basic"));

    let proof = URL_SAFE_NO_PAD.encode(random_bytes::<48>());
    let mut url = page;
    {
        let mut query = url.query_pairs_mut();
        query.append_pair("response_type", "code").append_pair("client_id", &app.id).append_pair("redirect_uri", &back);
        query.append_pair("state", &state).append_pair("code_challenge", &challenge_of(&proof)).append_pair("code_challenge_method", "S256");
        query.append_pair("resource", &resource);
        if let Some(scope) = &scope {
            query.append_pair("scope", scope);
        }
    }
    Ok(Waiting {
        url: url.into(),
        answer,
        server: back_server,
        http,
        issuer,
        must_name_issuer: about_service["authorization_response_iss_parameter_supported"] == true,
        state,
        proof,
        token_at: token_at.into(),
        back,
        basic,
        app,
        resource,
        scope,
    })
}

/// Shown when a service gives out no names by itself.
pub fn needs_app() -> String {
    say!("This service only lets apps in that it knows. Make an app there and enter its client ID.")
}

const BACK: &str = "<!doctype html><meta charset=utf-8><meta name=color-scheme content=\"light dark\"><title>Selancar</title>\
<style>body{font:15px system-ui;display:grid;place-items:center;height:90vh;margin:0}</style><p>You can close this tab and go on in Selancar.";

fn challenge_of(proof: &str) -> String {
    URL_SAFE_NO_PAD.encode(Sha256::digest(proof.as_bytes()))
}

async fn register(http: &reqwest::Client, at: Url, back: &str, scope: Option<&str>) -> Result<App> {
    let mut about = json!({
        "client_name": "Selancar",
        "application_type": "native",
        "redirect_uris": [back],
        "grant_types": ["authorization_code", "refresh_token"],
        "response_types": ["code"],
        "token_endpoint_auth_method": "none",
    });
    if let Some(scope) = scope {
        about["scope"] = scope.into();
    }
    let answer = http.post(at).json(&about).timeout(Duration::from_secs(20)).send().await.map_err(|_| say!("The sign-in service cannot be reached."))?;
    if !answer.status().is_success() {
        return Err(needs_app());
    }
    let answer = read(answer).await.ok_or(say!("The sign-in service gave an answer that Selancar cannot read."))?;
    Ok(App { id: text(&answer, "client_id").ok_or_else(needs_app)?, secret: text(&answer, "client_secret") })
}

impl Waiting {
    /// Waits for the person, and trades what comes back for a token.
    pub async fn finish(self) -> Result<Token> {
        let query = tokio::time::timeout(PATIENCE, self.answer).await.ok().and_then(Result::ok).ok_or(say!("The sign-in was not finished."))?;
        // The tab still has to get its page, so its server ends a little later.
        let server = self.server;
        tokio::spawn(async move {
            tokio::time::sleep(Duration::from_secs(2)).await;
            drop(server);
        });
        let get = |key: &str| url::form_urlencoded::parse(query.as_bytes()).find(|(k, _)| k == key).map(|(_, v)| v.into_owned());
        if get("state").as_deref() != Some(&self.state) {
            return Err(say!("The sign-in was not finished."));
        }
        // Compared letter by letter, before anything else in the answer is believed.
        match get("iss") {
            Some(named) if named != self.issuer => return Err(say!("The answer came from a different service, so Selancar stopped.")),
            None if self.must_name_issuer => return Err(say!("The answer did not say which service it came from, so Selancar stopped.")),
            _ => {}
        }
        if let Some(error) = get("error") {
            return Err(match get("error_description") {
                _ if error == "access_denied" => say!("You did not allow it."),
                Some(said) => say!("The service did not sign you in. It said: {said}", said = clip(&visible(&said), 200)),
                None => say!("The service did not sign you in."),
            });
        }
        let code = get("code").ok_or(say!("The sign-in was not finished."))?;
        let form = [("grant_type", "authorization_code"), ("code", &code), ("redirect_uri", &self.back), ("code_verifier", &self.proof)];
        let base = Token {
            access: String::new(),
            refresh: None,
            until: None,
            at: self.token_at,
            basic: self.basic,
            app: self.app,
            resource: self.resource,
            scope: self.scope,
            account: None,
        };
        trade(&self.http, &base, &form).await
    }
}

async fn trade(http: &reqwest::Client, base: &Token, form: &[(&str, &str)]) -> Result<Token> {
    let mut pairs = form.to_vec();
    pairs.push(("resource", &base.resource));
    let mut request = http.post(&base.at).header("content-type", "application/x-www-form-urlencoded").header("accept", "application/json");
    match (&base.app.secret, base.basic) {
        (Some(secret), true) => {
            let part = |s: &str| url::form_urlencoded::byte_serialize(s.as_bytes()).collect::<String>();
            request = request.header("authorization", format!("Basic {}", STANDARD.encode(format!("{}:{}", part(&base.app.id), part(secret)))));
        }
        (secret, _) => {
            pairs.push(("client_id", &base.app.id));
            pairs.extend(secret.as_ref().map(|s| ("client_secret", s.as_str())));
        }
    }
    let body = url::form_urlencoded::Serializer::new(String::new()).extend_pairs(pairs).finish();
    let answer = request.body(body).timeout(Duration::from_secs(20)).send().await.map_err(|_| say!("The sign-in service cannot be reached."))?;
    let ok = answer.status().is_success();
    let answer = read(answer).await.unwrap_or_default();
    let access = text(&answer, "access_token").filter(|_| ok).ok_or(say!("The service did not accept the sign-in."))?;
    if !answer["token_type"].as_str().is_some_and(|t| t.eq_ignore_ascii_case("bearer")) {
        return Err(say!("The service gave a kind of token that Selancar does not know."));
    }
    Ok(Token {
        access,
        refresh: text(&answer, "refresh_token").or(base.refresh.clone()),
        until: answer["expires_in"].as_u64().map(|s| now() + s),
        scope: text(&answer, "scope").or(base.scope.clone()),
        account: account(&answer).or(base.account.clone()),
        ..base.clone()
    })
}

/// There is no standard for it, so these are the names services use. Nothing is asked for it.
fn account(answer: &Value) -> Option<String> {
    let found = ["workspace_name", "team_name", "account_name", "email"].iter().find_map(|key| text(answer, key));
    let name = found.or_else(|| text(&answer["team"], "name")).or_else(|| text(&answer["workspace"], "name"))?;
    Some(crate::tools::clip(&crate::tools::visible(&name), 60)).filter(|n| !n.is_empty())
}

/// A fresh token for an old one, without the person. Nil when they have to sign in again.
pub async fn renew(old: &Token) -> Option<Token> {
    let refresh = old.refresh.clone()?;
    let http = client::http(&old.at).ok()?;
    trade(&http, old, &[("grant_type", "refresh_token"), ("refresh_token", &refresh)]).await.ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_proof_is_the_one_of_the_standard() {
        // The example of RFC 7636.
        assert_eq!(challenge_of("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM");
    }

    #[test]
    fn a_server_cannot_point_anywhere() {
        let far = Url::parse("https://mcp.test/mcp").unwrap();
        for bad in ["http://login.test/", "https://127.0.0.1/x", "http://192.168.1.1/", "file:///etc/passwd", "https://a:b@login.test/", "javascript:alert(1)"]
        {
            assert!(fine(bad, &far).is_err(), "{bad}");
        }
        assert!(fine("https://login.test/", &far).is_ok());
        assert!(fine("http://127.0.0.1:99/x", &Url::parse("http://127.0.0.1:98/mcp").unwrap()).is_ok());
    }

    #[test]
    fn a_token_is_only_for_the_server_itself() {
        let server = Url::parse("https://mcp.test/team/mcp").unwrap();
        for good in ["https://mcp.test/team/mcp", "https://mcp.test/team", "https://mcp.test", "https://mcp.test/"] {
            assert!(covers(good, &server), "{good}");
        }
        for bad in ["https://other.test/team/mcp", "https://mcp.test/te", "http://mcp.test/team/mcp", "https://mcp.test/other"] {
            assert!(!covers(bad, &server), "{bad}");
        }
        assert_eq!(canonical(&Url::parse("https://mcp.test/").unwrap()), "https://mcp.test");
        let urls: Vec<_> = well_known(&server, "x").into_iter().map(String::from).collect();
        assert_eq!(urls, ["https://mcp.test/.well-known/x/team/mcp", "https://mcp.test/.well-known/x"]);
    }
}
