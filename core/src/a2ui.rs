//! Cards that an AI or a connector puts together from our own parts, in A2UI 1.0 (https://a2ui.org, Apache-2.0).
//!
//! This reads the part of the standard that Selancar supports, see docs/a2ui.md. What comes in is never trusted: it has
//! limits, only known parts are kept, no function runs, and a press is only an answer to the AI.

use crate::cards::pretends;
use crate::chat::MessagePart;
use crate::random_id;
use crate::say::say;
use crate::site::site_of_text;
use crate::tools::{clip, untrusted, visible, visible_lines};
use crate::words::is_secret_field;
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value, json};
use std::collections::HashMap;

pub const CATALOG: &str = "https://selancar.akalstack.com/a2ui/v1/catalog.json";
pub const MIME: &str = "application/a2ui+json";
const VERSION: &str = "1.0";

/// Of one message list, as text.
const MOST_BYTES: usize = 64_000;
const MOST_MESSAGES: usize = 40;
const MOST_COMPONENTS: usize = 200;
const MOST_PARTS: usize = 200;
const MOST_DEPTH: usize = 10;
const MOST_WORDS: usize = 16_000;
const MOST_INPUTS: usize = 16;
const MOST_BUTTONS: usize = 6;
const MOST_OPTIONS: usize = 40;
const MOST_COLUMNS: usize = 8;
const MOST_ROWS: usize = 60;
const MOST_LINES: usize = 6;
/// Changes of one card. Whoever needs more is not showing a result.
const MOST_CHANGES: u32 = 40;
const MOST_SURFACES: usize = 30;

