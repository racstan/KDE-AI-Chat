"""A scheduled OpenCode run against an OpenCode 2.x server (the ``/api`` routes).

Used by schedule_opencode.run when the probe finds a 2.x server. Route and
field names follow docs/plan/08-opencode-v2.md. The prompt returns once it is
queued, so the end of the run is read from the event stream (with polling of
``/api/session/active`` as a fallback); the reply is then read from the
session's messages. Nobody can answer a permission request or a question (a
"form"): each one for this session is refused (a question is answered with "nobody is here") and the reply says so. Auth is HTTP Basic (see opencode_probe).
"""
import json
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from typing import Any, Callable, Dict, List, Optional

from kdeaichat import opencode_probe
from kdeaichat.schedule_direct import RunError

NOBODY = "Nobody is here to answer. Go on without an answer, using your best judgement."
END_EVENTS = ("session.execution.succeeded", "session.execution.failed", "session.execution.interrupted", "session.idle")


def _url(base: str, path: str, directory: str) -> str:
    extra = ("&" if "?" in path else "?") + "location[directory]=" + urllib.parse.quote(directory, safe="") if directory else ""
    return base + path + extra


def _call(base: str, password: str, method: str, path: str, directory: str = "", body: Optional[Dict[str, Any]] = None,
          timeout: float = 15) -> Any:
    headers = {"Content-Type": "application/json", "Accept": "application/json"}
    headers.update(opencode_probe.auth_header(password))
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(_url(base, path, directory), data=data, method=method, headers=headers)
    with urllib.request.urlopen(req, timeout=timeout) as response:
        text = response.read(50_000_000).decode("utf-8", "replace")
    try:
        return json.loads(text) if text.strip() else None
    except ValueError:
        return None


def _data(reply: Any) -> Any:
    return reply.get("data") if isinstance(reply, dict) else None


def _quote(value: str) -> str:
    return urllib.parse.quote(value, safe="")


Decide = Optional[Callable[[str, str], bool]]   # see schedule_opencode.Decide


def _watch(base: str, password: str, directory: str, sid: str, notes: List[str], ended: Dict[str, Any],
           stop: threading.Event, connected: threading.Event, decide: Decide = None) -> None:
    """Refuses permission requests for our session and notes when its run ended."""
    headers = {"Accept": "text/event-stream"}
    headers.update(opencode_probe.auth_header(password))
    while not stop.is_set():
        try:
            req = urllib.request.Request(base + "/api/event", headers=headers)
            with urllib.request.urlopen(req, timeout=60) as response:
                connected.set()
                for raw in response:
                    if stop.is_set():
                        return
                    line = raw.decode("utf-8", "replace").strip()
                    if not line.startswith("data:"):
                        continue
                    try:
                        event = json.loads(line[5:].strip())
                    except ValueError:
                        continue
                    _on_event(base, password, directory, sid, event, notes, ended, decide)
        except OSError:
            stop.wait(1)


def _track_subagents(sid: str, kind: Any, data: Dict[str, Any], ended: Dict[str, Any]) -> bool:
    """True while subagents work or their results wait to be read: 2.x runs them in the background, and the
    session answers once more by itself when they are done (the widget: createSubagentWatch in OpenCodeV2Events.js)."""
    known, running, results = (ended.setdefault(k, set()) for k in ("known", "running", "results"))
    who = str(data.get("sessionID") or "")
    if kind == "session.created" and (data.get("parentID") == sid or data.get("parentID") in known):
        known.add(who)
        running.add(who)
    elif kind == "session.inbox.enqueued" and who == sid and (data.get("item") or {}).get("type") == "synthetic":
        results.add(data.get("inboxID"))
    elif kind == "session.inbox.delivered":
        results.discard(data.get("inboxID"))
    elif kind == "session.execution.started" and who in known:
        running.add(who)
    elif kind in END_EVENTS:
        running.discard(who)
    return bool(running or results)


