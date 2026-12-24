//! What the core sends must also stay secret from somebody who records it today and has a quantum computer later.

use selancar_ai::connectors::client;
use std::time::Duration;
use tokio::io::AsyncReadExt;

/// X25519 together with ML-KEM-768, as its number on the wire. The share of the client is 1184 + 32 bytes long.
const HYBRID: (u16, usize) = (0x11ec, 1216);
const KEY_SHARE: u16 = 0x0033;
const VERSIONS: u16 = 0x002b;

struct Reader<'a>(&'a [u8]);

impl<'a> Reader<'a> {
    fn take(&mut self, count: usize) -> &'a [u8] {
        let (taken, rest) = self.0.split_at(count);
        self.0 = rest;
        taken
    }
    fn number(&mut self, bytes: usize) -> usize {
        self.take(bytes).iter().fold(0, |all, b| all << 8 | usize::from(*b))
    }
    /// What comes after its own length.
    fn block(&mut self, bytes: usize) -> Reader<'a> {
        let count = self.number(bytes);
        Reader(self.take(count))
    }
}

/// The keys and the newest version a client offers in its first message, in its order.
fn offered(hello: &[u8]) -> (Vec<(u16, usize)>, Vec<usize>) {
    let mut hello = Reader(hello);
    assert_eq!(hello.number(1), 1, "not the first message of a client");
    let mut body = hello.block(3);
    body.take(2 + 32);
    body.block(1);
    body.block(2);
    body.block(1);
    let mut extensions = body.block(2);
    let (mut keys, mut versions) = (vec![], vec![]);
    while !extensions.0.is_empty() {
        let kind = extensions.number(2) as u16;
        let mut content = extensions.block(2);
        if kind == KEY_SHARE {
            let mut shares = content.block(2);
            while !shares.0.is_empty() {
                keys.push((shares.number(2) as u16, shares.block(2).0.len()));
            }
        } else if kind == VERSIONS {
            let mut list = content.block(1);
            while !list.0.is_empty() {
                versions.push(list.number(2));
            }
        }
    }
    (keys, versions)
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn the_first_key_offered_holds_against_quantum_computers() {
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let address = format!("https://{}/", listener.local_addr().unwrap());
    let http = client::http(&address).unwrap();
    let asking = tokio::spawn(async move { http.get(address).send().await.is_err() });
    let hello = tokio::time::timeout(Duration::from_secs(20), async {
        let (mut connection, _) = listener.accept().await.unwrap();
        let mut message = vec![];
        // A long first message may come in several records.
        while message.len() < 4 || message.len() < 4 + Reader(&message[1..]).number(3) {
            let mut head = [0; 5];
            connection.read_exact(&mut head).await.unwrap();
            assert_eq!(head[0], 22, "not the start of a secure connection");
            let mut part = vec![0; usize::from(u16::from_be_bytes([head[3], head[4]]))];
            connection.read_exact(&mut part).await.unwrap();
            message.extend(part);
        }
        message
    })
    .await
    .unwrap();
    let (keys, versions) = offered(&hello);
    assert_eq!(keys.first(), Some(&HYBRID), "{keys:x?}");
    assert_eq!(versions.first(), Some(&0x0304), "TLS 1.3 comes first: {versions:x?}");
    // Servers that know neither still work.
    assert!(versions.contains(&0x0303), "{versions:x?}");
    assert!(asking.await.unwrap());
}

/// Asks real servers, so only when somebody wants to: scripts/core.sh --test real_servers -- --ignored
#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
#[ignore = "needs the internet"]
async fn real_servers_take_it_and_bad_certificates_are_refused() {
    let get = async |address: &str| client::http(address).unwrap().get(address).send().await;
    let said = get("https://www.cloudflare.com/cdn-cgi/trace").await.unwrap().text().await.unwrap();
    let line = |name: &str| said.lines().find_map(|l| l.strip_prefix(name)).unwrap_or_default().to_owned();
    assert_eq!((line("tls=").as_str(), line("kex=").as_str()), ("TLSv1.3", "X25519MLKEM768"));
    for bad in ["expired", "self-signed", "wrong.host", "untrusted-root"] {
        assert!(get(&format!("https://{bad}.badssl.com/")).await.is_err(), "{bad}");
    }
    assert!(get("https://tls-v1-2.badssl.com:1012/").await.is_ok(), "a server with TLS 1.2 still works");
}
