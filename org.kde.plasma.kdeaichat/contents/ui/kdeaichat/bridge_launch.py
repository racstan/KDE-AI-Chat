"""Starting and stopping a loopback bridge: shared by pi_bridge.py, acp_bridge.py, opencode_bridge.py and tool_bridge.py.

A bridge is one of our own small HTTP servers (<file>_server.py). It writes {pid, port, token, argv} to a
private state file and exits when idle, so starting one means: use the running one, or start it and wait
until it answers /health.
"""
import fcntl
import json
import os
import signal
import subprocess
import sys
import time
import urllib.request
from typing import Any, Dict

from kdeaichat import chats, common, procs

LOG_MAX_BYTES = 1024 * 1024


class Bridge:
    def __init__(self, name: str, label: str):
        """name: "pi" for pi_bridge_server.py, pi-bridge.json, .lock and .log. label: its name in errors."""
        self.name = name
        self.label = label
        self.server = os.path.join(os.path.dirname(os.path.abspath(__file__)), name + "_bridge_server.py")

    def _path(self, suffix: str) -> str:
        return os.path.join(chats.data_root(), self.name + "-bridge." + suffix)

    def read_state(self) -> Dict[str, Any]:
        try:
            with open(self._path("json"), encoding="utf-8") as f:
                return json.load(f)
        except (OSError, ValueError):
            return {}

    def running(self) -> Dict[str, Any]:
        """The state of the running bridge, or {}."""
        state = self.read_state()
        if procs.is_ours(state) and _healthy(int(state.get("port") or 0)):
            return state
        return {}

    def ensure(self) -> Dict[str, Any]:
        """{status: running|started, port, token}, starting the bridge if needed, or {status: error, message}.

        The check and the start happen under a file lock, so two calls at once (two widgets, a chat and the
        settings page) can't each start a bridge."""
        common.ensure_private_dir(chats.data_root())
        fd = os.open(self._path("lock"), os.O_RDWR | os.O_CREAT, 0o600)
        try:
            os.fchmod(fd, 0o600)
            fcntl.flock(fd, fcntl.LOCK_EX)
            return self._ensure_locked()
        finally:
            os.close(fd)  # also releases the lock; the bridge never inherits it (close_fds, O_CLOEXEC)

    def _ensure_locked(self) -> Dict[str, Any]:
        state = self.running()
        if state:
            return {"status": "running", "port": state["port"], "token": state["token"]}
        log_path = self._path("log")
        with common.private_log(log_path, LOG_MAX_BYTES) as log:
            process = subprocess.Popen([sys.executable, "-I", self.server, self._path("json")], cwd=os.path.expanduser("~"),
                                       stdin=subprocess.DEVNULL, stdout=log, stderr=log, start_new_session=True, close_fds=True)
        deadline = time.time() + 10
        while time.time() < deadline:
            state = self.read_state()
            if state.get("pid") == process.pid and _healthy(int(state.get("port") or 0)):
                return {"status": "started", "port": state["port"], "token": state["token"]}
            if process.poll() is not None:
                break
            time.sleep(0.1)
        return {"status": "error", "message": f"The {self.label} bridge didn't start (see {log_path})."}

    def stop(self) -> Dict[str, Any]:
        """Signals the bridge, only if its pid still runs the recorded command (tests and dev scripts)."""
        state = self.read_state()
        if not procs.is_ours(state):
            return {"status": "not-running"}
        os.kill(int(state["pid"]), signal.SIGTERM)
        return {"status": "stopped", "pid": state["pid"]}


def _healthy(port: int) -> bool:
    try:
        with urllib.request.urlopen(f"http://127.0.0.1:{port}/health", timeout=1.0) as response:
            return response.status == 200
    except OSError:
        return False
