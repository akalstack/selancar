//! The three dialects: how a request looks, and how an answer is read line by line.

use super::*;
use crate::say::say;
use serde_json::json;
use std::collections::BTreeMap;

pub fn request(style: ApiStyle, ask: &Ask) -> (&'static str, Value) {
    match style {
        ApiStyle::OpenAi => ("/chat/completions", openai(ask)),
        ApiStyle::Anthropic => ("/messages", anthropic(ask)),
        ApiStyle::Ollama => ("/api/chat", ollama(ask)),
    }
}

fn args_text(call: &Call) -> String {
    call.args.as_ref().map(Value::to_string).unwrap_or_else(|| "{}".into())
}

fn openai(ask: &Ask) -> Value {
    let mut messages = vec![json!({"role": "system", "content": ask.system})];
    for turn in ask.turns {
        let mut parts = Vec::new();
        let mut calls = Vec::new();
        let mut later = Vec::new();
        for content in &turn.content {
            match content {
                Content::Text(text) => parts.push(json!({"type": "text", "text": text})),
                Content::Picture { mime, data } => parts.push(json!({"type": "image_url", "image_url": {"url": format!("data:{mime};base64,{data}")}})),
                Content::Pdf { name, data } => {
                    parts.push(json!({"type": "file", "file": {"filename": name, "file_data": format!("data:application/pdf;base64,{data}")}}))
                }
                Content::Call(call) => calls.push(json!({"id": call.id, "type": "function", "function": {"name": call.name, "arguments": args_text(call)}})),
                Content::Result { id, text, picture, .. } => {
                    messages.push(json!({"role": "tool", "tool_call_id": id, "content": text}));
                    // Tool results hold text only, so a picture follows as its own message.
                    if let Some(data) = picture {
                        later.push(json!({"type": "image_url", "image_url": {"url": format!("data:{};base64,{data}", picture_mime(data))}}));
                    }
                }
            }
        }
        parts.extend(later);
        match turn.role {
            Role::Model => {
                let text = turn.content.iter().filter_map(|c| if let Content::Text(t) = c { Some(t.as_str()) } else { None }).collect::<Vec<_>>().join("\n");
                let mut message = json!({"role": "assistant", "content": text});
                if !calls.is_empty() {
                    message["tool_calls"] = calls.into();
                }
                messages.push(message);
            }
            Role::Person if parts.is_empty() => {}
            // Plain text as plain text: many local apps know nothing else.
            Role::Person if parts.len() == 1 && parts[0]["type"] == "text" => messages.push(json!({"role": "user", "content": parts[0]["text"]})),
            Role::Person => messages.push(json!({"role": "user", "content": parts})),
        }
    }
    let mut body = json!({"model": ask.model, "messages": messages, "stream": true});
    if !ask.tools.is_empty() {
        body["tools"] = functions(ask);
    }
    if let Some(effort) = ask.effort {
        body["reasoning_effort"] = effort.into();
    }
    body
}

fn functions(ask: &Ask) -> Value {
    ask.tools.iter().map(|t| json!({"type": "function", "function": {"name": t.name, "description": t.description, "parameters": t.schema}})).collect()
}

fn anthropic(ask: &Ask) -> Value {
    let messages: Vec<_> = ask
        .turns
        .iter()
        .map(|turn| {
            let content: Vec<_> = turn
                .content
                .iter()
                // An empty text block is refused.
                .filter(|c| !matches!(c, Content::Text(t) if t.trim().is_empty()))
                .map(|content| match content {
                    Content::Text(text) => json!({"type": "text", "text": text}),
                    Content::Picture { mime, data } => json!({"type": "image", "source": {"type": "base64", "media_type": mime, "data": data}}),
                    Content::Pdf { name, data } => {
                        json!({"type": "document", "title": name, "source": {"type": "base64", "media_type": "application/pdf", "data": data}})
                    }
                    Content::Call(call) => {
                        json!({"type": "tool_use", "id": call.id, "name": call.name, "input": call.args.clone().filter(Value::is_object).unwrap_or(json!({}))})
                    }
                    Content::Result { id, text, picture, is_error, .. } => {
                        let mut parts = vec![json!({"type": "text", "text": text})];
                        if let Some(data) = picture {
                            parts.push(json!({"type": "image", "source": {"type": "base64", "media_type": picture_mime(data), "data": data}}));
                        }
                        json!({"type": "tool_result", "tool_use_id": id, "content": parts, "is_error": is_error})
                    }
                })
                .collect();
            json!({"role": if turn.role == Role::Person { "user" } else { "assistant" }, "content": content})
        })
        .filter(|m| m["content"].as_array().is_some_and(|c| !c.is_empty()))
        .collect();
    let mut body = json!({"model": ask.model, "max_tokens": ask.max_answer, "system": ask.system, "messages": messages, "stream": true});
    if !ask.tools.is_empty() {
        body["tools"] = ask.tools.iter().map(|t| json!({"name": t.name, "description": t.description, "input_schema": t.schema})).collect();
    }
    if let Some(effort) = ask.effort {
        body["output_config"] = json!({"effort": effort});
    }
    body
}

