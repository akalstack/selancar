//! A small web server on this computer only. It carries the private browser tools, and it plays the pretend
//! AI service that shows which tools an AI app really offers to its model.

use http_body_util::{BodyExt, Limited};
use hyper::body::{Body, Bytes, Frame, Incoming, SizeHint};
use hyper::service::service_fn;
use hyper::{Request, Response};
use hyper_util::rt::TokioIo;
use std::convert::Infallible;
use std::net::{Ipv4Addr, SocketAddr};
use std::pin::Pin;
use std::sync::Arc;
use std::task::{Context, Poll};
use tokio::net::TcpListener;
use tokio::sync::mpsc::UnboundedReceiver;
use tokio::task::{JoinHandle, JoinSet};

pub struct Received {
    pub method: String,
    pub path: String,
    /// What stands behind the question mark.
    pub query: String,
    pub headers: hyper::HeaderMap,
    pub body: Bytes,
}

pub struct Outgoing {
    pub status: u16,
    pub kind: &'static str,
    pub body: Vec<u8>,
    /// What comes after it, piece by piece, until its sender is gone.
    pub rest: Option<UnboundedReceiver<Vec<u8>>>,
}

impl Outgoing {
    pub fn json(value: &serde_json::Value) -> Self {
        Self { status: 200, kind: "application/json", body: value.to_string().into_bytes(), rest: None }
    }
    pub fn status(status: u16) -> Self {
        Self { status, kind: "text/plain", body: vec![], rest: None }
    }
    pub fn page(text: String) -> Self {
        Self { status: 200, kind: "text/html; charset=utf-8", body: text.into_bytes(), rest: None }
    }
    pub fn stream(text: String) -> Self {
        Self { status: 200, kind: "text/event-stream", body: text.into_bytes(), rest: None }
    }
    pub fn slowly(kind: &'static str, rest: UnboundedReceiver<Vec<u8>>) -> Self {
        Self { status: 200, kind, body: vec![], rest: Some(rest) }
    }
}

/// The body of an answer: a part that is there, and then what still comes.
#[derive(Default)]
struct Pieces {
    first: Option<Bytes>,
    rest: Option<UnboundedReceiver<Vec<u8>>>,
}

impl Body for Pieces {
    type Data = Bytes;
    type Error = Infallible;

    fn poll_frame(mut self: Pin<&mut Self>, context: &mut Context<'_>) -> Poll<Option<Result<Frame<Bytes>, Infallible>>> {
        if let Some(first) = self.first.take() {
            return Poll::Ready(Some(Ok(Frame::data(first))));
        }
        match &mut self.rest {
            Some(rest) => rest.poll_recv(context).map(|piece| piece.map(|p| Ok(Frame::data(p.into())))),
            None => Poll::Ready(None),
        }
    }

    fn is_end_stream(&self) -> bool {
        self.first.is_none() && self.rest.is_none()
    }

    fn size_hint(&self) -> SizeHint {
        match &self.rest {
            Some(_) => SizeHint::default(),
            None => SizeHint::with_exact(self.first.as_ref().map_or(0, |f| f.len() as u64)),
        }
    }
}

/// Ends, with all its connections, when it is dropped.
pub struct Server {
    pub port: u16,
    task: JoinHandle<()>,
}

impl Drop for Server {
    fn drop(&mut self) {
        self.task.abort();
    }
}

const MAX_BODY: usize = 32 * 1024 * 1024;

/// Listens on a free port of 127.0.0.1. `admit` sees each connection before a byte of it is read.
pub async fn serve<A, H, F>(admit: A, handle: H) -> std::io::Result<Server>
where
    A: Fn(SocketAddr) -> bool + Send + Sync + 'static,
    H: Fn(Received) -> F + Send + Sync + 'static,
    F: Future<Output = Outgoing> + Send + 'static,
{
    serve_at(0, admit, handle).await
}

/// The same at a chosen port. 0 takes a free one.
pub async fn serve_at<A, H, F>(port: u16, admit: A, handle: H) -> std::io::Result<Server>
where
    A: Fn(SocketAddr) -> bool + Send + Sync + 'static,
    H: Fn(Received) -> F + Send + Sync + 'static,
    F: Future<Output = Outgoing> + Send + 'static,
{
    let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, port)).await?;
    let port = listener.local_addr()?.port();
    let (admit, handle) = (Arc::new(admit), Arc::new(handle));
    let task = tokio::spawn(async move {
        let mut connections = JoinSet::new();
        loop {
            let (stream, peer) = tokio::select! {
                accepted = listener.accept() => match accepted {
                    Ok(accepted) => accepted,
                    Err(_) => {
                        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
                        continue;
                    }
                },
                Some(_) = connections.join_next() => continue,
            };
            let (admit, handle) = (admit.clone(), handle.clone());
            connections.spawn(async move {
                if !tokio::task::spawn_blocking(move || admit(peer)).await.unwrap_or(false) {
                    return;
                }
                let service = service_fn(move |request: Request<Incoming>| {
                    let handle = handle.clone();
                    async move { Ok::<_, Infallible>(answer(request, handle.as_ref()).await) }
                });
                let _ = hyper::server::conn::http1::Builder::new().serve_connection(TokioIo::new(stream), service).await;
            });
        }
    });
    Ok(Server { port, task })
}

async fn answer<H, F>(request: Request<Incoming>, handle: &H) -> Response<Pieces>
where
    H: Fn(Received) -> F,
    F: Future<Output = Outgoing>,
{
    let (parts, body) = request.into_parts();
    let out = match Limited::new(body, MAX_BODY).collect().await {
        Ok(body) => {
            handle(Received {
                method: parts.method.to_string(),
                path: parts.uri.path().to_owned(),
                query: parts.uri.query().unwrap_or_default().to_owned(),
                headers: parts.headers,
                body: body.to_bytes(),
            })
            .await
        }
        Err(_) => Outgoing::status(413),
    };
    Response::builder()
        .status(out.status)
        .header("content-type", out.kind)
        .body(Pieces { first: (!out.body.is_empty()).then(|| out.body.into()), rest: out.rest })
        .unwrap_or_default()
}
