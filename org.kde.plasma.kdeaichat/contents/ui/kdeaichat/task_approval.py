"""A background task waiting for the user's OK (docs/plan/09-topics.md, section 2).

The runner writes ``pending.json`` ({id, tool, summary, kind, at}) into the task folder and waits; the widget
(chat/Tasks.qml) shows it as a card and the user's answer comes back through ``task_answer`` as ``answer.json``
({id, allow}). The answer counts only for the request it names. Nothing is ever approved by itself: no answer
within the time limit, or a stopped task, means "no".

  task_answer {id, requestId, allow} -> {ok}
"""
import json
import os
import secrets
import time
from typing import Any, Callable, Dict, Optional

from kdeaichat import task_store
from kdeaichat.common import atomic_write_json


def _path(tid: str, name: str) -> str:
    return os.path.join(task_store.task_dir(tid), name)


def _read(tid: str, name: str) -> Optional[Dict[str, Any]]:
    try:
        with open(_path(tid, name), encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        return None
    return data if isinstance(data, dict) else None


def _remove(tid: str, name: str) -> None:
    try:
        os.remove(_path(tid, name))
    except OSError:
        pass


def read_pending(tid: str) -> Optional[Dict[str, Any]]:
    return _read(tid, "pending.json")


def request(tid: str, tool: str, summary: str, kind: str = "tool") -> str:
    """Writes the waiting request and returns its id (an earlier answer is forgotten)."""
    rid = "r-" + secrets.token_hex(4)
    _remove(tid, "answer.json")
    atomic_write_json(_path(tid, "pending.json"), {"id": rid, "tool": str(tool)[:100], "summary": str(summary)[:500],
                                                    "kind": kind, "at": int(time.time())})
    return rid


def answer(tid: str, rid: str, allow: bool) -> bool:
    """Records the user's answer; False when the request is not the one waiting (stale card)."""
    pending = read_pending(tid)
    if not pending or pending.get("id") != rid:
        return False
    atomic_write_json(_path(tid, "answer.json"), {"id": rid, "allow": allow is True})
    return True


def clear(tid: str) -> None:
    _remove(tid, "pending.json")
    _remove(tid, "answer.json")


def wait(tid: str, rid: str, timeout: float, *, stopped: Callable[[], bool] = lambda: False,
         sleep: Callable[[float], None] = time.sleep, clock: Callable[[], float] = time.time,
         poll: float = 1.0) -> str:
    """"allow", "deny", "timeout" or "stopped". Clears the request files before returning."""
    end = clock() + timeout
    try:
        while True:
            got = _read(tid, "answer.json")
            if got and got.get("id") == rid:
                return "allow" if got.get("allow") is True else "deny"
            if stopped():
                return "stopped"
            if clock() >= end:
                return "timeout"
            sleep(poll)
    finally:
        clear(tid)


def cmd_task_answer(payload: Dict[str, Any]) -> None:
    task_store._run(lambda: {"accepted": answer(str(payload.get("id", "")), str(payload.get("requestId", "")),
                                                payload.get("allow") is True)})


COMMANDS = {"task_answer": cmd_task_answer}
