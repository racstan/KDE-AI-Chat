"""After an update: which version of the widget is installed on disk, and restarting Plasma.

Plasma keeps running the widget code it loaded at login; an update only replaces the files.
The running widget compares its own version with the one this file reads (a fresh helper
process always sees the files now on disk) and, when they differ, asks the user to restart
Plasma (chat/UpdateRestart.qml).

package_version: payload {}. Reply {version}: metadata.json's version of the package this
helper belongs to ("" when it can't be read). Nothing is written.

plasma_restart: payload {}. Restarts plasmashell through systemd, in its own session, so it
goes on after plasmashell (and the widget that asked) stops. Reply {ok, message}.
"""
import json
import os
import shutil
import subprocess
from typing import Any, Dict

# <package>/contents/ui/kdeaichat/package_info.py -> <package>/metadata.json
METADATA = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "metadata.json")
RESTART = ["systemctl", "--user", "restart", "plasma-plasmashell.service"]


def installed_version(path: str = METADATA) -> str:
    try:
        with open(path, encoding="utf-8") as f:
            meta = json.load(f)
    except (OSError, ValueError):
        return ""
    if not isinstance(meta, dict):
        return ""
    plugin = meta.get("KPlugin") if isinstance(meta.get("KPlugin"), dict) else {}
    return str(plugin.get("Version") or meta.get("Version") or "")


def cmd_package_version(payload: Dict[str, Any]) -> None:
    print(json.dumps({"version": installed_version()}))


def cmd_plasma_restart(payload: Dict[str, Any]) -> None:
    if not shutil.which(RESTART[0]):
        print(json.dumps({"ok": False, "message": "systemctl isn't available: log out and back in instead."}))
        return
    subprocess.Popen(RESTART, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                     start_new_session=True, close_fds=True)
    print(json.dumps({"ok": True, "message": ""}))


COMMANDS = {"package_version": cmd_package_version, "plasma_restart": cmd_plasma_restart}
