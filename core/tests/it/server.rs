//! A pretend AI service. It gives prepared answers in the three API dialects, good ones and broken ones.

use selancar_ai::store::ApiStyle;
use serde_json::{Value, json};
use std::collections::VecDeque;
use std::sync::{Arc, Mutex};
use tokio::io::{AsyncBufReadExt, AsyncReadExt, AsyncWriteExt, BufReader};
use tokio::net::{TcpListener, TcpStream};

#[derive(Clone)]
pub enum Say {
    Text(&'static str),
    Call(&'static str, Value),
    /// A tool call whose arguments are not JSON.
    BadCall(&'static str),
    /// Sent as it is.
    Raw(&'static str),
    /// Words without end.
    Endless,
    /// Never answers.
    Silent,
    /// Half an answer, then the connection breaks.
    Breaks,
    Status(u16, &'static str),
}

pub struct Service {
    pub address: String,
    pub style: ApiStyle,
    script: Arc<Mutex<VecDeque<Say>>>,
    seen: Arc<Mutex<Vec<(String, Value)>>>,
    task: tokio::task::JoinHandle<()>,
}

impl Drop for Service {
    fn drop(&mut self) {
        self.task.abort();
    }
}

impl Service {
    pub async fn start(style: ApiStyle) -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = listener.local_addr().unwrap().port();
        let script: Arc<Mutex<VecDeque<Say>>> = Arc::default();
        let seen: Arc<Mutex<Vec<(String, Value)>>> = Arc::default();
        let (s, r) = (script.clone(), seen.clone());
        let task = tokio::spawn(async move {
            loop {
                let (stream, _) = listener.accept().await.unwrap();
                let (s, r) = (s.clone(), r.clone());
                tokio::spawn(async move { serve(stream, style, s, r).await });
            }
        });
        let path = if style == ApiStyle::Ollama { "" } else { "/v1" };
        Self { address: format!("http://127.0.0.1:{port}{path}"), style, script, seen, task }
    }

    pub fn will(&self, answers: impl IntoIterator<Item = Say>) {
        self.script.lock().unwrap().extend(answers);
    }

    /// Whatever else was to be said is forgotten.
    pub fn will_instead(&self, answers: impl IntoIterator<Item = Say>) {
        let mut script = self.script.lock().unwrap();
        script.clear();
        script.extend(answers);
    }

    /// Everything the core sent, oldest first.
    pub fn seen(&self) -> Vec<Value> {
        self.seen.lock().unwrap().iter().map(|(_, b)| b.clone()).collect()
    }

    pub fn heads(&self) -> Vec<String> {
        self.seen.lock().unwrap().iter().map(|(h, _)| h.clone()).collect()
    }
}

async fn serve(stream: TcpStream, style: ApiStyle, script: Arc<Mutex<VecDeque<Say>>>, seen: Arc<Mutex<Vec<(String, Value)>>>) -> Option<()> {
    let (read, mut write) = stream.into_split();
    let mut read = BufReader::new(read);
    let (mut head, mut length) = (String::new(), 0);
    loop {
        let mut line = String::new();
        if read.read_line(&mut line).await.ok()? == 0 {
            return None;
        }
        if line == "\r\n" {
            break;
        }
        if let Some(n) = line.to_ascii_lowercase().strip_prefix("content-length:") {
            length = n.trim().parse().ok()?;
        }
        head += &line;
    }
    let mut body = vec![0; length];
    read.read_exact(&mut body).await.ok()?;
    let ok = "HTTP/1.1 200 OK\r\nconnection: close\r\ncontent-type: text/event-stream\r\n\r\n";
    if head.starts_with("GET") {
        let models = json!({"data": [{"id": "m"}], "models": [{"name": "m"}]}).to_string();
        write.write_all(format!("{ok}{models}").as_bytes()).await.ok()?;
        return Some(());
    }
    let asked: Value = serde_json::from_slice(&body).ok()?;
    seen.lock().unwrap().push((head, asked));
    let say = script.lock().unwrap().pop_front().unwrap_or(Say::Text("The script is over."));
    match say {
        Say::Text(text) => write.write_all(format!("{ok}{}", words(style, text) + &end(style)).as_bytes()).await.ok()?,
        Say::Call(name, args) => write.write_all(format!("{ok}{}", call(style, name, &args.to_string()) + &end(style)).as_bytes()).await.ok()?,
        Say::BadCall(name) => write.write_all(format!("{ok}{}", call(style, name, "{\"element\":") + &end(style)).as_bytes()).await.ok()?,
        Say::Raw(raw) => write.write_all(format!("{ok}{raw}").as_bytes()).await.ok()?,
        Say::Breaks => write.write_all(format!("{ok}{}", words(style, "Half an ans")).as_bytes()).await.ok()?,
        Say::Silent => tokio::time::sleep(std::time::Duration::from_secs(60)).await,
        Say::Endless => {
            write.write_all(ok.as_bytes()).await.ok()?;
            let chunk = words(style, &"blah ".repeat(200));
            loop {
                write.write_all(chunk.as_bytes()).await.ok()?;
                tokio::time::sleep(std::time::Duration::from_micros(200)).await;
            }
        }
        Say::Status(status, body) => {
            write.write_all(format!("HTTP/1.1 {status} X\r\nconnection: close\r\ncontent-length: {}\r\n\r\n{body}", body.len()).as_bytes()).await.ok()?
        }
    }
    Some(())
}

fn data(value: Value) -> String {
    format!("data: {value}\n\n")
}

fn words(style: ApiStyle, text: &str) -> String {
    match style {
        ApiStyle::OpenAi => data(json!({"choices": [{"delta": {"content": text}}]})),
        ApiStyle::Anthropic => {
            data(json!({"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}}))
                + &data(json!({"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": text}}))
        }
        ApiStyle::Ollama => format!("{}\n", json!({"message": {"role": "assistant", "content": text}, "done": false})),
    }
}

fn call(style: ApiStyle, name: &str, args: &str) -> String {
    match style {
        ApiStyle::OpenAi => {
            data(json!({"choices": [{"delta": {"tool_calls": [{"index": 0, "id": "c1", "type": "function", "function": {"name": name, "arguments": args}}]}}]}))
        }
        ApiStyle::Anthropic => {
            data(json!({"type": "content_block_start", "index": 0, "content_block": {"type": "tool_use", "id": "c1", "name": name}}))
                + &data(json!({"type": "content_block_delta", "index": 0, "delta": {"type": "input_json_delta", "partial_json": args}}))
        }
        ApiStyle::Ollama => {
            let args: Value = serde_json::from_str(args).unwrap_or(json!(args));
            format!(
                "{}\n",
                json!({"message": {"role": "assistant", "content": "", "tool_calls": [{"function": {"name": name, "arguments": args}}]}, "done": false})
            )
        }
    }
}

fn end(style: ApiStyle) -> String {
    match style {
        ApiStyle::OpenAi => data(json!({"choices": [{"delta": {}, "finish_reason": "stop"}]})) + "data: [DONE]\n\n",
        ApiStyle::Anthropic => data(json!({"type": "message_delta", "delta": {"stop_reason": "end_turn"}})) + &data(json!({"type": "message_stop"})),
        ApiStyle::Ollama => format!("{}\n", json!({"message": {"content": ""}, "done": true, "done_reason": "stop"})),
    }
}
