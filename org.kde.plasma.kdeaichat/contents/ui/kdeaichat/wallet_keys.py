"""Saves the settings page's provider keys in KWallet when OK or Apply is pressed.

The settings page keeps changed keys as a draft until then (config/WalletDraft.qml). On OK the
dialog closes at once, which would cut off D-Bus calls the page makes itself, so the page hands
the keys to this command: the helper process keeps running after the dialog is gone.

The keys come in the private payload file (never on a command line) and go to kwalletd over
D-Bus with minidbus (busctl would put them in its arguments). Nothing here prints, logs or
writes a key anywhere else. Same place as store/Wallet.qml: the network wallet, the folder
the page names ("KDEAIChat", or "KDEAIChat-dev" in dev runs), entry = provider id.
"""
import json
import re
from typing import Any, Dict, List

from kdeaichat import minidbus

SERVICE = "org.kde.kwalletd6"
PATH = "/modules/kwalletd6"
IFACE = "org.kde.KWallet"
APP_ID = "org.kde.plasma.kdeaichat"
FOLDERS = ("KDEAIChat", "KDEAIChat-dev")
_ID = re.compile(r"^[A-Za-z0-9_.-]{1,80}\Z")
_BAD = re.compile(r"[\x00-\x1f\x7f]")
MAX_KEYS = 64
MAX_KEY_LENGTH = 4096

# Tests replace it with a fake connection.
connect = minidbus.Connection


def _valid(payload: Dict[str, Any]) -> "tuple[str, Dict[str, str]]":
    folder = str(payload.get("folder") or "")
    if folder not in FOLDERS:
        raise ValueError("Unknown wallet folder.")
    raw = payload.get("keys")
    if not isinstance(raw, dict) or not raw or len(raw) > MAX_KEYS:
        raise ValueError("No keys to save.")
    keys = {}
    for entry, value in raw.items():
        value = value.strip() if isinstance(value, str) else ""
        if not isinstance(entry, str) or not _ID.match(entry):
            raise ValueError("A provider name isn't valid.")
        if len(value) > MAX_KEY_LENGTH or _BAD.search(value):
            raise ValueError("A key doesn't look valid.")
        keys[entry] = value
    return folder, keys


def _call(conn: Any, member: str, sig: str = "", body: tuple = ()) -> Any:
    reply = conn.call(SERVICE, PATH, IFACE, member, sig, body, timeout=60.0)
    return reply.body[0] if reply.body else None


def save(folder: str, keys: Dict[str, str]) -> List[str]:
    """Writes each key (an empty one removes its entry); returns the ids that failed.

    Raises minidbus.DBusError or OSError when the wallet can't be reached or opened. Opening
    may ask the user to unlock the wallet (the page only queues keys while it is usable).
    """
    conn = connect()
    try:
        wallet = _call(conn, "networkWallet") or "kdewallet"
        handle = _call(conn, "open", "sxs", (wallet, 0, APP_ID))
        if not isinstance(handle, int) or handle < 0:
            raise minidbus.DBusError("wallet not opened")
        failed = []
        try:
            if any(keys.values()) and _call(conn, "hasFolder", "iss", (handle, folder, APP_ID)) is not True:
                _call(conn, "createFolder", "iss", (handle, folder, APP_ID))
            for entry, value in keys.items():
                try:
                    if value:
                        ok = _call(conn, "writePassword", "issss", (handle, folder, entry, value, APP_ID)) == 0
                    else:
                        _call(conn, "removeEntry", "isss", (handle, folder, entry, APP_ID))
                        ok = True
                except minidbus.DBusError:
                    ok = False
                if not ok:
                    failed.append(entry)
        finally:
            try:
                _call(conn, "close", "ibs", (handle, False, APP_ID))
            except (minidbus.DBusError, OSError):
                pass
        return failed
    finally:
        conn.close()


def cmd_wallet_keys_save(payload: Dict[str, Any]) -> None:
    """{folder, keys: {providerId: key}} -> {status: saved|error, failed: [ids], message}."""
    try:
        folder, keys = _valid(payload)
    except ValueError as exc:
        print(json.dumps({"status": "error", "failed": [], "message": str(exc)}))
        return
    try:
        failed = save(folder, keys)
    except (minidbus.DBusError, OSError, ValueError, KeyError):
        print(json.dumps({"status": "error", "failed": sorted(keys), "message": "KWallet could not be reached."}))
        return
    print(json.dumps({"status": "error" if failed else "saved", "failed": failed,
                      "message": "KWallet refused some keys." if failed else ""}))


COMMANDS = {
    "wallet_keys_save": cmd_wallet_keys_save,
}
