"""OpenCode 1.x vs 2.x on the Python side: the probe, Check setup, starting a server, scheduled runs.

The servers are scripts/dev-opencode-mock.py (MOCK_OPENCODE_VERSION=2 serves the /api routes and answers
the old paths with the web UI's HTML) and a plain web server; no real OpenCode is involved.
"""
import datetime as dt
import io
import contextlib
import json
import os
import socket
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from unittest.mock import patch

import pytest

from kdeaichat import diag_agents, opencode_probe, opencode_server, schedule_exec, schedule_wallet

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MOCK = os.path.join(ROOT, "scripts", "dev-opencode-mock.py")
NOW = dt.datetime(2026, 10, 27, 9, 0)
SCHEDULE = {"id": "agent-1", "name": "Morning check", "chatId": "s-1", "message": "Check the build", "notify": True}


def _free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def _wait_listening(port):
    for _ in range(100):
        with socket.socket() as s:
            s.settimeout(0.2)
            if s.connect_ex(("127.0.0.1", port)) == 0:
                return
        time.sleep(0.1)
    raise AssertionError("mock did not start")


@pytest.fixture
def mock(tmp_path):
    started = []

    def start(version="1", password=""):
        port = _free_port()
        log = tmp_path / f"mock-{port}.log"
        process = subprocess.Popen([sys.executable, MOCK, str(port)], stdout=open(log, "w"),
                                   env=dict(os.environ, MOCK_OPENCODE_VERSION=version, MOCK_OPENCODE_PASSWORD=password))
        started.append(process)
        _wait_listening(port)

        class Mock:
            url = f"http://127.0.0.1:{port}"

            def __init__(self):
                self.port = port

            def requests(self):
                return [json.loads(line) for line in open(log) if line.startswith("{")]
        return Mock()
    yield start
    for process in started:
        process.terminate()


@pytest.fixture
def web_page():
    """A server that answers every path with HTTP 200 and the web UI's HTML."""
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            body = b"<!doctype html><html></html>"
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    yield f"http://127.0.0.1:{server.server_address[1]}"
    server.shutdown()


@pytest.fixture(autouse=True)
def no_wallet(monkeypatch):
    """No KWallet unless a test says so."""
    monkeypatch.setattr(opencode_probe, "wallet_password", lambda: "")


def test_probe_tells_the_versions_apart(mock, web_page):
    assert opencode_probe.probe(mock("1").url)["kind"] == "v1"
    v2 = opencode_probe.probe(mock("2").url)
    assert v2 == {"kind": "v2", "version": "2.0.0-mock", "status": 200}
    assert opencode_probe.probe(web_page)["kind"] == "not-api"      # HTTP 200 + HTML is not healthy
    assert opencode_probe.probe(f"http://127.0.0.1:{_free_port()}")["kind"] == "down"


def test_probe_with_a_password(mock):
    server = mock("2", password="s3cret")
    assert opencode_probe.probe(server.url)["kind"] == "v2-auth"
    assert opencode_probe.probe(server.url, "wrong")["kind"] == "v2-denied"
    assert opencode_probe.probe(server.url, "s3cret")["kind"] == "v2"
    assert opencode_probe.is_up("v2-auth") and not opencode_probe.is_up("not-api")


def test_html_health_is_not_a_running_server(mock, web_page):
    port = int(web_page.rsplit(":", 1)[1])
    assert not opencode_server.healthy(port)
    assert opencode_server.healthy(mock("2").port) and opencode_server.healthy(mock("1").port)


def test_check_setup_names_the_version_and_what_to_do(mock, web_page, monkeypatch):
    rows = diag_agents.check_opencode(mock("1").url + "/v1")
    assert [(r["status"], r["code"]) for r in rows] == [("ok", "opencode-running")]
    rows = diag_agents.check_opencode(mock("2").url)
    assert [(r["status"], r["code"]) for r in rows] == [("ok", "opencode-running-2")] and rows[0]["args"][1] == "2.0.0-mock"
    locked = mock("2", password="pw")
    assert [r["code"] for r in diag_agents.check_opencode(locked.url)] == ["opencode-v2-auth"]
    assert [r["code"] for r in diag_agents.check_opencode(locked.url, password="bad")] == ["opencode-v2-denied"]
    assert [r["code"] for r in diag_agents.check_opencode(locked.url, password="pw")] == ["opencode-running-2"]
    monkeypatch.setattr(diag_agents.opencode_server, "find_binary", lambda: None)
    assert "opencode-not-api" in [r["code"] for r in diag_agents.check_opencode(web_page)]


def _run(fn, payload):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        fn(payload)
    return json.loads(out.getvalue())


