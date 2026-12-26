#!/usr/bin/env python3
"""A made-up site with a certificate that nobody vouches for.
Usage: locked.py <port> <empty folder>. Only this Mac can reach it.
On the port ten further, the pages of server.py stand behind a certificate that the browser is told to take: trusted.key has it."""
import base64
import hashlib
import http.server
import os
import ssl
import subprocess
import sys
import threading

import server as pages
from quick import QuickServer


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = b"<!doctype html><title>Locked reef</title><p>Behind a certificate of its own.</p>"
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *arguments):
        pass


def openssl(*words):
    return subprocess.run(["/usr/bin/openssl", *words], capture_output=True, check=True).stdout


def serve(name, port, handler):
    key, certificate = os.path.join(folder, f"{name}-key.pem"), os.path.join(folder, f"{name}.pem")
    openssl("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", key, "-out", certificate, "-days", "2", "-subj",
            f"/CN={name}.example")
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(certificate, key)
    made = QuickServer(("127.0.0.1", port), handler)
    made.socket = context.wrap_socket(made.socket, server_side=True)
    threading.Thread(target=made.serve_forever).start()
    return openssl("rsa", "-in", key, "-pubout", "-outform", "DER")


port, folder = int(sys.argv[1]), sys.argv[2]
serve("locked", port, Handler)
public = serve("trusted", port + 10, pages.Handler)
with open(os.path.join(folder, "trusted.key"), "w") as file:
    file.write(base64.b64encode(hashlib.sha256(public).digest()).decode())
