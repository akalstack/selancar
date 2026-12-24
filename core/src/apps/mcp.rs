//! The private tool server for one chat and one AI app (Model Context Protocol over HTTP on this computer).
//!
//! Three locks keep other programs out: it only listens on 127.0.0.1, every request needs a secret made for
//! this run, and the connection must come from the app we started or a helper of it.

use crate::broker::{ChatState, Stop, lock};
use crate::httpd::{self, Outgoing, Received, Server};
use crate::tools;
use serde_json::{Value, json};
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::{Arc, Mutex};

pub struct ToolServer {
    server: Server,
    pub secret: String,
    /// The app allowed to connect. Nobody until it is set.
    pub app: Arc<AtomicU32>,
    link: Arc<Link>,
}

/// What a call reaches. The stop changes with every answer.
struct Link {
    chat: Arc<ChatState>,
    stop: Mutex<Option<Stop>>,
}

impl ToolServer {
    pub async fn start(chat: Arc<ChatState>) -> std::io::Result<Self> {
        let secret = crate::random_id(43);
        let app = Arc::new(AtomicU32::new(0));
        let link = Arc::new(Link { chat, stop: Mutex::default() });
        let own_port = Arc::new(AtomicU32::new(0));
        let admit = {
            let (app, own_port) = (app.clone(), own_port.clone());
            move |peer: std::net::SocketAddr| {
                let app = app.load(Ordering::SeqCst);
                peer.ip().is_loopback() && app != 0 && belongs_to(app, peer.port(), own_port.load(Ordering::SeqCst) as u16)
            }
        };
        let handle = {
            let (secret, link) = (secret.clone(), link.clone());
            move |request: Received| {
                let (secret, link) = (secret.clone(), link.clone());
                async move { respond(request, &secret, &link).await }
            }
        };
        let server = httpd::serve(admit, handle).await?;
        own_port.store(server.port as u32, Ordering::SeqCst);
        Ok(Self { server, secret, app, link })
    }

    pub fn url(&self) -> String {
        format!("http://127.0.0.1:{}/mcp", self.server.port)
    }

    /// Calls only work while an answer is under way.
    pub fn open(&self, stop: Stop) {
        *lock(&self.link.stop) = Some(stop);
    }

    pub fn close(&self) {
        *lock(&self.link.stop) = None;
    }
}

fn same(a: &str, b: &str) -> bool {
    a.len() == b.len() && a.bytes().zip(b.bytes()).fold(0, |d, (x, y)| d | (x ^ y)) == 0
}

async fn respond(request: Received, secret: &str, link: &Link) -> Outgoing {
    let header = |name: &str| request.headers.get(name).and_then(|v| v.to_str().ok());
    let known = header("authorization").and_then(|v| v.strip_prefix("Bearer ")).is_some_and(|s| same(s, secret));
    // A web page that found the port sends an Origin, or a Host that is a name.
    let from_page = header("origin").is_some() || !header("host").is_some_and(|h| h.starts_with("127.0.0.1:"));
    if !known || from_page || request.path != "/mcp" {
        return Outgoing::status(403);
    }
    if request.method != "POST" {
        return Outgoing::status(405);
    }
    let Ok(message) = serde_json::from_slice::<Value>(&request.body) else { return Outgoing::status(400) };
    let Some(id) = message.get("id").filter(|i| !i.is_null()) else { return Outgoing::status(202) };
    let result = match message["method"].as_str() {
        Some("initialize") => json!({
            "protocolVersion": message.pointer("/params/protocolVersion").and_then(Value::as_str).unwrap_or("2025-06-18"),
            "capabilities": {"tools": {}},
            "serverInfo": {"name": "selancar", "version": env!("CARGO_PKG_VERSION")},
        }),
        Some("ping") => json!({}),
        Some("tools/list") => {
            json!({"tools": tools::tools(link.chat.tool_set()).iter().map(|t| json!({"name": t.name, "description": t.description, "inputSchema": t.schema, "annotations": {"readOnlyHint": tools::may_run_together(t.name)}})).collect::<Vec<_>>()})
        }
        Some("tools/call") => {
            let stop = lock(&link.stop).clone();
            let Some(stop) = stop else {
                return Outgoing::json(
                    &json!({"jsonrpc": "2.0", "id": id, "result": {"content": [{"type": "text", "text": "No task is running."}], "isError": true}}),
                );
            };
            let name = message.pointer("/params/name").and_then(Value::as_str).unwrap_or_default();
            let args = message.pointer("/params/arguments").cloned().unwrap_or(json!({}));
            let reply = link.chat.call(name, &args, &stop).await;
            let mut content = vec![json!({"type": "text", "text": reply.text})];
            if let Some(picture) = reply.picture {
                let data = base64::Engine::encode(&base64::engine::general_purpose::STANDARD, picture);
                content.push(json!({"type": "image", "mimeType": crate::api::wire::picture_mime(&data), "data": data}));
            }
            json!({"content": content, "isError": reply.is_error})
        }
        _ => return Outgoing::json(&json!({"jsonrpc": "2.0", "id": id, "error": {"code": -32601, "message": "Not available"}})),
    };
    Outgoing::json(&json!({"jsonrpc": "2.0", "id": id, "result": result}))
}

