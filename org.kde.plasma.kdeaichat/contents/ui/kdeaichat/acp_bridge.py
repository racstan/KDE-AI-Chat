"""Starting the ACP bridge (acp_bridge_server.py) for the widget, and checking an ACP agent.

`acp_bridge_start` returns the bridge's loopback port and access token, starting the bridge first if it
isn't running; it exits when idle. `acp_check` {command, directory} starts the agent once, asks its name and
what it can do, and stops it (Settings › Connection › Check). `cmd_acp_bridge_stop` is not a helper command:
tests call it, and it only signals a bridge whose pid still runs the recorded command.
"""
import json
import os
from typing import Any, Dict

from kdeaichat import bridge_launch

bridge = bridge_launch.Bridge("acp", "ACP")
ensure_bridge = bridge.ensure


def cmd_acp_bridge_start(payload: Dict[str, Any]) -> None:
    print(json.dumps(ensure_bridge()))


def cmd_acp_bridge_stop(payload: Dict[str, Any]) -> None:
    print(json.dumps(bridge.stop()))


def check(payload: Dict[str, Any]) -> Dict[str, Any]:
    """{ok, name, version, canList, canResume, canLoad, canDelete, auth} or {ok: false, message}."""
    from kdeaichat import acp_agent
    try:
        argv = acp_agent.parse_command(payload.get("command"))
    except ValueError as exc:
        return {"ok": False, "message": str(exc)}
    folder = str(payload.get("directory") or "").strip()
    directory = os.path.realpath(os.path.expanduser(folder)) if folder else os.path.expanduser("~")
    if not os.path.isdir(directory):
        directory = os.path.expanduser("~")
    agent = None
    try:
        agent = acp_agent.Agent(argv, directory)
        agent.initialize()
        info = agent.info
        return {"ok": True, "name": str(info.get("title") or info.get("name") or "")[:100], "version": str(info.get("version") or "")[:50],
                "canList": agent.can("list"), "canResume": agent.can("resume"), "canLoad": agent.can("load"),
                "canDelete": agent.can("delete"),
                "auth": [str(m.get("name") or m.get("id") or "")[:100] for m in agent.auth_methods if isinstance(m, dict)][:10]}
    except (OSError, acp_agent.AcpError) as exc:
        tail = "\n".join(agent.stderr_tail)[-400:] if agent else ""
        return {"ok": False, "message": "The agent didn't answer: %s%s" % (exc, ("\n" + tail) if tail else "")}
    finally:
        if agent:
            agent.stop(quiet=True)


def cmd_acp_check(payload: Dict[str, Any]) -> None:
    print(json.dumps(check(payload)))


COMMANDS = {
    "acp_bridge_start": cmd_acp_bridge_start,
    "acp_check": cmd_acp_check,
}
