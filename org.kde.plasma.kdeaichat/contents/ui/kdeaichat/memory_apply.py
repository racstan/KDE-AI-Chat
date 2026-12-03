"""Settings › Memory's changes, saved in one go when OK or Apply is pressed.

The settings page keeps its edits as a draft (config/MemoryDraft.qml) and sends what changed
here as one command, so OK closing the dialog can't cut a chain of commands short. The
changes are applied to the file as it is now, under the store's lock: a memory the widget
added meanwhile (/remember) stays, and one deleted meanwhile is not brought back by an edit.

  memory_apply  {delete: [ids], update: [{id, text?, pinned?, enabled?, scope?, projectId?, chatId?}],
                 add: [{text, scope, projectId?, chatId?, pinned?, enabled?}]}
                -> {memories, skipped}  (skipped: edits of memories no longer there, or that
                   would make a copy of another memory, and additions already there)
"""
from typing import Any, Dict, List

from kdeaichat import memory as store
from kdeaichat.common import as_bool


def _clean_update(raw: Any) -> Dict[str, Any]:
    if not isinstance(raw, dict):
        raise ValueError("each update must be an object")
    fields: Dict[str, Any] = {"id": store._id(raw.get("id"), store._MEMORY_ID, "memory id")}
    if "text" in raw:
        fields["text"] = store.clean_text(raw.get("text"))
    if "scope" in raw:
        fields.update(store._scope_fields(raw))
    for flag in ("pinned", "enabled"):
        if flag in raw:
            fields[flag] = as_bool(raw.get(flag), False)
    return fields


def _clean_add(raw: Any) -> Dict[str, Any]:
    if not isinstance(raw, dict):
        raise ValueError("each item must be an object")
    memory = {"text": store.clean_text(raw.get("text"))}
    memory.update(store._scope_fields(raw))
    memory["pinned"] = as_bool(raw.get("pinned"), False)
    memory["enabled"] = as_bool(raw.get("enabled"), True)
    memory["created"] = store._created(raw.get("created"))
    memory["sourceChatId"] = store._id(raw.get("sourceChatId"), store._CHAT_ID, "chat id", allow_empty=True)
    return memory


def apply(memories: List[Dict[str, Any]], delete: List[str], updates: List[Dict[str, Any]],
          additions: List[Dict[str, Any]]) -> "tuple[List[Dict[str, Any]], int]":
    """The list after the changes, and how many were skipped. Pure: no file access."""
    doomed = set(delete)
    out = [m for m in memories if m["id"] not in doomed]
    skipped = 0
    for fields in updates:
        index = next((i for i, m in enumerate(out) if m["id"] == fields["id"]), -1)
        if index < 0:
            skipped += 1
            continue
        changed = dict(out[index], **fields)
        key = store._key(changed)
        if key != store._key(out[index]) and any(store._key(m) == key for j, m in enumerate(out) if j != index):
            skipped += 1
            continue
        out[index] = changed
    taken = {m["id"] for m in out}
    keys = {store._key(m) for m in out}
    for memory in additions:
        if store._key(memory) in keys:
            skipped += 1
            continue
        if len(out) >= store.MAX_MEMORIES:
            raise ValueError("there are already %d memories" % store.MAX_MEMORIES)
        memory_id = store._new_id(taken)
        out.append(dict({"id": memory_id}, **memory))
        taken.add(memory_id)
        keys.add(store._key(memory))
    return out, skipped


def cmd_memory_apply(payload: Dict[str, Any]) -> None:
    delete = [store._id(v, store._MEMORY_ID, "memory id")
              for v in store._list_of(payload, "delete", store.MAX_IDS_PER_CALL)]
    updates = [_clean_update(v) for v in store._list_of(payload, "update", store.MAX_MEMORIES)]
    additions = [_clean_add(v) for v in store._list_of(payload, "add", store.MAX_ITEMS_PER_CALL)]
    with store._locked():
        before = store.load()
        memories, skipped = apply(before, delete, updates, additions)
        if memories != before:
            store._save(memories)
    store._print({"memories": memories, "skipped": skipped})


COMMANDS = {
    "memory_apply": cmd_memory_apply,
}
