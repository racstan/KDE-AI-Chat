"""The ACP bridge: one Agent Client Protocol agent per chat behind token-protected loopback HTTP.

Uses tests/fixtures/fake_acp_agent.py as the agent (command "fake-acp", put on PATH here).
"""
import contextlib
import io
import json
import os
import queue
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
from unittest.mock import patch

import pytest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "org.kde.plasma.kdeaichat", "contents", "ui"))
from kdeaichat import acp_agent, acp_bridge  # noqa: E402

FAKE = os.path.join(ROOT, "tests", "fixtures", "fake_acp_agent.py")


def _run(fn, payload=None):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        fn(payload or {})
    return json.loads(out.getvalue())


class Bridge:
    def __init__(self, port, token):
        self.base = f"http://127.0.0.1:{port}"
        self.token = token

    def post(self, path, body=None, token=None):
        req = urllib.request.Request(self.base + path, data=json.dumps(body or {}).encode(), method="POST",
                                     headers={"Authorization": "Bearer " + (token if token is not None else self.token)})
        try:
            with urllib.request.urlopen(req, timeout=20) as r:
                return r.status, json.loads(r.read())
        except urllib.error.HTTPError as e:
            return e.code, json.loads(e.read())

    def events(self, chat):
        q = queue.Queue()
        req = urllib.request.Request(self.base + f"/chats/{chat}/events", headers={"Authorization": "Bearer " + self.token})
        response = urllib.request.urlopen(req, timeout=30)

        def read():
            try:
                for raw in response:
                    line = raw.decode().strip()
                    if line.startswith("data: "):
                        q.put(json.loads(line[6:]))
            except (OSError, ValueError):
                pass
        threading.Thread(target=read, daemon=True).start()
        assert q.get(timeout=5)["type"] == "bridge_connected"
        return q


def until(q, kind, timeout=15):
    seen = []
    deadline = time.time() + timeout
    while time.time() < deadline:
        event = q.get(timeout=max(0.1, deadline - time.time()))
        seen.append(event)
        if event["type"] == kind:
            return seen
    raise AssertionError(f"no {kind} in {[e['type'] for e in seen]}")


def texts(events, kind="agent_message_chunk"):
    return "".join(e["update"]["content"]["text"] for e in events
                   if e["type"] == "update" and e["update"].get("sessionUpdate") == kind)


@pytest.fixture
def env():
    with tempfile.TemporaryDirectory() as tmp:
        bindir = os.path.join(tmp, "bin")
        os.makedirs(bindir)
        os.symlink(FAKE, os.path.join(bindir, "fake-acp"))
        os.chmod(FAKE, 0o755)
        ws = os.path.join(tmp, "ws")
        os.makedirs(ws)
        values = {"PATH": bindir + os.pathsep + os.environ["PATH"], "XDG_DATA_HOME": os.path.join(tmp, "data"),
                  "FAKE_ACP_STATE": os.path.join(tmp, "state.json"), "FAKE_ACP_LOG": os.path.join(tmp, "agent.log"),
                  "KDEAICHAT_ACP_REQUEST_TIMEOUT": "10"}
        with patch.dict(os.environ, values):
            yield {"tmp": tmp, "ws": ws}


@pytest.fixture
def bridge(env):
    started = _run(acp_bridge.cmd_acp_bridge_start)
    assert started["status"] == "started", started
    b = Bridge(started["port"], started["token"])
    b.ws, b.tmp = env["ws"], env["tmp"]
    try:
        yield b
    finally:
        _run(acp_bridge.cmd_acp_bridge_stop)


def agent_log(b):
    with open(os.path.join(b.tmp, "agent.log")) as f:
        return [json.loads(line) for line in f]


def test_command_is_parsed_without_a_shell(env):
    assert acp_agent.parse_command("fake-acp --acp")[1:] == ["--acp"]
    for bad in ("", "  ", "nope-not-installed acp", "fake-acp 'unclosed", "fake-acp\nrm"):
        with pytest.raises(ValueError):
            acp_agent.parse_command(bad)


