"""Which OpenCode is behind an address: 1.x, 2.x, or not an OpenCode API at all.

OpenCode 2 removed the 1.x routes; on a 2.x server the old paths answer the
web UI's index.html with HTTP 200, so a status code alone proves nothing. A
reply only counts when it is JSON of the expected shape. See
docs/plan/08-opencode-v2.md.

``probe`` returns ``{"kind": ..., "version": str, "status": int}``; kind is
  v1          a 1.x server (GET /global/health is JSON)
  v2          a 2.x server (GET /api/info is JSON with a version)
  v2-auth     answers 401/403 on /api/info and no password was given
  v2-denied   the same, but the given password was refused
  not-api     answers 2xx, but with a web page, not OpenCode's API
  http        answers, but with another HTTP status (``status``)
  down        nothing listens there
  timeout     no answer in time
  unreachable anything else (host name, TLS, reset)

2.x servers use HTTP Basic: user ``opencode``, password from the server's
``OPENCODE_SERVER_PASSWORD`` (also ``OPENCODE_PASSWORD`` from 2.4). The password is kept in KWallet (entry ``opencode-server``;
without KWallet, opencode_server.py keeps the one of its own server)
and only ever sent in the Authorization header, never on a command line.
"""
import base64
import json
import os
import re
import secrets
import socket
import subprocess
import urllib.error
import urllib.request
from typing import Any, Dict, Optional, Tuple

from kdeaichat import schedule_wallet

WALLET_ENTRY = "opencode-server"
USERNAME = "opencode"
MAX_BODY = 256 * 1024


def auth_header(password: str) -> Dict[str, str]:
    if not password:
        return {}
    token = base64.b64encode(f"{USERNAME}:{password}".encode()).decode()
    return {"Authorization": "Basic " + token}


def new_password() -> str:
    return secrets.token_urlsafe(24)


def _get(url: str, password: str, timeout: float) -> Tuple[str, int, Any]:
    """-> (outcome, status, parsed JSON | "html" | None); outcome ok|http|down|timeout|unreachable."""
    headers = {"Accept": "application/json"}
    headers.update(auth_header(password))
    request = urllib.request.Request(url, headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            return "ok", response.status, _parse(response.read(MAX_BODY))
    except urllib.error.HTTPError as e:
        try:
            body = _parse(e.read(MAX_BODY))
        except OSError:
            body = None
        return "http", e.code, body
    except urllib.error.URLError as e:
        if isinstance(e.reason, ConnectionRefusedError):
            return "down", 0, None
        if isinstance(e.reason, (socket.timeout, TimeoutError)):
            return "timeout", 0, None
        return "unreachable", 0, None
    except (socket.timeout, TimeoutError):
        return "timeout", 0, None
    except ConnectionRefusedError:
        return "down", 0, None
    except OSError:
        return "unreachable", 0, None


def _parse(raw: bytes) -> Any:
    text = raw.decode("utf-8", "replace")
    try:
        return json.loads(text)
    except ValueError:
        return "html" if text.strip() else None


def probe(base: str, password: str = "", timeout: float = 2.0) -> Dict[str, Any]:
    base = base.rstrip("/")
    outcome, status, data = _get(base + "/global/health", password, timeout)
    if outcome == "ok" and isinstance(data, dict):
        return {"kind": "v1", "version": str(data.get("version") or ""), "status": status}
    html = outcome == "ok" and data is not None
    outcome2, status2, data2 = _get(base + "/api/info", password, timeout)
    if outcome2 == "ok" and isinstance(data2, dict) and isinstance(data2.get("version"), str):
        return {"kind": "v2", "version": data2["version"], "status": status2}
    if outcome2 == "http" and status2 in (401, 403) and data2 != "html":
        return {"kind": "v2-denied" if password else "v2-auth", "version": "", "status": status2}
    if html or (outcome2 == "ok" and data2 is not None):
        return {"kind": "not-api", "version": "", "status": status2 or status}
    if outcome in ("down", "timeout", "unreachable") and outcome2 == outcome:
        return {"kind": outcome, "version": "", "status": 0}
    return {"kind": "http", "version": "", "status": status2 or status}


def is_up(kind: str) -> bool:
    """A real OpenCode server answers (even if it wants a password)."""
    return kind in ("v1", "v2", "v2-auth", "v2-denied")


def wallet_password() -> str:
    """The stored server password ("" when none or the wallet can't be read)."""
    try:
        return schedule_wallet.read_key(WALLET_ENTRY)
    except schedule_wallet.WalletUnavailable:
        return ""


def binary_major(binary: Optional[str]) -> int:
    """Major version of the opencode program (0 when it can't be told)."""
    if not binary:
        return 0
    try:
        result = subprocess.run([binary, "--version"], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.SubprocessError):
        return 0
    # "2.0.28", "v1.14.0" or (2.4 and later) "opencode v2.4.3".
    match = re.search(r"(?<![\d.])v?(\d+)\.\d+", result.stdout or result.stderr or "")
    return int(match.group(1)) if match else 0


def server_env(password: str) -> Optional[Dict[str, str]]:
    """The environment for `opencode serve` with this password (None: no password). 2.0 reads
    OPENCODE_SERVER_PASSWORD, later versions both names; never on the command line."""
    if not password:
        return None
    return dict(os.environ, OPENCODE_SERVER_PASSWORD=password, OPENCODE_PASSWORD=password)


def message(result: Dict[str, Any], base: str) -> str:
    """Plain words for a probe that did not find a usable server (English; the widget translates its own)."""
    kind = result["kind"]
    if kind == "v2-auth":
        return (f"OpenCode v2 at {base} needs its password. Enter it in Settings > Connection > OpenCode "
                "(Server password); it is the OPENCODE_PASSWORD the server was started with.")
    if kind == "v2-denied":
        return f"OpenCode v2 at {base} refused the saved password. Check it in Settings > Connection > OpenCode."
    if kind == "not-api":
        return (f"Something answers at {base} with a web page, not OpenCode's API. If this is OpenCode v2, "
                f"its API is at {base}/api and could not be read; update the widget, or check the address.")
    if kind == "http":
        return f"{base} answered HTTP {result['status']}, which is not an OpenCode server."
    if kind == "timeout":
        return f"OpenCode at {base} didn't answer in time."
    return f"OpenCode isn't reachable at {base}."
