"""The keys the desktop-wide shortcuts have right now (Settings -> Desktop integration, the Features texts).

The widget's desktop shortcuts are ``.desktop`` files (kdeaichat/desktop_integration.py) that carry a default key
in ``X-KDE-Shortcuts=``. Plasma's global-shortcut service (kglobalacceld) owns them: the user changes them in
System Settings -> Keyboard -> Shortcuts, and the choice is kept in ``~/.config/kglobalshortcutsrc``::

    [services][kdeaichat-ask-selection.desktop]
    _launch=Meta+Alt+A\tCtrl+F9,Meta+Alt+A,Ask KDE AI Chat about the selected text

The first of the three comma-separated fields is what is in use (several keys are separated by a tab; ``none``
means no key), the second the default. This module only reads that file; it never writes it.

  desktop_shortcuts      {} -> {"type": "desktop_shortcuts", "shortcuts": {id: {"keys": str, "default": str, "changed": bool}}}
                         several keys are joined with " or " (a key the user removed gives "")
  open_shortcut_settings {} -> {"type": "shortcut_settings", "ok": bool}   (System Settings, Shortcuts page)

The ids are "selection", "screenshot", "action1" ... "action5" and "krunner" (KDE's own, read only).
"""
import configparser
import json
import os
import re
import shutil
import subprocess
from typing import Any, Dict, List

from kdeaichat import desktop_integration as di

# id -> (desktop file, the keys it ships with). KRunner's own shortcut is KDE's, not ours: it is only read, so
# the texts that say "open KRunner" can name the key in use.
SHORTCUTS: Dict[str, Any] = {
    "selection": (di.SELECTION_FILE, [di.DEFAULT_SHORTCUT]),
    "screenshot": (di.SCREENSHOT_FILE, [di.SCREENSHOT_SHORTCUT]),
    "krunner": ("org.kde.krunner.desktop", ["Alt+Space", "Alt+F2"]),
}
for _number in range(1, di.ACTION_COUNT + 1):
    SHORTCUTS["action%d" % _number] = (di.action_file(_number), ["Meta+Alt+%d" % _number])


def rc_path() -> str:
    """kglobalshortcutsrc (KDEAICHAT_KGLOBALSHORTCUTS replaces it in tests and dev runs)."""
    override = os.environ.get("KDEAICHAT_KGLOBALSHORTCUTS")
    if override:
        return override
    config = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
    return os.path.join(config, "kglobalshortcutsrc")


def _fields(value: str) -> List[str]:
    """The comma-separated fields of a KConfig list value (a backslash and a comma is a comma inside a field)."""
    parts = re.split(r"(?<!\\),", value)
    return [p.replace("\\,", ",") for p in parts]


def _split_keys(text: str) -> List[str]:
    """The keys of one field: separated by a tab (KConfig writes it as a backslash and t)."""
    keys = []
    for key in re.split(r"\t|\\t", text):
        key = key.strip()
        if key and key.lower() != "none":
            keys.append(key)
    return keys


def _read_rc(path: str) -> "configparser.RawConfigParser":
    parser = configparser.RawConfigParser(strict=False, interpolation=None)
    parser.optionxform = str  # type: ignore[assignment,method-assign]  # key names are case-sensitive
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            parser.read_file(handle)
    except (OSError, configparser.Error):
        return configparser.RawConfigParser(strict=False, interpolation=None)
    return parser


def live_keys(path: str = "") -> Dict[str, Dict[str, Any]]:
    """The keys in use for every desktop shortcut of the widget; the default for one the file does not list."""
    parser = _read_rc(path or rc_path())
    out: Dict[str, Dict[str, Any]] = {}
    for shortcut_id, (desktop, defaults) in SHORTCUTS.items():
        keys = list(defaults)
        # The header [services][x.desktop] is one section name to configparser: "services][x.desktop".
        section = "services][%s" % desktop
        if parser.has_option(section, "_launch"):
            fields = _fields(parser.get(section, "_launch"))
            if fields and fields[0].strip() != "":
                keys = _split_keys(fields[0])
        out[shortcut_id] = {"keys": " or ".join(keys), "default": " or ".join(defaults), "changed": keys != defaults}
    return out


def cmd_desktop_shortcuts(payload: Dict[str, Any]) -> None:
    print(json.dumps({"type": "desktop_shortcuts", "shortcuts": live_keys()}), flush=True)


def settings_command() -> List[str]:
    """The command that opens System Settings on the Shortcuts page, or []."""
    for argv in (["kcmshell6", "kcm_keys"], ["systemsettings", "kcm_keys"], ["systemsettings6", "kcm_keys"]):
        if shutil.which(argv[0]):
            return argv
    return []


def cmd_open_shortcut_settings(payload: Dict[str, Any]) -> None:
    argv = settings_command()
    ok = False
    if argv:
        try:
            subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             start_new_session=True)
            ok = True
        except OSError:
            ok = False
    print(json.dumps({"type": "shortcut_settings", "ok": ok}), flush=True)


COMMANDS = {"desktop_shortcuts": cmd_desktop_shortcuts, "open_shortcut_settings": cmd_open_shortcut_settings}
