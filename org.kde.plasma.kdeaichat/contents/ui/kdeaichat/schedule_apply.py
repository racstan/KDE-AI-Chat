"""Settings › Schedules' changes, saved in one go when OK or Apply is pressed.

The settings page keeps its edits as a draft (config/ScheduleDraftService.qml). Done in the
editor only checks a schedule (schedule_check); Apply or OK sends every change as one command
(schedules_apply), so OK closing the dialog can't cut a chain of commands short. Changes are
made under the store's lock to the file as it is then; the timers are synced once.

  schedule_check   {schedule}  -> {ok, error?, schedule (checked, with its id),
                                               summary, nextRuns, warnings}
  schedules_apply  {save: [schedules], delete: [ids]}
                   -> {ok, errors: [{id, name, error}], saved: [ids], removed: [ids], units}
                   A schedule that can't be saved is skipped and named in `errors`.
"""
from typing import Any, Dict, List

from kdeaichat import schedule_store as ss
from kdeaichat.common import atomic_write_json, schedule_store_lock
from kdeaichat.schedule_model import ID_RE, now_local
from kdeaichat.schedule_runs import remove_run_state

MAX_CHANGES = 200


def cmd_schedule_check(payload: Dict[str, Any]) -> None:
    """Whether a draft could be saved, without saving it (the editor's Done)."""
    now = now_local()
    raw = payload.get("schedule")
    try:
        if not isinstance(raw, dict):
            raise ValueError("schedule is required")
        store = ss.load_store(now)
        schedule, _ = ss.prepare(store, raw, now)
    except (ValueError, TypeError) as e:
        ss._out({"ok": False, "error": str(e)})
        return
    ss._out({"ok": True, "schedule": schedule, **ss._describe(schedule, now)})


def _list(payload: Dict[str, Any], name: str) -> List[Any]:
    value = payload.get(name) or []
    if not isinstance(value, list) or len(value) > MAX_CHANGES:
        raise ValueError(name + " must be a list of at most %d" % MAX_CHANGES)
    return value


def cmd_schedules_apply(payload: Dict[str, Any]) -> None:
    now = now_local()
    try:
        saves = _list(payload, "save")
        deletes = _list(payload, "delete")
        if any(not isinstance(sid, str) or not ID_RE.match(sid) for sid in deletes):
            raise ValueError("invalid schedule id")
    except ValueError as e:
        ss._out({"ok": False, "error": str(e), "errors": [], "saved": [], "removed": []})
        return
    errors, saved = [], []
    with schedule_store_lock():
        store = ss.read_store() or ss._migrate_locked(now)
        doomed = set(deletes)
        removed = [s["id"] for s in store["schedules"] if s["id"] in doomed]
        store["schedules"] = [s for s in store["schedules"] if s["id"] not in doomed]
        for raw in saves:
            name = str(raw.get("name") or "") if isinstance(raw, dict) else ""
            sid = str(raw.get("id") or "") if isinstance(raw, dict) else ""
            try:
                if not isinstance(raw, dict):
                    raise ValueError("schedule is required")
                if sid in doomed:
                    continue
                saved.append(ss.put(store, raw, now)["id"])
            except (ValueError, TypeError) as e:
                errors.append({"id": sid, "name": name, "error": str(e)})
        if saved or removed:
            atomic_write_json(ss.store_path(), store)
        units = ss._sync(store, now)
    for sid in removed:
        remove_run_state(sid)
    ss._out({"ok": not errors, "errors": errors, "saved": saved, "removed": removed, "units": units})


COMMANDS = {
    "schedule_check": cmd_schedule_check,
    "schedules_apply": cmd_schedules_apply,
}
