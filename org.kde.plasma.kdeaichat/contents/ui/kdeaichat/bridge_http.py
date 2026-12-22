"""The loopback HTTP server the Pi, ACP and tool bridges share. Stdlib only; imported by plain name
(the bridges run with `python -I`, which adds only their own folder).

Every request but /health needs `Authorization: Bearer <token>`; the port and token go to a private state file.
JsonHandler is the common request handling; ChatHub and ChatHandler add one agent per chat with its
events streamed as server-sent events (Pi and ACP).
"""
import hmac
import json
import os
import queue
import re
import secrets
import signal
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from pi_files import private_write

CHAT_ID = re.compile(r"[A-Za-z0-9._:-]{1,128}")
_server = None


class JsonHandler(BaseHTTPRequestHandler):
    token = ""
    max_body = 40 * 1024 * 1024

    def log_message(self, *args):
        pass

    def _reply(self, status, obj):
        body = json.dumps(obj).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _authorised(self):
        given = self.headers.get("Authorization", "")
        if hmac.compare_digest(given.encode(), ("Bearer " + self.token).encode()):
            return True
        self._reply(401, {"error": "unauthorised"})
        return False

    def _payload(self):
        """The request's JSON object, or None when it was refused (the answer is already sent)."""
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            length = -1
        if length < 0 or length > self.max_body:
            self._reply(413, {"error": "request too large"})
            return None
        try:
            payload = json.loads(self.rfile.read(length) or b"{}")
        except ValueError:
            self._reply(400, {"error": "invalid JSON"})
            return None
        if not isinstance(payload, dict):
            self._reply(400, {"error": "expected an object"})
            return None
        return payload

    def _shut_down(self, shutdown):
        self._reply(200, {"ok": True})
        threading.Thread(target=shutdown, daemon=True).start()


class ChatHub:
    """The running agents and the open event streams, by chat id. `lock` guards all of it."""

    def __init__(self):
        self.lock = threading.Lock()
        self.agents = {}
        self.subscribers = {}   # chat id -> set of queue.Queue
        self.last_activity = time.monotonic()

    def broadcast(self, chat_id, event):
        line = json.dumps(event, separators=(",", ":"))
        with self.lock:
            for q in list(self.subscribers.get(chat_id, ())):
                q.put(line)

    def is_idle(self, seconds):
        """No agent, no stream and no request for that long (call with the lock held)."""
        return not self.agents and not any(self.subscribers.values()) and time.monotonic() - self.last_activity > seconds


class ChatHandler(JsonHandler):
    hub = None
    route = None    # a compiled pattern: (chat id, action)

    def _route(self):
        match = self.route.match(self.path.split("?", 1)[0])
        if not match or not CHAT_ID.fullmatch(match.group(1)):
            self._reply(404, {"error": "not found"})
            return None, None
        return match.group(1), match.group(2)

    def do_GET(self):
        hub = self.hub
        if self.path == "/health":
            return self._reply(200, {"ok": True})
        if not self._authorised():
            return
        chat_id, action = self._route()
        if action == "status":
            with hub.lock:
                agent = hub.agents.get(chat_id)
            alive = bool(agent and agent.alive())
            return self._reply(200, {"running": alive and agent.running, "alive": alive})
        if action != "events":
            return chat_id and self._reply(405, {"error": "use POST"})
        q = queue.Queue()
        with hub.lock:
            hub.subscribers.setdefault(chat_id, set()).add(q)
            agent = hub.agents.get(chat_id)
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-cache")
        self.end_headers()
        try:
            hello = {"type": "bridge_connected", "running": bool(agent and agent.running)}
            self.wfile.write(("data: " + json.dumps(hello) + "\n\n").encode())
            self.wfile.flush()
            while True:
                try:
                    self.wfile.write(("data: " + q.get(timeout=15) + "\n\n").encode("utf-8"))
                except queue.Empty:
                    self.wfile.write(b": keepalive\n\n")
                self.wfile.flush()
        except OSError:
            pass
        finally:
            with hub.lock:
                hub.subscribers.get(chat_id, set()).discard(q)
                hub.last_activity = time.monotonic()


def stop_serving():
    _server.shutdown()


def serve(handler, shutdown, janitor):
    """Runs the bridge until shutdown() calls stop_serving(). The state file is the script's only argument."""
    global _server
    state_path = sys.argv[1]
    handler.token = secrets.token_urlsafe(32)
    _server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
    _server.daemon_threads = True
    private_write(state_path, json.dumps({"pid": os.getpid(), "port": _server.server_address[1], "token": handler.token,
                                          "argv": [sys.executable] + sys.argv}))
    signal.signal(signal.SIGTERM, lambda *_: threading.Thread(target=shutdown, daemon=True).start())
    threading.Thread(target=janitor, daemon=True).start()
    try:
        _server.serve_forever()
    finally:
        try:
            with open(state_path, encoding="utf-8") as f:
                if json.load(f).get("pid") == os.getpid():
                    os.unlink(state_path)
        except (OSError, ValueError):
            pass
