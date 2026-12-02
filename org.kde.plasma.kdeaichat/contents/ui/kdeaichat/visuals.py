"""Mermaid diagrams for replies: drawn to a picture in a short-lived process of their own, never in plasmashell.

  visuals_status  {}                                   -> {"type": "visuals_status", "available", "reason"}
  visuals_render  {"kind": "mermaid", "text", "theme"} -> {"type": "visuals", "ok", "path", "width", "height",
                                                          "cached", "error", "code"}

``visuals_render`` writes the page (visuals/page.html with the diagram text and the path of the bundled
mermaid.min.js filled in) to a private temporary folder, then runs ``qml6 -platform offscreen visuals/render.qml --
<page> <out.png> <scale>`` (QtWebEngine in an offscreen window; the page allows no network, see page.html and
render.qml) and waits at most TIMEOUT seconds, then kills the whole process group. The picture is cached in
``~/.local/share/kdeaichat/visuals-cache/<hash of version, theme and text>.png``: the same diagram is drawn once.
The text arrives in a private payload file (store/HelperRunner.qml), never on the command line.

Environment, for tests: ``KDEAICHAT_VISUALS_CACHE`` (cache folder), ``KDEAICHAT_VISUALS_QML`` (command that
replaces ``qml6 -platform offscreen``), ``KDEAICHAT_VISUALS_WEBENGINE_DIRS`` (folders searched for QtWebEngine,
separated like PATH) and ``KDEAICHAT_VISUALS_TIMEOUT`` (seconds).
"""
import fcntl
import hashlib
import json
import os
import re
import shlex
import shutil
import signal
import subprocess
import tempfile
import time
from typing import Any, Dict, List, Optional

MERMAID_VERSION = "11.4.1"
MAX_TEXT = 20000
TIMEOUT = 20.0
SCALE = 2
KINDS = ("mermaid",)
THEMES = ("light", "dark")
KEEP_FILES = 200
KEEP_SECONDS = 30 * 24 * 3600
_CACHED = re.compile(r"^[0-9a-f]{32}\.png\Z")
WEBENGINE_DIRS = ("/usr/lib64/qt6/qml/QtWebEngine", "/usr/lib/qt6/qml/QtWebEngine", "/usr/lib/x86_64-linux-gnu/qt6/qml/QtWebEngine")
VISUALS_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "visuals")
INSTALL_HINT = "Diagrams need Qt WebEngine for QML (on openSUSE: qt6-webengine-imports; on Fedora: qt6-qtwebengine; on Arch: qt6-webengine)."


class VisualsError(Exception):
    def __init__(self, message: str, code: str = "failed"):
        super().__init__(message)
        self.code = code


def cache_dir() -> str:
    folder = os.environ.get("KDEAICHAT_VISUALS_CACHE") or os.path.join(
        os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "kdeaichat", "visuals-cache")
    os.makedirs(folder, mode=0o700, exist_ok=True)
    return folder


def cache_key(kind: str, text: str, theme: str) -> str:
    """32 hex characters that name the picture: the same diagram text, theme and Mermaid version give the same name."""
    material = "\0".join((kind, MERMAID_VERSION, theme, str(SCALE), text))
    return hashlib.sha256(material.encode("utf-8")).hexdigest()[:32]


def renderer_command() -> Optional[List[str]]:
    override = os.environ.get("KDEAICHAT_VISUALS_QML")
    if override:
        return shlex.split(override)
    tool = shutil.which("qml6")
    return [tool, "-platform", "offscreen"] if tool else None


def webengine_present() -> bool:
    searched = os.environ.get("KDEAICHAT_VISUALS_WEBENGINE_DIRS")
    folders = searched.split(os.pathsep) if searched is not None else list(WEBENGINE_DIRS)
    return any(folder and os.path.isdir(folder) for folder in folders)


def availability() -> str:
    """"" when diagrams can be drawn, else the reason in plain words."""
    if not os.path.isfile(os.path.join(VISUALS_DIR, "mermaid", "mermaid.min.js")):
        return "The bundled Mermaid file is missing."
    if renderer_command() is None:
        return "qml6 is not installed. " + INSTALL_HINT
    if not webengine_present():
        return INSTALL_HINT
    return ""


def validate(payload: Dict[str, Any]) -> Dict[str, str]:
    kind, text, theme = payload.get("kind", "mermaid"), payload.get("text"), payload.get("theme", "light")
    if kind not in KINDS or theme not in THEMES:
        raise VisualsError("Unknown kind or theme.", "bad-payload")
    if not isinstance(text, str) or not text.strip() or len(text) > MAX_TEXT:
        raise VisualsError("The diagram text is empty or too long.", "bad-payload")
    return {"kind": kind, "text": text, "theme": theme}


def timeout() -> float:
    try:
        return float(os.environ.get("KDEAICHAT_VISUALS_TIMEOUT") or TIMEOUT)
    except ValueError:
        return TIMEOUT


def png_size(path: str) -> Optional[tuple]:
    """(width, height) of a PNG file, or None when it is not one."""
    try:
        with open(path, "rb") as f:
            head = f.read(24)
    except OSError:
        return None
    if len(head) < 24 or head[:8] != b"\x89PNG\r\n\x1a\n" or head[12:16] != b"IHDR":
        return None
    return int.from_bytes(head[16:20], "big"), int.from_bytes(head[20:24], "big")