@pytest.fixture
def opencode2(tmp_path, monkeypatch):
    """An `opencode` 2.4 on PATH (the mock server behind it) and an empty data folder."""
    bindir = tmp_path / "bin"
    bindir.mkdir()
    fake = bindir / "opencode"
    fake.write_text(f"""#!{sys.executable}
import os, runpy, sys
if "--version" in sys.argv:
    print("opencode v2.4.3")   # how 2.4 and later say it
    sys.exit(0)
port = sys.argv[sys.argv.index("--port") + 1]
# OpenCode 2.0 reads only OPENCODE_SERVER_PASSWORD.
os.environ.update(MOCK_OPENCODE_VERSION="2", MOCK_OPENCODE_PASSWORD=os.environ.get("OPENCODE_SERVER_PASSWORD", ""))
sys.argv = [{MOCK!r}, port]    # in this process: the widget knows its server by its command line
runpy.run_path({MOCK!r}, run_name="__main__")
""")
    fake.chmod(0o755)
    monkeypatch.setenv("PATH", str(bindir) + os.pathsep + os.environ["PATH"])
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path / "data"))


def test_start_a_2x_server_hands_it_a_password_through_the_environment_only(opencode2, tmp_path, monkeypatch):
    stored = {}
    monkeypatch.setattr(schedule_wallet, "write_key", lambda entry, value, folder=None: stored.update({entry: value}) or True)
    monkeypatch.setattr(opencode_probe, "wallet_password", lambda: stored.get(opencode_probe.WALLET_ENTRY, ""))
    port = _free_port()
    started = _run(opencode_server.cmd_opencode_server_start, {"port": port, "directory": str(tmp_path)})
    try:
        assert started["status"] == "started" and started["api"] == "v2" and started["password"] is True, started
        assert "serverPassword" not in started, "KWallet has it"
        password = stored["opencode-server"]
        assert len(password) >= 20
        state = open(opencode_server._state_path()).read()
        assert password not in state                                           # not on the recorded command line
        assert opencode_probe.probe(f"http://127.0.0.1:{port}")["kind"] == "v2-auth"   # the server wants it
        assert opencode_probe.probe(f"http://127.0.0.1:{port}", password)["kind"] == "v2"
        assert _run(opencode_server.cmd_opencode_server_start, {"port": port})["status"] == "already-running"
    finally:
        try:
            os.kill(started["pid"], 9)
        except (OSError, KeyError):
            pass


@pytest.mark.parametrize("wallet", ["off", "refuses"])
def test_without_kwallet_the_password_stays_with_our_server(opencode2, tmp_path, monkeypatch, wallet):
    def write_key(entry, value, folder=None):
        if wallet == "off":
            raise schedule_wallet.WalletUnavailable("wallet unavailable")
        return False
    monkeypatch.setattr(schedule_wallet, "write_key", write_key)
    port = _free_port()
    url = f"http://127.0.0.1:{port}"
    os.makedirs(os.path.dirname(opencode_server._state_path()))
    with open(opencode_server._state_path(), "w") as f:      # an older record anyone could read
        f.write("{}")
    os.chmod(opencode_server._state_path(), 0o644)
    started = _run(opencode_server.cmd_opencode_server_start, {"port": port, "directory": str(tmp_path)})
    assert started["status"] == "started" and started["password"] is False, started
    password = started["serverPassword"]
    try:
        assert len(password) >= 20 and opencode_probe.probe(url)["kind"] == "v2-auth"
        assert opencode_probe.probe(url, password)["kind"] == "v2"
        assert os.stat(opencode_server._state_path()).st_mode & 0o777 == 0o600
        assert not any(password in part for part in json.load(open(opencode_server._state_path()))["argv"])
        # After Plasma was restarted the widget asks again; schedules and Check setup look it up themselves.
        again = _run(opencode_server.cmd_opencode_server_start, {"port": port})
        assert again["status"] == "already-running" and again["api"] == "v2" and again["serverPassword"] == password
        assert opencode_server.server_password(url + "/v1") == password
        assert diag_agents.check_opencode(url)[0]["code"].startswith("opencode-running-2")
        # Never for another server.
        for other in (f"http://127.0.0.1:{port + 1}", f"http://192.168.1.5:{port}", f"http://example.com:{port}", "http://127.0.0.1:bad"):
            assert opencode_server.server_password(other) == ""
        assert _run(opencode_server.cmd_opencode_server_stop, {})["status"] == "stopped"
        assert not os.path.exists(opencode_server._state_path())
        assert opencode_server.server_password(url) == ""
    finally:
        try:
            os.kill(started["pid"], 9)
        except (OSError, KeyError):
            pass


