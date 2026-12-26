"""A direct-mode background task: the model works in a loop of requests and tool calls (docs/plan/09-topics.md, 2).

Each round is one non-streaming request to the chat's provider (schedule_direct.post) with the tools of the tool
bridge (the same MCP servers and web tools the widget offers) plus ``task_note``. A tool the user already chose
"Always allow" for (Settings -> Tools) and ``task_note`` run at once; any other call pauses the task: the runner
writes a request (task_approval.py), the task shows as "needs you" and the loop goes on only with the user's
answer. Nobody is asked anything by the model: there is no ask_user tool. Nothing is ever approved by itself.

The loop ends with the model's answer ("done") or, as "stopped", at a limit (model calls, minutes, output
characters), a stop by the user, or an approval nobody answered. Minutes spent waiting for an approval do not
count against the time limit. Provider and bridge are passed in, so tests need neither network nor processes.
"""
import json
import time
import urllib.request
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

from kdeaichat import schedule_direct, schedule_notify, task_approval, task_store
from kdeaichat.schedule_direct import RunError

NOTE_TOOL = "task_note"
NOTE_DESCRIPTION = ("Save a short note in this task's notes file. The notes are shown to you again if the task is run again, "
                    "so write down findings, decisions and what is left to do.")
TASK_PROMPT = ("You are working on a background task for the user. Nobody is watching and nobody can answer questions, so "
               "work on your own and make sensible choices. Use the task_note tool to keep notes on your progress. When you "
               "are done, reply with a short final answer that summarises the result.")
MAX_TOOL_OUTPUT = 30000
REQUEST_TIMEOUT = 300.0


def clean_schema(schema: Any) -> Dict[str, Any]:
    """DirectTools.cleanSchema: always an object schema with an object ``properties``."""
    if not isinstance(schema, dict) or schema.get("type") != "object":
        return {"type": "object", "properties": {}}
    out = dict(schema)
    if not isinstance(out.get("properties"), dict):
        out["properties"] = {}
    return out


