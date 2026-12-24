//! The Gallery: a reviewed list of skills, macros and connectors. There is no server behind it, only one file and its
//! signature. The app brings one along, so it works without a connection.
//!
//! The file holds the whole text of every entry. So what the person reads before adding something is what they get, and
//! there is never half of a list. `scripts/gallery.py` makes it from the folder `gallery/`.

use crate::broker::lock;
use crate::say::say;
use crate::skills::{self, SkillText};
use crate::store::{private_dir, write_file};
use crate::tools::{clip, visible};
use ed25519_dalek::{Signature, VerifyingKey};
use serde::Deserialize;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

const LARGEST: usize = 5_000_000;
const MOST: usize = 5_000;

#[derive(Debug, Clone, Default, PartialEq, uniffi::Record)]
pub struct Gallery {
    /// It only ever goes up. An older list, signed or not, never replaces a newer one.
    pub number: u32,
    pub items: Vec<GalleryItem>,
    pub discover: Discover,
}

/// What the first page shows, chosen by hand and the same for everybody.
#[derive(Debug, Clone, Default, PartialEq, Deserialize, uniffi::Record)]
#[serde(default)]
pub struct Discover {
    /// Good to start with.
    pub start: Vec<String>,
    pub apps: Vec<GalleryApp>,
    pub lists: Vec<GalleryList>,
    /// Themes that come with Selancar, by their ids.
    pub themes: Vec<String>,
}

/// A service with everything there is for it.
#[derive(Debug, Clone, PartialEq, Deserialize, uniffi::Record)]
pub struct GalleryApp {
    /// Also the name of its icon.
    pub id: String,
    pub title: String,
    #[serde(default)]
    pub site: String,
    /// The id of its connector, or nothing.
    #[serde(default)]
    pub connector: String,
}

#[derive(Debug, Clone, PartialEq, Deserialize, uniffi::Record)]
pub struct GalleryList {
    pub title: String,
    #[serde(default)]
    pub note: String,
    pub items: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct GalleryItem {
    pub id: String,
    pub version: u32,
    pub title: String,
    pub description: String,
    pub maker: String,
    /// One of a few plain words, such as "Writing".
    pub category: String,
    pub sites: Vec<String>,
    /// It is added by itself the first time.
    pub starter: bool,
    /// What a person could write to try it.
    pub example: String,
    pub what: GalleryThing,
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum GalleryThing {
    Skill {
        skill: SkillText,
    },
    Connector {
        address: String,
        sign_in: ConnectorSignIn,
        /// The maker's own page about it.
        about: String,
    },
    /// The steps as they are in the list. The part that runs macros reads them.
    Macro {
        json: String,
        needs_ai: bool,
    },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize, uniffi::Enum)]
#[serde(rename_all = "lowercase")]
pub enum ConnectorSignIn {
    None,
    /// In a tab of the browser.
    Browser,
    /// The person makes a name for Selancar at the service first.
    App,
    Key,
}

#[derive(Deserialize)]
struct List {
    number: u32,
    items: Vec<serde_json::Value>,
    #[serde(default)]
    discover: serde_json::Value,
}

#[derive(Deserialize)]
struct Entry {
    id: String,
    kind: String,
    version: u32,
    title: String,
    description: String,
    maker: String,
    category: String,
    #[serde(default)]
    sites: Vec<String>,
    #[serde(default)]
    starts: Vec<String>,
    #[serde(default)]
    opens_all: bool,
    #[serde(default)]
    at_once: bool,
    #[serde(default)]
    starter: bool,
    #[serde(default)]
    example: String,
    #[serde(default)]
    text: String,
    #[serde(default)]
    license: String,
    #[serde(default)]
    files: Vec<skills::SkillFile>,
    #[serde(default)]
    address: String,
    #[serde(default)]
    sign_in: Option<ConnectorSignIn>,
    #[serde(default)]
    about: String,
    #[serde(default, rename = "macro")]
    steps: Option<serde_json::Value>,
    #[serde(default)]
    needs_ai: bool,
}

/// An entry this version does not understand is left out, and the others stay.
fn read(data: &[u8]) -> Result<Gallery, String> {
    let list: List = serde_json::from_slice(data).map_err(|_| say!("The Gallery's list cannot be read."))?;
    let mut items: Vec<GalleryItem> = vec![];
    for value in list.items.into_iter().take(MOST) {
        let Some(item) = serde_json::from_value::<Entry>(value).ok().and_then(item) else { continue };
        if items.iter().all(|i| i.id != item.id) {
            items.push(item);
        }
    }
    // One that is not understood leaves the first page empty, and everything can still be found.
    let discover = serde_json::from_value(list.discover).map(|d| known(d, &items)).unwrap_or_default();
    Ok(Gallery { number: list.number, items, discover })
}

/// Only what is really there. An older app may not know every entry.
fn known(mut discover: Discover, items: &[GalleryItem]) -> Discover {
    let is_there = |id: &String| items.iter().any(|i| i.id == *id);
    discover.start.retain(is_there);
    for app in &mut discover.apps {
        if !is_there(&app.connector) {
            app.connector.clear();
        }
    }
    discover.apps.retain(|app| {
        let has_skill = !app.site.is_empty() && items.iter().any(|i| i.sites.contains(&app.site));
        visible(&app.title) == app.title && (has_skill || !app.connector.is_empty())
    });
    for list in &mut discover.lists {
        list.items.retain(is_there);
    }
    discover.lists.retain(|l| !l.items.is_empty() && visible(&l.title) == l.title && visible(&l.note) == l.note);
    discover
}

fn item(entry: Entry) -> Option<GalleryItem> {
    let words = SkillText {
        title: entry.title,
        description: entry.description,
        text: if entry.kind == "skill" { entry.text } else { "-".into() },
        sites: entry.sites,
        starts: entry.starts,
        opens_all: entry.opens_all,
        at_once: entry.at_once,
        maker: entry.maker,
        license: entry.license,
        files: entry.files,
    };
    let (skill, hidden) = skills::checked(words).ok()?;
    if hidden || entry.id.is_empty() {
        return None;
    }
    let (title, description, maker, sites) = (skill.title.clone(), skill.description.clone(), skill.maker.clone(), skill.sites.clone());
    let what = match entry.kind.as_str() {
        "skill" => GalleryThing::Skill { skill },
        "connector" => {
            let url = url::Url::parse(&entry.address).ok().filter(|u| u.scheme() == "https" && u.host_str().is_some())?;
            GalleryThing::Connector { address: url.into(), sign_in: entry.sign_in?, about: entry.about }
        }
        "macro" => GalleryThing::Macro { json: entry.steps?.to_string(), needs_ai: entry.needs_ai },
        _ => return None,
    };
    Some(GalleryItem {
        id: entry.id,
        version: entry.version,
        title,
        description,
        maker,
        category: entry.category,
        sites,
        starter: entry.starter,
        example: clip(&visible(&entry.example), 90),
        what,
    })
}

/// - `key` and `signature` are base64, as for updates.
fn is_signed(data: &[u8], signature: &[u8], key: &str) -> bool {
    let decode = |text: &[u8]| base64::Engine::decode(&base64::engine::general_purpose::STANDARD, text.trim_ascii()).ok();
    let key = decode(key.as_bytes()).and_then(|k| k.try_into().ok()).and_then(|k| VerifyingKey::from_bytes(&k).ok());
    let signature = decode(signature).and_then(|s| Signature::from_slice(&s).ok());
    matches!((key, signature), (Some(key), Some(signature)) if key.verify_strict(data, &signature).is_ok())
}

/// Where the list is, and who has to have signed it. Without an address nothing is ever fetched.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct GalleryPlace {
    pub address: String,
    pub key: String,
}

