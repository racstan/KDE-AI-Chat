"""The pop-out chat window (chat/PopOut.qml): keep it above other windows, and put it back where it was.

  popout_window  {title, keepAbove?: bool, position?: {x, y}, wait?: bool}
      -> {"ok", "found", "x", "y", "width", "height", "keepAbove", "error"}

On Wayland an app can neither keep its own window above others nor place it, so this asks KWin: it loads a
short KWin script (KWin's D-Bus scripting interface, the same on Wayland and X11), which finds the widget's
window, sets "keep above" and the position when they are given, and answers with the window's place by
calling back over D-Bus to this process's own unique bus name. The script is unloaded and its file removed
straight away; nothing stays behind in KWin.

The window is the one whose caption is ``title`` and that belongs to the process hosting the widget
(plasmashell, or plasmoidviewer and plasmawindowed in development), found among this process's parents.
A position is used only when it lies on a screen that exists now (a monitor may have been unplugged).
``wait``: when the window is not there yet (just opened), the script waits for it, up to WAIT seconds.
"""
import json
import os
import secrets
from typing import Any, Dict, Optional

from kdeaichat import minidbus, private_payload

HOSTS = ("plasmashell", "plasmoidviewer", "plasmawindowed")
INTERFACE = "org.kdeaichat.PopOut"
WAIT = 3.0
QUICK = 1.5
connect = minidbus.Connection  # tests replace it

SCRIPT = r"""(function () {
var P = %s;
function send(o) { callDBus(P.bus, "/", P.iface, "result", JSON.stringify(o)); }
function match(w) {
    if (!w || w.caption !== P.title || !w.normalWindow) return false;
    return P.pid > 0 ? w.pid === P.pid : P.hosts.indexOf(String(w.resourceClass)) >= 0;
}
function onScreen(x, y) {
    var s = workspace.screens;
    for (var i = 0; i < s.length; i++) {
        var r = s[i].geometry;
        if (x >= r.x && x < r.x + r.width && y >= r.y && y < r.y + r.height) return true;
    }
    return false;
}
function apply(w) {
    var g = w.frameGeometry;
    if (P.position && onScreen(P.position.x + 20, P.position.y + 20))
        w.frameGeometry = {x: P.position.x, y: P.position.y, width: g.width, height: g.height};
    if (P.keepAbove !== null) w.keepAbove = P.keepAbove;
    g = w.frameGeometry;
    send({found: true, x: Math.round(g.x), y: Math.round(g.y), width: Math.round(g.width), height: Math.round(g.height), keepAbove: w.keepAbove});
}
var list = workspace.windowList();
for (var i = 0; i < list.length; i++)
    if (match(list[i])) { apply(list[i]); return; }
if (!P.wait) { send({found: false}); return; }
workspace.windowAdded.connect(function (w) { if (match(w)) apply(w); });
})();
"""


def host_pid() -> int:
    """The pid of the plasmashell (or dev host) this helper runs under, 0 when none is found."""
    forced = os.environ.get("KDEAICHAT_POPOUT_PID", "")
    if forced.isdigit():
        return int(forced)
    pid = os.getppid()
    for _ in range(12):
        if pid <= 1:
            return 0
        try:
            with open("/proc/%d/comm" % pid, encoding="utf-8") as f:
                if f.read().strip() in HOSTS:
                    return pid
            with open("/proc/%d/stat" % pid, encoding="utf-8") as f:
                pid = int(f.read().rsplit(")", 1)[1].split()[1])
        except (OSError, ValueError, IndexError):
            return 0
    return 0


def _int(value: Any) -> Optional[int]:
    if isinstance(value, bool) or not isinstance(value, (int, float)) or abs(value) > 100000:
        return None
    return int(value)


def params(payload: Dict[str, Any], bus: str, pid: int) -> Dict[str, Any]:
    """The script's parameters, checked. ValueError for a payload that can't be used."""
    title = payload.get("title")
    if not isinstance(title, str) or not title.strip() or len(title) > 200:
        raise ValueError("a window title is needed")
    keep = payload.get("keepAbove")
    if keep is not None and not isinstance(keep, bool):
        raise ValueError("keepAbove must be true or false")
    position = None
    raw = payload.get("position")
    if isinstance(raw, dict):
        x, y = _int(raw.get("x")), _int(raw.get("y"))
        if x is not None and y is not None:
            position = {"x": x, "y": y}
    return {"bus": bus, "iface": INTERFACE, "title": title, "pid": pid, "hosts": list(HOSTS),
            "keepAbove": keep, "position": position, "wait": payload.get("wait") is True}


def script_text(p: Dict[str, Any]) -> str:
    # ensure_ascii: every character outside ASCII (a title in any script, U+2028) is a \\u escape.
    return SCRIPT % json.dumps(p, ensure_ascii=True)


def run(payload: Dict[str, Any]) -> Dict[str, Any]:
    try:
        conn = connect()
    except (OSError, minidbus.DBusError) as exc:
        return {"ok": False, "found": False, "error": "The session bus could not be reached: %s" % exc}
    path = ""
    plugin = "kdeaichat-popout-%s" % secrets.token_hex(6)
    try:
        p = params(payload, conn.unique_name, host_pid())
        folder = private_payload.runtime_dir()
        os.makedirs(folder, mode=0o700, exist_ok=True)
        path = os.path.join(folder, plugin + ".js")
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(script_text(p))
        sid = conn.call("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "loadScript", "ss", (path, plugin)).body[0]
        if not isinstance(sid, int) or sid < 0:
            return {"ok": False, "found": False, "error": "KWin did not load the window script."}
        conn.call("org.kde.KWin", "/Scripting/Script%d" % sid, "org.kde.kwin.Script", "run")
        return _answer(conn, WAIT if p["wait"] else QUICK)
    except ValueError as exc:
        return {"ok": False, "found": False, "error": str(exc)}
    except (OSError, minidbus.DBusError) as exc:
        return {"ok": False, "found": False, "error": "KWin could not be asked (is this a Plasma session?): %s" % exc}
    finally:
        try:
            conn.call("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "unloadScript", "s", (plugin,), timeout=2.0)
        except (OSError, minidbus.DBusError):
            pass
        if path:
            try:
                os.unlink(path)
            except OSError:
                pass
        conn.close()


def _answer(conn: Any, wait: float) -> Dict[str, Any]:
    import time
    deadline = time.monotonic() + wait
    while True:
        left = deadline - time.monotonic()
        message = conn.read(max(left, 0)) if left > 0 else None
        if message is None:
            return {"ok": True, "found": False}
        if message.type != minidbus.METHOD_CALL or message.interface != INTERFACE or message.member != "result":
            continue
        conn.reply(message)
        try:
            data = json.loads(message.body[0]) if message.body else {}
        except (ValueError, TypeError):
            data = {}
        if not isinstance(data, dict) or data.get("found") is not True:
            return {"ok": True, "found": False}
        out: Dict[str, Any] = {"ok": True, "found": True, "keepAbove": data.get("keepAbove") is True}
        for key in ("x", "y", "width", "height"):
            out[key] = _int(data.get(key))
        return out


def cmd_popout_window(payload: Dict[str, Any]) -> None:
    print(json.dumps(run(payload)))


COMMANDS = {"popout_window": cmd_popout_window}
