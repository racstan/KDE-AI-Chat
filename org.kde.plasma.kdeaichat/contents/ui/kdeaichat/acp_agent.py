"""One Agent Client Protocol (ACP) agent process: JSON-RPC 2.0, one JSON object per line on stdin/stdout.

Used by acp_bridge_server.py (one agent per chat) and acp_bridge.py (the setup check). Stdlib only.

What the widget gets, through `emit(event)` (acp_bridge_server.py streams them as server-sent events):
  {"type": "update", "update": <session/update's update>, "replay": bool}   replay: while a session loads
  {"type": "permission", "requestId", "toolCall", "options"}                session/request_permission
  {"type": "prompt_done", "stopReason"}  /  {"type": "prompt_error", "message"}
  {"type": "bridge_exit", "code", "stderr"}                                 the process ended

The client offers no file system or terminal to the agent (clientCapabilities all false): ACP agents then use
their own tools, with their own permission requests, which the widget shows as cards.
"""
import collections
import json
import os
import shlex
import shutil
import signal
import subprocess
import threading
import time

PROTOCOL_VERSION = 1
REQUEST_TIMEOUT = float(os.environ.get("KDEAICHAT_ACP_REQUEST_TIMEOUT", 60))
CLIENT_INFO = {"name": "kde-ai-chat", "title": "KDE AI Chat", "version": "1.5"}
EXTRA_PATH = ("~/.npm-global/bin", "~/.local/bin", "~/bin", "~/.opencode/bin", "~/.cargo/bin",
              "/home/linuxbrew/.linuxbrew/bin")


class AcpError(Exception):
    """A failed request: the agent's error message, or why there was no answer."""


def agent_env():
    env = os.environ.copy()
    extra = [os.path.expanduser(p) for p in EXTRA_PATH]
    env["PATH"] = os.pathsep.join([env.get("PATH", "")] + extra)
    return env


def parse_command(text):
    """The agent command from Settings ("opencode acp", "gemini --acp") as argv with the program found on
    PATH; ValueError when it is empty, not valid or not installed. Never run through a shell."""
    text = str(text or "").strip()
    if not text or len(text) > 1000 or any(ord(ch) < 0x20 for ch in text):
        raise ValueError("Set the agent's command in Settings › Connection.")
    try:
        argv = shlex.split(text)
    except ValueError:
        raise ValueError("The agent's command isn't valid (check its quotes).") from None
    program = shutil.which(argv[0], path=agent_env()["PATH"]) if argv else None
    if not program:
        raise ValueError("The program “%s” isn't installed (or not on PATH)." % (argv[0] if argv else text))
    return [program] + argv[1:]


