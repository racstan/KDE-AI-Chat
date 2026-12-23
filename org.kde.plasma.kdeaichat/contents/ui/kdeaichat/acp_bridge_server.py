"""ACP bridge: runs Agent Client Protocol agents (acp_agent.py) for the widget's ACP chats over loopback HTTP.

QML can't keep a pipe to a process open, so this small server does: one agent process per chat (started in
the chat's folder with the command from Settings, continuing the chat's ACP session), its events streamed to
the widget as server-sent events, and the widget's prompts, stops and permission answers sent on.

Every request but /health needs `Authorization: Bearer <token>`. The port and token are written to the state
file given as the only argument (mode 0600); acp_bridge.py starts this script and reads them there.

Routes:
  GET  /health
  GET  /chats/<id>/events       SSE: bridge_connected, then acp_agent.py's events, plus
                                {"type": "session", "sessionId"} when a chat's session is (re)opened
  GET  /chats/<id>/status       {running, alive}
  POST /chats/<id>/prompt       {command, directory, sessionId, instructions, message, images}
                                -> 202 {sessionId}; instructions go with the first prompt of a new session
  POST /chats/<id>/abort
  POST /chats/<id>/permission   {requestId, optionId} (optionId null or missing: cancelled)
  POST /chats/<id>/close        stops that chat's agent
  POST /sessions                {command, directory, cursor} -> {sessions, nextCursor, canDelete, canOpen, agent}
  POST /sessions/open           {command, directory, sessionId} -> {sessionId, updates}: the session's history
  POST /sessions/delete         {command, directory, sessionId}
  POST /streams/close           {id}: ends the event stream opened with that X-Stream-Id
  POST /shutdown

Idle agents exit after AGENT_IDLE seconds, and the bridge after SERVER_IDLE seconds without any. Stdlib only.
"""
import os
import re
import sys
import threading
import time

# Started with `python -I`: only this file's own folder is added.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from acp_agent import Agent, AcpError, parse_command  # noqa: E402
from bridge_http import ChatHandler, ChatHub, serve, stop_serving  # noqa: E402
from pi_files import private_dir  # noqa: E402

AGENT_IDLE = float(os.environ.get("KDEAICHAT_ACP_AGENT_IDLE", 15 * 60))
SERVER_IDLE = float(os.environ.get("KDEAICHAT_ACP_SERVER_IDLE", 10 * 60))
MAX_REPLAY = 5000
SESSION_ID = re.compile(r"[A-Za-z0-9._:@/+=-]{1,256}")
ROUTE = re.compile(r"^/chats/([^/]+)/(events|status|prompt|abort|permission|close)\Z")

hub = ChatHub()
lock, agents, broadcast = hub.lock, hub.agents, hub.broadcast   # agents: chat id -> Agent (with .key)
chat_locks = {}      # chat id -> Lock: one prompt at a time decides whether this chat's agent is started
helpers = {}         # (argv, directory) -> Agent used for /sessions*


def _directory(payload, chat_id=""):
    requested = str(payload.get("directory") or "").strip()
    if not requested:
        return os.path.realpath(private_dir("acp-workspaces", chat_id or "_sessions"))
    directory = os.path.realpath(os.path.expanduser(requested))
    if not os.path.isdir(directory):
        raise ValueError("the chat's folder doesn't exist: " + directory)
    return directory


def _session_id(payload):
    value = str(payload.get("sessionId") or "").strip()
    if value and not SESSION_ID.fullmatch(value):
        raise ValueError("invalid session id")
    return value


def _start(argv, directory, emit):
    agent = Agent(argv, directory, emit)
    try:
        agent.initialize()
    except AcpError as exc:
        agent.stop(quiet=True)
        tail = "\n".join(agent.stderr_tail)[-600:]
        raise OSError("The agent didn't start: %s%s" % (exc, ("\n" + tail) if tail else "")) from None
    return agent


def _blocks(message, images, instructions):
    blocks = []
    if instructions.strip():
        blocks.append({"type": "text", "text": "Instructions from the user for this chat:\n" + instructions.strip()})
    for image in images:
        blocks.append({"type": "image", "data": image["data"], "mimeType": image["mimeType"]})
    blocks.append({"type": "text", "text": message})
    return blocks


def _chat_lock(chat_id):
    with lock:
        return chat_locks.setdefault(chat_id, threading.Lock())


def prompt(chat_id, payload):
    argv = parse_command(payload.get("command"))
    directory = _directory(payload, chat_id)
    session_id = _session_id(payload)
    message = str(payload.get("message") or "")
    if not message.strip() or "\x00" in message:
        raise ValueError("the message is empty")
    instructions = str(payload.get("instructions") or "")
    if len(instructions) > 100000 or "\x00" in instructions:
        raise ValueError("invalid instructions")
    images = [{"data": str(i.get("data", "")), "mimeType": str(i.get("mimeType", "image/png"))}
              for i in (payload.get("images") or [])[:20] if isinstance(i, dict)]
    with _chat_lock(chat_id):   # a second prompt waits, then finds the agent running (409) instead of starting another
        key = (tuple(argv), directory)
        with lock:
            agent = agents.get(chat_id)
            if agent and (agent.key != key or not agent.alive()) and not agent.running:
                agents.pop(chat_id, None)
                stale = agent
                agent = None
            else:
                stale = None
            if agent and agent.running:
                return 409, {"error": "The agent is still working on this chat."}
        if stale:
            stale.stop(quiet=True)
        fresh = False
        if agent is None:
            agent = _start(argv, directory, lambda event: broadcast(chat_id, event))
            agent.key = key
            try:
                opened, _ = agent.open_session(session_id)
            except AcpError as exc:
                if not session_id:
                    agent.stop(quiet=True)
                    raise OSError("The agent didn't start a session: %s" % exc) from None
                # The old session is gone (deleted, or another computer): start a new one.
                opened, _ = agent.open_session("")
                broadcast(chat_id, {"type": "session_lost", "sessionId": session_id})
            fresh = opened != session_id
            with lock:
                agents[chat_id] = agent
            broadcast(chat_id, {"type": "session", "sessionId": opened})
        agent.prompt(_blocks(message, images, instructions if fresh else ""))
        return 202, {"ok": True, "sessionId": agent.session_id}


