"""The loopback HTTP server the Pi, ACP, OpenCode and tool bridges share. Stdlib only; imported by plain name
(the bridges run with `python -I`, which adds only their own folder).

Every request but /health needs `Authorization: Bearer <token>`; the port and token go to a private state file.
JsonHandler is the common request handling; ChatHub and ChatHandler add one agent per chat with its
events streamed as server-sent events (Pi and ACP).

Qt 6.12's XMLHttpRequest.abort() leaves the connection open, and Qt allows six per server, so an event stream
the widget is done with has to be ended from this side: the widget names each stream (X-Stream-Id) and says
`POST /streams/close {id}`. The stream then ends with HTTP/1.1's end marker and the connection stays for the next
request: closing it instead made about 1 in 50 messages fail that Qt was just sending on it.
"""
import collections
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


class OpenStreams:
    """The event streams the widget can end, by the id it gave them."""

    def __init__(self):
        self._lock = threading.Lock()
        self._ends = {}                                  # stream id -> function that ends it
        self._closed = collections.deque(maxlen=200)     # closed before they were opened, or just now

    def add(self, stream_id, end):
        """False when the widget already closed it (its close overtook the request)."""
        with self._lock:
            if stream_id and stream_id in self._closed:
                return False
            self._ends[stream_id or id(end)] = end
            return True

    def remove(self, stream_id, end):
        with self._lock:
            self._ends.pop(stream_id or id(end), None)

    def close(self, stream_id):
        with self._lock:
            self._closed.append(stream_id)
            end = self._ends.pop(stream_id, None)
        if end:
            end()

    def __len__(self):
        with self._lock:
            return len(self._ends)


streams = OpenStreams()


class JsonHandler(BaseHTTPRequestHandler):
    token = ""
    max_body = 40 * 1024 * 1024
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def _reply(self, status, obj):
        body = json.dumps(obj).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _start_stream(self, content_type="text/event-stream", status=200):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Cache-Control", "no-cache")
        self.send_header("Transfer-Encoding", "chunked")
        self.end_headers()

    def _send_part(self, data):
        """One piece of the stream; b"" ends it."""
        self.wfile.write(b"%x\r\n%s\r\n" % (len(data), data))
        self.wfile.flush()

    def _authorised(self):
        given = self.headers.get("Authorization", "")
        if hmac.compare_digest(given.encode(), ("Bearer " + self.token).encode()):
            return True
        self.close_connection = True    # its body was not read
        self._reply(401, {"error": "unauthorised"})
        return False

    def _payload(self):
        """The request's JSON object, or None when it was refused (the answer is already sent)."""
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            length = -1
        if length < 0 or length > self.max_body:
            self.close_connection = True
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

    def _close_stream(self, payload):
        streams.close(str(payload.get("id") or "")[:128])
        self._reply(200, {"ok": True})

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
        stream_id = self.headers.get("X-Stream-Id", "")[:128]

        def end():
            q.put(None)
        if not streams.add(stream_id, end):
            return self._reply(410, {"error": "the stream was closed"})
        with hub.lock:
            hub.subscribers.setdefault(chat_id, set()).add(q)
            agent = hub.agents.get(chat_id)
        try:
            self._start_stream()
            hello = {"type": "bridge_connected", "running": bool(agent and agent.running)}
            self._send_part(("data: " + json.dumps(hello) + "\n\n").encode())
            while True:
                try:
                    line = q.get(timeout=15)
                    if line is None:
                        break
                    self._send_part(("data: " + line + "\n\n").encode("utf-8"))
                except queue.Empty:
                    self._send_part(b": keepalive\n\n")
            self._send_part(b"")
        except OSError:
            self.close_connection = True
        finally:
            streams.remove(stream_id, end)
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
