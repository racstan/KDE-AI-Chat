#!/usr/bin/env python3
"""A fake `opencode serve` for testing the widget's OpenCode mode end to end.

Implements the routes the widget uses (OpenCode 1.18 v1 API) and, for each
prompt, plays a scripted run: reasoning, a `write` tool call with a permission
request, the reply text and token usage, then idle. Requests are logged to
stdout as JSON lines so a test can check what the widget sent.

OpenCode 2 mode: MOCK_OPENCODE_VERSION=2 serves the /api routes instead (the 1.x
paths answer the web UI's HTML with HTTP 200, like a real 2.x server), with the
same scripted run as 2.x events. MOCK_OPENCODE_PASSWORD=<pw> makes every request
need HTTP Basic auth (user "opencode"), answering 401 JSON without it.

Usage: scripts/dev-opencode-mock.py [port]   (default 4918)
"""
import base64
import json
import os
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 4918
V2 = os.environ.get("MOCK_OPENCODE_VERSION", "1") == "2"
PASSWORD = os.environ.get("MOCK_OPENCODE_PASSWORD", "")
HTML = b"<!doctype html><html><body>OpenCode web UI</body></html>"
SESSION = "ses_mock"
streams = []
streams_lock = threading.Lock()


def log(entry):
    print(json.dumps(entry), flush=True)


def broadcast(event_type, properties):
    if V2:
        data = f"event: {event_type}\ndata: " + json.dumps({"id": "evt", "created": 1, "type": event_type, "data": properties}) + "\n\n"
    else:
        data = "data: " + json.dumps({"type": event_type, "properties": properties}) + "\n\n"
    with streams_lock:
        for wfile in list(streams):
            try:
                wfile.write(data.encode())
                wfile.flush()
            except OSError:
                streams.remove(wfile)


def scripted_run(prompt_text):
    s = {"sessionID": SESSION}
    steps = [
        ("message.updated", {**s, "info": {"id": "msg_user", "role": "user"}}),
        ("message.part.updated", {**s, "part": {"id": "p_user", "messageID": "msg_user", "type": "text", "text": prompt_text}}),
        ("session.status", {**s, "status": {"type": "busy"}}),
        ("message.updated", {**s, "info": {"id": "msg_a", "role": "assistant"}}),
        ("message.part.updated", {**s, "part": {"id": "p_r", "messageID": "msg_a", "type": "reasoning", "text": "I'll write the file."}}),
        ("message.part.updated", {**s, "part": {"id": "p_t", "messageID": "msg_a", "type": "tool", "callID": "call_1", "tool": "write",
                                                 "state": {"status": "pending", "input": {"filePath": "hello.txt"}, "raw": ""}}}),
        ("permission.asked", {**s, "id": "per_mock", "permission": "edit", "patterns": ["hello.txt"], "metadata": {}, "always": []}),
        ("message.part.updated", {**s, "part": {"id": "p_t", "messageID": "msg_a", "type": "tool", "callID": "call_1", "tool": "write",
                                                 "state": {"status": "completed", "input": {}, "output": "Wrote hello.txt", "title": "hello.txt",
                                                           "metadata": {}, "time": {}}}}),
        ("message.part.updated", {**s, "part": {"id": "p_x", "messageID": "msg_a", "type": "text", "text": ""}}),
        ("message.part.delta", {**s, "messageID": "msg_a", "partID": "p_x", "field": "text", "delta": "Created "}),
        ("message.part.delta", {**s, "messageID": "msg_a", "partID": "p_x", "field": "text", "delta": "hello.txt."}),
        ("message.part.updated", {**s, "part": {"id": "p_f", "messageID": "msg_a", "type": "step-finish", "reason": "stop", "cost": 0.0012,
                                                 "tokens": {"input": 1200, "output": 9, "reasoning": 4}}}),
        ("session.status", {**s, "status": {"type": "idle"}}),
        ("session.idle", s),
    ]
    for event_type, properties in steps:
        time.sleep(0.15)
        broadcast(event_type, properties)


def scripted_run_v2(prompt_text):
    s = {"sessionID": SESSION}
    a = {**s, "assistantMessageID": "msg_a"}
    steps = [
        ("session.execution.started", s),
        ("session.reasoning.delta", {**a, "ordinal": 0, "delta": "I'll write the file."}),
        ("session.tool.input.started", {**a, "id": "call_1", "name": "write"}),
        ("session.tool.called", {**a, "id": "call_1", "input": {"path": "hello.txt", "content": "hi"}, "executed": False}),
        ("permission.asked", {**s, "id": "per_mock", "action": "edit", "resources": ["hello.txt"], "save": [], "metadata": {}}),
        ("session.tool.success", {**a, "id": "call_1", "content": [{"type": "text", "text": "Wrote hello.txt"}], "executed": True}),
        ("session.text.delta", {**a, "ordinal": 0, "delta": "Created "}),
        ("session.text.delta", {**a, "ordinal": 0, "delta": "hello.txt."}),
        ("session.execution.succeeded", s),
        ("session.idle", s),
    ]
    for event_type, data in steps:
        time.sleep(0.15)
        broadcast(event_type, data)


