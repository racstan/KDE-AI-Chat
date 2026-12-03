// Settings › Memory's working copy of the memories: adding, editing, pinning,
// turning on or off and deleting change only `list` until Apply or OK. flush()
// (the page's saveConfig()) sends what changed as one helper command,
// memory_apply (kdeaichat/memory_apply.py), which survives OK closing the
// dialog. Cancel drops the copy. `store` is store/MemoryStore.qml: it loads
// the saved list and takes the helper's answer.
import QtQuick

QtObject {
    id: draft

    property var store: null
    // The working copy; memories added here have a "new-" id until saved.
    property var list: []
    property bool dirty: false
    property int _made: 0
    // The saved list; the copy follows it until the first change.
    // (Only real memories: a broken helper answer must not break the page.)
    readonly property var _saved: (store && Array.isArray(store.list) ? store.list : [])
        .filter(function(m) { return !!m && typeof m === "object" && !!m.id; })

    on_SavedChanged: if (!dirty) list = _saved.slice()

    function _key(m) {
        return [String(m.text || "").split(/\s+/).join(" ").trim().toLowerCase(), m.scope || "all",
                m.scope === "project" ? m.projectId || "" : "", m.scope === "chat" ? m.chatId || "" : ""].join("\u0001");
    }

    function _set(next) {
        list = next;
        dirty = true;
    }

    function byId(id) {
        return list.filter(function(m) { return m.id === id; })[0] || null;
    }

    // callback(ok): false for an empty text. The same memory twice is kept once.
    function add(fields, callback) {
        var memory = Object.assign({"scope": "all", "projectId": "", "chatId": "", "pinned": false, "enabled": true},
                                   fields || {}, {"id": "new-" + (++_made), "created": Date.now()});
        memory.text = String(memory.text || "").trim();
        var key = _key(memory);
        if (memory.text === "" || list.some(function(m) { return draft._key(m) === key; })) {
            if (callback) callback(memory.text !== "");
            return;
        }
        _set(list.concat([memory]));
        if (callback) callback(true);
    }

    function update(id, fields, callback) {
        fields = Object.assign({}, fields || {});
        if (fields.text !== undefined)
            fields.text = String(fields.text).replace(/\r\n?/g, "\n").trim();
        var changed = false;
        var next = list.map(function(m) {
            if (m.id !== id) return m;
            changed = Object.keys(fields).some(function(name) { return m[name] !== fields[name]; });
            return Object.assign({}, m, fields);
        });
        if (changed) _set(next);
        if (callback) callback(changed);
    }

    function setPinned(id, on, callback) { update(id, {"pinned": on === true}, callback); }
    function setEnabled(id, on, callback) { update(id, {"enabled": on === true}, callback); }

    function remove(id, callback) {
        _set(list.filter(function(m) { return m.id !== id; }));
        if (callback) callback(true);
    }

    // Puts deleted memories back as they were (Undo).
    function restore(memories, callback) {
        var ids = {};
        list.forEach(function(m) { ids[m.id] = true; });
        _set(list.concat((memories || []).filter(function(m) { return !ids[m.id]; })));
        if (callback) callback(true);
    }

    // What changed against the saved list: {delete, update, add}, as memory_apply takes it.
    function changes() {
        var saved = {};
        _saved.forEach(function(m) { saved[m.id] = m; });
        var kept = {};
        var out = {"delete": [], "update": [], "add": []};
        list.forEach(function(m) {
            if (!saved[m.id]) {
                out.add.push({"text": m.text, "scope": m.scope, "projectId": m.projectId || "", "chatId": m.chatId || "",
                              "pinned": m.pinned === true, "enabled": m.enabled !== false});
                return;
            }
            kept[m.id] = true;
            var was = saved[m.id];
            var fields = {};
            ["text", "pinned", "enabled"].forEach(function(name) {
                if (m[name] !== was[name]) fields[name] = m[name];
            });
            if (m.scope !== was.scope || m.projectId !== was.projectId || m.chatId !== was.chatId) {
                fields.scope = m.scope;
                fields.projectId = m.projectId || "";
                fields.chatId = m.chatId || "";
            }
            if (Object.keys(fields).length > 0)
                out.update.push(Object.assign({"id": m.id}, fields));
        });
        _saved.forEach(function(m) { if (!kept[m.id]) out.delete.push(m.id); });
        return out;
    }

    function discard() {
        dirty = false;
        list = _saved.slice();
    }

    // Saves the changes; done(ok) runs only while the page is still open (Apply).
    function flush(done) {
        if (!dirty || !store) {
            if (done) done(true);
            return;
        }
        var payload = changes();
        dirty = false;   // the helper's answer replaces the copy
        if (payload.delete.length + payload.update.length + payload.add.length === 0) {
            list = _saved.slice();
            if (done) done(true);
            return;
        }
        store.apply(payload, function(ok) {
            if (!ok) draft.dirty = true;   // keep the edits: Apply again tries again
            else draft.list = draft._saved.slice();
            if (done) done(ok);
        });
    }
}