def _nobody_answer(form: Dict[str, Any]) -> Dict[str, Any]:
    """The answer saying nobody is here, or {} if a field takes no free text. Dismissing a form ends the whole run."""
    answer: Dict[str, Any] = {}
    for field in form.get("fields") or []:
        if not isinstance(field, dict) or field.get("hidden") is True:
            continue
        free = field.get("custom") is True or (field.get("type") == "string" and not field.get("options"))
        if field.get("type") not in ("string", "multiselect") or not free or not field.get("key"):
            return {}
        answer[str(field["key"])] = [NOBODY] if field["type"] == "multiselect" else NOBODY
    return answer


def _on_event(base: str, password: str, directory: str, sid: str, event: Any, notes: List[str], ended: Dict[str, Any],
              decide: Decide = None) -> None:
    if not isinstance(event, dict) or not isinstance(event.get("data"), dict):
        return
    data = event["data"]
    kind = event.get("type")
    waiting = _track_subagents(sid, kind, data, ended)
    form = data.get("form")
    if kind == "form.created" and isinstance(form, dict) and form.get("sessionID") == sid:
        path = f"/api/session/{_quote(sid)}/form/{_quote(str(form.get('id', '')))}"
        answer = _nobody_answer(form)
        notes.append("OpenCode asked a question; no one was there to answer, so "
                     + ("it was told to go on without one." if answer else "it was dismissed."))
        try:
            if answer:
                _call(base, password, "POST", path + "/reply", "", {"answer": answer})
            else:
                _call(base, password, "DELETE", path)
        except (OSError, ValueError):
            pass
        return
    if data.get("sessionID") != sid:
        return
    if kind == "permission.asked":
        what = str(data.get("action") or "a tool")
        allow = decide("permission", what) if decide else False
        if not allow:
            notes.append(f"OpenCode asked for permission ({what}); "
                         + ("it was refused." if decide else "no one was there to allow it, so it was refused."))
        try:
            _call(base, password, "POST", f"/api/session/{_quote(sid)}/permission/{_quote(str(data.get('id', '')))}/reply",
                  "", {"decision": "once" if allow else "reject"})
        except (OSError, ValueError):
            pass
    elif kind in END_EVENTS and (not waiting or kind in ("session.execution.failed", "session.execution.interrupted")):
        if kind == "session.execution.failed":
            err = data.get("error")
            ended["error"] = str((err.get("message") if isinstance(err, dict) else err) or "the request failed.")
        ended["done"] = True


def _body(v1: Dict[str, Any]) -> Dict[str, Any]:
    """The V2 prompt body for a V1 body built by schedule_opencode.prompt_body (V2 has no system/agent/model there)."""
    text = "\n\n".join(str(p.get("text", "")) for p in v1.get("parts", []) if p.get("type") == "text")
    if v1.get("system"):
        text = "[Instructions from KDE AI Chat]\n" + str(v1["system"]) + "\n[End of instructions]\n\n" + text
    return {"text": text, "resume": True}


def _model(v1: Dict[str, Any]) -> Optional[Dict[str, Any]]:
    model = v1.get("model")
    if not isinstance(model, dict):
        return None
    ref: Dict[str, Any] = {"id": model.get("modelID"), "providerID": model.get("providerID")}
    if v1.get("variant"):
        ref["variant"] = v1["variant"]
    return ref


def reply_of(messages: List[Dict[str, Any]]) -> Dict[str, Any]:
    """Text, reasoning and tokens of the assistant messages after the last user message (oldest first)."""
    last = max([i for i, m in enumerate(messages) if m.get("type") == "user"] or [-1])
    text: List[str] = []
    reasoning: List[str] = []
    tokens = {"input": 0, "output": 0}
    for message in messages[last + 1:]:
        if message.get("type") != "assistant":
            continue
        if message.get("error"):
            err = message["error"]
            raise RunError("OpenCode: " + str(err.get("message") if isinstance(err, dict) else err))
        for part in message.get("content") or []:
            if part.get("type") == "text":
                text.append(str(part.get("text", "")))
            elif part.get("type") == "reasoning":
                reasoning.append(str(part.get("text", "")))
        used = message.get("tokens") or {}
        tokens["input"] += int(used.get("input") or 0)
        tokens["output"] += int(used.get("output") or 0)
    out: Dict[str, Any] = {"content": "\n\n".join(text).strip(), "reasoning": "\n\n".join(reasoning).strip()}
    if tokens["input"] or tokens["output"]:
        out["tokens"] = tokens
    return out


