"""KDE Connect "Run command" entry that lets a phone ask KDE AI Chat (see kdeaichat/kdeconnect.py).

KDE Connect's Run-command plugin keeps each paired device's commands in
``~/.config/kdeconnect/<deviceId>/kdeconnect_runcommand/config`` (a QSettings ini file) under the key
``commands``: a QByteArray holding a JSON object ``{"<id>": {"name": "...", "command": "..."}}`` (the plugin reads
it with ``getByteArray("commands")``; the phone lists the names and a tap runs the command through ``sh -c``).
QSettings writes that value as ``commands="@ByteArray({\\"id\\":{...}})"`` (quoted because it holds commas and
quotes); a bare ``commands=@ByteArray({...})`` or plain JSON is read too.

Only our own entry (the id ENTRY_ID) is ever added, replaced or removed; the user's other commands, and the
other lines of the file, are kept as they were. A file whose commands cannot be read is left alone (an error
is reported). The file is rewritten atomically. The phone has to fetch the list again to see a change.

``KDEAICHAT_KDECONNECT_CONFIG_DIR`` replaces ~/.config/kdeconnect (tests).
"""
import json
import os
import re
import shlex
import sys
from typing import Any, Dict, List, Optional

from kdeaichat import common

ENTRY_ID = "kdeaichat-ask"
ENTRY_NAME = "Ask KDE AI Chat"
_DEVICE = re.compile(r"^[A-Za-z0-9_]{1,128}\Z")
_KEY = "commands"


def config_dir() -> str:
    override = os.environ.get("KDEAICHAT_KDECONNECT_CONFIG_DIR")
    if override:
        return override
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
    return os.path.join(base, "kdeconnect")


def ask_command() -> str:
    """What the phone runs: copy the clipboard text into a new chat's message box (never sends it)."""
    script = os.path.join(os.path.dirname(os.path.dirname(os.path.realpath(__file__))), "scripts", "kdeaichat-ask")
    python = sys.executable if os.path.isabs(sys.executable or "") else "python3"
    return "%s %s --clipboard" % (shlex.quote(python), shlex.quote(script))


def device_ids() -> List[str]:
    """Paired devices that have a folder here (the trusted list is used when there is one)."""
    folder = config_dir()
    try:
        names = sorted(n for n in os.listdir(folder) if _DEVICE.match(n) and os.path.isdir(os.path.join(folder, n)))
    except OSError:
        return []
    try:
        with open(os.path.join(folder, "trusted_devices"), encoding="utf-8") as f:
            trusted = set(re.findall(r"^\[([A-Za-z0-9_]+)\]", f.read(), re.M))
        return [n for n in names if n in trusted]
    except OSError:
        return names


def config_path(device: str) -> str:
    return os.path.join(config_dir(), device, "kdeconnect_runcommand", "config")


def _unquote(value: str) -> str:
    value = value.strip()
    if len(value) >= 2 and value[0] == '"' and value[-1] == '"':
        return re.sub(r"\\(.)", lambda m: m.group(1), value[1:-1])
    return value


def parse_commands(lines: List[str]) -> Optional[Dict[str, Any]]:
    """The commands object of a config file's lines; {} when there is none; None when unreadable."""
    for line in lines:
        if line.startswith(_KEY + "="):
            text = _unquote(line.split("=", 1)[1].rstrip("\n"))
            if text.startswith("@ByteArray(") and text.endswith(")"):
                text = text[len("@ByteArray("):-1]
            try:
                data = json.loads(text)
            except ValueError:
                return None
            return data if isinstance(data, dict) else None
    return {}


def format_line(commands: Dict[str, Any]) -> str:
    text = "@ByteArray(" + json.dumps(commands, separators=(",", ":")) + ")"
    return _KEY + '="' + text.replace("\\", "\\\\").replace('"', '\\"') + '"\n'


def _read_lines(path: str) -> List[str]:
    try:
        with open(path, encoding="utf-8") as f:
            return f.read().splitlines(keepends=True)
    except FileNotFoundError:
        return []


def is_present(device: str) -> bool:
    commands = parse_commands(_read_lines(config_path(device)))
    return isinstance(commands, dict) and ENTRY_ID in commands


def set_entry(device: str, add: bool) -> None:
    """Adds (or refreshes) our command for one device, or removes it. Raises ValueError/OSError."""
    if not _DEVICE.match(device):
        raise ValueError("not a device id")
    path = config_path(device)
    lines = _read_lines(path)
    commands = parse_commands(lines)
    if commands is None:
        raise ValueError("its command list could not be read, so it was left as it is")
    if add:
        commands[ENTRY_ID] = {"name": ENTRY_NAME, "command": ask_command()}
    elif ENTRY_ID in commands:
        del commands[ENTRY_ID]
    else:
        return
    new = format_line(commands)
    out, done = [], False
    for line in lines:
        if line.startswith(_KEY + "="):
            if not done:
                out.append(new)
            done = True
        else:
            out.append(line)
    if not done:
        if not out:
            out = ["[General]\n"]
        elif not out[-1].endswith("\n"):
            out[-1] += "\n"
        out.append(new)
    common.atomic_write_text(path, "".join(out), 0o600)


def apply(action: str, names: Optional[Dict[str, str]] = None) -> Dict[str, Any]:
    """Runs add/remove on every paired device (status changes nothing). Returns what the page shows."""
    names = names or {}
    errors: List[str] = []
    devices = []
    for device in device_ids():
        label = names.get(device) or device
        try:
            if action in ("add", "remove"):
                set_entry(device, action == "add")
        except (OSError, ValueError) as error:
            errors.append("%s: %s" % (label, error))
        devices.append({"id": device, "name": label, "present": is_present(device)})
    return {"command": ask_command(), "devices": devices, "errors": errors}