/// Whether the connection from `port` to our `own` port was opened by `app` or something it started.
#[cfg(target_os = "macos")]
pub fn belongs_to(app: u32, port: u16, own: u16) -> bool {
    let mut family = vec![app];
    let mut next = 0;
    while next < family.len() && family.len() < 200 {
        let parent = family[next];
        next += 1;
        if let Ok(children) = libproc::processes::pids_by_type(libproc::processes::ProcFilter::ByParentProcess { ppid: parent }) {
            family.extend(children.into_iter().filter(|c| *c != 0));
        }
    }
    family.into_iter().any(|pid| has_connection(pid as i32, port, own))
}

#[cfg(target_os = "macos")]
fn has_connection(pid: i32, port: u16, own: u16) -> bool {
    use libproc::bsd_info::BSDInfo;
    use libproc::file_info::{ListFDs, ProcFDType, pidfdinfo};
    use libproc::net_info::{SocketFDInfo, SocketInfoKind};
    use libproc::proc_pid::{listpidinfo, pidinfo};
    let Ok(info) = pidinfo::<BSDInfo>(pid, 0) else { return false };
    let Ok(files) = listpidinfo::<ListFDs>(pid, info.pbi_nfiles as usize + 32) else { return false };
    files.into_iter().filter(|f| matches!(ProcFDType::from(f.proc_fdtype), ProcFDType::Socket)).any(|file| {
        let Ok(socket) = pidfdinfo::<SocketFDInfo>(pid, file.proc_fd) else { return false };
        if !matches!(SocketInfoKind::from(socket.psi.soi_kind), SocketInfoKind::Tcp) {
            return false;
        }
        // The kind above says which part of the union is filled.
        let tcp = unsafe { socket.psi.soi_proto.pri_tcp.tcpsi_ini };
        let number = |n: i32| u16::from_be(n as u16);
        number(tcp.insi_lport) == port && number(tcp.insi_fport) == own
    })
}

/// Windows and Linux get their own check when Selancar comes there. Until then the secret has to do.
#[cfg(not(target_os = "macos"))]
pub fn belongs_to(_app: u32, _port: u16, _own: u16) -> bool {
    // Not written yet for this system. Until then nobody gets in.
    false
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Antigravity keeps two tools that read what a connected server offers. Ours must never offer anything.
    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn it_offers_tools_and_nothing_to_read() {
        let server = ToolServer::start(crate::apps::probe::nobody().unwrap()).await.unwrap();
        server.app.store(std::process::id(), Ordering::SeqCst);
        let http = reqwest::Client::builder().no_proxy().build().unwrap();
        let ask = async |method: &str| {
            let body = json!({"jsonrpc": "2.0", "id": 1, "method": method, "params": {"uri": "file:///made-up"}});
            let request = http.post(server.url()).bearer_auth(&server.secret).header("content-type", "application/json").body(body.to_string());
            serde_json::from_slice::<Value>(&request.send().await.unwrap().bytes().await.unwrap()).unwrap()
        };
        assert_eq!(ask("initialize").await["result"]["capabilities"], json!({"tools": {}}));
        for method in ["resources/list", "resources/templates/list", "resources/read", "prompts/list"] {
            assert_eq!(ask(method).await["error"]["code"], -32601, "{method}");
        }
    }
}
