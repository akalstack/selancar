//! What waits for the person at GitHub, for the small card beside its pinned site. It is read directly over the connection
//! the person made, with two questions that are always the same. No AI takes part, and nothing of it is kept.

use crate::say::say;
use serde_json::{Value, json};

use super::{Connector, ConnectorPlace, ConnectorTool, Hub, ToolUse, Trouble};

/// GitHub's own server, and no other that calls itself so.
const PLACE: &str = "https://api.githubcopilot.com/";
/// The card has room for so many.
const MOST: usize = 4;

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct GitHubGlance {
    pub reviews: u32,
    pub mentions: u32,
    /// The first four, reviews before mentions.
    pub items: Vec<GitHubItem>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct GitHubItem {
    /// As somebody wrote it.
    pub title: String,
    pub url: String,
    pub repository: String,
    pub number: u64,
    pub is_review: bool,
    pub is_draft: bool,
}

pub fn is_github(connector: &Connector) -> bool {
    matches!(&connector.place, ConnectorPlace::Web { address, has_key } if address.starts_with(PLACE) && (connector.signed_in || *has_key))
}

const REVIEWS: (&str, &str) = ("search_pull_requests", "is:open is:pr archived:false review-requested:@me");
/// Each of the two tools finds only its own kind.
const MENTIONS: [(&str, &str); 2] =
    [("search_pull_requests", "is:open is:pr archived:false mentions:@me"), ("search_issues", "is:open is:issue archived:false mentions:@me")];

pub async fn look(hub: &Hub, connector: &Connector) -> Result<GitHubGlance, Trouble> {
    let (reviews, mut items) = ask(hub, connector, REVIEWS, true).await?;
    let mut mentions = 0u32;
    for question in MENTIONS {
        let (count, others) = ask(hub, connector, question, false).await?;
        mentions = mentions.saturating_add(count);
        for item in others {
            if !items.iter().any(|known| known.url == item.url) {
                items.push(item);
            }
        }
    }
    items.truncate(MOST);
    Ok(GitHubGlance { reviews, mentions, items })
}

async fn ask(hub: &Hub, connector: &Connector, (name, query): (&str, &str), is_review: bool) -> Result<(u32, Vec<GitHubItem>), Trouble> {
    let trouble = |text: String| Trouble { text, needs_sign_in: false };
    let tool = reading(connector, name).ok_or_else(|| trouble(say!("GitHub does not offer this any more.")))?;
    let said = hub.call(connector, tool, &json!({ "query": query, "sort": "updated", "order": "desc", "perPage": MOST })).await?;
    if said.is_error {
        return Err(trouble(say!("GitHub did not answer.")));
    }
    read(&said.text, is_review).ok_or_else(|| trouble(say!("GitHub did not answer.")))
}

/// Only a tool that reads, as the person saw it when they connected.
fn reading<'a>(connector: &'a Connector, name: &str) -> Option<&'a ConnectorTool> {
    connector.tools.iter().find(|tool| tool.name == name && tool.says_reading && tool.asks == ToolUse::Reads)
}

fn read(text: &str, is_review: bool) -> Option<(u32, Vec<GitHubItem>)> {
    let answer: Value = serde_json::from_str(text).ok()?;
    let count = answer.get("total_count")?.as_u64()?;
    let items = answer.get("items").and_then(Value::as_array).map(Vec::as_slice).unwrap_or_default();
    Some((u32::try_from(count).unwrap_or(u32::MAX), items.iter().filter_map(|one| item(one, is_review)).take(MOST).collect()))
}

fn item(value: &Value, is_review: bool) -> Option<GitHubItem> {
    let words = |name: &str| value.get(name).and_then(Value::as_str);
    let url = words("html_url")?;
    // The address says which one it is, so nothing has to be believed that stands beside it.
    let mut parts = url.strip_prefix("https://github.com/")?.split('/');
    let (owner, name, kind, number) = (parts.next()?, parts.next()?, parts.next()?, parts.next()?);
    let is_name = |text: &str| !text.is_empty() && text.bytes().all(|b| b.is_ascii_alphanumeric() || b"-_.".contains(&b));
    if !is_name(owner) || !is_name(name) || !["pull", "issues"].contains(&kind) || parts.next().is_some() {
        return None;
    }
    Some(GitHubItem {
        title: words("title")?.chars().take(300).collect(),
        url: url.to_owned(),
        repository: format!("{owner}/{name}"),
        number: number.parse().ok()?,
        is_review,
        is_draft: value.get("draft").and_then(Value::as_bool).unwrap_or(false),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn connector(address: &str, tools: Vec<ConnectorTool>) -> Connector {
        serde_json::from_value(json!({
            "id": "c", "name": "GitHub", "place": serde_json::to_value(ConnectorPlace::Web { address: address.into(), has_key: true }).unwrap(),
            "tools": serde_json::to_value(tools).unwrap(), "looked_at": null, "signed_in": true,
        }))
        .unwrap()
    }

    fn tool(name: &str, says_reading: bool, asks: ToolUse) -> ConnectorTool {
        ConnectorTool { name: name.into(), title: String::new(), description: String::new(), input: "{}".into(), says_reading, asks }
    }

    #[test]
    fn only_the_server_of_github_is_asked() {
        assert!(is_github(&connector("https://api.githubcopilot.com/mcp/", vec![])));
        for other in ["https://api.githubcopilot.com.evil.example/mcp/", "http://api.githubcopilot.com/mcp/", "https://github.example/"] {
            assert!(!is_github(&connector(other, vec![])), "{other}");
        }
        let mut out = connector("https://api.githubcopilot.com/mcp/", vec![]);
        out.place = ConnectorPlace::Web { address: "https://api.githubcopilot.com/mcp/".into(), has_key: false };
        assert!(is_github(&out));
        out.signed_in = false;
        assert!(!is_github(&out), "signed out");
    }

    #[test]
    fn only_a_tool_that_reads_is_used() {
        let place = "https://api.githubcopilot.com/mcp/";
        assert!(reading(&connector(place, vec![tool("search_issues", true, ToolUse::Reads)]), "search_issues").is_some());
        assert!(reading(&connector(place, vec![tool("search_issues", false, ToolUse::Reads)]), "search_issues").is_none());
        assert!(reading(&connector(place, vec![tool("search_issues", true, ToolUse::Asks)]), "search_issues").is_none());
    }

    #[test]
    fn an_answer_is_read_and_strange_addresses_are_left_out() {
        let answer = json!({ "total_count": 12, "items": [
            { "title": "Fix the tide table", "html_url": "https://github.com/surf/app/pull/12", "draft": true },
            { "title": "Elsewhere", "html_url": "https://github.com.evil.example/surf/app/pull/1" },
            { "title": "A script", "html_url": "javascript:alert(1)" },
            { "title": "Too deep", "html_url": "https://github.com/surf/app/pull/12/files" },
            { "title": "No number", "html_url": "https://github.com/surf/app/issues/new" },
            { "html_url": "https://github.com/surf/app/issues/3" },
        ]});
        let (count, items) = read(&answer.to_string(), true).unwrap();
        assert_eq!((count, items.len()), (12, 1));
        assert_eq!((items[0].repository.as_str(), items[0].number, items[0].is_draft), ("surf/app", 12, true));
        for broken in ["", "Not Found", "{}", r#"{"total_count": "many"}"#] {
            assert_eq!(read(broken, true), None, "{broken}");
        }
        assert_eq!(read(r#"{"total_count": 0}"#, false), Some((0, vec![])));
    }
}