def tool_definitions(kind: str, tools: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
    """The provider's tool list (DirectTools.toolDefinitions): ``task_note`` first, then the bridge's tools."""
    listed = [{"name": NOTE_TOOL, "description": NOTE_DESCRIPTION,
               "inputSchema": {"type": "object", "properties": {"text": {"type": "string", "description": "The note."}},
                               "required": ["text"]}}]
    seen = {NOTE_TOOL}
    for tool in tools:
        name = str(tool.get("name") or "")
        if name and name not in seen:
            seen.add(name)
            listed.append({"name": name, "description": str(tool.get("description") or "")[:1000],
                           "inputSchema": clean_schema(tool.get("inputSchema"))})
    if kind == "anthropic":
        return [{"name": t["name"], "description": t["description"], "input_schema": t["inputSchema"]} for t in listed]
    return [{"type": "function", "function": {"name": t["name"], "description": t["description"], "parameters": t["inputSchema"]}}
            for t in listed]


def _args(raw: Any) -> Dict[str, Any]:
    if isinstance(raw, dict):
        return raw
    try:
        value = json.loads(str(raw or "") or "{}")
    except ValueError:
        return {}
    return value if isinstance(value, dict) else {}


def parse_turn(kind: str, obj: Dict[str, Any]) -> Dict[str, Any]:
    """{text, calls: [{id, name, args}], assistant}: the answer text, the tool calls and the message to keep in the history."""
    text = schedule_direct.parse_response(kind, obj)["content"]
    calls: List[Dict[str, Any]] = []
    if kind == "anthropic":
        blocks = [b for b in obj.get("content") or [] if isinstance(b, dict)]
        for b in blocks:
            if b.get("type") == "tool_use" and b.get("name"):
                calls.append({"id": str(b.get("id") or ""), "name": str(b["name"]), "args": _args(b.get("input"))})
        return {"text": text, "calls": calls, "assistant": {"role": "assistant", "content": blocks}}
    message = ((obj.get("choices") or [{}])[0] or {}).get("message") or {}
    raw_calls = [c for c in message.get("tool_calls") or [] if isinstance(c, dict) and isinstance(c.get("function"), dict)]
    for i, c in enumerate(raw_calls):
        calls.append({"id": str(c.get("id") or "call_%d" % i), "name": str(c["function"].get("name") or ""),
                      "args": _args(c["function"].get("arguments"))})
    assistant: Dict[str, Any] = {"role": "assistant", "content": message.get("content") or ""}
    if calls:
        assistant["tool_calls"] = [{"id": c["id"], "type": "function", "function": {"name": c["name"], "arguments": json.dumps(c["args"])}}
                                   for c in calls]
    return {"text": text, "calls": calls, "assistant": assistant}


def result_messages(kind: str, results: List[Tuple[Dict[str, Any], str, bool]]) -> List[Dict[str, Any]]:
    """The tool results as history messages; ``results`` is [(call, output, is_error)]."""
    if kind == "anthropic":
        return [{"role": "user", "content": [{"type": "tool_result", "tool_use_id": c["id"], "content": out, "is_error": err}
                                              for c, out, err in results]}]
    return [{"role": "tool", "tool_call_id": c["id"], "content": out} for c, out, err in results]


# ---- the tool bridge ----

def bridge_config(config: Dict[str, Any]) -> Dict[str, Any]:
    """The body for the bridge's /tools, from the widget's settings (ToolBridge._requestBody)."""
    servers: Dict[str, Any] = {}
    text = str(config.get("toolServers") or "").strip()
    if text:
        try:
            value = json.loads(text)
            servers = value if isinstance(value, dict) else {}
        except ValueError:
            servers = {}
    search = str(config.get("webSearchProvider") or "none") or "none"
    return {"servers": servers, "web": {"search": search, "searxngUrl": str(config.get("searxngUrl") or "").strip(),
                                        "fetch": config.get("webFetchEnabled") is True}}


class Bridge:
    """The running tool bridge over loopback: ``tools`` (after ``load``) and ``call``."""

    def __init__(self, config: Dict[str, Any]):
        self.config = bridge_config(config)
        self.tools: List[Dict[str, Any]] = []
        self.base = ""
        self.token = ""
        self._opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))

    def _post(self, path: str, body: Dict[str, Any], timeout: float) -> Dict[str, Any]:
        request = urllib.request.Request(self.base + path, data=json.dumps(body).encode("utf-8"), method="POST",
                                         headers={"Authorization": "Bearer " + self.token, "Content-Type": "application/json"})
        try:
            with self._opener.open(request, timeout=timeout) as response:
                data = json.loads(response.read(8 * 1024 * 1024).decode("utf-8"))
        except (OSError, ValueError) as e:
            raise RunError("The tool bridge did not answer: %s" % e) from None
        return data if isinstance(data, dict) else {}

    def load(self) -> None:
        from kdeaichat import tool_bridge
        found = tool_bridge.ensure_bridge()
        if found.get("status") not in ("running", "started"):
            raise RunError(str(found.get("message") or "The tool bridge couldn't be started."))
        self.base, self.token = "http://127.0.0.1:%d" % int(found["port"]), str(found["token"])
        self.tools = [t for t in self._post("/tools", self.config, 60).get("tools", []) if isinstance(t, dict)]

    def call(self, name: str, args: Dict[str, Any]) -> Tuple[str, bool]:
        data = self._post("/call", {"name": name, "arguments": args}, 150)
        return str(data.get("output") or ""), data.get("isError") is True


# ---- the loop ----

def _cap(text: str) -> str:
    return text if len(text) <= MAX_TOOL_OUTPUT else text[:MAX_TOOL_OUTPUT] + "\n[output shortened]"


def system_text(base: str, notes: Dict[str, Any]) -> str:
    parts = [base.strip(), TASK_PROMPT]
    if notes.get("text"):
        parts.append("Task notes so far%s:\n%s" % (" (only the newest part; older notes were left out)" if notes.get("cut") else "",
                                                    notes["text"]))
    return "\n\n".join(p for p in parts if p)


