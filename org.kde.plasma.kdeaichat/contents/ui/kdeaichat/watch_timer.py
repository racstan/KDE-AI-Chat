"""The one systemd user timer that checks all due watches (``kdeaichat-watch.timer``).

Every 15 minutes it starts ``kde_ai_helper.py watch_check`` (all watches that are due; the intervals and the
back-off are in watches.json, not in systemd). It exists only while the feature is on and at least one watch is
active; otherwise it is stopped and its files are deleted. Same unit folder, ``systemctl`` and test overrides as
schedule_units.py (``KDEAICHAT_UNIT_DIR``, ``KDEAICHAT_SYSTEMCTL``).
"""
import os
from typing import Any, Callable, Dict, List, Optional

from kdeaichat import schedule_units
from kdeaichat.common import atomic_write_text
from kdeaichat.schedule_calendar import HEADER, _exec_quote, helper_path, python_path

NAME = "kdeaichat-watch"
EVERY = "15min"


def wanted(store: Dict[str, Any]) -> bool:
    return store.get("enabled") is True and any(w.get("enabled", True) is not False for w in store.get("watches", []))


def service_text(helper: Optional[str] = None, python: Optional[str] = None) -> str:
    exec_start = f"{_exec_quote(python or python_path())} {_exec_quote(helper or helper_path())} watch_check"
    return "\n".join([HEADER.rstrip("\n"), "[Unit]", "Description=KDE AI Chat web page watches", "",
                      "[Service]", "Type=oneshot", f"ExecStart={exec_start}", "TimeoutStartSec=10min", ""])


def timer_text() -> str:
    return "\n".join([HEADER.rstrip("\n"), "[Unit]", "Description=KDE AI Chat web page watches (every 15 minutes)", "",
                      "[Timer]", "OnBootSec=5min", f"OnUnitActiveSec={EVERY}", "AccuracySec=1min", f"Unit={NAME}.service", "",
                      "[Install]", "WantedBy=timers.target", ""])


def _read(path: str) -> Optional[str]:
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except OSError:
        return None


def sync(store: Dict[str, Any], *, directory: Optional[str] = None, run: Optional[Callable[[List[str]], int]] = None,
         helper: Optional[str] = None, python: Optional[str] = None) -> Dict[str, Any]:
    """Installs, refreshes or removes the timer to match ``store``; returns {timer: bool, changed: bool, errors: []}."""
    directory = directory or schedule_units.unit_dir()
    run = run or schedule_units.systemctl
    timer_path = os.path.join(directory, NAME + ".timer")
    service_path = os.path.join(directory, NAME + ".service")
    errors: List[str] = []
    if not wanted(store):
        present = os.path.lexists(timer_path) or os.path.lexists(service_path)
        if present:
            run(["disable", "--now", NAME + ".timer"])
            for path in (timer_path, service_path):
                try:
                    os.remove(path)
                except FileNotFoundError:
                    pass
            if run(["daemon-reload"]) != 0:
                errors.append("systemctl --user daemon-reload failed")
        return {"timer": False, "changed": present, "errors": errors}
    changed = False
    for path, text in ((service_path, service_text(helper, python)), (timer_path, timer_text())):
        if _read(path) != text:
            atomic_write_text(path, text, mode=0o644)
            changed = True
    if changed and run(["daemon-reload"]) != 0:
        errors.append("systemctl --user daemon-reload failed")
    if run(["enable", "--now", NAME + ".timer"]) != 0:
        errors.append("could not start " + NAME + ".timer")
    return {"timer": True, "changed": changed, "errors": errors}