/// One part of a card. Children always stand behind their parent in the list, so there is no circle.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Enum)]
pub enum MadePart {
    Text {
        text: String,
        style: MadeStyle,
    },
    /// Without an address it is only its words.
    Picture {
        url: Option<String>,
        about: String,
    },
    Row {
        children: Vec<u32>,
    },
    Column {
        children: Vec<u32>,
    },
    List {
        children: Vec<u32>,
    },
    Table {
        columns: Vec<String>,
        rows: Vec<Vec<String>>,
    },
    Chart {
        kind: String,
        title: String,
        unit: String,
        labels: Vec<String>,
        series: Vec<MadeSeries>,
    },
    Choice {
        key: String,
        label: String,
        options: Vec<MadeOption>,
        many: bool,
        chosen: Vec<String>,
    },
    Field {
        key: String,
        label: String,
        text: String,
        long: bool,
    },
    Date {
        key: String,
        label: String,
        value: String,
        with_date: bool,
        with_time: bool,
    },
    /// `event` is what the AI hears, as JSON.
    Button {
        label: String,
        event: String,
    },
    Link {
        text: String,
        url: String,
    },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum MadeStyle {
    Title,
    Body,
    Caption,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct MadeSeries {
    pub name: String,
    pub values: Vec<Option<f64>>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct MadeOption {
    pub label: String,
    pub value: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct MadeCard {
    pub id: String,
    /// The connector that made it. Nil for the AI of the chat.
    pub maker: Option<String>,
    pub surface: String,
    /// The first one is the root.
    pub parts: Vec<MadePart>,
    /// Goes up with each change, so that a press is for what the person saw.
    pub changes: u32,
    /// Its maker took it away.
    pub gone: bool,
    /// What the AI hears of the press, as JSON. The card does not change any more from then on.
    pub answer: Option<String>,
}

/// What the person entered in one input of a card.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct MadeInput {
    pub key: String,
    pub values: Vec<String>,
}

/// Why something in a card was not taken, in the form of the standard.
fn trouble(surface: &str, path: &str, message: impl Into<String>) -> Value {
    json!({"code": "VALIDATION_FAILED", "surfaceId": surface, "path": path, "message": message.into()})
}

/// A card while its maker may still change it.
#[derive(Debug, Clone)]
struct Surface {
    maker: Option<String>,
    /// The only site it may show pictures of.
    pictures: Option<String>,
    id: String,
    card: String,
    components: Map<String, Value>,
    data: Value,
    changes: u32,
    is_shown: bool,
}

#[derive(Debug, Default)]
pub struct Surfaces(Vec<Surface>);

#[derive(Debug, Default)]
pub struct Applied {
    pub new: Vec<MadeCard>,
    pub changed: Vec<MadeCard>,
    pub gone: Vec<String>,
    pub errors: Vec<Value>,
}

/// Who sends it.
#[derive(Debug, Clone, Default)]
pub struct Maker {
    pub name: Option<String>,
    pub site: Option<String>,
}

/// A list of messages, one message, or either of them as text.
fn messages(sent: &Value) -> Result<Vec<Value>, String> {
    let parsed;
    let sent = match sent {
        Value::String(text) if text.len() > MOST_BYTES => return Err("The card is too large.".into()),
        Value::String(text) => {
            parsed = serde_json::from_str::<Value>(text).map_err(|_| "This is no JSON.".to_owned())?;
            &parsed
        }
        other => other,
    };
    if depth(sent) > 40 || sent.to_string().len() > MOST_BYTES {
        return Err("The card is too large.".into());
    }
    match sent {
        Value::Array(list) if list.len() <= MOST_MESSAGES => Ok(list.clone()),
        Value::Array(_) => Err("These are too many messages at once.".into()),
        Value::Object(_) => Ok(vec![sent.clone()]),
        _ => Err("A list of A2UI messages is needed.".into()),
    }
}

/// Without calling itself, since it is what guards everything that does.
fn depth(value: &Value) -> usize {
    let (mut most, mut open) = (0, vec![(value, 1)]);
    while let Some((value, at)) = open.pop() {
        most = most.max(at);
        match value {
            Value::Array(list) => open.extend(list.iter().map(|v| (v, at + 1))),
            Value::Object(map) => open.extend(map.values().map(|v| (v, at + 1))),
            _ => {}
        }
    }
    most
}

impl Surfaces {
    /// Takes the messages one after the other. One that does not fit is told, and the others still count.
    pub fn apply(&mut self, maker: &Maker, sent: &Value) -> Result<Applied, String> {
        let mut out = Applied::default();
        let mut touched: Vec<String> = vec![];
        for message in messages(sent)? {
            if message.get("version").is_some_and(|v| v != VERSION) {
                out.errors.push(trouble("", "/version", format!("Only version {VERSION} is supported.")));
                continue;
            }
            if message.get("callRendererFunction").is_some() {
                let id = message.pointer("/callRendererFunction/functionCallId").and_then(Value::as_str).unwrap_or_default();
                out.errors.push(json!({"code": "INVALID_FUNCTION_CALL", "functionCallId": clip(&visible(id), 80), "message": "Selancar has no functions that can be called."}));
                continue;
            }
            let known = ["createSurface", "updateComponents", "updateDataModel", "deleteSurface"].into_iter().find_map(|k| message.get(k).map(|b| (k, b)));
            let Some((kind, body)) = known else {
                out.errors.push(trouble("", "", "This is none of createSurface, updateComponents, updateDataModel, deleteSurface."));
                continue;
            };
            let Some(id) = body.get("surfaceId").and_then(Value::as_str).filter(|s| !s.is_empty() && s.len() <= 100) else {
                out.errors.push(trouble("", "/surfaceId", "A surfaceId is needed."));
                continue;
            };
            let at = self.0.iter().position(|s| s.id == id && s.maker == maker.name);
            let result = match (kind, at) {
                ("createSurface", Some(_)) => Err(
                    json!({"code": "INTEGRITY_ERROR", "surfaceId": id, "message": "There is a card with this surfaceId. Update it, delete it, or take another id."}),
                ),
                ("createSurface", None) => self.create(maker, id, body),
                ("deleteSurface", None) => Ok(()),
                ("deleteSurface", Some(at)) => {
                    let old = self.0.remove(at);
                    touched.retain(|t| *t != old.id);
                    out.gone.extend(old.is_shown.then_some(old.card));
                    continue;
                }
                (_, None) => Err(trouble(id, "/surfaceId", "There is no card with this surfaceId that can still change. Create one.")),
                (_, Some(at)) if self.0[at].changes >= MOST_CHANGES => Err(trouble(id, "", "This card has changed too often. Leave it as it is.")),
                ("updateComponents", Some(at)) => self.0[at].take(&body["components"]),
                (_, Some(at)) => self.0[at].set(body.get("path").and_then(Value::as_str).unwrap_or("/"), &body["value"]),
            };
            match result {
                Err(error) => out.errors.push(error),
                Ok(()) if !touched.iter().any(|t| t == id) && kind != "deleteSurface" => touched.push(id.to_owned()),
                Ok(()) => {}
            }
        }
        for id in touched {
            let Some(at) = self.0.iter().position(|s| s.id == id && s.maker == maker.name) else { continue };
            let surface = &mut self.0[at];
            if !surface.components.contains_key("root") {
                out.errors.push(trouble(&id, "/components", "Nothing shows until a component has the id \"root\"."));
                continue;
            }
            match surface.draw() {
                Err(why) => {
                    out.errors.push(trouble(&id, "/components", why));
                    // What cannot be shown at all is not kept half. One that is shown stays as it was.
                    if !surface.is_shown {
                        self.0.remove(at);
                    }
                }
                Ok((card, errors)) => {
                    out.errors.extend(errors);
                    if std::mem::replace(&mut surface.is_shown, true) { out.changed.push(card) } else { out.new.push(card) }
                }
            }
        }
        out.errors.truncate(12);
        Ok(out)
    }

    fn create(&mut self, maker: &Maker, id: &str, body: &Value) -> Result<(), Value> {
        // The standard knows no fallback to another catalog.
        if body.get("catalogId").and_then(Value::as_str) != Some(CATALOG) {
            return Err(json!({"code": "CATALOG_NOT_FOUND", "surfaceId": id, "message": format!("The only catalog here is {CATALOG}")}));
        }
        let mut surface = Surface {
            maker: maker.name.clone(),
            pictures: maker.site.clone(),
            id: id.to_owned(),
            card: random_id(12),
            components: Map::new(),
            data: body.get("dataModel").filter(|d| d.is_object()).cloned().unwrap_or(json!({})),
            changes: 0,
            is_shown: false,
        };
        if let Some(components) = body.get("components") {
            surface.take(components)?;
        }
        if self.0.len() >= MOST_SURFACES {
            self.0.remove(0);
        }
        self.0.push(surface);
        Ok(())
    }

    /// The person answered it, so nobody changes it any more, and its name is free again.
    pub fn close(&mut self, card: &str) {
        self.0.retain(|s| s.card != card);
    }
}

/// The steps of a JSON Pointer, from the scope of a template when it does not begin with "/".
fn steps(path: &str, scope: &str) -> Vec<String> {
    let whole = if path.starts_with('/') { path.to_owned() } else { format!("{scope}/{}", if path == "." { "" } else { path }) };
    whole.split('/').filter(|s| !s.is_empty()).map(|s| s.replace("~1", "/").replace("~0", "~")).collect()
}

fn pointer(steps: &[String]) -> String {
    steps.iter().map(|s| format!("/{}", s.replace('~', "~0").replace('/', "~1"))).collect()
}

/// As the standard turns a value into text.
fn as_text(value: &Value) -> String {
    match value {
        Value::Null => String::new(),
        Value::String(s) => s.clone(),
        other => other.to_string(),
    }
}

impl Surface {
    fn take(&mut self, components: &Value) -> Result<(), Value> {
        let list = components.as_array().filter(|l| !l.is_empty()).ok_or_else(|| trouble(&self.id, "/components", "A list of components is needed."))?;
        for (n, component) in list.iter().enumerate() {
            let id = component.get("id").and_then(Value::as_str).filter(|i| !i.is_empty() && i.len() <= 100);
            let (Some(id), Some(_)) = (id, component.get("component").and_then(Value::as_str)) else {
                return Err(trouble(&self.id, &format!("/components/{n}"), "Every component needs an \"id\" and a \"component\"."));
            };
            self.components.insert(id.to_owned(), component.clone());
        }
        if self.components.len() > MOST_COMPONENTS {
            return Err(trouble(&self.id, "/components", format!("A card has at most {MOST_COMPONENTS} components.")));
        }
        Ok(())
    }

    fn set(&mut self, path: &str, value: &Value) -> Result<(), Value> {
        let steps = steps(path, "");
        let Some((last, before)) = steps.split_last() else {
            self.data = value.clone();
            return Ok(());
        };
        if steps.len() > 20 {
            return Err(trouble(&self.id, "/path", "This path is too deep."));
        }
        let mut place = &mut self.data;
        for step in before {
            if !place.is_object() && !place.is_array() {
                *place = json!({});
            }
            place = match place {
                Value::Array(list) => match step.parse::<usize>().ok().and_then(|n| list.get_mut(n)) {
                    Some(inner) => inner,
                    None => return Err(trouble(&self.id, "/path", "There is nothing at this place of the list.")),
                },
                Value::Object(map) => map.entry(step.clone()).or_insert_with(|| json!({})),
                _ => unreachable!("made an object above"),
            };
        }
        match place {
            Value::Array(list) => match last.parse::<usize>().ok().or((last == "-").then_some(list.len())) {
                Some(n) if n < list.len() && value.is_null() => drop(list.remove(n)),
                Some(n) if n < list.len() => list[n] = value.clone(),
                Some(n) if n == list.len() && n < 1_000 => list.push(value.clone()),
                _ => return Err(trouble(&self.id, "/path", "There is nothing at this place of the list.")),
            },
            other => {
                if !other.is_object() {
                    *other = json!({});
                }
                let map = other.as_object_mut().expect("made one above");
                if value.is_null() { drop(map.shift_remove(last)) } else { drop(map.insert(last.clone(), value.clone())) }
            }
        }
        // Many small updates must not grow into something huge.
        if self.data.to_string().len() > 4 * MOST_BYTES {
            return Err(trouble(&self.id, "/value", "The data of this card is too large."));
        }
        Ok(())
    }

    fn draw(&mut self) -> Result<(MadeCard, Vec<Value>), String> {
        let mut drawing = Drawing { surface: self, parts: vec![], errors: vec![], words: 0, inputs: vec![], buttons: 0 };
        drawing.part("root", &Scope::default(), &mut vec![])?;
        let (mut parts, errors, inputs) = (drawing.parts, drawing.errors, drawing.inputs);
        if parts.is_empty() {
            return Err("None of its components is known here.".into());
        }
        // What is entered is only known at the press.
        for part in &mut parts {
            if let MadePart::Button { event, .. } = part {
                let mut read: Value = serde_json::from_str(event).unwrap_or_default();
                let scope = Scope { path: read["scope"].take().as_str().unwrap_or_default().to_owned(), index: None };
                let context = read["context"].take();
                let entries = context.as_object().into_iter().flatten().take(30).map(|(key, value)| {
                    let bound = value.get("@path").and_then(Value::as_str).map(|p| pointer(&steps(p, &scope.path)));
                    let value = match bound {
                        Some(key) if inputs.contains(&key) => json!({"@path": key}),
                        _ => self.value(value, &scope, 0).unwrap_or(Value::Null),
                    };
                    (clip(&visible(key), 80), value)
                });
                *event = json!({"name": read["name"], "surfaceId": self.id, "sourceComponentId": read["sourceComponentId"], "context": entries.collect::<Map<_, _>>()}).to_string();
            }
        }
        let card =
            MadeCard { id: self.card.clone(), maker: self.maker.clone(), surface: self.id.clone(), parts, changes: self.changes, gone: false, answer: None };
        check(&card)?;
        self.changes += 1;
        Ok((card, errors))
    }

    /// Follows bindings. The only function there is counts the items of a list.
    fn value(&self, value: &Value, scope: &Scope, depth: usize) -> Result<Value, String> {
        if depth > 20 {
            return Err("This value is nested too deeply.".into());
        }
        Ok(match value {
            Value::Object(map) if map.contains_key("@path") => {
                let path = map["@path"].as_str().ok_or("\"@path\" has to be text.")?;
                steps(path, &scope.path)
                    .iter()
                    .try_fold(&self.data, |v, step| match v {
                        Value::Array(list) => step.parse::<usize>().ok().and_then(|n| list.get(n)),
                        other => other.get(step),
                    })
                    .cloned()
                    .unwrap_or(Value::Null)
            }
            Value::Object(map) if map.contains_key("@call") => match (map["@call"].as_str(), scope.index) {
                (Some("@index"), Some(index)) => json!(index as i64 + map.get("args").and_then(|a| a["offset"].as_i64()).unwrap_or(0)),
                _ => return Err("Selancar's catalog has no functions.".into()),
            },
            Value::Object(map) => {
                let mut out = Map::new();
                for (key, inner) in map {
                    let key = key.strip_prefix('@').filter(|k| k.starts_with('@')).unwrap_or(key);
                    out.insert(key.to_owned(), self.value(inner, scope, depth + 1)?);
                }
                Value::Object(out)
            }
            Value::Array(list) => Value::Array(list.iter().map(|v| self.value(v, scope, depth + 1)).collect::<Result<_, _>>()?),
            plain => plain.clone(),
        })
    }
}

#[derive(Debug, Clone, Default)]
struct Scope {
    path: String,
    index: Option<usize>,
}

struct Drawing<'a> {
    surface: &'a Surface,
    parts: Vec<MadePart>,
    errors: Vec<Value>,
    words: usize,
    inputs: Vec<String>,
    buttons: usize,
}

impl<'a> Drawing<'a> {
    fn tell(&mut self, id: &str, property: &str, why: impl Into<String>) {
        if self.errors.len() < 12 {
            self.errors.push(trouble(&self.surface.id, &format!("/components/{id}/{property}"), why));
        }
    }

    fn count(&mut self, text: String) -> Result<String, String> {
        self.words += text.len();
        if self.words > MOST_WORDS { Err("The card has too much text.".into()) } else { Ok(text) }
    }

    fn text(&mut self, component: &Value, id: &str, property: &str, scope: &Scope, most: usize) -> Result<String, String> {
        let Some(value) = component.get(property) else { return Ok(String::new()) };
        match self.surface.value(value, scope, 0) {
            Ok(value) => self.count(clip(visible_lines(&as_text(&value)).trim(), most)),
            Err(why) => {
                self.tell(id, property, why);
                Ok(String::new())
            }
        }
    }

    fn list(&mut self, component: &Value, id: &str, property: &str, scope: &Scope) -> Vec<Value> {
        match component.get(property).map(|v| self.surface.value(v, scope, 0)) {
            Some(Ok(Value::Array(list))) => list,
            Some(Err(why)) => {
                self.tell(id, property, why);
                vec![]
            }
            _ => vec![],
        }
    }

    /// Where an input keeps what is entered.
    fn key(&mut self, component: &Value, id: &str, scope: &Scope) -> Result<String, String> {
        let bound = component.pointer("/value/@path").and_then(Value::as_str);
        let key = bound.map_or_else(|| format!("{}#{id}", scope.path), |p| pointer(&steps(p, &scope.path)));
        self.inputs.push(key.clone());
        if self.inputs.len() > MOST_INPUTS { Err(format!("A card has at most {MOST_INPUTS} inputs.")) } else { Ok(key) }
    }

    /// Nil for one that is left out. An error means that the whole card is not shown.
    fn part(&mut self, id: &str, scope: &Scope, above: &mut Vec<String>) -> Result<Option<u32>, String> {
        let surface: &'a Surface = self.surface;
        let Some(component) = surface.components.get(id) else {
            // It may still come.
            self.tell(id, "", "There is no component with this id.");
            return Ok(None);
        };
        if above.len() >= MOST_DEPTH {
            return Err(format!("Its parts are nested more than {MOST_DEPTH} deep."));
        }
        if above.iter().any(|a| a == id) {
            return Err(format!("\"{}\" contains itself.", clip(&visible(id), 40)));
        }
        if self.parts.len() >= MOST_PARTS {
            return Err(format!("A card has at most {MOST_PARTS} parts."));
        }
        if component.get("@catalogId").is_some_and(|c| c != CATALOG) {
            self.tell(id, "@catalogId", format!("The only catalog here is {CATALOG}"));
            return Ok(None);
        }
        if component.get("@checks").is_some() {
            self.tell(id, "@checks", "Checks are not supported. The person's answer shows what they entered.");
        }
        let kind = component["component"].as_str().unwrap_or_default();
        let part = match kind {
            "Text" => {
                let style = match component["variant"].as_str() {
                    Some("title") => MadeStyle::Title,
                    Some("caption") => MadeStyle::Caption,
                    _ => MadeStyle::Body,
                };
                let text = self.text(component, id, "text", scope, 4_000)?;
                if text.is_empty() {
                    return Ok(None);
                }
                MadePart::Text { text, style }
            }
            "Image" => {
                let about = self.text(component, id, "description", scope, 300)?;
                let address = self.text(component, id, "url", scope, 2_000)?;
                let url = self
                    .surface
                    .pictures
                    .as_ref()
                    .filter(|site| address.starts_with("https://") && site_of_text(&address).as_ref() == Some(site))
                    .map(|_| address);
                if url.is_none() {
                    self.tell(id, "url", "Only pictures from the connector's own site load. The person sees the description.");
                    if about.is_empty() {
                        return Ok(None);
                    }
                }
                MadePart::Picture { url, about }
            }
            "Row" | "Column" | "List" => {
                // Its own place comes first, so that every child stands behind it.
                let place = self.parts.len();
                self.parts.push(MadePart::Column { children: vec![] });
                above.push(id.to_owned());
                let children = self.children(component, id, scope, above)?;
                above.pop();
                self.parts[place] = match kind {
                    "Row" => MadePart::Row { children },
                    "List" => MadePart::List { children },
                    _ => MadePart::Column { children },
                };
                return Ok(Some(place as u32));
            }
            "Table" => {
                let columns = self.list(component, id, "columns", scope);
                let rows = self.list(component, id, "rows", scope);
                if columns.is_empty()
                    || columns.len() > MOST_COLUMNS
                    || rows.len() > MOST_ROWS
                    || rows.iter().any(|r| r.as_array().is_none_or(|r| r.len() != columns.len()))
                {
                    self.tell(
                        id,
                        "rows",
                        format!("A table has 1 to {MOST_COLUMNS} columns and up to {MOST_ROWS} rows, each a list with one value for every column."),
                    );
                    return Ok(None);
                }
                let mut line = |cells: &[Value]| cells.iter().map(|c| self.count(clip(&visible(&as_text(c)), 300))).collect::<Result<Vec<_>, _>>();
                let names = line(&columns)?;
                let rows = rows.iter().filter_map(Value::as_array).map(|r| line(r)).collect::<Result<_, _>>()?;
                MadePart::Table { columns: names, rows }
            }
            "Chart" => {
                let labels: Vec<String> = self.list(component, id, "labels", scope).iter().map(|l| clip(&visible(&as_text(l)), 60)).collect();
                let series: Vec<MadeSeries> = self
                    .list(component, id, "series", scope)
                    .iter()
                    .map(|s| MadeSeries {
                        name: clip(&visible(&as_text(&s["name"])), 60),
                        values: s["values"].as_array().into_iter().flatten().map(Value::as_f64).collect(),
                    })
                    .collect();
                let fits = !labels.is_empty() && labels.len() <= MOST_ROWS && !series.is_empty() && series.len() <= MOST_LINES;
                if !fits || series.iter().any(|s| s.values.len() != labels.len()) {
                    self.tell(id, "series", format!("A chart has up to {MOST_ROWS} labels and up to {MOST_LINES} series, each with a number for every label."));
                    return Ok(None);
                }
                let kind = component["variant"].as_str().filter(|k| ["line", "bar", "parts"].contains(k)).unwrap_or("bar").to_owned();
                MadePart::Chart {
                    kind,
                    title: self.text(component, id, "title", scope, 100)?,
                    unit: self.text(component, id, "unit", scope, 20)?,
                    labels,
                    series,
                }
            }
            "ChoicePicker" => {
                let given = self.list(component, id, "options", scope);
                let mut options: Vec<MadeOption> = vec![];
                for option in &given {
                    // A plain word is its own value.
                    let label = clip(&visible(&as_text(option.get("label").unwrap_or(option))), 120);
                    let value = clip(&visible(&as_text(option.get("value").unwrap_or(option))), 200);
                    if !label.is_empty() && options.iter().all(|o| o.value != value) {
                        options.push(MadeOption { label: self.count(label)?, value });
                    }
                }
                if options.is_empty() || given.len() > MOST_OPTIONS {
                    self.tell(id, "options", format!("A choice has 1 to {MOST_OPTIONS} different options."));
                    return Ok(None);
                }
                let many = component["variant"] == "multipleSelection";
                let mut chosen: Vec<String> = match component.get("value").map(|v| self.surface.value(v, scope, 0)) {
                    Some(Ok(Value::Array(list))) => list.iter().map(as_text).collect(),
                    Some(Ok(Value::String(one))) => vec![one],
                    _ => vec![],
                };
                chosen.retain(|c| options.iter().any(|o| o.value == *c));
                chosen.truncate(if many { MOST_OPTIONS } else { 1 });
                MadePart::Choice { key: self.key(component, id, scope)?, label: self.text(component, id, "label", scope, 120)?, options, many, chosen }
            }
            "TextField" => {
                let label = self.text(component, id, "label", scope, 120)?;
                let hint = self.text(component, id, "placeholder", scope, 120)?;
                if component["variant"] == "obscured" || [label.as_str(), &hint, id].iter().any(|w| is_secret_field(w, "", "")) {
                    return Err("It asks for something private. Passwords, card numbers and codes are only entered with private_entry.".into());
                }
                let text = self.text(component, id, "value", scope, 2_000)?;
                MadePart::Field {
                    key: self.key(component, id, scope)?,
                    label: if label.is_empty() { hint } else { label },
                    text,
                    long: component["variant"] == "longText",
                }
            }
            "DateTimeInput" => {
                let with_time = component["enableTime"] == true;
                let value = self.text(component, id, "value", scope, 40)?;
                MadePart::Date {
                    key: self.key(component, id, scope)?,
                    label: self.text(component, id, "label", scope, 120)?,
                    value,
                    with_date: component["enableDate"] == true || !with_time,
                    with_time,
                }
            }
            "Button" => {
                let child = component["child"].as_str().and_then(|c| surface.components.get(c)).filter(|c| c["component"] == "Text");
                let label = match child {
                    Some(text) => self.text(text, id, "text", scope, 60)?,
                    None => self.text(component, id, "label", scope, 60)?,
                };
                let name = component.pointer("/action/event/name").and_then(Value::as_str);
                let (Some(name), false) = (name, label.is_empty()) else {
                    self.tell(id, "action", "A button needs a Text as its child and an \"action\" with an \"event\". It cannot call a function.");
                    return Ok(None);
                };
                self.buttons += 1;
                if self.buttons > MOST_BUTTONS {
                    return Err(format!("A card has at most {MOST_BUTTONS} buttons."));
                }
                let event = json!({"name": clip(&visible(name), 80), "sourceComponentId": id, "scope": scope.path,
                    "context": component.pointer("/action/event/context").cloned().unwrap_or(json!({}))});
                MadePart::Button { label: visible(&label), event: event.to_string() }
            }
            "Link" => {
                let text = self.text(component, id, "text", scope, 200)?;
                let address = self.text(component, id, "url", scope, 2_000)?;
                let page =
                    url::Url::parse(&address).ok().filter(|u| matches!(u.scheme(), "http" | "https") && u.username().is_empty() && u.password().is_none());
                let Some(page) = page.filter(|p| p.host().is_some()) else {
                    self.tell(id, "url", "A link needs an address of the web.");
                    return Ok(None);
                };
                MadePart::Link { text: visible(&text), url: page.to_string() }
            }
            _ => {
                self.tell(id, "component", format!("Selancar has no component \"{}\".", clip(&visible(kind), 40)));
                // Its words are not lost.
                let words = ["text", "label", "title", "description"].iter().find(|k| component.get(**k).is_some());
                let text = words.map(|k| self.text(component, id, k, scope, 1_000)).transpose()?.unwrap_or_default();
                if text.is_empty() {
                    return Ok(None);
                }
                MadePart::Text { text, style: MadeStyle::Body }
            }
        };
        self.parts.push(part);
        Ok(Some(self.parts.len() as u32 - 1))
    }

    fn children(&mut self, component: &Value, id: &str, scope: &Scope, above: &mut Vec<String>) -> Result<Vec<u32>, String> {
        let mut out = vec![];
        match &component["children"] {
            Value::Array(list) if list.len() > MOST_PARTS => return Err(format!("A card has at most {MOST_PARTS} parts.")),
            Value::Array(list) => {
                for child in list.iter().filter_map(Value::as_str) {
                    out.extend(self.part(child, scope, above)?);
                }
            }
            // One part for each item of a list in the data.
            Value::Object(template) => {
                let (Some(child), Some(path)) = (template.get("componentId").and_then(Value::as_str), template.get("path").and_then(Value::as_str)) else {
                    self.tell(id, "children", "A template needs a \"componentId\" and a \"path\".");
                    return Ok(out);
                };
                let place = pointer(&steps(path, &scope.path));
                let items = self.surface.value(&json!({"@path": place}), scope, 0)?;
                let count = items.as_array().map_or(0, Vec::len);
                if count > MOST_PARTS {
                    return Err(format!("A card has at most {MOST_PARTS} parts."));
                }
                for index in 0..count {
                    out.extend(self.part(child, &Scope { path: format!("{place}/{index}"), index: Some(index) }, above)?);
                }
            }
            _ => self.tell(id, "children", "\"children\" is a list of ids, or a template."),
        }
        Ok(out)
    }
}

/// What no card may be, whatever its parts say one by one.
fn check(card: &MadeCard) -> Result<(), String> {
    let text = made_card_as_text(card.clone());
    if pretends(&text) {
        return Err("Only Selancar asks for permissions, and never with such a card.".into());
    }
    let can_be_written_in = card.parts.iter().any(|p| matches!(p, MadePart::Field { .. }));
    // The label may stand beside the field instead of on it.
    if can_be_written_in && text.lines().any(|l| l.split_whitespace().count() <= 6 && is_secret_field(l, "", "")) {
        return Err("It asks for something private. Passwords, card numbers and codes are only entered with private_entry.".into());
    }
    Ok(())
}

/// For the clipboard, for an AI that goes on with the chat, and wherever a card cannot be shown.
#[uniffi::export]
pub fn made_card_as_text(card: MadeCard) -> String {
    let titled = |label: &str, text: &str| if label.is_empty() { text.to_owned() } else { format!("{label}: {text}") };
    let mut lines = vec![];
    for part in &card.parts {
        match part {
            MadePart::Text { text, .. } => lines.push(text.clone()),
            MadePart::Picture { about, .. } => lines.push(about.clone()),
            MadePart::Table { columns, rows } => {
                lines.push(columns.join(" | "));
                lines.extend(rows.iter().map(|r| r.join(" | ")));
            }
            MadePart::Chart { title, unit, labels, series, .. } => {
                lines.push(titled(title, unit));
                for one in series {
                    let value = |n: usize| one.values.get(n).copied().flatten().map_or("–".to_owned(), |v| v.to_string());
                    lines.push(titled(&one.name, &labels.iter().enumerate().map(|(n, l)| format!("{l} {}", value(n))).collect::<Vec<_>>().join(", ")));
                }
            }
            MadePart::Choice { label, options, .. } => lines.push(titled(label, &options.iter().map(|o| o.label.as_str()).collect::<Vec<_>>().join(", "))),
            MadePart::Field { label, text, .. } => lines.push(titled(label, text)),
            MadePart::Date { label, value, .. } => lines.push(titled(label, value)),
            MadePart::Button { label, .. } => lines.push(format!("[{label}]")),
            MadePart::Link { text, url } => lines.push(format!("{text} {url}")),
            MadePart::Row { .. } | MadePart::Column { .. } | MadePart::List { .. } => {}
        }
    }
    lines.retain(|l| !l.trim().is_empty());
    lines.join("\n")
}

impl MadeCard {
    /// What the person says with a press, and what the AI hears of it. `changes` is what the person saw.
    pub fn press(&self, button: u32, changes: u32, inputs: &[MadeInput]) -> Result<(String, String), String> {
        if self.gone || self.answer.is_some() {
            return Err(say!("This card is over."));
        }
        if self.changes != changes {
            return Err(say!("The card has just changed. Look at it again."));
        }
        let Some(MadePart::Button { label, event }) = self.parts.get(button as usize) else {
            return Err(say!("This card does not offer that."));
        };
        let mut given: HashMap<&str, Value> = HashMap::new();
        let mut said = vec![];
        for part in &self.parts {
            let entered = |key: &str| inputs.iter().find(|i| i.key == key).map(|i| i.values.as_slice());
            let (key, label, text, value) = match part {
                MadePart::Choice { key, label, options, many, chosen } => {
                    let wanted = entered(key).unwrap_or(chosen);
                    let picked: Vec<_> = options.iter().filter(|o| wanted.contains(&o.value)).take(if *many { MOST_OPTIONS } else { 1 }).collect();
                    let names = picked.iter().map(|o| o.label.as_str()).collect::<Vec<_>>().join(", ");
                    (key, label, names, json!(picked.iter().map(|o| &o.value).collect::<Vec<_>>()))
                }
                MadePart::Field { key, label, text, .. } => {
                    let text = clip(&visible_lines(entered(key).map_or(text.as_str(), |v| v.first().map_or("", String::as_str))), 2_000);
                    (key, label, text.clone(), json!(text))
                }
                MadePart::Date { key, label, value, .. } => {
                    let text = clip(&visible(entered(key).map_or(value.as_str(), |v| v.first().map_or("", String::as_str))), 40);
                    (key, label, text.clone(), json!(text))
                }
                _ => continue,
            };
            if !text.trim().is_empty() {
                said.push(if label.is_empty() { text } else { format!("{}: {text}", label.trim_end_matches(':')) });
            }
            given.insert(key, value);
        }
        let mut event: Value = serde_json::from_str(event).unwrap_or_default();
        for value in event["context"].as_object_mut().into_iter().flat_map(|m| m.values_mut()) {
            if let Some(known) = value.get("@path").and_then(Value::as_str).and_then(|p| given.get(p)) {
                *value = known.clone();
            }
        }
        let now = jiff::Timestamp::from_second(crate::now() as i64).unwrap_or_default().to_string();
        event["timestamp"] = json!(now);
        let words = if said.is_empty() { label.clone() } else { format!("{label}\n{}", said.join("\n")) };
        Ok((words, json!({"version": VERSION, "action": event}).to_string()))
    }
}

/// What the AI reads after a press.
pub fn told(card: &MadeCard, words: &str) -> String {
    let maker = card.maker.as_deref().unwrap_or("your card");
    format!("{}\n{}", crate::cards::told(words), untrusted(maker, card.answer.as_deref().unwrap_or_default()))
}

/// The card with this id in a chat.
pub fn find<'a>(parts: impl Iterator<Item = &'a MessagePart>, id: &str) -> Option<&'a MadeCard> {
    parts.into_iter().find_map(|p| {
        if let MessagePart::Made { card } = p
            && card.id == id
        {
            Some(card)
        } else {
            None
        }
    })
}