def write_page(folder: str, text: str, theme: str) -> str:
    with open(os.path.join(VISUALS_DIR, "page.html"), encoding="utf-8") as f:
        page = f.read()
    mermaid = "file://" + os.path.join(VISUALS_DIR, "mermaid", "mermaid.min.js")
    # "<" is escaped so no text can end the script element it sits in.
    job = json.dumps({"text": text, "theme": theme}).replace("<", "\\u003c")
    page = page.replace("__MERMAID_URL__", mermaid).replace("__JOB__", job)
    path = os.path.join(folder, "page.html")
    with open(path, "w", encoding="utf-8") as f:
        f.write(page)
    return path


def _environment(folder: str) -> Dict[str, str]:
    env = dict(os.environ)
    flags = ["--disable-gpu", "--proxy-server=127.0.0.1:9", "--host-resolver-rules=MAP * ~NOTFOUND", "--disable-background-networking"]
    if os.getuid() == 0:
        flags.append("--no-sandbox")
    env.update({
        "QT_QPA_PLATFORM": "offscreen",
        "QT_QUICK_BACKEND": "software",
        "QT_FORCE_STDERR_LOGGING": "1",
        "QTWEBENGINE_CHROMIUM_FLAGS": " ".join(flags),
        "XDG_DATA_HOME": os.path.join(folder, "data"),   # the web engine's own files stay in the temporary folder
        "XDG_CACHE_HOME": os.path.join(folder, "cache"),
        "XDG_CONFIG_HOME": os.path.join(folder, "config"),
    })
    return env


def run_renderer(command: List[str], page: str, out: str, folder: str, seconds: float) -> None:
    """Runs the renderer; kills its whole process group on timeout. Raises VisualsError."""
    log = os.path.join(folder, "log.txt")
    try:
        with open(log, "wb") as log_file:
            process = subprocess.Popen(command + [os.path.join(VISUALS_DIR, "render.qml"), "--", page, out, str(SCALE)],
                                       stdin=subprocess.DEVNULL, stdout=log_file, stderr=subprocess.STDOUT,
                                       env=_environment(folder), start_new_session=True)
            try:
                process.wait(timeout=seconds)
            except subprocess.TimeoutExpired:
                _kill(process)
                raise VisualsError("Drawing the diagram took too long.", "timeout")
            finally:
                _kill(process)  # leftovers of the web engine, if any
    except OSError as error:
        raise VisualsError("The diagram program could not be started: %s" % error, "failed")
    if process.returncode != 0:
        raise VisualsError(_reason(log), "failed")


def _kill(process: "subprocess.Popen[bytes]") -> None:
    try:
        os.killpg(process.pid, signal.SIGKILL)
    except (ProcessLookupError, PermissionError):
        pass
    try:
        process.wait(timeout=5)
    except subprocess.TimeoutExpired:
        pass


def _reason(log: str) -> str:
    """The renderer's own line ("visuals: <why>"), else a general sentence."""
    try:
        with open(log, encoding="utf-8", errors="replace") as f:
            for line in f.read().splitlines():
                if "visuals: " in line:
                    return line.split("visuals: ", 1)[1][:200]
    except OSError:
        pass
    return "The diagram could not be drawn."


def prune(folder: str, now: float = 0.0) -> None:
    """Old pictures go: older than 30 days, and all but the newest KEEP_FILES."""
    try:
        files = [e for e in os.scandir(folder) if _CACHED.match(e.name) and e.is_file(follow_symlinks=False)]
    except OSError:
        return
    files.sort(key=lambda e: e.stat().st_mtime, reverse=True)
    cutoff = (now or time.time()) - KEEP_SECONDS
    for index, entry in enumerate(files):
        try:
            if index >= KEEP_FILES or entry.stat().st_mtime < cutoff:
                os.unlink(entry.path)
        except OSError:
            pass


def render(payload: Dict[str, Any]) -> Dict[str, Any]:
    job = validate(payload)
    folder = cache_dir()
    target = os.path.join(folder, cache_key(job["kind"], job["text"], job["theme"]) + ".png")
    size = png_size(target)
    if size:
        os.utime(target, None)
        return {"ok": True, "path": target, "width": size[0], "height": size[1], "cached": True}
    problem = availability()
    if problem:
        raise VisualsError(problem, "no-webengine")
    command = renderer_command() or []
    with open(os.path.join(folder, ".lock"), "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)  # one drawing at a time; the lock goes with the process
        size = png_size(target)  # another run may have drawn it while this one waited
        if size:
            return {"ok": True, "path": target, "width": size[0], "height": size[1], "cached": True}
        work = tempfile.mkdtemp(prefix="work-", dir=folder)
        try:
            page = write_page(work, job["text"], job["theme"])
            out = os.path.join(work, "out.png")
            run_renderer(command, page, out, work, timeout())
            size = png_size(out)
            if not size:
                raise VisualsError("The diagram program made no picture.", "failed")
            os.replace(out, target)
            prune(folder)
        finally:
            shutil.rmtree(work, ignore_errors=True)
    return {"ok": True, "path": target, "width": size[0], "height": size[1], "cached": False}


def cmd_visuals_status(payload: Dict[str, Any]) -> None:
    reason = availability()
    print(json.dumps({"type": "visuals_status", "available": not reason, "reason": reason}), flush=True)


def cmd_visuals_render(payload: Dict[str, Any]) -> None:
    try:
        result = render(payload)
        result.update({"type": "visuals", "error": "", "code": ""})
    except VisualsError as error:
        result = {"type": "visuals", "ok": False, "path": "", "width": 0, "height": 0, "cached": False, "error": str(error), "code": error.code}
    print(json.dumps(result), flush=True)


COMMANDS = {"visuals_status": cmd_visuals_status, "visuals_render": cmd_visuals_render}
