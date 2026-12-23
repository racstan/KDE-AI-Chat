"""Starting and stopping an `opencode serve` for the widget.

The widget only ever stops a server it started itself: the process id and
the exact command are recorded when starting, and stopping checks both
before sending SIGTERM. A server the user runs on their own is left alone
(older versions ran `pkill -f opencode`, which also killed terminal sessions).

A 2.x server always wants a password. The one made for our server goes in KWallet; when KWallet is off or locked
it is kept in the server's private record (mode 0600, gone when the server is stopped) and used for that server only.
"""
import json
import os
import shutil
import signal
import subprocess
import time
from typing import Any, Dict, List, Optional, Tuple
from urllib.parse import urlsplit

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
    return opencode_probe.is_up(opencode_probe.probe(f"http://127.0.0.1:{port}", server_password(f"http://127.0.0.1:{port}"), timeout)["kind"])


def _read_state() -> Dict[str, Any]:
    try:
        with open(_state_path(), encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def own_password(url: str) -> str:
    """The password of the server at ``url``, when the widget started it and KWallet couldn't keep the password."""
    state = _read_state()
    try:
        parts = urlsplit(url)
        ours = parts.hostname in ("127.0.0.1", "localhost") and parts.port == state.get("port")
    except ValueError:
        return ""
    return str(state.get("password") or "") if ours and procs.is_ours(state) else ""


def server_password(url: str) -> str:
    """The password for the server at ``url`` ("" when none is known)."""
    return own_password(url) or opencode_probe.wallet_password()


def _new_server_password(binary: str) -> Tuple[str, bool]:
    """(the password to start this server with, whether KWallet has it); ("", False) for 1.x, which has none by default.

    Taken from KWallet (entry ``opencode-server``); made and stored there when there is none.
    """
    if opencode_probe.binary_major(binary) < 2:
        return "", False
    stored = opencode_probe.wallet_password()
    if stored:
        return stored, True
    fresh = opencode_probe.new_password()
    try:
        return fresh, bool(schedule_wallet.write_key(opencode_probe.WALLET_ENTRY, fresh))
    except schedule_wallet.WalletUnavailable:
        return fresh, False


def _stop_unusable(port: int) -> bool:
    """Stops our own server on ``port`` when nobody knows its password, so a new one can take its place.
    Up to 1.5.3 a server started without KWallet was left like that, and it outlives an update."""
    state = _read_state()
    if state.get("port") != port or not procs.is_ours(state):
        return False
    os.kill(int(state["pid"]), signal.SIGTERM)
    deadline = time.time() + 5
    while time.time() < deadline:
        if opencode_probe.probe(f"http://127.0.0.1:{port}", "", timeout=1.0)["kind"] == "down":
            return True
        time.sleep(0.1)
    return False


def cmd_opencode_server_start(payload: Dict[str, Any]) -> None:
    """Starts `opencode serve` on 127.0.0.1:<port> unless something already answers there.

    In the answer, ``password`` says KWallet has the server's password; ``serverPassword`` is the password itself
    when KWallet couldn't keep it (over the same private pipe as the bridges' tokens)."""
    port = _port(payload)
    base = f"http://127.0.0.1:{port}"
    wanted = _wanted(payload)
    found = opencode_probe.probe(base, server_password(base))
    running = 1 if found["kind"] == "v1" else 2 if opencode_probe.is_up(found["kind"]) else 0
    if wanted and running and running != wanted:
        print(json.dumps({"status": "other-version", "running": running,
                          "message": f"OpenCode v{running} already runs at {base}. To use v{wanted} as well, give it its own "
                                     f"address (another port, such as http://127.0.0.1:{port + 1}) and press Start."}))
        return
    if found["kind"] in ("v2-auth", "v2-denied") and _stop_unusable(port):
        found = {"kind": "down", "version": "", "status": 0}
    if opencode_probe.is_up(found["kind"]):
        own = own_password(base)
        print(json.dumps({"status": "already-running", "ours": procs.is_ours(_read_state()), "api": found["kind"],
                          "version": found["version"], **({"serverPassword": own} if own else {})}))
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
    password, in_wallet = _new_server_password(binary)
    own = {} if in_wallet or not password else {"password": password}
    env = opencode_probe.server_env(password)   # the environment, never the command line
    log_path = os.path.join(chats.data_root(), "opencode-server.log")
    os.makedirs(chats.data_root(), mode=0o700, exist_ok=True)
    with open(log_path, "ab") as log:
        process = subprocess.Popen(argv, cwd=directory, stdin=subprocess.DEVNULL, stdout=log, stderr=log, env=env,
                                   start_new_session=True, close_fds=True)
    with open(os.open(_state_path(), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w", encoding="utf-8") as f:
        os.fchmod(f.fileno(), 0o600)    # before the password is written, also to an older file
        json.dump({"pid": process.pid, "port": port, "argv": argv, **own}, f)
    deadline = time.time() + float(payload.get("wait", 20))
    while time.time() < deadline:
        if process.poll() is not None:
            print(json.dumps({"status": "error", "message": f"OpenCode exited right away (see {log_path})."}))
            return
        result = opencode_probe.probe(base, password, timeout=1.0)
        if opencode_probe.is_up(result["kind"]):
            print(json.dumps({"status": "started", "pid": process.pid, "api": result["kind"], "version": result["version"],
                              "password": in_wallet, **({"serverPassword": password} if own else {})}))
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
