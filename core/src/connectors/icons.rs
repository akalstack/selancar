//! The picture a server has for itself (`serverInfo.icons`). A server can name anything, so only a small one is taken, only
//! over https from the open internet, or as data within the answer.

use crate::site::{self, Place};
use crate::skills::import;
use serde_json::Value;
use std::time::Duration;
use url::Url;

pub const LARGEST: usize = 256 * 1024;
const KINDS: [&str; 4] = ["image/png", "image/jpeg", "image/webp", "image/svg+xml"];

#[derive(Debug, Clone, PartialEq)]
pub enum IconPlace {
    Web(Url),
    Data(Vec<u8>),
}

/// The best ones first.
pub fn places(info: &Value) -> Vec<IconPlace> {
    let icons = info["icons"].as_array().map(Vec::as_slice).unwrap_or_default();
    let mut found: Vec<(u32, IconPlace)> = icons.iter().take(12).filter_map(|icon| Some((worth(icon), place(icon)?))).collect();
    found.sort_by_key(|(worth, _)| std::cmp::Reverse(*worth));
    found.into_iter().map(|(_, place)| place).collect()
}

/// It is drawn at up to 84 points. One for a dark background comes last, because the tile is light in the light theme.
fn worth(icon: &Value) -> u32 {
    let sizes = icon["sizes"].as_array().map(Vec::as_slice).unwrap_or_default();
    let largest = sizes.iter().filter_map(Value::as_str).filter_map(|s| if s == "any" { Some(512) } else { s.split('x').next()?.parse::<u32>().ok() }).max();
    let size = match largest {
        Some(size @ 0..=512) => size,
        // Larger than needed, or it does not say.
        Some(_) => 256,
        None => 64,
    };
    if icon["theme"] == "dark" { size } else { size + 1000 }
}

fn place(icon: &Value) -> Option<IconPlace> {
    let src = icon["src"].as_str()?;
    if let Some(kind) = icon["mimeType"].as_str()
        && !KINDS.contains(&kind)
    {
        return None;
    }
    if let Some(data) = src.strip_prefix("data:") {
        let (kind, text) = data.split_once(";base64,")?;
        if !KINDS.contains(&kind) || text.len() > LARGEST * 4 / 3 + 4 {
            return None;
        }
        let data = base64::Engine::decode(&base64::engine::general_purpose::STANDARD, text).ok()?;
        return (data.len() <= LARGEST).then_some(IconPlace::Data(data));
    }
    let url = Url::parse(src).ok().filter(|u| u.scheme() == "https" && u.username().is_empty() && u.password().is_none())?;
    // Never something at home, also when the server is there.
    (site::place_of(&url) == Place::Internet).then_some(IconPlace::Web(url))
}

pub async fn fetch(place: &IconPlace) -> Option<Vec<u8>> {
    match place {
        IconPlace::Data(data) => Some(data.clone()),
        IconPlace::Web(url) => tokio::time::timeout(Duration::from_secs(10), import::fetch(url.as_str(), LARGEST)).await.ok()?.ok(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn only_a_small_picture_from_the_open_internet_or_the_answer_itself_is_taken() {
        let one = |icon: Value| places(&json!({"icons": [icon]}));
        assert_eq!(one(json!({"src": "https://x.example.com/icon.png"})).len(), 1);
        assert_eq!(one(json!({"src": "data:image/png;base64,AAEC"})), vec![IconPlace::Data(vec![0, 1, 2])]);
        for bad in [
            json!({"src": "http://x.example.com/icon.png"}),
            json!({"src": "https://127.0.0.1/icon.png"}),
            json!({"src": "https://192.168.0.1/icon.png"}),
            json!({"src": "https://localhost/icon.png"}),
            json!({"src": "https://me:secret@x.example.com/icon.png"}),
            json!({"src": "file:///etc/passwd"}),
            json!({"src": "data:text/html;base64,AAEC"}),
            json!({"src": "data:image/png,plain"}),
            json!({"src": "https://x.example.com/icon", "mimeType": "text/html"}),
            json!({"src": format!("data:image/png;base64,{}", "A".repeat(LARGEST * 2))}),
            json!({"src": 5}),
            json!("https://x.example.com/icon.png"),
        ] {
            assert!(one(bad.clone()).is_empty(), "{bad}");
        }
        assert!(places(&Value::Null).is_empty());
    }

    #[test]
    fn the_one_that_fits_best_comes_first() {
        let found = places(&json!({"icons": [
            {"src": "https://x.example.com/small.png", "sizes": ["16x16"]},
            {"src": "https://x.example.com/dark.svg", "sizes": ["any"], "theme": "dark"},
            {"src": "https://x.example.com/any.svg", "sizes": ["any"]},
        ]}));
        let names: Vec<_> = found.iter().map(|p| if let IconPlace::Web(u) = p { u.path().to_owned() } else { String::new() }).collect();
        assert_eq!(names, ["/any.svg", "/small.png", "/dark.svg"]);
    }
}
