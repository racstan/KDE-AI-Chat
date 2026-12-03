"""The clipboard through Klipper, Plasma's clipboard service, when no clipboard tool is installed.

wl-clipboard (Wayland) and xclip or xsel (X11) are not installed by default on many Plasma systems. Klipper
always is: it runs inside plasmashell and offers the clipboard on the session bus (org.kde.klipper,
/klipper, getClipboardContents and setClipboardContents). The text goes over the user's own session bus,
never on a command line. Klipper has no primary selection call, so the selection falls back to the
clipboard (selection.py says so to the user). Text only: pictures still need a clipboard tool.
"""
from typing import Optional

from kdeaichat import minidbus

SERVICE, PATH, IFACE = "org.kde.klipper", "/klipper", "org.kde.klipper.klipper"
TIMEOUT = 3.0
connect = minidbus.Connection  # tests replace it


def get(max_chars: int = 150000) -> Optional[str]:
    """The clipboard text, "" when empty, None when Klipper can't be reached."""
    try:
        conn = connect()
    except (OSError, minidbus.DBusError):
        return None
    try:
        reply = conn.call(SERVICE, PATH, IFACE, "getClipboardContents", timeout=TIMEOUT)
        text = reply.body[0] if reply.body and isinstance(reply.body[0], str) else ""
        return text[:max_chars]
    except (OSError, minidbus.DBusError):
        return None
    finally:
        conn.close()


def set_text(text: str) -> bool:
    """Puts text on the clipboard; False when Klipper can't be reached."""
    try:
        conn = connect()
    except (OSError, minidbus.DBusError):
        return False
    try:
        conn.call(SERVICE, PATH, IFACE, "setClipboardContents", "s", (text,), timeout=TIMEOUT)
        return True
    except (OSError, minidbus.DBusError):
        return False
    finally:
        conn.close()
