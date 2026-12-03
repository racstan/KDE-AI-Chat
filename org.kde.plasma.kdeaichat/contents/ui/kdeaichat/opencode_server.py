"""Starting and stopping an `opencode serve` for the widget.

The widget only ever stops a server it started itself: the process id and
the exact command are recorded when starting, and stopping checks both
before sending SIGTERM. A server the user runs on their own is left alone
(older versions ran `pkill -f opencode`, which also killed terminal sessions).
"""
import json
import os
import shutil
import signal
import subprocess
import time
from typing import Any, Dict, List, Optional

from kdeaichat import chats, opencode_probe, procs, schedule_wallet


def _state_path() -> str:
    return os.path.join(chats.data_root(), "opencode-server.json")


# Where installers put it in the home folder, for a Plasma session whose PATH lacks them (system folders are on PATH).
CANDIDATES = ("~/.opencode/bin/opencode", "~/.npm-global/bin/opencode", "~/.local/bin/opencode", "~/.bun/bin/opencode")


def find_binaries() -> List[str]:
    """Every installed `opencode`: the ones on PATH in PATH order, then the usual folders (one entry per program).
    People may have v1 (npm) and v2 (OpenCode's installer) side by side."""
    found: List[str] = []
    seen = set()
    dirs = [d for d in os.environ.get("PATH", "").split(os.pathsep) if d]
    for path in [os.path.join(d, "opencode") for d in dirs] + [os.path.expanduser(c) for c in CANDIDATES]:
        if not (os.path.isfile(path) and os.access(path, os.X_OK)):
            continue
        real = os.path.realpath(path)
        if real not in seen:
            seen.add(real)
            found.append(path)
    return found


def find_binary(major: int = 0) -> Optional[str]:
    """The first installed `opencode`, or the first of that major version (1 or 2) when one is asked for."""
    for path in find_binaries():
        if not major or opencode_probe.binary_major(path) == major:
            return path
    return None


def _wanted(payload: Dict[str, Any]) -> int:
    """The version chosen in Settings (1 or 2), 0 for Automatic."""
    value = str(payload.get("version") or "auto")
    return int(value) if value in ("1", "2") else 0


def _port(payload: Dict[str, Any]) -> int:
    port = int(payload.get("port", 4096))
    if not 1024 <= port <= 65535:
        raise ValueError("port must be between 1024 and 65535")
    return port


def healthy(port: int, timeout: float = 1.5) -> bool:
    """A real OpenCode server (1.x or 2.x, even one that wants a password) answers on ``port``."""
    return opencode_probe.is_up(opencode_probe.probe(f"http://127.0.0.1:{port}", opencode_probe.wallet_password(), timeout)["kind"])


def _read_state() -> Dict[str, Any]:
    try:
        with open(_state_path(), encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def _server_password(binary: str) -> str:
    """The password to start a 2.x server with ("" for 1.x, which has none by default).

    Taken from KWallet (entry ``opencode-server``); made and stored there when
    there is none. A wallet that can't be used means no password (a server on
    127.0.0.1, as 1.x always was).
    """
    if opencode_probe.binary_major(binary) < 2:
        return ""
    stored = opencode_probe.wallet_password()
    if stored:
        return stored
    fresh = opencode_probe.new_password()
    try:
        return fresh if schedule_wallet.write_key(opencode_probe.WALLET_ENTRY, fresh) else ""
    except schedule_wallet.WalletUnavailable:
        return ""


def cmd_opencode_server_start(payload: Dict[str, Any]) -> None:
    """Starts `opencode serve` on 127.0.0.1:<port> unless something already answers there."""
    port = _port(payload)
    base = f"http://127.0.0.1:{port}"
    wanted = _wanted(payload)
    found = opencode_probe.probe(base, opencode_probe.wallet_password())
    running = 1 if found["kind"] == "v1" else 2 if opencode_probe.is_up(found["kind"]) else 0
    if wanted and running and running != wanted:
        print(json.dumps({"status": "other-version", "running": running,
                          "message": f"OpenCode v{running} already runs at {base}. To use v{wanted} as well, give it its own "
                                     f"address (another port, such as http://127.0.0.1:{port + 1}) and press Start."}))
        return
    if opencode_probe.is_up(found["kind"]):
        print(json.dumps({"status": "already-running", "ours": procs.is_ours(_read_state()), "api": found["kind"],
                          "version": found["version"]}))
        return
    if found["kind"] in ("not-api", "http"):
        print(json.dumps({"status": "error", "message": opencode_probe.message(found, base)}))
        return
    binary = find_binary(wanted)
    if not binary:
        message = ("OpenCode isn't installed (no `opencode` command found)." if not wanted or not find_binaries() else
                   f"OpenCode v{wanted} isn't installed: only " + ", ".join(sorted({f"v{opencode_probe.binary_major(b)}" for b in find_binaries()}))
                   + f" was found. Install v{wanted}" + (" (npm install -g opencode-ai@1)" if wanted == 1 else " (see opencode.ai)")
                   + " or choose another version.")
        print(json.dumps({"status": "error", "message": message}))
        return
    directory = os.path.expanduser(str(payload.get("directory") or "~"))
    if not os.path.isdir(directory):
        directory = os.path.expanduser("~")
    argv = [binary, "serve", "--port", str(port), "--hostname", "127.0.0.1"]
    password = _server_password(binary)
    env = opencode_probe.server_env(password)   # the environment, never the command line
    log_path = os.path.join(chats.data_root(), "opencode-server.log")
    os.makedirs(chats.data_root(), mode=0o700, exist_ok=True)
    with open(log_path, "ab") as log:
        process = subprocess.Popen(argv, cwd=directory, stdin=subprocess.DEVNULL, stdout=log, stderr=log, env=env,
                                   start_new_session=True, close_fds=True)
    with open(_state_path(), "w", encoding="utf-8") as f:
        json.dump({"pid": process.pid, "port": port, "argv": argv}, f)
    os.chmod(_state_path(), 0o600)
    deadline = time.time() + float(payload.get("wait", 20))
    while time.time() < deadline:
        if process.poll() is not None:
            print(json.dumps({"status": "error", "message": f"OpenCode exited right away (see {log_path})."}))
            return
        result = opencode_probe.probe(base, password, timeout=1.0)
        if opencode_probe.is_up(result["kind"]):
            print(json.dumps({"status": "started", "pid": process.pid, "api": result["kind"], "version": result["version"],
                              "password": bool(password)}))
            return
        time.sleep(0.3)
    print(json.dumps({"status": "error", "message": f"OpenCode didn't start answering on port {port} (see {log_path})."}))


def cmd_opencode_server_stop(payload: Dict[str, Any]) -> None:
    """Stops the server this widget started, and nothing else."""
    state = _read_state()
    if not procs.is_ours(state):
        print(json.dumps({"status": "not-ours", "message": "No OpenCode server started by the widget is running."}))
        return
    os.kill(int(state["pid"]), signal.SIGTERM)
    try:
        os.unlink(_state_path())
    except OSError:
        pass
    print(json.dumps({"status": "stopped", "pid": state["pid"]}))


COMMANDS = {
    "opencode_server_start": cmd_opencode_server_start,
    "opencode_server_stop": cmd_opencode_server_stop,
}
