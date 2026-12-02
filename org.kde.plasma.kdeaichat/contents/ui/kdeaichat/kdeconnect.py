"""KDE Connect (Settings -> Features -> KDE Connect): send a message to a phone, and ask from the phone.

  kdeconnect_installed  {}                   -> {"type": "kdeconnect_installed", "installed": bool}
  kdeconnect_devices    {}                   -> {"type": "kdeconnect_devices", "installed": bool, "devices": [{id, name}], "error": str}
  kdeconnect_share_text {device, text}       -> {"type": "kdeconnect_share", "ok": bool, "error": str}
  kdeconnect_commands   {action: status|add|remove}
                                             -> {"type": "kdeconnect_commands", "command": str, "devices": [{id, name, present}], "errors": [str]}

Devices: ``kdeconnect-cli -a --id-name-only`` lists the available ones (paired and reachable), one
"<id> <name>" per line. Ids are checked against ``[A-Za-z0-9_]+`` before they go anywhere.

Sharing: the text goes to ``org.kde.kdeconnect.device.share.shareText`` over D-Bus (kdeaichat/dbus_min.py), not
to ``kdeconnect-cli --share-text``: that takes the text as an argument, which every local user could read
in the process list, and the tool has no way to read it from standard input or a file (no standard D-Bus tool
does either: gdbus, busctl and qdbus all take arguments). So the call is made with kdeaichat/minidbus.py, the
stdlib D-Bus client the helper already has. The payload file the widget writes for this command is private (the
runtime folder), and the text is capped at MAX_TEXT.

Ask from the phone: see kdeaichat/kdeconnect_run.py (the "Run command" entry). ``KDEAICHAT_KDECONNECT_CLI``
replaces the kdeconnect-cli binary and ``KDEAICHAT_KDECONNECT_BUS`` the D-Bus address (tests use fakes).
"""
import json
import os
import re
import shutil
import subprocess
from typing import Any, Dict, List, Optional

from kdeaichat import kdeconnect_run, minidbus

MAX_TEXT = 50000
TIMEOUT = 10
ID_PATTERN = re.compile(r"^[A-Za-z0-9_]{1,128}\Z")


def cli_path() -> Optional[str]:
    override = os.environ.get("KDEAICHAT_KDECONNECT_CLI")
    if override:
        return override if os.path.isfile(override) and os.access(override, os.X_OK) else None
    return shutil.which("kdeconnect-cli")


def valid_id(value: Any) -> bool:
    return isinstance(value, str) and ID_PATTERN.match(value) is not None


def parse_devices(output: str) -> List[Dict[str, str]]:
    """Devices from `--id-name-only` output: "<id> <name>" lines. Lines without a valid id (such as
    "0 devices found") are skipped."""
    devices: List[Dict[str, str]] = []
    for line in output.splitlines():
        if re.match(r"^\d+ devices? found\s*\Z", line):
            continue
        parts = line.strip().split(None, 1)
        if len(parts) == 2 and valid_id(parts[0]):
            devices.append({"id": parts[0], "name": parts[1].strip()[:100]})
    return devices


def list_devices(flag: str = "-a") -> Dict[str, Any]:
    cli = cli_path()
    if not cli:
        return {"installed": False, "devices": [], "error": "KDE Connect is not installed (kdeconnect-cli was not found)."}
    try:
        done = subprocess.run([cli, flag, "--id-name-only"], capture_output=True, text=True, timeout=TIMEOUT,
                              check=False, stdin=subprocess.DEVNULL)
    except (OSError, subprocess.SubprocessError):
        return {"installed": True, "devices": [], "error": "KDE Connect did not answer."}
    if done.returncode != 0:
        return {"installed": True, "devices": [], "error": "KDE Connect did not answer."}
    return {"installed": True, "devices": parse_devices(done.stdout), "error": ""}


def share_text(device: Any, text: Any) -> Dict[str, Any]:
    if not valid_id(device):
        return {"ok": False, "error": "That is not a valid phone."}
    if not isinstance(text, str) or not text.strip():
        return {"ok": False, "error": "There is no text to send."}
    if len(text) > MAX_TEXT:
        return {"ok": False, "error": "The text is too long to send (at most %d characters)." % MAX_TEXT}
    if "\0" in text:
        return {"ok": False, "error": "The text has a character that cannot be sent."}
    address = os.environ.get("KDEAICHAT_KDECONNECT_BUS") or None
    try:
        conn = minidbus.Connection(address)
        try:
            conn.call("org.kde.kdeconnect", "/modules/kdeconnect/devices/%s/share" % device, "org.kde.kdeconnect.device.share",
                      "shareText", "s", (text,), timeout=TIMEOUT)
        finally:
            conn.close()
    except minidbus.DBusError as error:
        return {"ok": False, "error": _explain(str(error))}
    except (OSError, ValueError) as error:
        return {"ok": False, "error": "Could not reach KDE Connect (%s)." % error.__class__.__name__}
    return {"ok": True, "error": ""}


def _explain(error: str) -> str:
    """Plain words for what the bus said ("org.freedesktop.DBus.Error.UnknownObject: ...")."""
    if "ServiceUnknown" in error or "NameHasNoOwner" in error:
        return "KDE Connect is not running."
    if "UnknownObject" in error or "UnknownMethod" in error or "UnknownInterface" in error:
        return "That phone is not connected right now."
    return "KDE Connect could not send it."


def cmd_kdeconnect_installed(payload: Dict[str, Any]) -> None:
    print(json.dumps({"type": "kdeconnect_installed", "installed": cli_path() is not None}), flush=True)


def cmd_kdeconnect_devices(payload: Dict[str, Any]) -> None:
    print(json.dumps(dict(list_devices(), type="kdeconnect_devices")), flush=True)


def cmd_kdeconnect_share_text(payload: Dict[str, Any]) -> None:
    print(json.dumps(dict(share_text(payload.get("device"), payload.get("text")), type="kdeconnect_share")), flush=True)


def cmd_kdeconnect_commands(payload: Dict[str, Any]) -> None:
    names = {d["id"]: d["name"] for d in list_devices("-l")["devices"]}
    result = kdeconnect_run.apply(str(payload.get("action", "status")), names)
    print(json.dumps(dict(result, type="kdeconnect_commands")), flush=True)


COMMANDS = {"kdeconnect_installed": cmd_kdeconnect_installed, "kdeconnect_devices": cmd_kdeconnect_devices,
            "kdeconnect_share_text": cmd_kdeconnect_share_text, "kdeconnect_commands": cmd_kdeconnect_commands}
