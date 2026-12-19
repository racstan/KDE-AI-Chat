"""Background tasks ("topics"): the task folders and their commands (docs/plan/09-topics.md).

One folder per task in ``<data>/tasks/<id>/`` (0700, files 0600):
  task.json   the task (request, chat it came from, mode, provider, model, state, counters)
  notes.md    the task's notes: the user edits them, the model adds to them with ``task_note``
  log.jsonl   what happened (capped); pending.json / answer.json: a tool waiting for the user's OK
``<data>/tasks/config.json`` records whether the feature is on (``enabled``, set by ``task_sync``: the helper
cannot read the widget's settings) and the limits. Nothing is ever stored for an incognito chat.

States: queued, running, needs_you, done, failed, stopped. Limits (defaults, see LIMITS): tasks at once,
minutes per task, model calls per task, output characters per task, minutes to wait for an approval.

Commands (payload -> one JSON object on stdout):
  task_add {request, chatId, mode, provider, model, title?, projectDir?}  -> {ok, task | error}
  task_list {} -> {ok, enabled, tasks}      task_get {id} -> {ok, task, notes, pending}
  task_notes_set {id, notes} -> {ok}        task_remove {id} -> {ok}
"""
import contextlib
import fcntl
import json
import os
import re
import secrets
import shutil
import time
from typing import Any, Dict, Iterator, List, Optional, Tuple

from kdeaichat import chats
from kdeaichat.common import atomic_write_json, atomic_write_text

ID_RE = re.compile(r"^t-[a-z0-9]{6,32}\Z")
STATES = ("queued", "running", "needs_you", "done", "failed", "stopped")
ACTIVE = ("queued", "running", "needs_you")
MODES = ("direct", "opencode", "pi")
LIMITS = {"maxParallel": 2, "maxMinutes": 30, "maxCalls": 40, "maxOutputChars": 400000, "approvalMinutes": 30}
LIMIT_RANGES = {"maxParallel": (1, 8), "maxMinutes": (1, 240), "maxCalls": (1, 200),
                "maxOutputChars": (1000, 4000000), "approvalMinutes": (1, 240)}
MAX_REQUEST = 20000
MAX_TASKS = 200
NOTES_FILE_CAP = 64 * 1024
NOTES_CONTEXT_CAP = 8000
LOG_CAP = 200 * 1024
SETTABLE = ("state", "statusText", "calls", "outputChars", "sessionId", "startedAt", "endedAt", "unit", "error",
            "lastActivity", "result", "updatedAt")


def root() -> str:
    return os.path.join(chats.data_root(), "tasks")


def task_dir(tid: str) -> str:
    if not isinstance(tid, str) or not ID_RE.match(tid):
        raise ValueError("That is not a task.")
    return os.path.join(root(), tid)