class Agent:
    """A running agent. Call initialize() first; requests block until answered (or REQUEST_TIMEOUT)."""

    def __init__(self, argv, cwd, emit=lambda event: None):
        self.emit = emit
        self.cwd = cwd
        self.capabilities = {}
        self.info = {}
        self.auth_methods = []
        self.session_id = ""
        self.running = False        # a prompt is in progress
        self.replaying = False      # session/load is replaying the history
        self.quiet = False          # stopped on purpose: its exit is not news
        self.last_active = time.monotonic()
        self.stderr_tail = collections.deque(maxlen=40)
        self._next_id = 0
        self._pending = {}          # request id -> [threading.Event, response]
        self._permissions = {}      # our request id (str) -> the agent's JSON-RPC id
        self._lock = threading.Lock()
        self._write_lock = threading.Lock()
        self.proc = subprocess.Popen(argv, cwd=cwd, env=agent_env(), stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                     stderr=subprocess.PIPE, start_new_session=True, close_fds=True)
        threading.Thread(target=self._read_stdout, daemon=True).start()
        threading.Thread(target=self._read_stderr, daemon=True).start()

    # --- JSON-RPC -------------------------------------------------------------------------------

    def _write(self, message):
        data = (json.dumps(message, separators=(",", ":")) + "\n").encode("utf-8")
        with self._write_lock:
            self.proc.stdin.write(data)
            self.proc.stdin.flush()
        self.last_active = time.monotonic()

    def request(self, method, params, timeout=REQUEST_TIMEOUT):
        with self._lock:
            self._next_id += 1
            rid = self._next_id
            slot = self._pending[rid] = [threading.Event(), None]
        try:
            self._write({"jsonrpc": "2.0", "id": rid, "method": method, "params": params})
        except OSError:
            raise AcpError("the agent stopped") from None
        if not slot[0].wait(timeout):
            with self._lock:
                self._pending.pop(rid, None)
            raise AcpError("the agent didn't answer %s in time" % method)
        response = slot[1] or {}
        if "error" in response:
            error = response["error"] if isinstance(response["error"], dict) else {}
            raise AcpError(str(error.get("message") or "the agent refused %s" % method)[:500])
        return response.get("result") if isinstance(response.get("result"), dict) else {}

    def notify(self, method, params):
        try:
            self._write({"jsonrpc": "2.0", "method": method, "params": params})
        except OSError:
            pass

    def _read_stdout(self):
        buffer = b""
        while True:
            chunk = self.proc.stdout.read1(65536)
            if not chunk:
                break
            buffer += chunk
            while b"\n" in buffer:
                line, buffer = buffer.split(b"\n", 1)
                self._handle(line.strip())
        code = self.proc.wait()
        with self._lock:
            waiting = list(self._pending.values())
            self._pending.clear()
        for slot in waiting:
            slot[1] = {"error": {"message": "the agent stopped"}}
            slot[0].set()
        self.running = False
        if not self.quiet:
            self.emit({"type": "bridge_exit", "code": code, "stderr": "\n".join(self.stderr_tail)[-4000:]})

    def _read_stderr(self):
        for raw in self.proc.stderr:
            self.stderr_tail.append(raw.decode("utf-8", "replace").rstrip())

    def _handle(self, line):
        try:
            message = json.loads(line.decode("utf-8"))
        except ValueError:
            return
        if not isinstance(message, dict):
            return
        self.last_active = time.monotonic()
        method = message.get("method")
        if method is None and "id" in message:
            with self._lock:
                slot = self._pending.pop(message.get("id"), None)
            if slot:
                slot[1] = message
                slot[0].set()
            return
        params = message.get("params") if isinstance(message.get("params"), dict) else {}
        if method == "session/update":
            update = params.get("update")
            if isinstance(update, dict) and params.get("sessionId") in (None, self.session_id):
                self.emit({"type": "update", "update": update, "replay": self.replaying})
        elif method == "session/request_permission" and "id" in message:
            key = "perm-%d-%s" % (int(time.time() * 1000), len(self._permissions))
            self._permissions[key] = message["id"]
            self.emit({"type": "permission", "requestId": key, "toolCall": params.get("toolCall") or {},
                       "options": params.get("options") or []})
        elif "id" in message:
            # fs/*, terminal/* and anything newer: not offered by this client.
            self._write({"jsonrpc": "2.0", "id": message["id"], "error": {"code": -32601, "message": "Method not found"}})

    # --- ACP --------------------------------------------------------------------------------------

    def initialize(self):
        result = self.request("initialize", {"protocolVersion": PROTOCOL_VERSION, "clientInfo": CLIENT_INFO,
                                             "clientCapabilities": {"fs": {"readTextFile": False, "writeTextFile": False},
                                                                    "terminal": False}})
        self.capabilities = result.get("agentCapabilities") if isinstance(result.get("agentCapabilities"), dict) else {}
        self.info = result.get("agentInfo") if isinstance(result.get("agentInfo"), dict) else {}
        self.auth_methods = result.get("authMethods") if isinstance(result.get("authMethods"), list) else []
        return result

    def _session_caps(self):
        caps = self.capabilities.get("sessionCapabilities")
        return caps if isinstance(caps, dict) else {}

    def can(self, what):
        """"list", "resume", "delete" (sessionCapabilities) or "load" (loadSession)."""
        return self.capabilities.get("loadSession") is True if what == "load" else what in self._session_caps()

    def open_session(self, session_id="", replay=False):
        """Continues session_id (resume, or load when replay is wanted or resume isn't offered) or starts a new
        one. Returns (session id, replayed): replayed when the agent sent the history as updates."""
        params = {"cwd": self.cwd, "mcpServers": []}
        if session_id and self.can("resume") and not replay:
            self.request("session/resume", dict(params, sessionId=session_id))
            self.session_id = session_id
            return session_id, False
        if session_id and self.can("load"):
            self.session_id = session_id
            self.replaying = True
            try:
                self.request("session/load", dict(params, sessionId=session_id), timeout=REQUEST_TIMEOUT * 2)
            finally:
                self.replaying = False
            return session_id, True
        result = self.request("session/new", params)
        self.session_id = str(result.get("sessionId") or "")
        if not self.session_id:
            raise AcpError("the agent started no session")
        return self.session_id, False

    def prompt(self, blocks):
        """Sends a prompt and returns at once; prompt_done or prompt_error follows as an event."""
        self.running = True

        def run():
            try:
                result = self.request("session/prompt", {"sessionId": self.session_id, "prompt": blocks}, timeout=24 * 3600)
                self.running = False
                done = {"type": "prompt_done", "stopReason": str(result.get("stopReason") or "end_turn")}
                if isinstance(result.get("usage"), dict):
                    done["usage"] = result["usage"]
                self.emit(done)
            except AcpError as exc:
                self.running = False
                self.emit({"type": "prompt_error", "message": str(exc)})
        threading.Thread(target=run, daemon=True).start()

    def cancel(self):
        self.notify("session/cancel", {"sessionId": self.session_id})
        for key in list(self._permissions):
            self.answer_permission(key, None)

    def answer_permission(self, key, option_id):
        """The user's answer to a permission card: an option id, or None (cancelled)."""
        rid = self._permissions.pop(key, None)
        if rid is None:
            return False
        outcome = {"outcome": "selected", "optionId": str(option_id)} if option_id else {"outcome": "cancelled"}
        try:
            self._write({"jsonrpc": "2.0", "id": rid, "result": {"outcome": outcome}})
        except OSError:
            return False
        return True

    def list_sessions(self, cwd="", cursor=""):
        params = {}
        if cwd:
            params["cwd"] = cwd
        if cursor:
            params["cursor"] = cursor
        result = self.request("session/list", params)
        sessions = [s for s in (result.get("sessions") or []) if isinstance(s, dict) and s.get("sessionId")]
        return [{"sessionId": str(s["sessionId"]), "cwd": str(s.get("cwd") or ""), "title": str(s.get("title") or "")[:300],
                 "updatedAt": str(s.get("updatedAt") or "")} for s in sessions[:500]], str(result.get("nextCursor") or "")

    def delete_session(self, session_id):
        self.request("session/delete", {"sessionId": session_id})

    def alive(self):
        return self.proc.poll() is None

    def stop(self, quiet=False):
        self.quiet = quiet
        try:
            os.killpg(self.proc.pid, signal.SIGTERM)
            self.proc.wait(timeout=3)
        except (OSError, subprocess.TimeoutExpired):
            try:
                os.killpg(self.proc.pid, signal.SIGKILL)
            except OSError:
                pass