#[derive(Default)]
pub struct Shelf {
    root: PathBuf,
    now: Mutex<Gallery>,
}

impl Shelf {
    pub fn new(root: &Path) -> Self {
        Self { root: root.to_owned(), now: Mutex::default() }
    }

    fn put(&self, gallery: Gallery) -> bool {
        let mut now = lock(&self.now);
        let newer = gallery.number > now.number;
        if newer {
            *now = gallery;
        }
        newer
    }

    pub fn gallery(&self) -> Gallery {
        lock(&self.now).clone()
    }

    /// The list of the app, and the last one that was fetched when that is newer. The second is checked again, because
    /// other programs can write there.
    pub fn open(&self, brought: &Path, place: Option<&GalleryPlace>) -> Result<Gallery, String> {
        self.put(read(&fs::read(brought).map_err(|_| say!("The Gallery's list is missing."))?)?);
        if let Some(place) = place
            && let (Ok(data), Ok(signature)) = (fs::read(self.root.join("gallery.json")), fs::read(self.root.join("gallery.json.sig")))
            && is_signed(&data, &signature, &place.key)
            && let Ok(kept) = read(&data)
        {
            self.put(kept);
        }
        Ok(self.gallery())
    }

    /// Looks for a newer list. Nothing the person added changes because of it.
    pub async fn fetch(&self, place: &GalleryPlace) -> Result<Gallery, String> {
        if place.address.is_empty() || place.key.is_empty() {
            return Err(say!("There is no address for the Gallery yet."));
        }
        let data = skills::import::fetch(&place.address, LARGEST).await?;
        let signature = skills::import::fetch(&format!("{}.sig", place.address), 1_000).await?;
        if !is_signed(&data, &signature, &place.key) {
            return Err(say!("The new list is not signed by Selancar, so it was not used."));
        }
        if self.put(read(&data)?) {
            // Without them it is fetched again next time.
            let _ = private_dir(&self.root)
                .and_then(|()| write_file(&self.root.join("gallery.json"), &data))
                .and_then(|()| write_file(&self.root.join("gallery.json.sig"), &signature));
        }
        Ok(self.gallery())
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use ed25519_dalek::{Signer, SigningKey};
    use serde_json::json;

    pub fn base64(data: &[u8]) -> String {
        base64::Engine::encode(&base64::engine::general_purpose::STANDARD, data)
    }

    fn list(number: u32, more: serde_json::Value) -> Vec<u8> {
        let skill =
            json!({"id": "s", "kind": "skill", "version": 1, "title": "S", "description": "d", "maker": "akalstack", "category": "Writing", "text": "Do."});
        serde_json::to_vec(&json!({"number": number, "items": [skill, more]})).unwrap()
    }

    /// One that the core cannot use would be missing without a word.
    #[test]
    fn every_entry_that_comes_with_the_app_can_be_used() {
        let data = fs::read(concat!(env!("CARGO_MANIFEST_DIR"), "/../gallery/gallery.json")).unwrap();
        let written: serde_json::Value = serde_json::from_slice(&data).unwrap();
        let ids: Vec<&str> = written["items"].as_array().unwrap().iter().filter_map(|e| e["id"].as_str()).collect();
        assert_eq!(read(&data).unwrap().items.iter().map(|i| i.id.as_str()).collect::<Vec<_>>(), ids);
    }

    #[test]
    fn an_entry_that_is_not_right_is_left_out() {
        let entry = |change: serde_json::Value| {
            let mut entry = json!({"id": "x", "kind": "connector", "version": 1, "title": "X", "description": "d", "maker": "m", "category": "Work",
                "address": "https://x.example/mcp", "sign_in": "browser"});
            change.as_object().unwrap().iter().for_each(|(k, v)| entry[k] = v.clone());
            read(&list(1, entry)).unwrap().items.len()
        };
        assert_eq!(entry(json!({})), 2);
        assert_eq!(entry(json!({"kind": "macro", "macro": {"steps": []}})), 2);
        for bad in [
            json!({"address": "http://x.example/mcp"}),
            json!({"address": "file:///etc/passwd"}),
            json!({"kind": "program"}),
            json!({"id": "s"}),
            json!({"title": "X\u{202e}"}),
            json!({"sites": ["com"]}),
            json!({"sign_in": null}),
            json!({"kind": "macro"}),
        ] {
            assert_eq!(entry(bad.clone()), 1, "{bad}");
        }
        assert!(read(b"{").is_err());
    }

    #[test]
    fn the_first_page_names_only_what_is_there() {
        let mut value: serde_json::Value = serde_json::from_slice(&list(1, json!({}))).unwrap();
        value["discover"] = json!({
            "start": ["s", "gone"],
            "apps": [{"id": "a", "title": "A", "site": "a.example", "connector": "gone"}],
            "lists": [{"title": "One", "items": ["gone"]}, {"title": "Two", "note": "n", "items": ["gone", "s"]}],
        });
        let discover = read(&serde_json::to_vec(&value).unwrap()).unwrap().discover;
        assert_eq!((discover.start, discover.apps.len()), (vec!["s".to_owned()], 0));
        assert_eq!(discover.lists, vec![GalleryList { title: "Two".into(), note: "n".into(), items: vec!["s".into()] }]);
        value["discover"] = json!("later");
        let gallery = read(&serde_json::to_vec(&value).unwrap()).unwrap();
        assert_eq!((gallery.items.len(), gallery.discover), (1, Discover::default()));
    }

    #[test]
    fn a_kept_list_is_checked_again_and_an_older_one_never_wins() {
        let dir = tempfile::tempdir().unwrap();
        let key = SigningKey::from_bytes(&[7; 32]);
        let place = GalleryPlace { address: "https://g.example/gallery.json".into(), key: base64(key.verifying_key().as_bytes()) };
        let brought = dir.path().join("brought.json");
        fs::write(&brought, list(5, json!({}))).unwrap();
        let keep = |data: &[u8], signature: &[u8]| {
            fs::write(dir.path().join("gallery.json"), data).unwrap();
            fs::write(dir.path().join("gallery.json.sig"), signature).unwrap();
            Shelf::new(dir.path()).open(&brought, Some(&place)).unwrap().number
        };
        let sign = |data: &[u8]| base64(&key.sign(data).to_bytes());
        let newer = list(6, json!({}));
        assert_eq!(keep(&newer, sign(&newer).as_bytes()), 6);
        assert_eq!(keep(&list(9, json!({})), sign(&newer).as_bytes()), 5, "another list with the same signature");
        assert_eq!(keep(&newer, b""), 5);
        assert_eq!(keep(&list(4, json!({})), sign(&list(4, json!({}))).as_bytes()), 5);
        let other = SigningKey::from_bytes(&[8; 32]);
        assert_eq!(keep(&newer, base64(&other.sign(&newer).to_bytes()).as_bytes()), 5);
    }
}
