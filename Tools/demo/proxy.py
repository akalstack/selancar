#!/usr/bin/env python3
"""A made-up proxy, for looking at what goes through one. Every name leads to the pages of this Mac, so nothing leaves it.
Usage: proxy.py <port> <port of the pages> <log>. HTTP is on the port, and wants reef / tide-made-up-secret when the name of
the site begins with "locked". SOCKS5 is on the next port. Each line of the log is "kind host:port path"."""
import base64
import http.server
import select
import socket
import socketserver
import sys
import threading

from quick import QuickServer

port, pages, log = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
wanted = "Basic " + base64.b64encode(b"reef:tide-made-up-secret").decode()
lock = threading.Lock()


def note(*words):
    with lock, open(log, "a") as file:
        file.write(" ".join(words) + "\n")


def join(a, b):
    while True:
        ready, _, _ = select.select([a, b], [], [], 30)
        if not ready:
            return
        for one in ready:
            data = one.recv(65536)
            if not data:
                return
            (b if one is a else a).sendall(data)


class Proxy(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def may_pass(self, host):
        if not host.startswith("locked") or self.headers.get("Proxy-Authorization") == wanted:
            return True
        note("refused", host)
        self.send_response(407)
        self.send_header("Proxy-Authenticate", 'Basic realm="reef"')
        self.send_header("Content-Length", "0")
        self.end_headers()
        return False

    def do_CONNECT(self):
        if not self.may_pass(self.path):
            return
        note("connect", self.path)
        # Only plain pages are behind it. An encrypted connection ends, and the browser takes the plain address.
        if self.path.endswith(":443"):
            self.send_response(502)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        self.send_response(200)
        self.end_headers()
        with socket.create_connection(("127.0.0.1", pages)) as other:
            join(self.connection, other)
        self.close_connection = True

    def pass_on(self):
        host = self.path.split("/")[2] if "://" in self.path else self.headers.get("Host", "")
        if not self.may_pass(host):
            return
        path = "/" + self.path.split("/", 3)[3] if "://" in self.path else self.path
        note("http", host, path)
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        with socket.create_connection(("127.0.0.1", pages)) as other:
            lines = [f"{self.command} {path} HTTP/1.0"]
            lines += [f"{k}: {v}" for k, v in self.headers.items() if not k.lower().startswith(("proxy-", "connection"))]
            other.sendall(("\r\n".join(lines) + "\r\nConnection: close\r\n\r\n").encode() + body)
            while data := other.recv(65536):
                self.wfile.write(data)
        self.close_connection = True

    do_GET = do_POST = do_HEAD = pass_on

    def log_message(self, *arguments):
        pass


class Socks(socketserver.BaseRequestHandler):
    def read(self, count):
        data = b""
        while len(data) < count:
            more = self.request.recv(count - len(data))
            if not more:
                raise ConnectionError
            data += more
        return data

    def handle(self):
        try:
            self.read(self.read(2)[1])
            self.request.sendall(b"\x05\x00")
            kind = self.read(4)[3]
            if kind == 3:
                host = self.read(self.read(1)[0]).decode()
            else:
                host = "number:" + self.read(4 if kind == 1 else 16).hex()
            to = int.from_bytes(self.read(2), "big")
            note("socks", f"{host}:{to}")
            if to == 443:
                self.request.sendall(b"\x05\x05\x00\x01" + bytes(6))
                return
            self.request.sendall(b"\x05\x00\x00\x01" + bytes(6))
            with socket.create_connection(("127.0.0.1", pages)) as other:
                join(self.request, other)
        except OSError:
            pass


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = daemon_threads = True


threading.Thread(target=Server(("127.0.0.1", port + 1), Socks).serve_forever, daemon=True).start()
QuickServer(("127.0.0.1", port), Proxy).serve_forever()
