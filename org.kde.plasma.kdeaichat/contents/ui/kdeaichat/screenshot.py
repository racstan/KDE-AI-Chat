"""Ask about my screen: a picture of the current window, made with Spectacle, for the message box.

  screenshot_take  {mode: "window"|"screen"} -> {"type": "screenshot", "ok", "path", "error", "code"}

``kdeaichat-ask --screenshot`` (the Meta+Alt+S shortcut) and the composer button both end up in capture().
It runs ``spectacle --activewindow|--fullscreen --background --nonotify --output FILE``: the window that is
active when it runs (the shortcut leaves it active; the composer button hides the popup first). The file is
``$XDG_RUNTIME_DIR/kdeaichat_shot_<time>-<random>.png`` (that folder is private, 0700, and gone at logout; the
file is 0600). It is named like a pasted picture, so it is attached, kept and removed by the same rules
(doc_extractor.py: removed when sent or dropped, anything older than a day swept; incognito pictures go
when the chat closes). Nothing is sent: the picture only waits in the message box.
``KDEAICHAT_SCREENSHOT_PATH`` replaces the search path for spectacle (tests); the folder follows XDG_RUNTIME_DIR.
"""
import os
import re
import secrets
import shutil
import stat
import subprocess
import time
from typing import Any, Dict, Optional

from kdeaichat import private_payload

PREFIX = "kdeaichat_shot_"
NAME = re.compile(r"^kdeaichat_shot_[0-9]+-[0-9a-f]+\.png\Z")
TIMEOUT = 30
FLAGS = {"window": "--activewindow", "screen": "--fullscreen"}
INSTALL_HINT = ("Spectacle is not installed. Install it (for example 'sudo apt install kde-spectacle', "
                "'sudo dnf install spectacle' or 'sudo pacman -S spectacle') and try again.")


class ScreenshotError(Exception):
    def __init__(self, message: str, code: str = "failed"):
        super().__init__(message)
        self.code = code


def shot_dir() -> str:
    """The runtime folder, created 0700 when missing; refused when it is not ours or others can open it."""
    folder = private_payload.runtime_dir()
    os.makedirs(folder, mode=0o700, exist_ok=True)
    info = os.stat(folder)
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) & 0o077:
        raise ScreenshotError("The private runtime folder is not safe to use.", "unsafe")
    return folder


def is_screenshot(real_path: str) -> bool:
    """True for a picture made here: a regular file of ours, with our name, directly in the runtime folder."""
    try:
        if os.path.dirname(real_path) != os.path.realpath(private_payload.runtime_dir()) or not NAME.match(os.path.basename(real_path)):
            return False
        info = os.lstat(real_path)
        return stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid()
    except OSError:
        return False


def find_spectacle() -> Optional[str]:
    return shutil.which("spectacle", path=os.environ.get("KDEAICHAT_SCREENSHOT_PATH") or None)


def capture(mode: str = "window") -> str:
    """Takes the picture and returns its path. Raises ScreenshotError with a message for the user."""
    if mode not in FLAGS:
        raise ScreenshotError("Unknown screenshot mode.", "bad-mode")
    tool = find_spectacle()
    if not tool:
        raise ScreenshotError(INSTALL_HINT, "no-spectacle")
    path = os.path.join(shot_dir(), "%s%d-%s.png" % (PREFIX, time.time_ns(), secrets.token_hex(4)))
    try:
        subprocess.run([tool, FLAGS[mode], "--background", "--nonotify", "--output", path],
                       capture_output=True, timeout=TIMEOUT, check=False, stdin=subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        _discard(path)
        raise ScreenshotError("Spectacle took too long. On Wayland it may be waiting for your permission to share the screen.", "timeout")
    except OSError as error:
        raise ScreenshotError("Spectacle could not be started: %s" % error, "failed")
    try:
        if not os.path.isfile(path) or os.path.getsize(path) == 0:
            raise ScreenshotError("No picture was made. On Wayland the first capture asks for permission: allow it and try again.", "no-file")
        os.chmod(path, 0o600)
    except OSError:
        raise ScreenshotError("No picture was made.", "no-file")
    return path


def _discard(path: str) -> None:
    try:
        os.unlink(path)
    except OSError:
        pass


def cmd_screenshot_take(payload: Dict[str, Any]) -> None:
    import json
    try:
        result = {"type": "screenshot", "ok": True, "path": capture(str(payload.get("mode") or "window")), "error": "", "code": ""}
    except ScreenshotError as error:
        result = {"type": "screenshot", "ok": False, "path": "", "error": str(error), "code": error.code}
    print(json.dumps(result), flush=True)


COMMANDS = {"screenshot_take": cmd_screenshot_take}