def _wait(base: str, password: str, directory: str, sid: str, ended: Dict[str, Any], timeout: float) -> None:
    """Until the event stream says the run ended; falls back to asking which sessions are running."""
    deadline = time.time() + timeout
    started = time.time()
    idle_polls = 0
    while time.time() < deadline and not ended.get("done"):
        time.sleep(0.3)
        if time.time() - started < 3:
            continue
        try:
            active = _data(_call(base, password, "GET", "/api/session/active", directory)) or {}
        except (OSError, ValueError):
            continue
        idle_polls = idle_polls + 1 if not any(s in active for s in {sid} | ended.get("known", set())) else 0
        if idle_polls >= 3:
            return
    if not ended.get("done"):
        raise RunError("OpenCode didn't finish in time.")


def _prepare(base: str, password: str, chat: Dict[str, Any], directory: str, v1: Dict[str, Any], sid: str) -> str:
    """The session to prompt: a new one, or the chat's own with this run's agent and model set."""
    agent = v1.get("agent")
    model = _model(v1)
    if sid:
        for field, value in (("agent", agent), ("model", model)):
            if value:
                _call(base, password, "POST", f"/api/session/{_quote(sid)}/{field}", directory, {field: value})
        return sid
    create: Dict[str, Any] = {"title": chat.get("text") or "KDE AI Chat"}
    if agent:
        create["agent"] = agent
    if model:
        create["model"] = model
    if directory:
        create["location"] = {"directory": directory}
    made = str((_data(_call(base, password, "POST", "/api/session", "", create)) or {}).get("id") or "")
    if not made:
        raise RunError("OpenCode didn't create a session.")
    return made


def run(base: str, password: str, chat: Dict[str, Any], directory: str, v1_body: Dict[str, Any], timeout: float,
        decide: Decide = None, on_session: Optional[Callable[[str], None]] = None) -> Dict[str, Any]:
    """Runs one prompt; returns {content, reasoning, tokens?, notes, sessionId}. Raises RunError."""
    notes: List[str] = []
    ended: Dict[str, Any] = {}
    stop = threading.Event()
    try:
        sid = str(chat.get("openCodeSessionId") or "")
        for attempt in range(2):
            try:
                sid = _prepare(base, password, chat, directory, v1_body, sid)
                if on_session:
                    on_session(sid)
                connected = threading.Event()
                threading.Thread(target=_watch, args=(base, password, directory, sid, notes, ended, stop, connected, decide), daemon=True).start()
                connected.wait(10)   # listen before the prompt goes out, so no request is missed
                _call(base, password, "POST", f"/api/session/{_quote(sid)}/prompt", directory, _body(v1_body), timeout=30)
                break
            except urllib.error.HTTPError as e:
                if e.code == 404 and attempt == 0 and chat.get("openCodeSessionId"):
                    sid = ""     # the server forgot the session: start a new one, once
                    continue
                raise RunError(f"OpenCode answered HTTP {e.code}.") from None
            except (OSError, ValueError) as e:
                raise RunError(f"OpenCode: {getattr(e, 'reason', e)}") from None
        _wait(base, password, directory, sid, ended, timeout)
        if ended.get("error"):
            raise RunError("OpenCode: " + ended["error"])
        try:
            reply = _data(_call(base, password, "GET", f"/api/session/{_quote(sid)}/message?order=desc&limit=50", directory, timeout=30))
        except (OSError, ValueError) as e:
            raise RunError(f"OpenCode: {getattr(e, 'reason', e)}") from None
        out = reply_of(list(reversed(reply if isinstance(reply, list) else [])))
        out.update({"notes": notes, "sessionId": sid})
        return out
    finally:
        stop.set()
