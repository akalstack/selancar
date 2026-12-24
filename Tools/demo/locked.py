#!/usr/bin/env python3
"""A made-up site with a certificate that nobody vouches for.
Usage: locked.py <port> <empty folder>. Only this Mac can reach it."""
import http.server
import os
import ssl
import subprocess
import sys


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


port, folder = int(sys.argv[1]), sys.argv[2]
key, certificate = os.path.join(folder, "locked-key.pem"), os.path.join(folder, "locked.pem")
subprocess.run(
    ["/usr/bin/openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", key, "-out", certificate,
     "-days", "2", "-subj", "/CN=locked.example"], capture_output=True, check=True)
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(certificate, key)
server = http.server.ThreadingHTTPServer(("127.0.0.1", port), Handler)
server.socket = context.wrap_socket(server.socket, server_side=True)
server.serve_forever()
