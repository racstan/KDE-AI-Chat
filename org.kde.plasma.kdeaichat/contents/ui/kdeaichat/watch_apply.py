"""Settings › Schedules › Watches: changes saved in one go when OK or Apply is pressed.

The section keeps its edits as a draft (config/WatchDraftService.qml). Done in the form only
checks a watch (watch_validate); Apply or OK sends every change as one command (watches_apply),
so OK closing the dialog can't cut a chain of commands short. Changes are made under the store's
lock to the file as it is then; the timer is synced once.

  watch_validate {watch, id?}  -> {ok, watch (cleaned, over the saved one when id is given) | error}
  watches_apply  {add: [watch], update: [{id, ...fields}], remove: [ids]}
                 -> {ok, errors: [{id, name, error}], watches}
                 A watch that can't be saved is skipped and named in `errors`.
"""
import time
from typing import Any, Dict, List

from kdeaichat import watch_store as ws
from kdeaichat import watch_timer

MAX_CHANGES = 2 * ws.MAX_WATCHES


def cmd_watch_validate(payload: Dict[str, Any]) -> None:
    def check() -> Dict[str, Any]:
        raw = payload.get("watch") if isinstance(payload.get("watch"), dict) else {}
        wid = str(payload.get("id") or "")
        old = next((w for w in ws.read()["watches"] if w["id"] == wid), None) if wid else None
        if wid and old is None:
            raise ValueError("That watch no longer exists.")
        return {"watch": ws.clean({k: raw[k] for k in ws.EDITABLE if k in raw}, old)}
    ws._run(check)


def _list(payload: Dict[str, Any], name: str) -> List[Any]:
    value = payload.get(name) or []
    if not isinstance(value, list) or len(value) > MAX_CHANGES:
        raise ValueError("Too many changes at once.")
    return value


def cmd_watches_apply(payload: Dict[str, Any]) -> None:
    def apply() -> Dict[str, Any]:
        additions, updates, removals = _list(payload, "add"), _list(payload, "update"), _list(payload, "remove")
        now = time.time()
        errors = []
        with ws.lock():
            store = ws.read()
            before = list(store["watches"])
            doomed = {str(w) for w in removals}
            store["watches"] = [w for w in store["watches"] if w["id"] not in doomed]
            for fields in updates:
                wid = str(fields.get("id", "")) if isinstance(fields, dict) else ""
                try:
                    if not isinstance(fields, dict):
                        raise ValueError("Each change must be an object.")
                    ws.put_update(store, wid, {k: fields[k] for k in ws.EDITABLE if k in fields}, now)
                except ValueError as e:
                    errors.append({"id": wid, "name": str(fields.get("name") or "") if isinstance(fields, dict) else "", "error": str(e)})
            for raw in additions:
                try:
                    if not isinstance(raw, dict):
                        raise ValueError("Each watch must be an object.")
                    ws.put_new(store, raw, now)
                except ValueError as e:
                    errors.append({"id": "", "name": str(raw.get("name") or "") if isinstance(raw, dict) else "", "error": str(e)})
            if store["watches"] != before:
                ws.write(store)
        watch_timer.sync(store)
        return {"errors": errors, "watches": store["watches"]}
    ws._run(apply)


COMMANDS = {
    "watch_validate": cmd_watch_validate,
    "watches_apply": cmd_watches_apply,
}