def test_check_reports_the_agent_and_what_it_can_do(env):
    result = acp_bridge.check({"command": "fake-acp", "directory": env["ws"]})
    assert result["ok"] and result["name"] == "Fake Agent" and result["canList"] and result["canDelete"]
    assert not acp_bridge.check({"command": "nope-not-installed"})["ok"]


def test_prompt_streams_updates_and_finishes(bridge):
    q = bridge.events("c1")
    status, body = bridge.post("/chats/c1/prompt", {"command": "fake-acp", "directory": bridge.ws, "message": "hello",
                                                    "instructions": "Be brief. instructions"})
    assert status == 202 and body["sessionId"] == "s1"
    seen = until(q, "prompt_done")
    assert seen[0] == {"type": "session", "sessionId": "s1"}
    assert texts(seen) == "echo: hello (with instructions)"
    assert texts(seen, "agent_thought_chunk") == "thinking about it"
    assert [e["update"]["sessionUpdate"] for e in seen if e["type"] == "update"][1:3] == ["tool_call", "tool_call_update"]
    assert seen[-1]["stopReason"] == "end_turn"
    init = agent_log(bridge)[0]
    assert init["method"] == "initialize" and init["params"]["clientCapabilities"]["terminal"] is False
    # The second prompt reuses the agent and the session; instructions only went with the first.
    assert bridge.post("/chats/c1/prompt", {"command": "fake-acp", "directory": bridge.ws, "sessionId": "s1", "message": "again",
                                            "instructions": "instructions"})[0] == 202
    assert texts(until(q, "prompt_done")) == "echo: again"
    assert [m["method"] for m in agent_log(bridge)].count("initialize") == 1


def test_two_prompts_at_once_start_one_agent(bridge):
    results = []
    barrier = threading.Barrier(4)

    def send():
        barrier.wait()
        results.append(bridge.post("/chats/c9/prompt", {"command": "fake-acp", "directory": bridge.ws, "message": "hello"})[0])
    threads = [threading.Thread(target=send) for _ in range(4)]
    for t in threads:
        t.start()
    for t in threads:
        t.join(30)
    assert len(results) == 4 and 202 in results
    assert [m["method"] for m in agent_log(bridge)].count("initialize") == 1


def test_a_known_session_is_resumed_after_a_restart(bridge):
    q = bridge.events("c2")
    bridge.post("/chats/c2/prompt", {"command": "fake-acp", "directory": bridge.ws, "message": "one"})
    until(q, "prompt_done")
    bridge.post("/chats/c2/close")
    time.sleep(0.3)
    bridge.post("/chats/c2/prompt", {"command": "fake-acp", "directory": bridge.ws, "sessionId": "s1", "message": "two"})
    seen = until(q, "prompt_done")
    assert {"type": "session", "sessionId": "s1"} in seen
    assert "session/resume" in [m["method"] for m in agent_log(bridge)]


def test_a_lost_session_starts_a_new_one_and_says_so(bridge):
    q = bridge.events("c3")
    bridge.post("/chats/c3/prompt", {"command": "fake-acp", "directory": bridge.ws, "sessionId": "gone", "message": "hi"})
    seen = until(q, "prompt_done")
    assert {"type": "session_lost", "sessionId": "gone"} in seen and {"type": "session", "sessionId": "s1"} in seen


def test_permission_is_asked_and_answered(bridge):
    q = bridge.events("c4")
    bridge.post("/chats/c4/prompt", {"command": "fake-acp", "directory": bridge.ws, "message": "permission please"})
    ask = until(q, "permission")[-1]
    assert [o["optionId"] for o in ask["options"]] == ["yes", "always", "no"] and ask["toolCall"]["title"] == "Write notes.txt"
    bridge.post("/chats/c4/permission", {"requestId": ask["requestId"], "optionId": "no"})
    assert texts(until(q, "prompt_done")) == "permission: no"