@contextlib.contextmanager
def lock() -> Iterator[None]:
    path = os.path.join(root(), ".lock")
    os.makedirs(root(), mode=0o700, exist_ok=True)
    fd = os.open(path, os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        os.close(fd)


# ---- config ----

def read_config() -> Dict[str, Any]:
    try:
        with open(os.path.join(root(), "config.json"), encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        data = {}
    data = data if isinstance(data, dict) else {}
    limits = dict(LIMITS)
    for key, (low, high) in LIMIT_RANGES.items():
        value = (data.get("limits") or {}).get(key) if isinstance(data.get("limits"), dict) else None
        if isinstance(value, int) and not isinstance(value, bool) and low <= value <= high:
            limits[key] = value
    return {"enabled": data.get("enabled") is True, "limits": limits}


def write_config(enabled: bool, limits: Optional[Dict[str, Any]] = None) -> Dict[str, Any]:
    old = read_config()
    merged = dict(old["limits"], **(limits or {}))
    os.makedirs(root(), mode=0o700, exist_ok=True)
    atomic_write_json(os.path.join(root(), "config.json"), {"enabled": enabled is True, "limits": merged})
    return read_config()


# ---- tasks ----

def _read_task(tid: str) -> Optional[Dict[str, Any]]:
    try:
        with open(os.path.join(task_dir(tid), "task.json"), encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        return None
    return data if isinstance(data, dict) and data.get("id") == tid else None


def get(tid: str) -> Optional[Dict[str, Any]]:
    return _read_task(tid)


def list_tasks() -> List[Dict[str, Any]]:
    try:
        names = [n for n in os.listdir(root()) if ID_RE.match(n)]
    except OSError:
        return []
    tasks = [t for t in (_read_task(n) for n in names) if t]
    return sorted(tasks, key=lambda t: t.get("createdAt", 0), reverse=True)


def active_count() -> int:
    return sum(1 for t in list_tasks() if t.get("state") in ("running", "needs_you"))


def _clean_text(value: Any, limit: int) -> str:
    return str(value or "").replace("\0", "").strip()[:limit]


def create(raw: Dict[str, Any], now: Optional[float] = None) -> Dict[str, Any]:
    """A new queued task from user input; raises ValueError with a sentence to show."""
    if not read_config()["enabled"]:
        raise ValueError("Background tasks are turned off in Settings › Features.")
    chat_id = _clean_text(raw.get("chatId"), 200)
    if chat_id.startswith("s-incognito-") or raw.get("incognito") is True:
        raise ValueError("Incognito chats can't start background tasks.")
    request = _clean_text(raw.get("request"), MAX_REQUEST)
    if not request:
        raise ValueError("Write what the task should do.")
    mode = raw.get("mode")
    if mode not in MODES:
        raise ValueError("Choose a mode: direct, OpenCode or Pi.")
    project = _clean_text(raw.get("projectDir"), 1000)
    if project and (not os.path.isabs(project) or ".." in project.split("/")):
        raise ValueError("The project folder is not valid.")
    title = re.sub(r"\s+", " ", _clean_text(raw.get("title"), 200) or request)[:60]
    now = int(now or time.time())
    task = {"id": "t-" + secrets.token_hex(5), "title": title, "request": request, "chatId": chat_id, "mode": mode,
            "provider": _clean_text(raw.get("provider"), 100), "model": _clean_text(raw.get("model"), 200),
            "projectDir": project, "state": "queued", "statusText": "", "calls": 0, "outputChars": 0,
            "sessionId": "", "createdAt": now, "updatedAt": now, "startedAt": 0, "endedAt": 0, "error": "", "result": ""}
    with lock():
        if len(list_tasks()) >= MAX_TASKS:
            raise ValueError("At most %d tasks are kept. Remove old ones first." % MAX_TASKS)
        os.makedirs(task_dir(task["id"]), mode=0o700)
        atomic_write_json(os.path.join(task_dir(task["id"]), "task.json"), task)
    return task


def update(tid: str, changes: Dict[str, Any], now: Optional[float] = None,
           only_if_state: Optional[Tuple[str, ...]] = None) -> Optional[Dict[str, Any]]:
    """Merges ``changes`` (only SETTABLE fields) into the task; None when it no longer exists, or, with
    ``only_if_state``, when its state (read under the same lock) is another: a stop the user made is never undone."""
    with lock():
        task = _read_task(tid)
        if task is None or (only_if_state is not None and task.get("state") not in only_if_state):
            return None
        for key in SETTABLE:
            if key in changes:
                task[key] = changes[key]
        if task.get("state") not in STATES:
            task["state"] = "failed"
        task["updatedAt"] = int(now or time.time())
        atomic_write_json(os.path.join(task_dir(tid), "task.json"), task)
        return task


def claim(tid: str, now: Optional[float] = None) -> Optional[Dict[str, Any]]:
    """queued -> running when a slot is free (decided under the lock, so two starts never exceed the limit)."""
    with lock():
        task = _read_task(tid)
        if task is None or task.get("state") != "queued":
            return None
        running = sum(1 for t in list_tasks() if t.get("state") in ("running", "needs_you"))
        if running >= read_config()["limits"]["maxParallel"]:
            return None
        task.update(state="running", startedAt=int(now or time.time()), updatedAt=int(now or time.time()))
        atomic_write_json(os.path.join(task_dir(tid), "task.json"), task)
        return task


def remove(tid: str) -> bool:
    with lock():
        task = _read_task(tid)
        if task is None:
            return False
        if task.get("state") in ACTIVE:
            raise ValueError("Stop the task before removing it.")
        shutil.rmtree(task_dir(tid), ignore_errors=True)
        return True


# ---- notes ----

def _notes_path(tid: str) -> str:
    return os.path.join(task_dir(tid), "notes.md")


def read_notes(tid: str) -> str:
    try:
        with open(_notes_path(tid), encoding="utf-8", errors="replace") as f:
            return f.read(NOTES_FILE_CAP * 2)
    except OSError:
        return ""


def write_notes(tid: str, text: str) -> None:
    if _read_task(tid) is None:
        raise ValueError("That task no longer exists.")
    text = str(text or "").replace("\0", "")
    if len(text.encode("utf-8")) > NOTES_FILE_CAP:
        raise ValueError("The notes are too long (64 KB at most).")
    atomic_write_text(_notes_path(tid), text)


def append_note(tid: str, text: str) -> str:
    """Adds a paragraph to the notes (the model's ``task_note`` tool); raises ValueError when the file would be too big."""
    text = str(text or "").replace("\0", "").strip()
    if not text:
        raise ValueError("Nothing to note.")
    old = read_notes(tid)
    new = (old.rstrip("\n") + "\n\n" if old.strip() else "") + text + "\n"
    write_notes(tid, new)
    return new


def notes_for_context(tid: str) -> Dict[str, Any]:
    """{text, cut}: the notes as the model sees them, the newest part when longer than NOTES_CONTEXT_CAP."""
    notes = read_notes(tid).strip()
    if len(notes) <= NOTES_CONTEXT_CAP:
        return {"text": notes, "cut": False}
    return {"text": notes[-NOTES_CONTEXT_CAP:], "cut": True}


# ---- log ----

def log(tid: str, kind: str, **data: Any) -> None:
    """Appends one event to log.jsonl; when the file passes LOG_CAP its older half is dropped."""
    path = os.path.join(task_dir(tid), "log.jsonl")
    line = json.dumps(dict(data, t=int(time.time()), kind=kind), ensure_ascii=False) + "\n"
    try:
        fd = os.open(path, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)
        with os.fdopen(fd, "a", encoding="utf-8") as f:
            f.write(line)
        if os.path.getsize(path) > LOG_CAP:
            with open(path, encoding="utf-8", errors="replace") as f:
                rows = f.readlines()
            atomic_write_text(path, "".join(rows[len(rows) // 2:]))
    except OSError:
        pass


def read_log(tid: str, last: int = 200) -> List[Dict[str, Any]]:
    try:
        with open(os.path.join(task_dir(tid), "log.jsonl"), encoding="utf-8", errors="replace") as f:
            rows = f.readlines()[-last:]
    except OSError:
        return []
    out = []
    for row in rows:
        try:
            out.append(json.loads(row))
        except ValueError:
            continue
    return out


# ---- commands ----

def _say(value: Dict[str, Any]) -> None:
    print(json.dumps(value, ensure_ascii=False), flush=True)


def _run(action) -> None:  # type: ignore[no-untyped-def]
    try:
        _say(dict(ok=True, **action()))
    except (ValueError, OSError) as e:
        _say({"ok": False, "error": str(e)})


def cmd_task_add(payload: Dict[str, Any]) -> None:
    def action() -> Dict[str, Any]:
        from kdeaichat import task_agents
        task = create(payload)
        return {"task": task, "folder": task_agents.folder_hint(task)}    # "" = a scratch folder (or direct mode)
    _run(action)


def cmd_task_list(payload: Dict[str, Any]) -> None:
    _run(lambda: {"enabled": read_config()["enabled"], "limits": read_config()["limits"], "tasks": list_tasks()})


def cmd_task_get(payload: Dict[str, Any]) -> None:
    def action() -> Dict[str, Any]:
        tid = str(payload.get("id", ""))
        task_dir(tid)
        task = get(tid)
        if task is None:
            raise ValueError("That task no longer exists.")
        from kdeaichat import task_approval
        return {"task": task, "notes": read_notes(tid), "pending": task_approval.read_pending(tid), "log": read_log(tid, 100)}
    _run(action)


def cmd_task_notes_set(payload: Dict[str, Any]) -> None:
    def action() -> Dict[str, Any]:
        write_notes(str(payload.get("id", "")), str(payload.get("notes", "")))
        return {}
    _run(action)


def cmd_task_remove(payload: Dict[str, Any]) -> None:
    _run(lambda: {"removed": remove(str(payload.get("id", "")))})


COMMANDS = {"task_add": cmd_task_add, "task_list": cmd_task_list, "task_get": cmd_task_get,
            "task_notes_set": cmd_task_notes_set, "task_remove": cmd_task_remove}
