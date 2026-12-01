"""scripts/dev-agui-mock.py: the fake AG-UI agent the widget is tried against."""
import importlib.util
import json
import os
import threading
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer

import pytest

SCRIPT = os.path.join(os.path.dirname(__file__), "..", "scripts", "dev-agui-mock.py")


@pytest.fixture(scope="module")
def server():
    spec = importlib.util.spec_from_file_location("agui_mock", SCRIPT)
    mock = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mock)
    mock.OPTIONS.update({"key": "sekret", "delay": 0})
    httpd = ThreadingHTTPServer(("127.0.0.1", 0), mock.Handler)
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    yield "http://127.0.0.1:%d/agent" % httpd.server_address[1]
    httpd.shutdown()


def post(url, text=None, extra=None, key="sekret"):
    body = {"threadId": "t", "runId": "r9", "messages": [{"id": "1", "role": "user", "content": text or "hi"}],
            "tools": [], "context": [], "forwardedProps": {}}
    body.update(extra or {})
    headers = {"Content-Type": "application/json", "Accept": "text/event-stream"}
    if key:
        headers["Authorization"] = "Bearer " + key
    request = urllib.request.Request(url, json.dumps(body).encode(), headers)
    with urllib.request.urlopen(request, timeout=10) as response:
        raw = response.read().decode()
        return response.headers["Content-Type"], [json.loads(line[6:]) for line in raw.split("\n\n") if line.startswith("data: ")]


def types(events):
    return [e["type"] for e in events]


def test_plain_reply_streams_and_echoes_the_run_ids(server):
    content_type, events = post(server)
    assert content_type == "text/event-stream"
    assert events[0] == {"type": "RUN_STARTED"} or events[0]["type"] == "RUN_STARTED"
    assert events[-1]["type"] == "RUN_FINISHED"
    assert "".join(e.get("delta", "") for e in events).startswith("Hello from the mock")


def test_scenarios_follow_the_words_in_the_message(server):
    assert "TOOL_CALL_RESULT" in types(post(server, "what is the weather")[1])
    interrupt = post(server, "please delete it")[1]
    assert interrupt[-1]["outcome"]["interrupts"][0]["id"] == "i1"
    assert post(server, "langgraph please")[1][1]["name"] == "on_interrupt"
    assert types(post(server, "make an error")[1])[-1] == "RUN_ERROR"
    assert "RUN_FINISHED" not in types(post(server, "cut it")[1])


def test_resume_gets_the_resumed_run_and_the_thread_ids_match(server):
    events = post(server, "delete", {"resume": [{"interruptId": "i1", "status": "resolved", "payload": {"approved": False}}]})[1]
    assert events[0]["runId"] == "r9" and events[0]["threadId"] == "t"
    assert events[-1]["type"] == "RUN_FINISHED"
    assert "denied" in json.dumps(events)
    via_langgraph = post(server, "x", {"forwardedProps": {"command": {"resume": "Paris"}}})[1]
    assert "TOOL_CALL_RESULT" in types(via_langgraph)


def test_key_is_checked_and_html_is_not_agui(server):
    with pytest.raises(urllib.error.HTTPError) as error:
        post(server, key="")
    assert error.value.code == 401
    assert post(server, "html")[0] == "text/html"