fn ollama(ask: &Ask) -> Value {
    let mut messages = vec![json!({"role": "system", "content": ask.system})];
    for turn in ask.turns {
        let mut text = Vec::new();
        let mut pictures = Vec::new();
        let mut calls = Vec::new();
        for content in &turn.content {
            match content {
                Content::Text(t) => text.push(t.as_str()),
                Content::Picture { data, .. } => pictures.push(data.clone()),
                Content::Pdf { .. } => {}
                Content::Call(call) => calls.push(json!({"function": {"name": call.name, "arguments": call.args.clone().unwrap_or(json!({}))}})),
                Content::Result { name, text, picture, .. } => {
                    messages.push(json!({"role": "tool", "tool_name": name, "content": text}));
                    pictures.extend(picture.clone());
                }
            }
        }
        if turn.role == Role::Person && text.is_empty() && pictures.is_empty() {
            continue;
        }
        let mut message = json!({"role": if turn.role == Role::Person { "user" } else { "assistant" }, "content": text.join("\n")});
        if !pictures.is_empty() {
            message["images"] = pictures.into();
        }
        if !calls.is_empty() {
            message["tool_calls"] = calls.into();
        }
        messages.push(message);
    }
    let mut body = json!({"model": ask.model, "messages": messages, "stream": true, "options": {"num_ctx": ask.context, "num_predict": ask.max_answer}});
    if !ask.tools.is_empty() {
        body["tools"] = functions(ask);
    }
    if let Some(effort) = ask.effort {
        body["think"] = effort.into();
    }
    body
}

pub fn picture_mime(base64: &str) -> &'static str {
    if base64.starts_with("/9j/") { "image/jpeg" } else { "image/png" }
}

#[derive(Default)]
struct PartialCall {
    id: String,
    name: String,
    raw: String,
}

/// Puts an answer together from the lines of the stream.
pub struct Reader {
    style: ApiStyle,
    text: String,
    calls: BTreeMap<u64, PartialCall>,
    call_chars: usize,
    pub cut: bool,
    pub finished: bool,
    ended_well: bool,
    /// Some local apps send the model's thinking as text between marks. It is not part of the answer.
    thinking: Option<String>,
    started: bool,
}

impl Reader {
    pub fn new(style: ApiStyle) -> Self {
        Self {
            style,
            text: String::new(),
            calls: BTreeMap::new(),
            call_chars: 0,
            cut: false,
            finished: false,
            ended_well: false,
            thinking: None,
            started: false,
        }
    }

    pub fn chars(&self) -> usize {
        self.text.len() + self.call_chars + self.thinking.as_ref().map_or(0, String::len)
    }

    /// Reads one line and returns new words for the person.
    pub fn line(&mut self, line: &str) -> Result<Option<String>, Problem> {
        let line = line.trim();
        let data = if self.style == ApiStyle::Ollama {
            line
        } else {
            match line.strip_prefix("data:") {
                Some(data) => data.trim(),
                None => return Ok(None),
            }
        };
        if data.is_empty() {
            return Ok(None);
        }
        if data == "[DONE]" {
            self.finished = true;
            self.ended_well = true;
            return Ok(None);
        }
        let value: Value = serde_json::from_str(data).map_err(|_| Problem::new(ProblemKind::BadAnswer, say!("The answer could not be read.")))?;
        if let Some(error) = value.get("error").filter(|e| !e.is_null()) {
            let text = error.get("message").and_then(Value::as_str).or(error.as_str()).map(str::to_owned).unwrap_or_else(|| say!("The AI reported an error."));
            let kind = match error.get("type").and_then(Value::as_str) {
                Some("rate_limit_error" | "insufficient_quota") => ProblemKind::LimitReached,
                Some("authentication_error" | "permission_error") => ProblemKind::KeyRefused,
                _ => ProblemKind::Other,
            };
            return Err(Problem::new(kind, text));
        }
        let new = match self.style {
            ApiStyle::OpenAi => self.openai(&value),
            ApiStyle::Anthropic => self.anthropic(&value),
            ApiStyle::Ollama => self.ollama(&value),
        };
        Ok(new.and_then(|t| self.without_thinking(t)).filter(|t| !t.is_empty()).inspect(|t| self.text.push_str(t)))
    }

