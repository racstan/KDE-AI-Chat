"""Checks the watches: ``watch_check`` (what the systemd timer starts) and ``watch_sync``.

- ``watch_check {id?}``  -> ``{ok, checked, alerts, watches}``: no id: every watch that is due (at most 20 per
  run; the rest are due next time); with an id: that watch now ("Check now"). Does nothing while the feature is off.
- ``watch_sync {enabled}`` -> ``{ok, timer, errors}``: records whether the feature is on and installs or removes
  the timer to match (watch_timer.py). The widget calls it on start and when the switch is saved.

A page is read with web_tools.fetch_url, so the same rules apply as for the AI's own tool: public addresses
only (also after redirects and DNS), size and time limits, text only. Nothing is sent to any AI, no key is
involved, and the address is never on a command line. After a failure the next check waits
interval x 2 for each failure in a row, at most 24 hours; a success starts over (watch_rules.next_delay).
"""
import os
import sys
import time
from typing import Any, Callable, Dict, List, Optional, Tuple

from kdeaichat import watch_alert, watch_rules, watch_store, watch_timer

MAX_PER_RUN = 20
MAX_CHARS = 100000

Fetcher = Callable[[str], Tuple[str, bool]]


def default_fetch(url: str) -> Tuple[str, bool]:
    folder = os.path.dirname(os.path.abspath(__file__))
    if folder not in sys.path:
        sys.path.insert(0, folder)    # web_tools imports its helpers by plain name (it also runs inside the tool bridge)
    import web_tools
    return web_tools.fetch_url(url, MAX_CHARS)


def check_one(watch: Dict[str, Any], fetch: Fetcher, now: float) -> Tuple[Dict[str, Any], Optional[str]]:
    """(changes to save on the watch, alert text or None). Never raises."""
    interval = int(watch.get("intervalMinutes") or 60)
    failures = int(watch.get("failures") or 0)
    problem = ""
    try:
        text, is_error = fetch(watch["url"])
        if is_error:
            problem = text
        else:
            state, alert = watch_rules.evaluate(watch, text)
            problem = state.pop("problem", "")
    except Exception as e:  # noqa: BLE001  (a bad page must never stop the other watches)
        problem, state, alert = "The check failed: %s" % e, {}, None
    if problem:
        failures += 1
        return {"failures": failures, "lastStatus": "error", "lastText": problem[:300], "lastCheckAt": int(now),
                "nextCheckAt": int(now) + watch_rules.next_delay(interval, failures)}, None
    state.update(failures=0, lastStatus="ok", lastText=state.pop("summary"), lastCheckAt=int(now),
                 nextCheckAt=int(now) + watch_rules.next_delay(interval, 0))
    return state, alert


def run_checks(ident: str = "", *, fetch: Optional[Fetcher] = None, now: Optional[float] = None) -> Dict[str, Any]:
    fetch = fetch or default_fetch
    now = now if now is not None else time.time()
    with watch_store.lock():
        store = watch_store.read()
        if not store["enabled"]:
            return {"ok": True, "checked": 0, "alerts": 0, "off": True, "watches": store["watches"]}
        picked = [w for w in store["watches"] if (w["id"] == ident if ident else
                                                  w.get("enabled", True) is not False and int(w.get("nextCheckAt") or 0) <= now)]
    picked = picked[:MAX_PER_RUN]
    results = [(w["id"], w.get("lastCheckAt"), *check_one(w, fetch, now)) for w in picked]
    alerts: List[Tuple[Dict[str, Any], str]] = []
    with watch_store.lock():
        store = watch_store.read()
        for wid, stamp, patch, alert in results:
            current = next((w for w in store["watches"] if w["id"] == wid), None)
            if current is None or current.get("lastCheckAt") != stamp:   # removed, or another check got there first
                continue
            current.update(patch)
            if alert:
                alerts.append((dict(current), alert))
        if results:
            watch_store.write(store)
    for watch, text in alerts:
        watch_alert.deliver(watch, text)
    return {"ok": True, "checked": len(results), "alerts": len(alerts), "watches": store["watches"]}


def sync(enabled: bool) -> Dict[str, Any]:
    with watch_store.lock():
        store = watch_store.read()
        if store["enabled"] != enabled:
            store["enabled"] = enabled
            watch_store.write(store)
    return watch_timer.sync(store)


def cmd_watch_check(payload: Dict[str, Any]) -> None:
    watch_store._run(lambda: run_checks(str(payload.get("id", ""))))


def cmd_watch_sync(payload: Dict[str, Any]) -> None:
    watch_store._run(lambda: sync(payload.get("enabled") is True))


COMMANDS = {"watch_check": cmd_watch_check, "watch_sync": cmd_watch_sync}
