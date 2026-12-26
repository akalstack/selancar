"""A small server that is there at once. The one of Python asks the network for the name of this Mac before it begins, and where
nobody answers, as on the Macs of GitHub, that takes minutes."""

import socketserver
from http.server import ThreadingHTTPServer


class QuickServer(ThreadingHTTPServer):
    daemon_threads = True

    def server_bind(self):
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address[:2]
