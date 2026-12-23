//! Finds AI apps that run on this computer, and tries out a new connection.

use super::*;
use crate::say::say;
use crate::store::ApiModel;
use serde_json::json;

/// A known app that answers on its usual port.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct LocalApp {
    pub name: String,
    pub address: String,
    pub style: ApiStyle,
    pub models: Vec<String>,
}

/// Name, port, style, and a path only that app knows, so another server on the port is not mistaken for it.
const KNOWN: &[(&str, u16, ApiStyle, &str)] = &[
    ("Ollama", 11434, ApiStyle::Ollama, "/api/version"),
    ("LM Studio", 1234, ApiStyle::OpenAi, "/api/v0/models"),
    ("llama.cpp", 8080, ApiStyle::OpenAi, "/props"),
    ("vLLM", 8000, ApiStyle::OpenAi, "/version"),
    ("Jan", 1337, ApiStyle::OpenAi, "/v1/models"),
];

/// Looks for running apps. Only called when the person opens the list, never on its own.
pub async fn find_local_apps() -> Vec<LocalApp> {
    let mut searches = tokio::task::JoinSet::new();
    for (i, known) in KNOWN.iter().enumerate() {
        searches.spawn(async move { (i, look_at(known).await) });
    }
    let mut found = Vec::new();
    while let Some(result) = searches.join_next().await {
        if let Ok((i, Some(app))) = result {
            found.push((i, app));
        }
    }
    found.sort_by_key(|(i, _)| *i);
    found.into_iter().map(|(_, app)| app).collect()
}

async fn look_at((name, port, style, sign): &(&str, u16, ApiStyle, &str)) -> Option<LocalApp> {
    let address = format!("http://127.0.0.1:{port}");
    let short = Duration::from_millis(1500);
    // The sign is asked at the root, which is how the Ollama style joins paths.
    Endpoint::new(ApiStyle::Ollama, &address, None).ok()?.get(sign, short).await.ok()?;
    let endpoint = Endpoint::new(*style, &address, None).ok()?;
    let models = list_models(&endpoint).await.ok()?;
    Some(LocalApp { name: (*name).into(), address, style: *style, models: models.into_iter().map(|m| m.id).collect() })
}

/// Asks which models there are. Knows nothing about their abilities yet, except what Ollama tells.
pub async fn list_models(endpoint: &Endpoint) -> Result<Vec<ApiModel>, Problem> {
    let time = Duration::from_secs(15);
    let blank = |id: &str| ApiModel { id: id.into(), can_act: None, reads_pictures: None, context: None };
    if endpoint.style == ApiStyle::Ollama {
        let tags = endpoint.get("/api/tags", time).await?;
        let mut models = Vec::new();
        for name in tags["models"].as_array().into_iter().flatten().filter_map(|m| m["name"].as_str()).take(200) {
            models.push(ollama_model(endpoint, name).await.unwrap_or_else(|| blank(name)));
        }
        return Ok(models);
    }
    let list = endpoint.get("/models", time).await?;
    let data = list["data"]
        .as_array()
        .or(list["models"].as_array())
        .ok_or_else(|| Problem::new(ProblemKind::BadAnswer, say!("The address answered, but gave no list of models.")))?;
    Ok(data
        .iter()
        .filter_map(|m| {
            let context = ["context_length", "max_context_length", "max_model_len", "context_window", "max_input_tokens"]
                .iter()
                .find_map(|k| m[*k].as_u64())
                .map(|c| c.min(u32::MAX as u64) as u32);
            Some(ApiModel { context, ..blank(m["id"].as_str()?) })
        })
        .take(2000)
        .collect())
}

async fn ollama_model(endpoint: &Endpoint, name: &str) -> Option<ApiModel> {
    let show = endpoint.post("/api/show", &json!({"model": name}), Duration::from_secs(10)).await.ok()?;
    let can = |what: &str| show["capabilities"].as_array().map(|c| c.iter().any(|v| v == what));
    let context = show["model_info"].as_object()?.iter().find(|(k, _)| k.ends_with(".context_length")).and_then(|(_, v)| v.as_u64()).map(|c| c as u32);
    Some(ApiModel { id: name.into(), can_act: can("tools"), reads_pictures: can("vision"), context })
}