    fn openai(&mut self, value: &Value) -> Option<String> {
        let choice = value.pointer("/choices/0")?;
        let delta = choice.get("delta").or_else(|| choice.get("message"))?;
        for (i, call) in delta.get("tool_calls").and_then(Value::as_array).into_iter().flatten().enumerate() {
            let index = call.get("index").and_then(Value::as_u64).unwrap_or(i as u64);
            let function = &call["function"];
            let args = match &function["arguments"] {
                Value::String(s) => s.clone(),
                Value::Null => String::new(),
                // Some apps send finished JSON instead of text.
                other => other.to_string(),
            };
            self.add_call(index, call["id"].as_str(), function["name"].as_str(), &args);
        }
        if let Some(reason) = choice.get("finish_reason").and_then(Value::as_str) {
            self.ended_well = true;
            self.cut |= reason == "length";
        }
        delta.get("content").and_then(Value::as_str).map(str::to_owned)
    }

    fn anthropic(&mut self, value: &Value) -> Option<String> {
        let index = value["index"].as_u64().unwrap_or(0);
        match value["type"].as_str()? {
            "content_block_start" => {
                let block = &value["content_block"];
                if block["type"] == "tool_use" {
                    self.add_call(index, block["id"].as_str(), block["name"].as_str(), "");
                }
                block["text"].as_str().map(str::to_owned)
            }
            "content_block_delta" => {
                if let Some(json) = value["delta"]["partial_json"].as_str() {
                    self.add_call(index, None, None, json);
                }
                value["delta"]["text"].as_str().map(str::to_owned)
            }
            "message_delta" => {
                self.cut |= value["delta"]["stop_reason"] == "max_tokens";
                None
            }
            "message_stop" => {
                self.finished = true;
                self.ended_well = true;
                None
            }
            _ => None,
        }
    }

    fn ollama(&mut self, value: &Value) -> Option<String> {
        for call in value.pointer("/message/tool_calls").and_then(Value::as_array).into_iter().flatten() {
            let index = self.calls.len() as u64;
            let args = &call["function"]["arguments"];
            let args = args.as_str().map(str::to_owned).unwrap_or_else(|| args.to_string());
            self.add_call(index, call["id"].as_str(), call["function"]["name"].as_str(), &args);
        }
        if value["done"] == true {
            self.finished = true;
            self.ended_well = true;
            self.cut |= value["done_reason"] == "length";
        }
        value.pointer("/message/content").and_then(Value::as_str).map(str::to_owned)
    }

    fn add_call(&mut self, index: u64, id: Option<&str>, name: Option<&str>, args: &str) {
        let call = self.calls.entry(index).or_default();
        if let Some(id) = id.filter(|i| !i.is_empty()) {
            call.id = id.to_owned();
        }
        if let Some(name) = name.filter(|_| call.name.is_empty()) {
            call.name = name.to_owned();
        }
        call.raw.push_str(args);
        self.call_chars += args.len() + 1;
    }

    fn without_thinking(&mut self, new: String) -> Option<String> {
        const OPEN: &str = "<think>";
        const CLOSE: &str = "</think>";
        if self.started {
            return Some(new);
        }
        let held = self.thinking.get_or_insert_default();
        held.push_str(&new);
        let text = held.trim_start();
        if text.starts_with(OPEN) {
            let end = text.find(CLOSE)?;
            let rest = text[end + CLOSE.len()..].trim_start().to_owned();
            self.thinking = None;
            self.started = !rest.is_empty();
            return Some(rest);
        }
        if OPEN.starts_with(text) {
            return None;
        }
        self.started = true;
        self.thinking.take()
    }

