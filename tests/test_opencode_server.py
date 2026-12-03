"""Starting/stopping `opencode serve`: the widget only stops what it started."""
import contextlib
import io
import json
import os
import socket
import subprocess
import sys
import tempfile
import time
from unittest.mock import patch

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(__file__)), "org.kde.plasma.kdeaichat", "contents", "ui"))

from kdeaichat import opencode_server  # noqa: E402

FAKE_OPENCODE = """#!/usr/bin/env python3
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
port = int(sys.argv[sys.argv.index("--port") + 1])
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        ok = self.path == "/global/health"
        self.send_response(200 if ok else 404)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(b'{"healthy": true, "version": "1.18.2"}' if ok else b'{}')
HTTPServer(("127.0.0.1", port), H).serve_forever()
"""


def _free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def _run(fn, payload):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        fn(payload)
    return json.loads(out.getvalue())


def test_start_status_stop_only_our_server():
    with tempfile.TemporaryDirectory() as tmp:
        bindir = os.path.join(tmp, "bin")
        os.makedirs(bindir)
        fake = os.path.join(bindir, "opencode")
        with open(fake, "w") as f:
            f.write(FAKE_OPENCODE)
        os.chmod(fake, 0o755)
        env = {"PATH": bindir + os.pathsep + os.environ["PATH"], "XDG_DATA_HOME": os.path.join(tmp, "data")}
        port = _free_port()
        with patch.dict(os.environ, env):
            started = _run(opencode_server.cmd_opencode_server_start, {"port": port, "directory": tmp})
            assert started["status"] == "started", started
            pid = started["pid"]
            try:
                assert opencode_server.healthy(port) and opencode_server.find_binary() == fake
                assert _run(opencode_server.cmd_opencode_server_start, {"port": port})["status"] == "already-running"
                assert _run(opencode_server.cmd_opencode_server_stop, {})["status"] == "stopped"
                for _ in range(50):
                    if not opencode_server.healthy(port, 0.2):
                        break
                    time.sleep(0.1)
                assert not opencode_server.healthy(port, 0.2)
            finally:
                try:
                    os.kill(pid, 9)
                except OSError:
                    pass


def test_a_server_we_did_not_start_is_never_stopped():
    with tempfile.TemporaryDirectory() as tmp:
        fake = os.path.join(tmp, "opencode")
        with open(fake, "w") as f:
            f.write(FAKE_OPENCODE)
        port = _free_port()
        foreign = subprocess.Popen([sys.executable, fake, "serve", "--port", str(port)])
        try:
            with patch.dict(os.environ, {"XDG_DATA_HOME": os.path.join(tmp, "data")}):
                for _ in range(50):
                    if opencode_server.healthy(port, 0.2):
                        break
                    time.sleep(0.1)
                assert _run(opencode_server.cmd_opencode_server_start, {"port": port})["status"] == "already-running"
                assert _run(opencode_server.cmd_opencode_server_stop, {})["status"] == "not-ours"
                assert foreign.poll() is None, "the user's own server must keep running"
        finally:
            foreign.kill()
            foreign.wait()


def test_missing_binary_and_bad_port():
    # No system folders either: a real /usr/bin/opencode would be started (and make a password in the real wallet).
    with tempfile.TemporaryDirectory() as tmp, patch.dict(os.environ, {"PATH": tmp, "HOME": tmp, "XDG_DATA_HOME": tmp}), \
            patch.object(opencode_server, "CANDIDATES", ()):
        result = _run(opencode_server.cmd_opencode_server_start, {"port": _free_port()})
        assert result["status"] == "error" and "isn't installed" in result["message"]
    try:
        _run(opencode_server.cmd_opencode_server_start, {"port": 80})
        assert False, "privileged port accepted"
    except ValueError:
        pass


def _fake(folder, printed):
    os.makedirs(folder, exist_ok=True)
    path = os.path.join(folder, "opencode")
    with open(path, "w") as f:
        f.write(f"#!/bin/sh\necho '{printed}'\n")
    os.chmod(path, 0o755)
    return path


def test_v1_and_v2_side_by_side_each_is_found(tmp_path, monkeypatch):
    # The owner's setup: v2 from OpenCode's installer first on PATH, v1 from npm after it.
    v2 = _fake(str(tmp_path / "opencode-bin"), "opencode v2.4.3")
    v1 = _fake(str(tmp_path / "npm-global"), "1.19.6")
    monkeypatch.setenv("PATH", os.pathsep.join([os.path.dirname(v2), os.path.dirname(v1), os.path.dirname(v2)]))
    monkeypatch.setattr(opencode_server, "CANDIDATES", ())
    assert opencode_server.find_binaries() == [v2, v1], "each program once, in PATH order"
    assert opencode_server.find_binary() == v2
    assert opencode_server.find_binary(1) == v1
    assert opencode_server.find_binary(2) == v2


def test_start_says_when_the_chosen_version_is_missing_or_the_other_runs(tmp_path, monkeypatch):
    _fake(str(tmp_path / "bin"), "opencode v2.4.3")
    monkeypatch.setenv("PATH", str(tmp_path / "bin"))
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path / "data"))
    monkeypatch.setattr(opencode_server, "CANDIDATES", ())
    monkeypatch.setattr(opencode_server.opencode_probe, "wallet_password", lambda: "")
    monkeypatch.setattr(opencode_server.opencode_probe, "probe", lambda base, password, timeout=2.0: {"kind": "down", "version": ""})
    reply = _run(opencode_server.cmd_opencode_server_start, {"port": 4300, "version": "1"})
    assert reply["status"] == "error" and "OpenCode v1 isn't installed: only v2 was found" in reply["message"], reply
    monkeypatch.setattr(opencode_server.opencode_probe, "probe", lambda base, password, timeout=2.0: {"kind": "v2", "version": "2.4.3"})
    reply = _run(opencode_server.cmd_opencode_server_start, {"port": 4300, "version": "1"})
    assert reply["status"] == "other-version" and reply["running"] == 2, reply
    assert "OpenCode v2 already runs at http://127.0.0.1:4300" in reply["message"] and "127.0.0.1:4301" in reply["message"]
    assert _run(opencode_server.cmd_opencode_server_start, {"port": 4300, "version": "2"})["status"] == "already-running"
    assert _run(opencode_server.cmd_opencode_server_start, {"port": 4300})["status"] == "already-running"
