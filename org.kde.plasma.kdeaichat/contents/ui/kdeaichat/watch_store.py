"""The saved web-page watches (``watches.json`` in the widget's data folder) and their commands.

A private file (0600), written atomically under a lock; it holds the watches and whether the feature is
on (``enabled``, set by ``watch_sync``: the helper cannot read the widget's settings). The page itself is
never stored, only a short result and what the next check compares with (see watch_rules.py).

Commands (payload -> one JSON object on stdout; URLs and text arrive in a private payload file):
- ``watch_add {watch}``      -> ``{ok, watch | error}``
- ``watch_list {}``          -> ``{ok, enabled, watches}``
- ``watch_update {id, ...}`` -> ``{ok, watch | error}``: any field; ``enabled`` pauses or resumes
- ``watch_remove {id}``      -> ``{ok}``
- ``watch_draft_set {draft}`` / ``watch_draft_take {}``: the form values of the chat's ``/watch`` line
"""
import contextlib
import fcntl
import ipaddress
import json
import os
import re
import secrets
import time
from typing import Any, Dict, Iterator, List, Optional
from urllib.parse import urlsplit

from kdeaichat import chats, watch_rules, watch_timer
from kdeaichat.common import atomic_write_json

MAX_WATCHES = 50
MAX_BYTES = 2 * 1024 * 1024
ID_RE = re.compile(r"^w-[a-z0-9]{6,32}\Z")
EDITABLE = ("name", "url", "kind", "anchor", "threshold", "needle", "intervalMinutes", "enabled", "notify", "chatId")
WATCHING = ("url", "kind", "anchor", "threshold", "needle")   # changing one of these starts over


def store_path() -> str:
    return os.path.join(chats.data_root(), "watches.json")


def draft_path() -> str:
    return os.path.join(chats.data_root(), "watch-draft.json")