    pub fn answer(mut self) -> Result<Answer, Problem> {
        if !self.ended_well && !self.cut {
            return Err(Problem::new(ProblemKind::BadAnswer, say!("The answer broke off.")));
        }
        if let Some(held) = self.thinking.take()
            && !held.trim_start().starts_with("<think>")
        {
            self.text.push_str(&held);
        }
        let calls = self
            .calls
            .into_values()
            .enumerate()
            .map(|(i, c)| {
                let raw = if c.raw.trim().is_empty() { "{}".to_owned() } else { c.raw };
                Call {
                    id: if c.id.is_empty() { format!("call_{i}_{}", crate::random_id(6)) } else { c.id },
                    name: c.name,
                    args: serde_json::from_str(&raw).ok().filter(Value::is_object),
                    raw,
                }
            })
            .collect();
        Ok(Answer { text: self.text, calls, cut: self.cut })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn read(style: ApiStyle, lines: &[&str]) -> Result<Answer, Problem> {
        let mut reader = Reader::new(style);
        for line in lines {
            reader.line(line)?;
        }
        reader.answer()
    }

    #[test]
    fn reads_openai_answers() {
        let a = read(
            ApiStyle::OpenAi,
            &[
                r#"data: {"choices":[{"delta":{"role":"assistant","content":"Hel"}}]}"#,
                "",
                ": ping",
                r#"data: {"choices":[{"delta":{"content":"lo"}}]}"#,
                r#"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"a","function":{"name":"click","arguments":"{\"ele"}}]}}]}"#,
                r#"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"ment\":12}"}}]}}]}"#,
                r#"data: {"choices":[{"delta":{},"finish_reason":"tool_calls"}]}"#,
                "data: [DONE]",
            ],
        )
        .unwrap();
        assert_eq!(a.text, "Hello");
        assert_eq!((a.calls[0].name.as_str(), a.calls[0].args.clone().unwrap()), ("click", json!({"element": 12})));
    }

    #[test]
    fn reads_anthropic_answers() {
        let a = read(
            ApiStyle::Anthropic,
            &[
                "event: content_block_start",
                r#"data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#,
                r#"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hi"}}"#,
                r#"data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"hm"}}"#,
                r#"data: {"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"t","name":"scroll"}}"#,
                r#"data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\"to\":\"down\"}"}}"#,
                r#"data: {"type":"message_delta","delta":{"stop_reason":"tool_use"}}"#,
                r#"data: {"type":"message_stop"}"#,
            ],
        )
        .unwrap();
        assert_eq!((a.text.as_str(), a.calls[0].id.as_str(), a.calls[0].args.clone().unwrap()), ("Hi", "t", json!({"to": "down"})));
    }

    #[test]
    fn reads_ollama_answers_and_hides_thinking() {
        let a = read(
            ApiStyle::Ollama,
            &[
                r#"{"message":{"role":"assistant","content":"<thi"},"done":false}"#,
                r#"{"message":{"content":"nk>secret</think>\n"},"done":false}"#,
                r#"{"message":{"content":"Hi","tool_calls":[{"function":{"name":"go_back","arguments":{}}}]},"done":false}"#,
                r#"{"message":{"content":""},"done":true,"done_reason":"stop"}"#,
            ],
        )
        .unwrap();
        assert_eq!((a.text.as_str(), a.calls[0].name.as_str()), ("Hi", "go_back"));
        assert_eq!(read(ApiStyle::Ollama, &[r#"{"message":{"content":"<"},"done":true}"#]).unwrap().text, "<");
    }

    #[test]
    fn broken_answers_are_errors_not_answers() {
        assert_eq!(read(ApiStyle::OpenAi, &["data: {oops"]).unwrap_err().kind, ProblemKind::BadAnswer);
        assert_eq!(read(ApiStyle::OpenAi, &[r#"data: {"choices":[{"delta":{"content":"Hel"}}]}"#]).unwrap_err().kind, ProblemKind::BadAnswer);
        assert_eq!(
            read(ApiStyle::Anthropic, &[r#"data: {"type":"error","error":{"type":"rate_limit_error","message":"slow down"}}"#]).unwrap_err().kind,
            ProblemKind::LimitReached
        );
        let bad = read(
            ApiStyle::OpenAi,
            &[r#"data: {"choices":[{"delta":{"tool_calls":[{"function":{"name":"click","arguments":"{\"element\":"}}]},"finish_reason":"stop"}]}"#],
        )
        .unwrap();
        assert_eq!(bad.calls[0].args, None);
    }

    #[test]
    fn ollama_is_told_how_much_to_keep() {
        let ask = Ask { model: "m", system: "s", turns: &[], tools: &[], max_answer: 100, context: 16384, effort: None };
        assert_eq!(request(ApiStyle::Ollama, &ask).1["options"]["num_ctx"], 16384);
    }
}
