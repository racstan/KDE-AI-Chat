"""Starting the OpenCode event relay (opencode_bridge_server.py) for the widget.

`opencode_bridge_start` returns the relay's loopback port and access token, starting it first if it isn't
running. It exits when idle. `cmd_opencode_bridge_stop` is not a helper command (tests call it directly).
"""
import json
from typing import Any, Dict

from kdeaichat import bridge_launch

bridge = bridge_launch.Bridge("opencode", "OpenCode")
ensure_bridge = bridge.ensure


def cmd_opencode_bridge_start(payload: Dict[str, Any]) -> None:
    print(json.dumps(ensure_bridge()))


def cmd_opencode_bridge_stop(payload: Dict[str, Any]) -> None:
    print(json.dumps(bridge.stop()))


COMMANDS = {
    "opencode_bridge_start": cmd_opencode_bridge_start,
}
