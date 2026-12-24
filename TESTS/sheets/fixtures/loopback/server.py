"""The loopback server of the test sheet hover.auth-loopback: python3 server.py <cert.pem> <key.pem> <log> <ports>.

Three listeners on 127.0.0.1, each on a free port: `main` and `other` over https, `plain` over http. Their ports go to
the file <ports> as JSON once all of them listen. Every request is one line of <log>, written before it is answered:
"<listener> <host name asked for> <path> <the Authorization header, or ->". Ends when its stdin closes (the editor
that started it is gone).
"""

import json
import os
import ssl
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

cert, key, log, ports_file = sys.argv[1:5]
ports = {}
lock = threading.Lock()

PAGE = b"""<!doctype html><html><head><title>Loopback page</title>
<meta name="description" content="A page served on this machine."></head><body><p>text</p></body></html>"""


def redirects():
    return {
        "/private/to-same": "/private/page",
        "/private/to-host": "https://localhost:%d/landed" % ports["main"],
        "/private/to-port": "https://127.0.0.1:%d/landed" % ports["other"],
        "/private/doc-to-host.pdf": "https://localhost:%d/doc.pdf" % ports["main"],
        "/private/to-http": "http://127.0.0.1:%d/landed" % ports["plain"],
    }


def handler(name):
    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            host = (self.headers.get("Host") or "").rsplit(":", 1)[0]
            line = "%s %s %s %s\n" % (name, host, self.path, self.headers.get("Authorization") or "-")
            with lock, open(log, "a", encoding="utf-8") as out:
                out.write(line)
            target = redirects().get(self.path)
            self.send_response(302 if target else 200)
            if target:
                self.send_header("Location", target)
            pdf = self.path.endswith(".pdf")
            body = b"" if target else b"not a document" if pdf else PAGE
            self.send_header("Content-Type", "application/pdf" if pdf else "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *_):
            pass

    return Handler


for listener in ("main", "other", "plain"):
    server = ThreadingHTTPServer(("127.0.0.1", 0), handler(listener))
    if listener != "plain":
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(cert, key)
        server.socket = context.wrap_socket(server.socket, server_side=True)
    ports[listener] = server.server_address[1]
    threading.Thread(target=server.serve_forever, daemon=True).start()

with open(ports_file + ".part", "w", encoding="utf-8") as out:
    json.dump(ports, out)
os.replace(ports_file + ".part", ports_file)
sys.stdin.read()
