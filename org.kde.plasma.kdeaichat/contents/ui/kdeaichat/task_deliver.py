"""Bringing a finished background task back (docs/plan/09-topics.md, section 4).

- **Chat:** one assistant message in the chat the task came from, written like a scheduled run's reply
  (schedule_chat.deliver: the chat file plus an inbox copy the widget merges), so nothing is lost while the widget is
  closed. It holds the task's title, how it ended and the final answer (4 000 characters at most). A chat that is gone
  gets no message.
- **Notification:** only the task title and how it ended, never any of the answer. With the widget running a task
  that finished normally is announced by the widget's own notifier (the click opens the chat; the inbox entry says
  ``noPreview``); in every other case the job sends it itself over D-Bus (schedule_notify.send).
- **Incognito:** a chat of that kind can't start a task (task_store.create), and nothing is ever delivered for one.
"""
import time
from typing import Any, Dict

from kdeaichat import applet_config, schedule_chat, schedule_notify

MAX_ANSWER = 4000
HEADINGS = {"done": "Task finished", "failed": "Task failed", "stopped": "Task stopped"}


def message_text(task: Dict[str, Any]) -> str:
    state = task.get("state", "")
    parts = ["**%s: %s**" % (HEADINGS.get(state, "Task ended"), task.get("title", ""))]
    detail = str(task.get("error") if state == "failed" else task.get("statusText") or "").strip()
    if detail:
        parts.append(detail)
    answer = str(task.get("result") or "").strip()
    if answer:
        parts.append(answer[:MAX_ANSWER] + ("\n\n_The answer was shortened; open the task for the rest._" if len(answer) > MAX_ANSWER else ""))
    parts.append("_Open the task in the Tasks list for its notes and log._")
    return "\n\n".join(parts)


def _line(task: Dict[str, Any], run_id: str) -> Dict[str, Any]:
    return {"id": "task-%s-a" % run_id, "role": "assistant", "content": message_text(task), "reasoning": "",
            "time": time.strftime("%H:%M"), "at": int(time.time() * 1000), "model": task.get("model", ""), "scheduled": True,
            "scheduleName": "Task: " + str(task.get("title", "")), "scheduleId": task["id"], "scheduleRunId": run_id}


def deliver(task: Dict[str, Any]) -> Dict[str, Any]:
    """Writes the chat message and notifies; returns {chat: bool, notified: "widget" | "job" | "none"}. Never raises."""
    out = {"chat": False, "notified": "none"}
    chat_id = str(task.get("chatId") or "")
    if chat_id.startswith("s-incognito-"):
        return out
    state = task.get("state")
    ok = state == "done"
    widget = False
    config: Dict[str, Any] = {}
    if chat_id:
        try:
            ref = schedule_chat.find_chat(chat_id)
            config = (applet_config.applet_settings(ref["appletId"]) if ref else None) or {}
            if ref and config:
                widget = schedule_notify.plasma_running() and config.get("_configFile", "").endswith("plasma-org.kde.plasma.desktop-appletsrc")
                run_id = "%s-%d" % (task["id"], int(time.time() * 1000))
                wants = ok and widget and config.get("notifyOnScheduled", True) is not False
                entry = {"scheduleId": task["id"], "scheduleName": str(task.get("title", "")), "notify": wants, "notified": not wants,
                         "noPreview": True}
                schedule_chat.deliver(ref, run_id, [_line(task, run_id)], entry)
                out["chat"] = True
                if wants:
                    out["notified"] = "widget"
        except (OSError, ValueError):
            pass
    if out["notified"] == "none" and config.get("notifyOnScheduled", True) is not False:
        title = str(task.get("title") or "Task")
        text = {"done": "%s is ready", "failed": "%s failed", "stopped": "%s was stopped"}.get(state, "%s ended") % title
        if schedule_notify.send(text, "", error=state == "failed", fallback_body="A task has ended"):
            out["notified"] = "job"
    return out