def _helper(payload):
    argv = parse_command(payload.get("command"))
    directory = _directory(payload)
    key = (tuple(argv), directory)
    with lock:
        agent = helpers.get(key)
    if agent and agent.alive():
        return agent
    agent = _start(argv, directory, lambda event: None)
    with lock:
        helpers[key] = agent
    return agent


def sessions(payload):
    agent = _helper(payload)
    if not agent.can("list"):
        return 200, {"sessions": [], "nextCursor": "", "supported": False, "agent": agent.info}
    cwd = agent.cwd if str(payload.get("directory") or "").strip() else ""
    rows, cursor = agent.list_sessions(cwd, str(payload.get("cursor") or "")[:2000])
    return 200, {"sessions": rows, "nextCursor": cursor, "supported": True, "canDelete": agent.can("delete"),
                 "canOpen": agent.can("load"), "agent": agent.info}


def open_history(payload):
    """Loads a session in a throwaway agent to read its history (the updates it replays)."""
    session_id = _session_id(payload)
    if not session_id:
        raise ValueError("no session id")
    argv = parse_command(payload.get("command"))
    updates = []

    def collect(event):
        if event.get("type") == "update" and len(updates) < MAX_REPLAY:
            updates.append(event["update"])
    agent = _start(argv, _directory(payload), collect)
    try:
        if not agent.can("load"):
            return 200, {"sessionId": session_id, "updates": [], "supported": False}
        agent.open_session(session_id, replay=True)
        time.sleep(0.2)  # updates sent just before the answer
        return 200, {"sessionId": session_id, "updates": updates, "supported": True}
    finally:
        agent.stop(quiet=True)


def delete_session(payload):
    session_id = _session_id(payload)
    agent = _helper(payload)
    if not session_id or not agent.can("delete"):
        return 400, {"error": "This agent can't delete sessions."}
    agent.delete_session(session_id)
    return 200, {"ok": True}


class Handler(ChatHandler):
    hub = hub
    route = ROUTE

    def do_POST(self):
        if not self._authorised():
            return
        payload = self._payload()
        if payload is None:
            return
        hub.last_activity = time.monotonic()
        path = self.path.split("?", 1)[0]
        if path == "/shutdown":
            return self._shut_down(shutdown)
        if path == "/streams/close":
            return self._close_stream(payload)
        handlers = {"/sessions": sessions, "/sessions/open": open_history, "/sessions/delete": delete_session}
        if path in handlers:
            try:
                return self._reply(*handlers[path](payload))
            except (ValueError, OSError, AcpError) as exc:
                return self._reply(400, {"error": str(exc)})
        chat_id, action = self._route()
        if not chat_id:
            return
        if action == "prompt":
            try:
                return self._reply(*prompt(chat_id, payload))
            except (ValueError, OSError, AcpError) as exc:
                return self._reply(400, {"error": str(exc)})
        with lock:
            agent = agents.get(chat_id)
        if action == "abort" and agent:
            agent.cancel()
        elif action == "permission" and agent:
            option = payload.get("optionId")
            agent.answer_permission(str(payload.get("requestId") or ""), str(option) if option else None)
        elif action == "close" and agent:
            with lock:
                agents.pop(chat_id, None)
            agent.stop()
        elif action == "events":
            return self._reply(405, {"error": "use GET"})
        self._reply(200, {"ok": True, "running": bool(agent and agent.running)})


def _all_agents():
    return list(agents.values()) + list(helpers.values())


def shutdown(only_if_idle=False):
    with lock:
        if only_if_idle and not hub.is_idle(SERVER_IDLE):
            return False
        running = _all_agents()
        agents.clear()
        helpers.clear()
    for agent in running:
        agent.stop(quiet=True)
    stop_serving()
    return True


def janitor():
    while True:
        time.sleep(min(30, max(1, AGENT_IDLE / 4)))
        now = time.monotonic()
        with lock:
            idle = [(cid, a) for cid, a in agents.items() if not a.running and not hub.subscribers.get(cid)
                    and now - a.last_active > AGENT_IDLE]
            for cid, _ in idle:
                agents.pop(cid, None)
            idle_helpers = [(k, a) for k, a in helpers.items() if now - a.last_active > min(AGENT_IDLE, 120)]
            for k, _ in idle_helpers:
                helpers.pop(k, None)
            empty = hub.is_idle(SERVER_IDLE)
        for _, agent in idle + idle_helpers:
            agent.stop(quiet=True)
        if empty and shutdown(only_if_idle=True):
            return


if __name__ == "__main__":
    serve(Handler, shutdown, janitor)
