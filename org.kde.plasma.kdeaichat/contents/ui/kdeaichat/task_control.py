"""Starting, stopping and tidying background tasks (docs/plan/09-topics.md, sections 1, 5 and 6).

A task runs as ``kde_ai_helper.py task_run <id>`` in its own transient systemd user unit
(``systemd-run --user --collect --unit=kdeaichat-task-<id>``), so it outlives the widget and plasmashell and
stopping the unit also ends its child processes. Without systemd-run it is a detached process whose pid and
command are recorded (``proc.json``) and only signalled while the pid still runs that command (procs.py).
At most ``maxParallel`` tasks run at once; the others wait as ``queued`` and the next one is started whenever a
task ends (``start_next``). ``sync`` follows the Settings switch: off stops every running task (their notes
stay), on starts waiting ones.

  task_start {id} -> {ok, state}      task_stop {id} -> {ok}      task_retry {id, fresh?} -> {ok, state}
  task_sync {enabled, limits?} -> {ok, enabled, stopped, started}   (also marks tasks whose process vanished)

Test overrides: ``KDEAICHAT_SYSTEMD_RUN`` (the program; "none" = not available), ``KDEAICHAT_SYSTEMCTL``.
"""
import json
import os
import shutil
import signal
import subprocess
import time
from typing import Any, Dict, List, Optional

from kdeaichat import procs, schedule_units, task_approval, task_store
from kdeaichat.common import atomic_write_json
from kdeaichat.schedule_calendar import helper_path, python_path

UNIT_PREFIX = "kdeaichat-task-"
GRACE = 15   # seconds a just-started runner may take to show up as a unit


def unit_name(tid: str) -> str:
    return UNIT_PREFIX + tid


def _systemd_run() -> Optional[str]:
    program = os.environ.get("KDEAICHAT_SYSTEMD_RUN")
    if program == "none":
        return None
    return program or shutil.which("systemd-run")


def _proc_path(tid: str) -> str:
    return os.path.join(task_store.task_dir(tid), "proc.json")


def _launch(tid: str, limits: Dict[str, Any]) -> Dict[str, Any]:
    """Starts the runner; returns {"mode": "systemd" | "pid", ...}. Raises OSError when nothing could be started."""
    argv = [python_path(), helper_path(), "task_run", tid]
    program = _systemd_run()
    if program:
        backstop = (limits["maxMinutes"] + limits["approvalMinutes"] + 5) * 60
        full = [program, "--user", "--collect", "--quiet", "--unit=" + unit_name(tid), "--description=KDE AI Chat task " + tid,
                "--property=RuntimeMaxSec=%d" % backstop, "--property=TimeoutStopSec=10", "--", *argv]
        if subprocess.run(full, capture_output=True, timeout=30).returncode == 0:
            return {"mode": "systemd", "unit": unit_name(tid)}
    proc = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                            start_new_session=True, close_fds=True)
    return {"mode": "pid", "pid": proc.pid, "argv": argv}


def start(tid: str) -> Dict[str, Any]:
    """Runs a queued task now when a slot is free (else it stays queued); {"state": ...}."""
    config = task_store.read_config()
    if not config["enabled"]:
        raise ValueError("Background tasks are turned off in Settings -> Features.")
    task = task_store.get(tid)
    if task is None:
        raise ValueError("That task no longer exists.")
    if task_store.claim(tid) is None:
        return {"state": (task_store.get(tid) or {}).get("state", "queued")}
    try:
        how = _launch(tid, config["limits"])
    except (OSError, subprocess.SubprocessError) as e:
        task_store.update(tid, {"state": "failed", "error": "The task could not be started: %s" % e, "endedAt": int(time.time())})
        task_store.log(tid, "error", text="could not start: %s" % e)
        return {"state": "failed"}
    atomic_write_json(_proc_path(tid), how)
    task_store.update(tid, {"unit": how.get("unit") or "pid:%d" % how["pid"]})
    task_store.log(tid, "started", mode=how["mode"])
    return {"state": "running"}


def start_next() -> List[str]:
    """Starts waiting tasks (oldest first) while slots are free; returns the ids started."""
    started: List[str] = []
    if not task_store.read_config()["enabled"]:
        return started
    for task in reversed(task_store.list_tasks()):
        if task.get("state") != "queued":
            continue
        if task_store.active_count() >= task_store.read_config()["limits"]["maxParallel"]:
            break
        if start(task["id"])["state"] == "running":
            started.append(task["id"])
    return started


