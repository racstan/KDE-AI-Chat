#!/usr/bin/env python3
"""A fake Agent Client Protocol agent for tests (stdin/stdout JSON-RPC, one object per line).

Sessions live in $FAKE_ACP_STATE (a JSON file) so list/delete/load work across processes. Prompts:
  "permission ..."  asks for permission (session/request_permission), then reports the outcome as text
  "slow ..."        keeps going until session/cancel, then ends with stopReason "cancelled"
  "fs ..."          asks the client to read a file (fs/read_text_file) and reports the error it got
  "crash"           exits at once
  anything else     answers "echo: <text>" in two chunks, with a thought and a tool call first
FAKE_ACP_CAPS=minimal: no list/resume/delete/load. Every message received is appended to $FAKE_ACP_LOG.
"""
import json
import os
import sys
import threading
import time

STATE = os.environ.get("FAKE_ACP_STATE", "")
LOG = os.environ.get("FAKE_ACP_LOG", "")
MINIMAL = os.environ.get("FAKE_ACP_CAPS") == "minimal"
out_lock = threading.Lock()
waiting = {}        # our request id -> [Event, response]
cancelled = threading.Event()
next_id = [100]


def send(obj):
    with out_lock:
        sys.stdout.write(json.dumps(obj) + "\n")
        sys.stdout.flush()


def log(obj):
    if LOG:
        with open(LOG, "a") as f:
            f.write(json.dumps(obj) + "\n")


def load_state():
    try:
        with open(STATE) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def save_state(state):
    if STATE:
        with open(STATE, "w") as f:
            json.dump(state, f)


def update(sid, upd):
    send({"jsonrpc": "2.0", "method": "session/update", "params": {"sessionId": sid, "update": upd}})


def text(sid, kind, value):
    update(sid, {"sessionUpdate": kind, "content": {"type": "text", "text": value}})


def ask(method, params):
    next_id[0] += 1
    rid = next_id[0]
    slot = waiting[rid] = [threading.Event(), None]
    send({"jsonrpc": "2.0", "id": rid, "method": method, "params": params})
    slot[0].wait(30)
    return slot[1] or {}


def prompt(rid, params):
    sid = params["sessionId"]
    words = " ".join(b.get("text", "") for b in params.get("prompt", []) if b.get("type") == "text")
    last = [b.get("text", "") for b in params.get("prompt", []) if b.get("type") == "text"][-1]
    state = load_state()
    state.setdefault(sid, {"cwd": "", "title": "", "history": []})["history"].append({"role": "user", "text": last})
    if last == "crash":
        os._exit(3)
    if last.startswith("permission"):
        update(sid, {"sessionUpdate": "tool_call", "toolCallId": "t1", "title": "Write notes.txt", "kind": "edit", "status": "pending"})
        answer = ask("session/request_permission", {"sessionId": sid, "toolCall": {"toolCallId": "t1", "title": "Write notes.txt", "kind": "edit"},
                                                     "options": [{"optionId": "yes", "name": "Allow", "kind": "allow_once"},
                                                                 {"optionId": "always", "name": "Always allow", "kind": "allow_always"},
                                                                 {"optionId": "no", "name": "Reject", "kind": "reject_once"}]})
        outcome = (answer.get("result") or {}).get("outcome") or {}
        chosen = outcome.get("optionId") if outcome.get("outcome") == "selected" else "cancelled"
        update(sid, {"sessionUpdate": "tool_call_update", "toolCallId": "t1", "status": "completed" if chosen in ("yes", "always") else "failed",
                     "content": [{"type": "content", "content": {"type": "text", "text": "outcome " + str(chosen)}}]})
        reply = "permission: " + str(chosen)
    elif last.startswith("slow"):
        text(sid, "agent_message_chunk", "working")
        cancelled.clear()
        cancelled.wait(30)
        save_state(state)
        send({"jsonrpc": "2.0", "id": rid, "result": {"stopReason": "cancelled"}})
        return
    elif last.startswith("fs"):
        answer = ask("fs/read_text_file", {"sessionId": sid, "path": "/etc/hostname"})
        reply = "fs: " + str((answer.get("error") or {}).get("code"))
    else:
        text(sid, "agent_thought_chunk", "thinking about it")
        update(sid, {"sessionUpdate": "tool_call", "toolCallId": "t0", "title": "Read README", "kind": "read", "status": "in_progress",
                     "rawInput": {"path": "README.md"}})
        update(sid, {"sessionUpdate": "tool_call_update", "toolCallId": "t0", "status": "completed",
                     "content": [{"type": "content", "content": {"type": "text", "text": "readme text"}}]})
        reply = "echo: " + last
        if "instructions" in words.lower():
            reply += " (with instructions)"
    text(sid, "agent_message_chunk", reply[: len(reply) // 2])
    text(sid, "agent_message_chunk", reply[len(reply) // 2:])
    state[sid]["history"].append({"role": "agent", "text": reply})
    state[sid]["title"] = state[sid]["title"] or last[:40]
    save_state(state)
    send({"jsonrpc": "2.0", "id": rid, "result": {"stopReason": "end_turn"}})


def handle(msg):
    log(msg)
    method, rid, params = msg.get("method"), msg.get("id"), msg.get("params") or {}
    if method is None:
        slot = waiting.pop(rid, None)
        if slot:
            slot[1] = msg
            slot[0].set()
        return
    if method == "initialize":
        caps = {"loadSession": not MINIMAL, "promptCapabilities": {"image": True}}
        if not MINIMAL:
            caps["sessionCapabilities"] = {"list": {}, "resume": {}, "delete": {}}
        send({"jsonrpc": "2.0", "id": rid, "result": {"protocolVersion": 1, "agentCapabilities": caps, "authMethods": [],
                                                       "agentInfo": {"name": "fake-acp", "title": "Fake Agent", "version": "0.1"}}})
    elif method == "session/new":
        state = load_state()
        sid = "s%d" % (len(state) + 1)
        state[sid] = {"cwd": params.get("cwd", ""), "title": "", "history": []}
        save_state(state)
        send({"jsonrpc": "2.0", "id": rid, "result": {"sessionId": sid}})
    elif method in ("session/resume", "session/load"):
        state = load_state()
        sid = params.get("sessionId")
        if sid not in state:
            send({"jsonrpc": "2.0", "id": rid, "error": {"code": -32002, "message": "Session not found"}})
            return
        if method == "session/load":
            for item in state[sid]["history"]:
                text(sid, "user_message_chunk" if item["role"] == "user" else "agent_message_chunk", item["text"])
        send({"jsonrpc": "2.0", "id": rid, "result": {}})
    elif method == "session/list":
        state = load_state()
        rows = [{"sessionId": k, "cwd": v["cwd"], "title": v["title"], "updatedAt": "2026-12-02T10:00:00Z"} for k, v in state.items()
                if not params.get("cwd") or v["cwd"] == params["cwd"]]
        send({"jsonrpc": "2.0", "id": rid, "result": {"sessions": rows}})
    elif method == "session/delete":
        state = load_state()
        state.pop(params.get("sessionId"), None)
        save_state(state)
        send({"jsonrpc": "2.0", "id": rid, "result": {}})
    elif method == "session/prompt":
        threading.Thread(target=prompt, args=(rid, params), daemon=True).start()
    elif method == "session/cancel":
        cancelled.set()
    elif rid is not None:
        send({"jsonrpc": "2.0", "id": rid, "error": {"code": -32601, "message": "Method not found"}})


for line in sys.stdin:
    line = line.strip()
    if line:
        handle(json.loads(line))
