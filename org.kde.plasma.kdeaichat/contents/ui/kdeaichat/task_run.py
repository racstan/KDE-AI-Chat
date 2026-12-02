"""``task_run <id>``: what a task's own unit runs (started by task_control.start, never by the widget).

It reads the task, the settings of the widget that holds the source chat and the provider key from KWallet,
runs the task in its mode (task_direct.py; OpenCode and Pi: task_agents.py), records the outcome (done, failed
or stopped) with the final answer, hands the finished task to the delivery (task_deliver.py, when there is
one) and starts the next waiting task. The task state is written by whoever ends the task first: a stop by the
user (task_control.stop) is never overwritten by a late "done".
"""
import time
from typing import Any, Callable, Dict, Optional

from kdeaichat import applet_config, schedule_chat, schedule_wallet, task_agents, task_control, task_deliver, task_direct, task_store, tool_rules
from kdeaichat import schedule_context as ctx
from kdeaichat.schedule_direct import RunError
from kdeaichat.schedule_wallet import WalletUnavailable

Outcome = Dict[str, Any]


def _direct(task: Dict[str, Any], config: Dict[str, Any], chat: Dict[str, Any], project: Optional[Dict[str, Any]],
            limits: Dict[str, Any]) -> Outcome:
    provider = task["provider"] or ctx.effective(config, chat, project)["provider"]
    cfg = ctx.provider_config(provider, config)
    if not cfg["found"]:
        raise RunError("the provider \"%s\" isn't set up in Settings any more." % provider)
    if cfg["type"] == "image":
        raise RunError("image providers can't run tasks.")
    if not cfg["baseUrl"].lower().startswith(("http://", "https://")):
        raise RunError("the provider \"%s\" has no valid server URL." % provider)
    model = task["model"] or cfg["model"]
    if not model:
        raise RunError("no model is chosen for \"%s\"." % provider)
    try:
        key = schedule_wallet.read_key(provider)
    except WalletUnavailable:
        if not cfg["allowEmptyKey"]:
            raise
        key = ""
    if not key and not cfg["allowEmptyKey"]:
        raise RunError("there is no API key for \"%s\" in KWallet." % provider)
    bridge = task_direct.Bridge(config)
    if task_direct.bridge_config(config) != {"servers": {}, "web": {"search": "none", "searxngUrl": "", "fetch": False}}:
        bridge.load()      # nothing is started when no tool is configured
    system = task_direct.system_text(ctx.system_prompt(config, chat, project, direct=True), task_store.notes_for_context(task["id"]))
    return task_direct.run(task, cfg=cfg, key=key, model=model, system=system, max_tokens=ctx.max_tokens(chat), bridge=bridge,
                           always_allowed=always_allowed(config, project), limits=limits, denied=denied(config, project))


def _verdicts(config: Dict[str, Any], project: Optional[Dict[str, Any]], verdict: str) -> list:
    """The tools whose rule (Settings › Tools › Tool permissions) is verdict in the task's project."""
    rules = tool_rules.parse(config)
    pid = str((project or {}).get("id") or "")
    names = set(rules["allow"]) | set(rules["deny"])
    for scope in rules["projects"].values():
        names |= set(scope["allow"]) | set(scope["deny"])
    return sorted(n for n in names if tool_rules.decide(rules, pid, n) == verdict)


def always_allowed(config: Dict[str, Any], project: Optional[Dict[str, Any]] = None) -> list:
    return _verdicts(config, project, "allow")


def denied(config: Dict[str, Any], project: Optional[Dict[str, Any]] = None) -> list:
    return _verdicts(config, project, "deny")


RUNNERS: Dict[str, Callable[..., Outcome]] = dict(task_agents.RUNNERS, direct=_direct)


def record(tid: str, outcome: Outcome) -> Optional[Dict[str, Any]]:
    """Writes the outcome unless the user stopped the task first; returns the task, or None when it was not written."""
    now = int(time.time())
    status = outcome["status"]
    changes: Dict[str, Any] = {"state": status, "endedAt": now, "result": str(outcome.get("text") or ""),
                               "statusText": str(outcome.get("reason") or ""), "error": ""}
    if status == "failed":
        changes.update(error=str(outcome.get("reason") or "The task failed."), statusText="")
    with task_store.lock():
        current = task_store.get(tid)
        if current is None or current.get("state") not in ("running", "needs_you"):
            return None
    task = task_store.update(tid, changes)
    task_store.log(tid, status, text=changes["error"] or changes["statusText"])
    return task


def run(tid: str, deliver: Optional[Callable[[Dict[str, Any]], None]] = None, runners: Optional[Dict[str, Callable[..., Outcome]]] = None) -> str:
    """Runs one task to its end; returns its final state."""
    task = task_store.get(tid)
    if task is None or task.get("state") != "running":
        return task.get("state", "") if task else ""
    limits = task_store.read_config()["limits"]
    try:
        ref = schedule_chat.find_chat(task["chatId"])
        config = applet_config.applet_settings(ref["appletId"]) if ref else None
        if ref is None or config is None:
            raise RunError("the chat this task came from no longer exists.")
        chat = dict(ref["meta"])
        project = ctx.project_of(chat, schedule_chat.load_projects(ref["directory"]))
        runner = (runners or RUNNERS).get(task["mode"])
        if runner is None:
            raise RunError("tasks in %s mode can't run yet." % task["mode"])
        outcome = runner(task, config, chat, project, limits)
    except WalletUnavailable as e:
        outcome = {"status": "failed", "reason": "KWallet is locked, so the API key couldn't be read. Unlock it and retry."
                   if e.reason == "wallet locked" else "KWallet isn't available, so the API key couldn't be read."}
    except RunError as e:
        outcome = {"status": "failed", "reason": str(e)[:500]}
    except Exception as e:  # noqa: BLE001  (never leave a task "running" behind, and never put a key into the message)
        outcome = {"status": "failed", "reason": "The task failed (%s)." % type(e).__name__}
    finished = record(tid, outcome)
    if finished is not None and deliver is not None:
        try:
            deliver(finished)
        except Exception:  # noqa: BLE001
            task_store.log(tid, "error", text="the result could not be delivered")
    try:
        task_control.start_next()
    except (OSError, ValueError):
        pass
    final = task_store.get(tid)
    return final.get("state", "") if final else ""


def cmd_task_run(payload: Dict[str, Any]) -> None:
    run(str(payload.get("id", "")), deliver=task_deliver.deliver)


COMMANDS = {"task_run": cmd_task_run}