/// What Selancar tells a connector it can show, as the standard's extension for connectors has it.
pub fn capabilities() -> Value {
    json!({VERSION: {"supportedCatalogIds": [CATALOG]}})
}

/// How an AI learns the parts.
pub const LEARN: &str = "Shows a card made of parts, in A2UI 1.0. Only when no kind of show_card fits. The person sees it, and a press comes as their next message. \
\"messages\" is a list such as [{\"version\":\"1.0\",\"createSurface\":{\"surfaceId\":\"trip1\",\"catalogId\":\"https://selancar.akalstack.com/a2ui/v1/catalog.json\",\
\"components\":[{\"id\":\"root\",\"component\":\"Column\",\"children\":[\"a\",\"b\",\"c\"]},{\"id\":\"a\",\"component\":\"Text\",\"text\":\"When?\",\"variant\":\"title\"},\
{\"id\":\"b\",\"component\":\"DateTimeInput\",\"label\":\"Day\",\"value\":{\"@path\":\"/day\"},\"enableDate\":true},\
{\"id\":\"c\",\"component\":\"Button\",\"label\":\"Look\",\"action\":{\"event\":{\"name\":\"look\",\"context\":{\"day\":{\"@path\":\"/day\"}}}}}],\"dataModel\":{\"day\":\"\"}}}]. \
Components: Text(text, variant title|body|caption); Row, Column, List(children: ids, or {componentId, path} for each item of a list in the data); \
Table(columns, rows: lists of values); Chart(variant bar|line|parts, title, unit, labels, series: [{name, values}]); Image(url, description); Link(text, url); \
ChoicePicker(label, options: [{label, value}], value, variant mutuallyExclusive|multipleSelection); TextField(label, value, variant shortText|longText|number); \
DateTimeInput(label, value, enableDate, enableTime); Button(label, action). There are no functions. \
updateComponents and updateDataModel {surfaceId, path, value} change a card until the person has answered it.";

#[cfg(test)]
mod tests;
