"""The OpenCode event relay, and ending an event stream from the bridge's side (Qt keeps an aborted one open)."""
import contextlib
import io
import json
import os
import sys
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import pytest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "org.kde.plasma.kdeaichat", "contents", "ui"))
from kdeaichat import opencode_bridge, pi_bridge  # noqa: E402


def _run(fn):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        fn({})
    return json.loads(out.getvalue())


def _wait(condition, seconds=5):
    deadline = time.time() + seconds
    while time.time() < deadline:
        if condition():
            return True
        time.sleep(0.02)
    return False


class OpenCode:
    """An event stream that never ends by itself, like OpenCode's."""

    def __init__(self):
        fake = self
        self.open, self.seen = 0, []

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *args):
                pass

            def do_GET(self):
                fake.seen.append((self.path, self.headers.get("Authorization")))
                if self.headers.get("Authorization") == "Basic wrong":
                    self.send_response(401)
                    self.send_header("Content-Length", "2")
                    self.end_headers()
                    self.wfile.write(b"no")
                    return
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.send_header("Transfer-Encoding", "chunked")
                self.end_headers()
                fake.open += 1
                try:
                    while True:
                        data = "data: {\"t\":\"é\"}\n\n".encode()
                        self.wfile.write(b"%x\r\n" % len(data) + data + b"\r\n")
                        time.sleep(0.05)
                except OSError:
                    pass
                finally:
                    fake.open -= 1
                    self.close_connection = True
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.server.daemon_threads = True
        self.url = f"http://127.0.0.1:{self.server.server_address[1]}"
        threading.Thread(target=self.server.serve_forever, daemon=True).start()


@pytest.fixture
def opencode():
    fake = OpenCode()
    yield fake
    fake.server.shutdown()
    fake.server.server_close()


@pytest.fixture(params=["opencode", "pi"])
def bridge(request, tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path))
    module = opencode_bridge if request.param == "opencode" else pi_bridge
    state = module.ensure_bridge()
    assert state["status"] == "started", state
    yield request.param, f"http://127.0.0.1:{state['port']}", state["token"]
    module.bridge.stop()


def _open(base, path, token, **headers):
    all_headers = {"Authorization": "Bearer " + token}
    all_headers.update({k.replace("_", "-"): v for k, v in headers.items()})
    return urllib.request.urlopen(urllib.request.Request(base + path, headers=all_headers), timeout=10)


def _close(base, token, stream_id):
    request = urllib.request.Request(base + "/streams/close", data=json.dumps({"id": stream_id}).encode(), method="POST",
                                     headers={"Authorization": "Bearer " + token})
    with urllib.request.urlopen(request, timeout=10) as response:
        return response.status


def test_a_closed_stream_ends_and_only_that_one(bridge, opencode):
    name, base, token = bridge
    path = "/events" if name == "opencode" else "/chats/c1/events"
    first = _open(base, path, token, X_Stream_Id="one", X_Target=opencode.url + "/event?directory=%2Fw")
    second = _open(base, path, token, X_Stream_Id="two", X_Target=opencode.url + "/event")
    assert first.readline().startswith(b"data: ") and second.readline().startswith(b"data: ")
    assert _close(base, token, "one") == 200
    done = threading.Event()
    threading.Thread(target=lambda: (first.read(), done.set()), daemon=True).start()
    assert done.wait(5), "the closed stream did not end"
    if name == "opencode":
        assert _wait(lambda: opencode.open == 1), "OpenCode's side is closed too, and only that one"
        assert second.readline() is not None
    _close(base, token, "two")
    assert _wait(lambda: opencode.open == 0)


def test_a_close_that_overtakes_the_stream(bridge, opencode):
    name, base, token = bridge
    _close(base, token, "late")
    with pytest.raises(urllib.error.HTTPError) as refused:
        _open(base, "/events" if name == "opencode" else "/chats/c1/events", token, X_Stream_Id="late", X_Target=opencode.url + "/event")
    assert refused.value.code == 410
    assert _wait(lambda: opencode.open == 0)


def test_the_relay_passes_address_password_and_refusals_on(tmp_path, monkeypatch, opencode):
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path))
    monkeypatch.setenv("KDEAICHAT_OPENCODE_SERVER_IDLE", "1")
    state = _run(opencode_bridge.cmd_opencode_bridge_start)
    base, token = f"http://127.0.0.1:{state['port']}", state["token"]
    assert _run(opencode_bridge.cmd_opencode_bridge_start)["status"] == "running"
    stream = _open(base, "/events", token, X_Stream_Id="a", X_Target=opencode.url + "/api/event?location[directory]=%2Fw", X_Target_Authorization="Basic right")
    assert stream.readline().decode() == "data: {\"t\":\"é\"}\n"
    assert opencode.seen == [("/api/event?location[directory]=%2Fw", "Basic right")], "never the relay's own token"
    time.sleep(1.5)
    assert opencode_bridge.bridge.running(), "not idle while a stream is open"
    for target, password, code in ((opencode.url + "/event", "Basic wrong", 401), ("http://127.0.0.1:1/event", "", 502), ("file:///etc/passwd", "", 502)):
        with pytest.raises(urllib.error.HTTPError) as refused:
            _open(base, "/events", token, X_Target=target, X_Target_Authorization=password)
        assert refused.value.code == code
    with pytest.raises(urllib.error.HTTPError) as refused:
        _open(base, "/events", "nope", X_Target=opencode.url + "/event")
    assert refused.value.code == 401
    _close(base, token, "a")
    assert _wait(lambda: not opencode_bridge.bridge.running(), 6), "it exits when idle"