def _read_proc(tid: str) -> Dict[str, Any]:
    try:
        with open(_proc_path(tid), encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def is_alive(tid: str) -> bool:
    how = _read_proc(tid)
    if how.get("mode") == "systemd":
        return schedule_units.systemctl(["is-active", "--quiet", unit_name(tid)]) == 0
    if how.get("mode") == "pid":
        return procs.is_ours(how)
    return False


def _kill(tid: str) -> None:
    how = _read_proc(tid)
    if how.get("mode") == "systemd":
        schedule_units.systemctl(["stop", unit_name(tid)])
    elif how.get("mode") == "pid" and procs.is_ours(how):
        try:
            os.killpg(int(how["pid"]), signal.SIGTERM)
        except OSError:
            pass


def stop(tid: str, text: str = "Stopped by you.") -> bool:
    """Ends a queued or running task (state "stopped" is set first, so the runner sees it); False when it was not active."""
    task = task_store.get(tid)
    if task is None or task.get("state") not in task_store.ACTIVE:
        return False
    task_store.update(tid, {"state": "stopped", "statusText": text, "endedAt": int(time.time())})
    task_store.log(tid, "stopped", text=text)
    _kill(tid)
    task_approval.clear(tid)
    return True


def stop_all(text: str = "Stopped: background tasks were turned off.") -> List[str]:
    return [t["id"] for t in task_store.list_tasks() if t.get("state") in task_store.ACTIVE and stop(t["id"], text)]


def retry(tid: str, fresh: bool = False) -> Dict[str, Any]:
    """Queues a finished task again (it continues its OpenCode/Pi session unless ``fresh``) and starts it."""
    task = task_store.get(tid)
    if task is None:
        raise ValueError("That task no longer exists.")
    if task.get("state") in task_store.ACTIVE:
        raise ValueError("That task is still running.")
    changes: Dict[str, Any] = {"state": "queued", "statusText": "", "error": "", "calls": 0, "outputChars": 0,
                               "startedAt": 0, "endedAt": 0, "result": ""}
    if fresh:
        changes["sessionId"] = ""
    task_store.update(tid, changes)
    task_store.log(tid, "retry", fresh=fresh)
    return start(tid)


def reconcile(now: Optional[float] = None) -> List[str]:
    """Marks tasks that say "running" but whose process is gone (a reboot, a crash) as failed."""
    now = now if now is not None else time.time()
    lost = []
    for task in task_store.list_tasks():
        if task.get("state") in ("running", "needs_you") and not is_alive(task["id"]):
            if now - int(task.get("startedAt") or 0) < GRACE:
                continue   # a runner that just started may not show as a unit yet
            task_store.update(task["id"], {"state": "failed", "endedAt": int(now),
                                           "error": "The task was interrupted (the computer or the process stopped)."})
            task_approval.clear(task["id"])
            lost.append(task["id"])
    return lost


def sync(enabled: bool, limits: Optional[Dict[str, Any]] = None) -> Dict[str, Any]:
    task_store.write_config(enabled, limits)
    stopped = stop_all() if not enabled else []
    interrupted = reconcile() if enabled else []
    started = start_next() if enabled else []
    return {"enabled": enabled, "stopped": stopped, "interrupted": interrupted, "started": started}


def cmd_task_start(payload: Dict[str, Any]) -> None:
    task_store._run(lambda: start(str(payload.get("id", ""))))


def cmd_task_stop(payload: Dict[str, Any]) -> None:
    def action() -> Dict[str, Any]:
        stopped = stop(str(payload.get("id", "")))
        start_next()
        return {"stopped": stopped}
    task_store._run(action)


def cmd_task_retry(payload: Dict[str, Any]) -> None:
    task_store._run(lambda: retry(str(payload.get("id", "")), payload.get("fresh") is True))


def cmd_task_sync(payload: Dict[str, Any]) -> None:
    limits = payload.get("limits") if isinstance(payload.get("limits"), dict) else None
    task_store._run(lambda: sync(payload.get("enabled") is True, limits))


COMMANDS = {"task_start": cmd_task_start, "task_stop": cmd_task_stop, "task_retry": cmd_task_retry, "task_sync": cmd_task_sync}
