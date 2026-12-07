"""Local dashboard server (standard library only).

GET  /              dashboard
GET  /api/state     latest panels as JSON
POST /api/action    {"module", "action", "payload"} -> module.handle()
"""
from __future__ import annotations

import json
import mimetypes
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

WEB = Path(__file__).parent / "web"


def make_handler(engine):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def _send(self, code: int, body: bytes, ctype: str):
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            if self.path.startswith("/api/state"):
                engine.last_seen = time.time()
                return self._send(200, json.dumps(engine.state, default=str).encode(), "application/json")
            name = "index.html" if self.path in ("/", "") else self.path.lstrip("/").split("?")[0]
            f = (WEB / name).resolve()
            if WEB.resolve() not in f.parents or not f.is_file():
                return self._send(404, b"not found", "text/plain")
            self._send(200, f.read_bytes(), mimetypes.guess_type(f.name)[0] or "application/octet-stream")

        def do_POST(self):
            if self.path != "/api/action":
                return self._send(404, b"not found", "text/plain")
            # Only the dashboard page itself may post (blocks other sites from sending orders).
            origin = self.headers.get("Origin")
            host = self.headers.get("Host", "")
            if origin and origin.split("://", 1)[-1] != host:
                return self._send(403, b'{"ok":false,"message":"cross-origin request refused"}', "application/json")
            try:
                body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
                res = engine.action(body.get("module", ""), body.get("action", ""), body.get("payload", {}))
            except (json.JSONDecodeError, ValueError) as exc:
                res = {"ok": False, "message": str(exc)}
            self._send(200, json.dumps(res, default=str).encode(), "application/json")

    return Handler


def serve(engine, host: str, port: int):
    httpd = ThreadingHTTPServer((host, port), make_handler(engine))
    return httpd
