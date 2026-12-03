"""Quick actions on selected text: putting the result on the clipboard.

The widget asks the AI (chat/QuickActions.qml) and hands the answer to this module:

  quick_action_copy  {text} -> {"type": "quick_action_copied", "ok": bool, "tool": str}

The text goes in a private payload file like every helper command, and to the clipboard tool on its
standard input, never on a command line. Tools: ``wl-copy`` on Wayland, ``xclip`` or ``xsel`` on X11,
found on PATH, else Klipper over D-Bus (kdeaichat/klipper_clip.py) (``KDEAICHAT_SELECTION_PATH`` replaces the PATH used: tests use fake tools). Nothing keeps or
logs the text. There is no "replace the selection in place": that needs a daemon with input-injection rights
or a permission prompt each time, so the result is copied and the user pastes it.
"""
import json
import os
import shutil
import subprocess
from typing import Any, Dict, List

TIMEOUT = 5
MAX_BYTES = 1000000


def _tools() -> List[List[str]]:
    wayland = [["wl-copy"]]
    x11 = [["xclip", "-selection", "clipboard"], ["xsel", "-b", "-i"]]
    return wayland + x11 if os.environ.get("WAYLAND_DISPLAY") else x11 + wayland


def copy(text: str) -> str:
    """Copies `text` to the clipboard; returns the tool used, or "" when none worked."""
    data = text.encode("utf-8")[:MAX_BYTES]
    path = os.environ.get("KDEAICHAT_SELECTION_PATH") or None
    for command in _tools():
        exe = shutil.which(command[0], path=path)
        if not exe:
            continue
        try:
            # The tool stays running to own the clipboard on some setups, so its output pipes must not be waited on.
            proc = subprocess.Popen([exe] + command[1:], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,
                                    stderr=subprocess.DEVNULL, start_new_session=True)
            try:
                proc.stdin.write(data)  # type: ignore[union-attr]
                proc.stdin.close()  # type: ignore[union-attr]
            except OSError:
                pass
            try:
                code = proc.wait(timeout=TIMEOUT)
            except subprocess.TimeoutExpired:
                code = 0  # still running: it holds the selection (xclip, xsel)
            if code == 0:
                return command[0]
        except (OSError, subprocess.SubprocessError):
            continue
    if not path:
        # No clipboard tool installed (common on Plasma): Klipper takes the text over the session bus.
        from kdeaichat import klipper_clip
        if klipper_clip.set_text(text[:MAX_BYTES]):
            return "klipper"
    return ""


def cmd_quick_action_copy(payload: Dict[str, Any]) -> None:
    text = payload.get("text")
    tool = copy(text) if isinstance(text, str) and text.strip() else ""
    print(json.dumps({"type": "quick_action_copied", "ok": bool(tool), "tool": tool}), flush=True)


COMMANDS = {"quick_action_copy": cmd_quick_action_copy}
