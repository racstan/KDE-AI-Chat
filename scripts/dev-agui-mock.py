#!/usr/bin/env python3
"""A fake AG-UI agent for testing the widget's AG-UI mode (docs/plan/10-ag-ui.md).

POST /agent (any path works) takes a RunAgentInput and answers with an SSE stream
replayed from tests/fixtures/agui-*.jsonl. The words in the last user message
pick the run:

  (anything else)  a short streamed text reply
  weather, tool    reasoning, text, a tool call and its result (agui-text-tool)
  delete, approve  ends with an approval request (agui-interrupt); the next run,
                   which carries `resume` (or LangGraph's command), is agui-interrupt-resume
  langgraph        ends with a LangGraph-style CUSTOM on_interrupt (agui-langgraph-interrupt)
  error            RUN_ERROR (agui-error)
  cut              the stream ends without RUN_FINISHED
  slow             one text delta every 2 seconds (to try the stop button)
  html             answers 200 text/html (not AG-UI)

With --key, a request without `Authorization: Bearer <key>` gets 401 (the key is
never logged). `GET /health` answers 200 for scripts. Standard library only.

  python3 scripts/dev-agui-mock.py --port 8000 [--key secret] [--delay 0.05]
"""
import argparse
import json
import os
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
FIXTURES = os.path.join(ROOT, "tests", "fixtures")
OPTIONS = {"key": "", "delay": 0.05}


def fixture(name):
    with open(os.path.join(FIXTURES, "agui-" + name + ".jsonl"), encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def last_user_text(body):
    for message in reversed(body.get("messages") or []):
        if message.get("role") != "user":
            continue
        content = message.get("content")
        if isinstance(content, list):
            content = " ".join(str(p.get("text", "")) for p in content if isinstance(p, dict))
        return str(content or "").lower()
    return ""


def plain_reply(text):
    out = [{"type": "RUN_STARTED"}, {"type": "TEXT_MESSAGE_START", "messageId": "m1", "role": "assistant"}]
    for word in text.split(" "):
        out.append({"type": "TEXT_MESSAGE_CONTENT", "messageId": "m1", "delta": word + " "})
    return out + [{"type": "TEXT_MESSAGE_END", "messageId": "m1"}, {"type": "RUN_FINISHED"}]


def pick(body):
    forwarded = body.get("forwardedProps") or {}
    if body.get("resume") or (forwarded.get("command") or {}).get("resume") is not None:
        return fixture("interrupt-resume"), 200
    text = last_user_text(body)
    if "reply with ok" in text:
        return plain_reply("OK"), 200
    for words, name in ((("weather", "tool"), "text-tool"), (("delete", "approve"), "interrupt"),
                        (("langgraph",), "langgraph-interrupt"), (("error",), "error")):
        if any(w in text for w in words):
            return fixture(name), 200
    if "cut" in text:
        return fixture("text-tool")[:9], 200
    if "slow" in text:
        return plain_reply(" ".join("word%d" % i for i in range(30))), 200
    return plain_reply("Hello from the mock AG-UI agent. Ask about the weather, or to delete a file."), 200


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):   # never log headers or bodies
        pass

    def _send(self, status, body=b"", content_type="text/plain"):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        self._send(200 if self.path == "/health" else 404, b"ok")

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length) if length else b"{}"
        if OPTIONS["key"] and self.headers.get("Authorization") != "Bearer " + OPTIONS["key"]:
            self._send(401, b'{"error":"unauthorized"}', "application/json")
            return
        try:
            body = json.loads(raw)
        except ValueError:
            self._send(400, b'{"error":"bad json"}', "application/json")
            return
        if "html" in last_user_text(body):
            self._send(200, b"<html>not an agent</html>", "text/html")
            return
        events, _ = pick(body)
        slow = "slow" in last_user_text(body)
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-cache")
        self.send_header("Connection", "close")
        self.end_headers()
        self.close_connection = True
        for event in events:
            event = dict(event)
            if "threadId" in event:
                event["threadId"] = body.get("threadId", event["threadId"])
            if "runId" in event:
                event["runId"] = body.get("runId", event["runId"])
            try:
                self.wfile.write(("data: " + json.dumps(event) + "\n\n").encode("utf-8"))
                self.wfile.flush()
            except (BrokenPipeError, ConnectionResetError):
                return   # the client closed the connection (stop button)
            time.sleep(2 if slow and event.get("type") == "TEXT_MESSAGE_CONTENT" else OPTIONS["delay"])


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=8000)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--key", default=os.environ.get("KDEAICHAT_AGUI_MOCK_KEY", ""))
    parser.add_argument("--delay", type=float, default=0.05)
    args = parser.parse_args()
    OPTIONS["key"] = args.key
    OPTIONS["delay"] = args.delay
    server = ThreadingHTTPServer((args.host, args.port), Handler)
    print("AG-UI mock on http://%s:%d/agent" % (args.host, args.port), flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