@contextlib.contextmanager
def lock() -> Iterator[None]:
    path = store_path() + ".lock"
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    fd = os.open(path, os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        os.close(fd)


def empty() -> Dict[str, Any]:
    return {"version": 1, "enabled": False, "watches": []}


def read() -> Dict[str, Any]:
    path = store_path()
    try:
        if os.path.getsize(path) > MAX_BYTES:
            raise ValueError("the watches file is too large")
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except FileNotFoundError:
        return empty()
    if not isinstance(data, dict) or not isinstance(data.get("watches"), list):
        raise ValueError("the watches file is not a watches file")
    return {"version": 1, "enabled": data.get("enabled") is True,
            "watches": [w for w in data["watches"] if isinstance(w, dict) and ID_RE.match(str(w.get("id", "")))]}


def write(store: Dict[str, Any]) -> None:
    atomic_write_json(store_path(), store)


def url_problem(url: str) -> Optional[str]:
    """Why a link can't be watched, or None. The fetch itself re-checks every address; this is the early, kind answer."""
    if not url or len(url) > 2000 or re.search(r"[\x00-\x20\x7f]", url):
        return "the link is empty, too long or has spaces"
    try:
        parts = urlsplit(url)
        parts.port  # noqa: B018
    except ValueError:
        return "the link is not valid"
    host = (parts.hostname or "").lower()
    if parts.scheme not in ("http", "https") or not host:
        return "only http and https links can be watched"
    if parts.username is not None or parts.password is not None:
        return "links with a user name or password are not allowed"
    local = host == "localhost" or host.endswith((".localhost", ".local", ".internal", ".lan", ".home.arpa"))
    try:
        local = local or not ipaddress.ip_address(host.strip("[]")).is_global
    except ValueError:
        pass
    return "addresses on this computer or your own network can't be watched" if local else None


def _number(value: Any) -> Optional[float]:
    try:
        number = float(str(value).strip().replace(",", ".")) if not isinstance(value, (int, float)) else float(value)
    except ValueError:
        return None
    return number if number == number and abs(number) < 1e12 else None


def clean(raw: Dict[str, Any], old: Optional[Dict[str, Any]] = None) -> Dict[str, Any]:
    """A valid watch from user input (merged over ``old``); raises ValueError with a sentence to show."""
    merged = dict(old or {}, **{k: raw[k] for k in EDITABLE if k in raw})
    watch: Dict[str, Any] = {k: v for k, v in merged.items() if k not in EDITABLE}
    url = str(merged.get("url") or "").strip()
    problem = url_problem(url)
    if problem:
        raise ValueError("Can't watch that link: " + problem + ".")
    kind = merged.get("kind")
    if kind not in watch_rules.KINDS:
        raise ValueError("Choose what to watch for: a change, a price or a text.")
    anchor = re.sub(r"\s+", " ", str(merged.get("anchor") or "")).strip()[:200]
    needle = re.sub(r"\s+", " ", str(merged.get("needle") or "")).strip()[:200]
    threshold = _number(merged.get("threshold")) if kind == "below" else None
    if kind == "below" and (threshold is None or threshold <= 0):
        raise ValueError("Give the price to watch for, a number above zero.")
    if kind == "appears" and not needle:
        raise ValueError("Give the text to wait for.")
    try:
        interval = int(merged.get("intervalMinutes") or 60)
    except (TypeError, ValueError):
        interval = 0
    if not watch_rules.MIN_INTERVAL <= interval <= watch_rules.MAX_INTERVAL:
        raise ValueError("Check every 15 minutes to 24 hours.")
    chat_id = str(merged.get("chatId") or "")
    watch.update(url=url, kind=kind, anchor=anchor if kind == "below" else "", needle=needle if kind == "appears" else "",
                 threshold=threshold, intervalMinutes=interval, enabled=merged.get("enabled", True) is not False,
                 notify=merged.get("notify", True) is not False,
                 chatId="" if chat_id.startswith("s-incognito-") or len(chat_id) > 200 else chat_id,
                 incognito=chat_id.startswith("s-incognito-") or merged.get("incognito") is True,
                 name=(re.sub(r"\s+", " ", str(merged.get("name") or "")).strip() or urlsplit(url).hostname or "Web page")[:80])
    return watch


def fresh_state(watch: Dict[str, Any], now: float) -> None:
    watch.update(lastValue=None, alertKey=None, failures=0, lastCheckAt=0, nextCheckAt=int(now), lastStatus="", lastText="")


def put_new(store: Dict[str, Any], raw: Dict[str, Any], now: float) -> Dict[str, Any]:
    """Adds a watch to ``store`` in memory (the caller writes it); raises ValueError."""
    watch = clean(raw)
    watch["id"] = "w-" + secrets.token_hex(5)
    watch["createdAt"] = int(now)
    fresh_state(watch, now)
    if len(store["watches"]) >= MAX_WATCHES:
        raise ValueError("At most %d watches. Remove one first." % MAX_WATCHES)
    store["watches"].append(watch)
    return watch


def put_update(store: Dict[str, Any], wid: str, raw: Dict[str, Any], now: float) -> Dict[str, Any]:
    """Changes a watch in ``store`` in memory (the caller writes it); raises ValueError."""
    old = next((w for w in store["watches"] if w["id"] == wid), None)
    if old is None:
        raise ValueError("That watch no longer exists.")
    watch = clean(raw, old)
    if any(watch.get(k) != old.get(k) for k in WATCHING):
        fresh_state(watch, now)
    elif watch["enabled"] and not old.get("enabled", True):
        watch["nextCheckAt"] = int(now)
    elif watch["intervalMinutes"] != old.get("intervalMinutes"):
        watch["nextCheckAt"] = min(int(old.get("nextCheckAt") or 0), int(now + watch_rules.next_delay(watch["intervalMinutes"], watch.get("failures", 0))))
    store["watches"] = [watch if w["id"] == wid else w for w in store["watches"]]
    return watch


def add(raw: Dict[str, Any], now: Optional[float] = None) -> Dict[str, Any]:
    with lock():
        store = read()
        watch = put_new(store, raw, now or time.time())
        write(store)
    watch_timer.sync(store)
    return watch


def update(wid: str, raw: Dict[str, Any], now: Optional[float] = None) -> Dict[str, Any]:
    with lock():
        store = read()
        watch = put_update(store, wid, raw, now or time.time())
        write(store)
    watch_timer.sync(store)
    return watch


def remove(wid: str) -> bool:
    with lock():
        store = read()
        kept: List[Dict[str, Any]] = [w for w in store["watches"] if w["id"] != wid]
        found = len(kept) != len(store["watches"])
        store["watches"] = kept
        write(store)
    watch_timer.sync(store)
    return found


def _say(value: Dict[str, Any]) -> None:
    print(json.dumps(value, ensure_ascii=False), flush=True)


def _run(action) -> None:  # type: ignore[no-untyped-def]
    try:
        _say({"ok": True, **action()})   # a check brings its own "ok"
    except (ValueError, OSError) as e:
        _say({"ok": False, "error": str(e)})


def cmd_watch_add(payload: Dict[str, Any]) -> None:
    _run(lambda: {"watch": add(payload.get("watch") if isinstance(payload.get("watch"), dict) else {})})


def cmd_watch_list(payload: Dict[str, Any]) -> None:
    _run(lambda: {k: v for k, v in read().items() if k in ("enabled", "watches")})


def cmd_watch_update(payload: Dict[str, Any]) -> None:
    _run(lambda: {"watch": update(str(payload.get("id", "")), {k: payload[k] for k in EDITABLE if k in payload})})


def cmd_watch_remove(payload: Dict[str, Any]) -> None:
    _run(lambda: {"removed": remove(str(payload.get("id", "")))})


def cmd_watch_draft_set(payload: Dict[str, Any]) -> None:
    draft = payload.get("draft") if isinstance(payload.get("draft"), dict) else {}

    def save() -> Dict[str, Any]:
        atomic_write_json(draft_path(), {k: draft[k] for k in EDITABLE if k in draft})
        return {}
    _run(save)


def cmd_watch_draft_take(payload: Dict[str, Any]) -> None:
    def take() -> Dict[str, Any]:
        try:
            with open(draft_path(), encoding="utf-8") as f:
                draft = json.load(f)
            os.unlink(draft_path())
        except (FileNotFoundError, ValueError):
            return {"draft": None}
        return {"draft": draft if isinstance(draft, dict) else None}
    _run(take)


COMMANDS = {"watch_add": cmd_watch_add, "watch_list": cmd_watch_list, "watch_update": cmd_watch_update,
            "watch_remove": cmd_watch_remove, "watch_draft_set": cmd_watch_draft_set, "watch_draft_take": cmd_watch_draft_take}
