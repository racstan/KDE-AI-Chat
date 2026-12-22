"""Starting the tool bridge (tool_bridge_server.py) for the widget, and the web-search keys.

`tools_bridge_start` returns the bridge's loopback port and access token,
starting the bridge first if it isn't running. The bridge only ever runs MCP
servers it started itself and exits when idle. `cmd_tools_bridge_stop` is not
a helper command (the widget never stops the bridge); tests call it directly,
and it only signals a bridge whose pid still runs the recorded command.

`tools_key_set` / `tools_key_status` keep the Brave and Tavily search keys in
KWallet (folder "KDEAIChat-tools"). The key is never printed or logged.
"""
import json
import re
from typing import Any, Dict

from kdeaichat import bridge_launch, schedule_wallet

KEY_NAMES = ("brave", "tavily")
bridge = bridge_launch.Bridge("tool", "tool")
ensure_bridge = bridge.ensure


def cmd_tools_bridge_start(payload: Dict[str, Any]) -> None:
    print(json.dumps(ensure_bridge()))


def cmd_tools_bridge_stop(payload: Dict[str, Any]) -> None:
    print(json.dumps(bridge.stop()))


def cmd_tools_key_set(payload: Dict[str, Any]) -> None:
    """Stores (or, with an empty key, removes) a search key: {name: brave|tavily, key}."""
    name = str(payload.get("name") or "")
    key = payload.get("key")
    key = key.strip() if isinstance(key, str) else ""
    if name not in KEY_NAMES:
        print(json.dumps({"status": "error", "message": "Unknown search service."}))
        return
    if len(key) > 512 or re.search(r"[\x00-\x1f\x7f]", key):
        print(json.dumps({"status": "error", "message": "That key doesn't look valid."}))
        return
    try:
        done = schedule_wallet.write_key(name, key, folder=schedule_wallet.tools_folder())
    except schedule_wallet.WalletUnavailable as exc:
        print(json.dumps({"status": "error", "message": f"The key could not be saved ({exc.reason})."}))
        return
    if not done:
        print(json.dumps({"status": "error", "message": "KWallet refused to save the key."}))
    else:
        print(json.dumps({"status": "saved" if key else "removed", "message": ""}))


def cmd_tools_key_status(payload: Dict[str, Any]) -> None:
    """{brave: bool, tavily: bool}: whether a key is saved (never the key)."""
    status = {}
    for name in KEY_NAMES:
        try:
            status[name] = bool(schedule_wallet.read_key(name, folder=schedule_wallet.tools_folder()))
        except schedule_wallet.WalletUnavailable:
            status[name] = False
    print(json.dumps(status))


COMMANDS = {
    "tools_bridge_start": cmd_tools_bridge_start,
    "tools_key_set": cmd_tools_key_set,
    "tools_key_status": cmd_tools_key_status,
}