def test_our_server_with_a_lost_password_is_replaced(opencode2, tmp_path, monkeypatch):
    """Up to 1.5.3, a server started without KWallet ran with a password nobody knew, also after an update."""
    def write_key(entry, value, folder=None):
        raise schedule_wallet.WalletUnavailable("wallet unavailable")
    monkeypatch.setattr(schedule_wallet, "write_key", write_key)
    port = _free_port()
    first = _run(opencode_server.cmd_opencode_server_start, {"port": port, "directory": str(tmp_path)})
    path = opencode_server._state_path()
    state = json.load(open(path))
    pids = [first["pid"]]
    try:
        del state["password"]
        json.dump(state, open(path, "w"))
        second = _run(opencode_server.cmd_opencode_server_start, {"port": port, "directory": str(tmp_path)})
        pids.append(second.get("pid"))
        assert second["status"] == "started" and second["pid"] != first["pid"], second
        assert opencode_probe.probe(f"http://127.0.0.1:{port}", second["serverPassword"])["kind"] == "v2"
        # Someone's own server is never stopped, whatever its password.
        json.dump({"pid": os.getpid(), "port": port, "argv": ["opencode", "serve"]}, open(path, "w"))
        third = _run(opencode_server.cmd_opencode_server_start, {"port": port})
        assert third["status"] == "already-running" and third["ours"] is False
        assert opencode_probe.probe(f"http://127.0.0.1:{port}", second["serverPassword"])["kind"] == "v2"
    finally:
        for pid in filter(None, pids):
            try:
                os.kill(pid, 9)
            except OSError:
                pass


def test_start_refuses_a_port_with_a_web_page(web_page, tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path / "data"))
    result = _run(opencode_server.cmd_opencode_server_start, {"port": int(web_page.rsplit(":", 1)[1])})
    assert result["status"] == "error" and "web page" in result["message"]


def test_scheduled_run_against_a_2x_server(chat_env, mock, tmp_path):
    server = mock("2", password="pw")
    chat_env.wallet("open", {"KDEAIChat": {"opencode-server": "pw"}})
    with patch.object(opencode_probe, "wallet_password", lambda: "pw"):
        chat_env.config(useOpenCode=False, openCodeUrl=server.url + "/v1", openCodeProvider="mockprov", openCodeModel="mock-model",
                        openCodeAgent="build", systemPrompt="Sys.")
        chat_env.add_chat("s-1", [], source="opencode", openCodeWorkspaceCwd=str(tmp_path))
        assert schedule_exec.run_prompt(dict(SCHEDULE), None, NOW) == "ok"
    calls = server.requests()
    create = next(c for c in calls if c["method"] == "POST" and c["path"] == "/api/session")
    assert create["body"]["agent"] == "build" and create["body"]["model"] == {"id": "mock-model", "providerID": "mockprov"}
    assert create["body"]["location"] == {"directory": str(tmp_path)}
    prompt = next(c for c in calls if c["path"].endswith("/prompt"))
    assert prompt["body"]["text"].endswith("Check the build") and "Sys." in prompt["body"]["text"]
    assert not any(c["path"] in ("/session", "/global/health") and c["method"] == "POST" for c in calls)
    assert any(c["path"] == "/api/session/ses_mock/permission/per_mock/reply" and c["body"] == {"decision": "reject"} for c in calls)
    reply = chat_env.messages("s-1")[-1]
    assert reply["content"].startswith("Created hello.txt.") and "no one was there to allow it" in reply["content"]
    assert reply["reasoning"] == "I'll write the file." and reply["tokens"] == {"input": 1200, "output": 9}
    assert chat_env.inbox_entry(chat_env.inbox()[0])["sessionUpdates"] == {"openCodeSessionId": "ses_mock"}


def test_scheduled_run_says_what_is_wrong_with_the_server(chat_env, mock, web_page):
    chat_env.add_chat("s-1", [], source="opencode")
    chat_env.config(openCodeUrl=mock("2", password="pw").url)
    assert "needs its password" in schedule_exec.run_prompt(dict(SCHEDULE), None, NOW)
    chat_env.config(openCodeUrl=web_page)
    assert "web page, not OpenCode's API" in schedule_exec.run_prompt(dict(SCHEDULE), None, NOW)


def test_binary_major_reads_every_version_format(tmp_path):
    for printed, major in (("2.0.28", 2), ("v1.14.0", 1), ("opencode v2.4.3", 2), ("opencode 3.0.0-beta", 3), ("", 0), ("unknown", 0)):
        fake = tmp_path / "opencode"
        fake.write_text(f"#!/bin/sh\necho '{printed}'\n")
        fake.chmod(0o755)
        assert opencode_probe.binary_major(str(fake)) == major, printed


def test_server_env_sets_both_password_names():
    env = opencode_probe.server_env("pw")
    assert env["OPENCODE_SERVER_PASSWORD"] == "pw" and env["OPENCODE_PASSWORD"] == "pw"
    assert opencode_probe.server_env("") is None