/// What the Test button found.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct TestReport {
    /// Nil when everything the person needs works.
    pub problem: Option<Problem>,
    pub models: Vec<ApiModel>,
    /// The model that was tried.
    pub model: Option<ApiModel>,
    /// "On this Mac", "On your network" or the name of the online service.
    pub place: String,
    /// The style that worked, for `add_api`.
    pub style: Option<ApiStyle>,
}

pub fn place_name(url: &Url) -> String {
    match site::place_of(url) {
        Place::ThisComputer => say!("On this Mac"),
        Place::HomeNetwork => say!("On your network"),
        Place::Internet => url.host_str().unwrap_or_default().into(),
    }
}

/// A red square of 32 by 32.
const RED: &str = "iVBORw0KGgoAAAANSUhEUgAAACAAAAAgCAIAAAD8GO2jAAAAKklEQVR42mN4ICBAU8QwasGoBaMWjFowasGoBaMWjFowasGoBaMWDBULALgcAD3G45K4AAAAAElFTkSuQmCC";

/// Checks the connection, finds the models, and tries a small action and a picture with one of them.
pub async fn test(endpoint: &Endpoint, model: Option<&str>) -> TestReport {
    let place = place_name(&endpoint.base);
    let mut report = TestReport { problem: None, models: vec![], model: None, place, style: None };
    match list_models(endpoint).await {
        Ok(models) => report.models = models,
        // Some APIs have no list. With a model's name the test can go on.
        Err(p) if model.is_none() || p.kind != ProblemKind::ModelMissing && p.kind != ProblemKind::BadAnswer => {
            report.problem = Some(p);
            return report;
        }
        Err(_) => {}
    }
    let Some(name) = model.map(str::to_owned).or_else(|| report.models.first().map(|m| m.id.clone())) else {
        report.problem = Some(Problem::new(ProblemKind::ModelMissing, say!("The connection works, but there is no model yet. Add one in that app first.")));
        return report;
    };
    let mut tried =
        report.models.iter().find(|m| m.id == name).cloned().unwrap_or(ApiModel { id: name.clone(), can_act: None, reads_pictures: None, context: None });
    let stop = Stop::default();

    let tool = [crate::tools::Tool {
        name: "click",
        description: "Clicks a link or button.",
        schema: json!({"type": "object", "properties": {"element": {"type": "integer", "description": "The number in [brackets]."}}, "required": ["element"]}),
    }];
    let say = |content| [Turn { role: Role::Person, content }];
    let turns = say(vec![Content::Text("The page shows [6] link \"Home\" and [7] link \"Weather\". Click the Weather link with the click tool.".into())]);
    let ask = Ask { model: &name, system: "You control a browser with tools.", turns: &turns, tools: &tool, max_answer: 2000, context: 4096, effort: None };
    match endpoint.ask(&ask, &mut |_| {}, &stop).await {
        Ok(answer) => {
            tried.can_act = Some(answer.calls.iter().any(|c| c.name == "click" && c.args.as_ref().is_some_and(|a| a["element"] == 7 || a["element"] == "7")))
        }
        Err(problem) => {
            // Without tools it may still chat.
            let turns = say(vec![Content::Text("Say hello.".into())]);
            let plain = Ask { turns: &turns, tools: &[], ..ask };
            if endpoint.ask(&plain, &mut |_| {}, &stop).await.is_err() {
                report.problem = Some(problem);
                return report;
            }
            tried.can_act = Some(false);
        }
    }

    let turns =
        say(vec![Content::Text("Which colour is this square? Answer with one word.".into()), Content::Picture { mime: "image/png".into(), data: RED.into() }]);
    let ask = Ask { model: &name, system: "Answer briefly.", turns: &turns, tools: &[], max_answer: 2000, context: 4096, effort: None };
    tried.reads_pictures = Some(endpoint.ask(&ask, &mut |_| {}, &stop).await.is_ok_and(|a| a.text.to_lowercase().contains("red")));

    match report.models.iter_mut().find(|m| m.id == name) {
        Some(known) => *known = tried.clone(),
        None => report.models.push(tried.clone()),
    }
    report.model = Some(tried);
    report
}