def test_stop_cancels_the_run_and_open_permissions(bridge):
    q = bridge.events("c5")
    bridge.post("/chats/c5/prompt", {"command": "fake-acp", "directory": bridge.ws, "message": "slow job"})
    until(q, "update")
    assert bridge.post("/chats/c5/prompt", {"command": "fake-acp", "directory": bridge.ws, "message": "x"})[0] == 409
    bridge.post("/chats/c5/abort")
    assert until(q, "prompt_done")[-1]["stopReason"] == "cancelled"


def test_file_system_requests_are_refused(bridge):
    q = bridge.events("c6")
    bridge.post("/chats/c6/prompt", {"command": "fake-acp", "directory": bridge.ws, "message": "fs read"})
    assert texts(until(q, "prompt_done")) == "fs: -32601"


def test_an_agent_that_dies_is_reported(bridge):
    q = bridge.events("c7")
    bridge.post("/chats/c7/prompt", {"command": "fake-acp", "directory": bridge.ws, "message": "crash"})
    seen = until(q, "bridge_exit")
    assert seen[-1]["code"] == 3


def test_bad_requests(bridge):
    assert bridge.post("/chats/c8/prompt", {"command": "nope-not-installed", "message": "hi"})[0] == 400
    assert bridge.post("/chats/c8/prompt", {"command": "fake-acp", "message": " "})[0] == 400
    assert bridge.post("/chats/c8/prompt", {"command": "fake-acp", "directory": "/nonexistent/x", "message": "hi"})[0] == 400
    assert bridge.post("/chats/c8/prompt", {"command": "fake-acp", "sessionId": "bad id\n", "message": "hi"})[0] == 400
    assert bridge.post("/chats/c8/abort", token="wrong")[0] == 401
    assert bridge.post("/chats/../x/abort")[0] == 404


def test_session_browser_lists_opens_and_deletes(bridge):
    q = bridge.events("c9")
    bridge.post("/chats/c9/prompt", {"command": "fake-acp", "directory": bridge.ws, "message": "first question"})
    until(q, "prompt_done")
    status, listed = bridge.post("/sessions", {"command": "fake-acp", "directory": bridge.ws})
    assert status == 200 and listed["supported"] and listed["canDelete"] and listed["canOpen"]
    assert [(s["sessionId"], s["title"]) for s in listed["sessions"]] == [("s1", "first question")]
    status, opened = bridge.post("/sessions/open", {"command": "fake-acp", "directory": bridge.ws, "sessionId": "s1"})
    assert status == 200 and [u["sessionUpdate"] for u in opened["updates"]] == ["user_message_chunk", "agent_message_chunk"]
    assert opened["updates"][1]["content"]["text"] == "echo: first question"
    assert bridge.post("/sessions/delete", {"command": "fake-acp", "directory": bridge.ws, "sessionId": "s1"})[0] == 200
    assert bridge.post("/sessions", {"command": "fake-acp", "directory": bridge.ws})[1]["sessions"] == []


def test_agents_without_sessions_support_say_so(bridge):
    # The bridge already runs, so the setting goes with the command.
    status, listed = bridge.post("/sessions", {"command": "env FAKE_ACP_CAPS=minimal fake-acp", "directory": bridge.ws})
    assert status == 200 and listed["supported"] is False and listed["sessions"] == []


def test_a_bad_content_length_is_refused(bridge):
    import http.client
    for value in ("-5", "abc"):
        conn = http.client.HTTPConnection("127.0.0.1", int(bridge.base.rsplit(":", 1)[1]), timeout=10)
        conn.putrequest("POST", "/chats/c1/prompt")
        conn.putheader("Authorization", "Bearer " + bridge.token)
        conn.putheader("Content-Length", value)
        conn.endheaders()
        assert conn.getresponse().status == 413, value
        conn.close()
