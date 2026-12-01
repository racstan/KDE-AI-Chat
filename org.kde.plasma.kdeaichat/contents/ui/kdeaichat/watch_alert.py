"""Tells the user a watch has news: a line in a chat, and a desktop notification.

- **Chat:** one assistant message in the chat that created the watch (the widget merges it like a
  scheduled run: schedule_chat.deliver). There is no separate "Watches" chat: the helper cannot create
  chats, and the answer belongs where the question was asked. A watch with no chat, or whose chat was
  deleted, only notifies.
- **Notification:** with the widget running it shows "<watch name>: <what happened>" with an "Open page"
  button (chat/Notifier.qml watchAlert); otherwise this job sends it over D-Bus (schedule_notify.send,
  no buttons). ``notify-send`` is only the fallback and gets a generic line.
- **Incognito:** a watch made in an incognito chat has no chat line, and its notification says only that
  a watched page has news: no name, address or result.
"""
import time
from typing import Any, Dict

from kdeaichat import applet_config, schedule_chat, schedule_notify

GENERIC = "A watched page has news"


def _line(watch: Dict[str, Any], text: str, run_id: str) -> Dict[str, Any]:
    stamp = time.strftime("%H:%M")
    name = str(watch.get("name") or "Watch")
    return {"id": "watch-%s-a" % run_id, "role": "assistant", "content": "**%s**: %s.\n\n[Open page](%s)" % (name, text, watch["url"]),
            "reasoning": "", "time": stamp, "at": int(time.time() * 1000), "model": "", "scheduled": True,
            "scheduleName": "Watch: " + name, "scheduleId": watch["id"], "scheduleRunId": run_id}


def deliver(watch: Dict[str, Any], text: str) -> Dict[str, Any]:
    """Sends the alert; returns {chat: bool, notified: "widget"|"job"|"none"}. Never raises."""
    incognito = watch.get("incognito") is True
    wants = watch.get("notify", True) is not False
    out = {"chat": False, "notified": "none"}
    widget = False
    if not incognito and watch.get("chatId"):
        try:
            ref = schedule_chat.find_chat(str(watch["chatId"]))
            config = applet_config.applet_settings(ref["appletId"]) if ref else None
            if ref and config is not None:
                widget = schedule_notify.plasma_running() and config.get("_configFile", "").endswith("plasma-org.kde.plasma.desktop-appletsrc")
                run_id = "%s-%d" % (watch["id"], int(time.time() * 1000))
                entry = {"scheduleId": watch["id"], "scheduleName": watch.get("name") or "Watch", "notify": wants and widget,
                         "notified": not widget, "watchUrl": watch["url"], "watchText": text}
                schedule_chat.deliver(ref, run_id, [_line(watch, text, run_id)], entry)
                out["chat"] = True
        except (OSError, ValueError):
            widget = False
    if wants and widget and out["chat"]:
        out["notified"] = "widget"
    elif wants:
        title = "Web page watch" if incognito else str(watch.get("name") or "Web page watch")
        shown = schedule_notify.send(title, GENERIC if incognito else text, fallback_body=GENERIC)
        out["notified"] = "job" if shown else "none"
    return out