def run(task: Dict[str, Any], *, cfg: Dict[str, Any], key: str, model: str, system: str, max_tokens: int,
        bridge: Any, always_allowed: List[str], limits: Dict[str, Any], denied: Sequence[str] = (), post: Callable[..., Dict[str, Any]] = schedule_direct.post,
        clock: Callable[[], float] = time.time, sleep: Callable[[float], None] = time.sleep,
        is_stopped: Optional[Callable[[], bool]] = None, widget_running: Callable[[], bool] = schedule_notify.plasma_running) -> Dict[str, Any]:
    """Runs the loop; returns {"status": "done" | "stopped" | "failed", "text", "reason"} and keeps the task's counters."""
    tid = task["id"]
    kind = cfg["type"]
    cfg = dict(cfg, sessionId=tid)
    tools = tool_definitions(kind, bridge.tools)
    messages: List[Dict[str, Any]] = [{"role": "user", "content": task["request"]}]
    deadline = clock() + limits["maxMinutes"] * 60
    calls = out_chars = 0

    def stopped() -> bool:
        if is_stopped is not None:
            return is_stopped()
        current = task_store.get(tid)
        return current is None or current.get("state") not in ("running", "needs_you")

    def finish(status: str, text: str = "", reason: str = "") -> Dict[str, Any]:
        return {"status": status, "text": text, "reason": reason}

    def ask(call: Dict[str, Any]) -> Tuple[str, str]:
        """(answer, ...) for a tool that is not always allowed: "allow", "deny", "timeout" or "stopped"."""
        summary = json.dumps(call["args"], ensure_ascii=False)
        rid = task_approval.request(tid, call["name"], summary)
        task_store.update(tid, {"state": "needs_you", "statusText": "Waiting for your OK: " + call["name"]}, only_if_state=("running",))
        task_store.log(tid, "needs_you", tool=call["name"])
        if not widget_running():
            schedule_notify.send("A task needs your OK", "%s wants to use the tool %s." % (task["title"], call["name"]), error=False)
        answer = task_approval.wait(tid, rid, limits["approvalMinutes"] * 60, stopped=stopped, sleep=sleep, clock=clock)
        if answer in ("allow", "deny"):
            task_store.update(tid, {"state": "running", "statusText": ""}, only_if_state=("needs_you",))
        return answer, rid

    while calls < limits["maxCalls"]:
        if stopped():
            return finish("stopped", reason="Stopped by you.")
        remaining = deadline - clock()
        if remaining <= 0:
            return finish("stopped", reason="Stopped: the time limit of %d minutes was reached." % limits["maxMinutes"])
        obj = post(cfg, key, model, system, messages, max_tokens, min(REQUEST_TIMEOUT, remaining), None, tools)
        obj.pop("_insecure_key_url", None)
        turn = parse_turn(kind, obj)
        calls += 1
        out_chars += len(turn["text"])
        task_store.update(tid, {"calls": calls, "outputChars": out_chars, "lastActivity": (turn["text"] or "Working")[:200]})
        task_store.log(tid, "model", n=calls, text=turn["text"][:2000], tools=[c["name"] for c in turn["calls"]])
        if not turn["calls"]:
            return finish("done", turn["text"] + (schedule_direct.CUT_OFF_NOTE if schedule_direct.cut_off(obj) else ""))
        if out_chars > limits["maxOutputChars"]:
            return finish("stopped", turn["text"], "Stopped: the task wrote more than its output limit.")
        messages.append(turn["assistant"])
        results: List[Tuple[Dict[str, Any], str, bool]] = []
        for call in turn["calls"]:
            name = call["name"]
            if name == NOTE_TOOL:
                try:
                    task_store.append_note(tid, str(call["args"].get("text", "")))
                    results.append((call, "Noted.", False))
                except ValueError as e:
                    results.append((call, str(e), True))
                continue
            if name not in {t["name"] for t in bridge.tools}:
                results.append((call, "Unknown tool: " + name[:100], True))
                continue
            if name in denied:
                task_store.log(tid, "denied", tool=name)
                results.append((call, "This tool is turned off in Settings › Tools › Tool permissions. Continue without it.", True))
                continue
            if name not in always_allowed:
                waited_from = clock()
                answer, _ = ask(call)
                deadline += clock() - waited_from      # time spent waiting for the user does not count
                if answer == "stopped":
                    return finish("stopped", reason="Stopped by you.")
                if answer == "timeout":
                    return finish("stopped", reason="Stopped: nobody answered the request to use %s." % name)
                if answer == "deny":
                    task_store.log(tid, "denied", tool=name)
                    results.append((call, "The user declined this tool call. Do not try it again; continue without it.", True))
                    continue
            task_store.log(tid, "tool", name=name)
            task_store.update(tid, {"lastActivity": "Using " + name})
            try:
                output, is_error = bridge.call(name, call["args"])
            except RunError as e:
                output, is_error = str(e), True
            results.append((call, _cap(output), is_error))
        messages += result_messages(kind, results)
    return finish("stopped", reason="Stopped: the task reached its limit of %d model calls." % limits["maxCalls"])