def v2_messages(query=""):
    reply = {"data": [
        {"id": "msg_user", "type": "user", "text": "hi", "time": {"created": 1}},
        {"id": "msg_a", "type": "assistant", "time": {"created": 2}, "tokens": {"input": 1200, "output": 9, "reasoning": 4}, "cost": 0.0012,
         "content": [{"type": "reasoning", "text": "I'll write the file."}, {"type": "text", "text": "Created hello.txt."}]}],
        "cursor": {"previous": None, "next": None}}
    if "order=desc" in query:
        reply["data"].reverse()
    return reply


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def _json(self, status, obj=None):
        body = b"" if obj is None else json.dumps(obj).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _body(self):
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length) if length else b""
        try:
            return json.loads(raw or b"null")
        except ValueError:
            return None

    def _html(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(HTML)))
        self.end_headers()
        self.wfile.write(HTML)

    def _authorised(self):
        if not PASSWORD:
            return True
        want = "Basic " + base64.b64encode(f"opencode:{PASSWORD}".encode()).decode()
        if self.headers.get("Authorization") == want:
            return True
        self._json(401, {"error": "unauthorized"})
        return False

    def do_GET(self):
        url = urlparse(self.path)
        log({"method": "GET", "path": url.path, "query": url.query})
        if V2:
            return self._get_v2(url)
        if url.path == "/event":
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Cache-Control", "no-cache")
            self.end_headers()
            self.wfile.write(b'data: {"type":"server.connected","properties":{}}\n\n')
            self.wfile.flush()
            with streams_lock:
                streams.append(self.wfile)
            try:
                while True:
                    time.sleep(1)
                    self.wfile.write(b": keepalive\n\n")
                    self.wfile.flush()
            except OSError:
                return
        if url.path == "/global/health":
            return self._json(200, {"healthy": True, "version": "mock"})
        return self._json(404, {"error": "not mocked"})

    def _get_v2(self, url):
        if not url.path.startswith("/api/"):
            return self._html()
        if not self._authorised():
            return
        if url.path == "/api/event":
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.end_headers()
            self.wfile.write(b'event: server.connected\ndata: {"id":"e0","created":1,"type":"server.connected","data":{}}\n\n')
            self.wfile.flush()
            with streams_lock:
                streams.append(self.wfile)
            try:
                while True:
                    time.sleep(1)
                    self.wfile.write(b": keepalive\n\n")
                    self.wfile.flush()
            except OSError:
                return
        if url.path == "/api/info":
            return self._json(200, {"version": "2.0.0-mock", "pid": os.getpid(), "urls": [], "paths": {"tmp": "/tmp"}})
        if url.path == "/api/model":
            return self._json(200, {"location": {}, "data": [{"id": "mockprov/mock-model", "modelID": "mock-model", "providerID": "mockprov",
                                                              "name": "Mock", "enabled": True, "variants": ["high"]}]})
        if url.path == "/api/agent":
            return self._json(200, {"location": {}, "data": [{"id": "build", "name": "Build", "mode": "primary", "hidden": False}]})
        if url.path == "/api/session/active":
            return self._json(200, {"data": {}})
        if url.path.endswith("/message"):
            return self._json(200, v2_messages(url.query))
        if url.path == "/api/permission/request":
            return self._json(200, {"location": {}, "data": []})
        return self._json(404, {"error": "not mocked"})

    def _post_v2(self, url, body):
        if not url.path.startswith("/api/"):
            return self._html()
        if not self._authorised():
            return
        if url.path == "/api/session":
            return self._json(200, {"data": {"id": SESSION, "title": (body or {}).get("title", "")}})
        if url.path.endswith("/prompt"):
            threading.Thread(target=scripted_run_v2, args=((body or {}).get("text", ""),), daemon=True).start()
            return self._json(200, {"data": {"id": "msg_user", "sessionID": SESSION, "type": "user"}})
        if url.path.endswith(("/interrupt",)):
            return self._json(200, {"interrupted": True})
        if url.path.endswith(("/reply", "/agent", "/model")):
            return self._json(204)
        return self._json(404, {"error": "not mocked"})

    def do_POST(self):
        url = urlparse(self.path)
        body = self._body()
        log({"method": "POST", "path": url.path, "query": url.query, "body": body})
        if V2:
            return self._post_v2(url, body)
        if url.path == "/session":
            return self._json(200, {"id": SESSION, "title": (body or {}).get("title", "")})
        if url.path.endswith("/prompt_async"):
            text = " ".join(p.get("text", "") for p in (body or {}).get("parts", []) if p.get("type") == "text")
            threading.Thread(target=scripted_run, args=(text,), daemon=True).start()
            return self._json(204)
        if url.path.endswith("/abort") or url.path.endswith("/reply") or url.path.endswith("/reject"):
            return self._json(200, True)
        return self._json(404, {"error": "not mocked"})


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
