"""OpenCode and Pi background tasks (docs/plan/09-topics.md, section 2).

A task runs in its own agent session, never in the chat's: OpenCode gets a new session (its id is kept in the task, so
Retry continues it), Pi gets the bridge session ``task-<id>``. The folder is the chat's project folder when it has one
(``projectDir`` of the task, else the chat's own or its project's), otherwise a scratch folder inside the task folder.
The runners are the scheduled-run ones (schedule_opencode.py, schedule_pi.py) with one difference: a permission
request or dialog is not refused at once but put to the user as an approval (task_approval.py); the task shows as
"needs you" until the answer comes. Nothing is approved by itself. A request nobody answers, or a stop by the user,
ends the task as "stopped" even when the agent went on.
"""
import os
import time
from typing import Any, Callable, Dict, Optional

from kdeaichat import schedule_chat, schedule_notify, schedule_opencode, schedule_pi, task_approval, task_store
from kdeaichat import schedule_context as ctx
from kdeaichat.schedule_exec import _workspace
from kdeaichat.schedule_direct import RunError

NOTES_HEADER = "Task notes so far%s:\n"


def workspace(task: Dict[str, Any], config: Dict[str, Any], chat: Dict[str, Any], project: Optional[Dict[str, Any]]) -> str:
    """The folder the agent works in; a scratch folder in the task folder when there is no project folder."""
    folder = task.get("projectDir") or _workspace(config, chat, project)
    if folder and os.path.isdir(folder):
        return folder
    scratch = os.path.join(task_store.task_dir(task["id"]), "work")
    os.makedirs(scratch, mode=0o700, exist_ok=True)
    return scratch


def prompt_text(task: Dict[str, Any]) -> str:
    """The request, with the notes in front; a retry that continues a session says so."""
    notes = task_store.notes_for_context(task["id"])
    parts = []
    if task.get("sessionId"):
        parts.append("Continue the task where you stopped.")
    if notes["text"]:
        parts.append((NOTES_HEADER % (" (only the newest part)" if notes["cut"] else "")) + notes["text"])
    parts.append("Task: " + task["request"])
    return "\n\n".join(parts)


def folder_hint(task: Dict[str, Any]) -> str:
    """Where an OpenCode or Pi task will work, for the start confirmation: its project folder, or "" (a scratch folder)."""
    if task.get("mode") == "direct":
        return ""
    if task.get("projectDir"):
        return str(task["projectDir"])
    ref = schedule_chat.find_chat(str(task.get("chatId") or ""))
    if ref is None:
        return ""
    chat = dict(ref["meta"])
    folder = _workspace({}, chat, ctx.project_of(chat, schedule_chat.load_projects(ref["directory"])))
    return folder if folder and os.path.isdir(folder) else ""


class Approver:
    """``decide(kind, label)`` for the agent runners: asks the user and waits; remembers why a task must stop."""

    def __init__(self, task: Dict[str, Any], limits: Dict[str, Any], widget_running: Callable[[], bool] = schedule_notify.plasma_running,
                 sleep: Callable[[float], None] = time.sleep, clock: Callable[[], float] = time.time):
        self.task, self.limits, self.widget_running, self.sleep, self.clock = task, limits, widget_running, sleep, clock
        self.abort = ""

    def stopped(self) -> bool:
        current = task_store.get(self.task["id"])
        return current is None or current.get("state") not in ("running", "needs_you")

    def __call__(self, kind: str, label: str) -> bool:
        tid = self.task["id"]
        what = label or ("a tool" if kind == "permission" else "a question")
        rid = task_approval.request(tid, what, "The agent asks for permission: " + what, kind)
        task_store.update(tid, {"state": "needs_you", "statusText": "Waiting for your OK: " + what[:100]}, only_if_state=("running",))
        task_store.log(tid, "needs_you", tool=what[:100])
        if not self.widget_running():
            schedule_notify.send("A task needs your OK", "%s asks for permission (%s)." % (self.task["title"], what[:100]))
        answer = task_approval.wait(tid, rid, self.limits["approvalMinutes"] * 60, stopped=self.stopped, sleep=self.sleep, clock=self.clock)
        if answer in ("allow", "deny"):
            task_store.update(tid, {"state": "running", "statusText": ""}, only_if_state=("needs_you",))
            return answer == "allow"
        self.abort = ("Stopped by you." if answer == "stopped" else "Stopped: nobody answered the request for %s." % what[:100])
        return False


def _outcome(result: Dict[str, Any], approver: Approver) -> Dict[str, Any]:
    text = str(result.get("content") or "")
    if result.get("notes"):
        text += "\n\n" + "\n".join("_" + n + "_" for n in result["notes"])
    if approver.abort:
        return {"status": "stopped", "text": text, "reason": approver.abort}
    return {"status": "done", "text": text}


def _remember(task: Dict[str, Any]) -> Callable[[str], None]:
    return lambda sid: task_store.update(task["id"], {"sessionId": sid}) if sid else None


def run_opencode(task, config, chat, project, limits, *, approver: Optional[Approver] = None) -> Dict[str, Any]:
    eff = dict(ctx.effective(config, chat, project))
    if task["provider"] and task["model"]:
        eff.update(provider=task["provider"], model=task["model"])
    approver = approver or Approver(task, limits)
    use_agent_model = chat.get("openCodeUseAgentModel", config.get("openCodeUseAgentModel")) is True
    body = schedule_opencode.prompt_body(prompt_text(task), eff, ctx.system_prompt(config, chat, project, direct=False), use_agent_model)
    session = {"openCodeSessionId": task.get("sessionId", ""), "text": task["title"]}
    result = schedule_opencode.run(config, session, workspace(task, config, chat, project), body, limits["maxMinutes"] * 60,
                                   decide=approver, on_session=_remember(task))
    if result.get("sessionId"):
        task_store.update(task["id"], {"sessionId": result["sessionId"]})
    return _outcome(result, approver)


def run_pi(task, config, chat, project, limits, *, approver: Optional[Approver] = None) -> Dict[str, Any]:
    eff = ctx.effective(config, chat, project)
    approver = approver or Approver(task, limits)
    body = {"directory": workspace(task, config, chat, project), "instructions": ctx.agent_instructions(chat, project),
            "provider": task["provider"] or eff["provider"], "model": task["model"] or eff["model"], "thinking": eff["thinking"],
            "message": prompt_text(task)}
    session = task.get("sessionId") or "task-%s-%d" % (task["id"], int(time.time()))   # Pi keeps its session by this name
    task_store.update(task["id"], {"sessionId": session})                              # so a retry continues it
    result = schedule_pi.run(session, body, limits["maxMinutes"] * 60, decide=approver)
    return _outcome(result, approver)


RUNNERS = {"opencode": run_opencode, "pi": run_pi}
