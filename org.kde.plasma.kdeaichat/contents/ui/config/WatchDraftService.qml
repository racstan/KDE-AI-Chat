// Settings › Schedules › Watches' working copy: it offers WatchService.qml's
// API to config/WatchesSection.qml (watches, add, update, remove, check), but
// add and update only check a watch with the helper (watch_validate) and keep
// it here; remove only marks it. Apply or OK sends every change as one
// command, watches_apply (kdeaichat/watch_apply.py), which survives OK
// closing the dialog. Cancel drops the copy. "Check now" works on saved
// watches only.
import QtQuick

QtObject {
    id: drafts

    property var base: null            // config/WatchService.qml: the saved list and the helper

    property var watches: []
    // newId -> values; id -> changed fields; ids to remove.
    property var pendingAdds: ({})
    property var pendingUpdates: ({})
    property var pendingRemoves: []
    // Checks still running; Apply waits for them (flush runs when the last one answers).
    property int _checking: 0
    property bool _flushWanted: false
    readonly property bool dirty: _checking > 0 || Object.keys(pendingAdds).length > 0 || Object.keys(pendingUpdates).length > 0
                                  || pendingRemoves.length > 0
    property string error: ""
    property int _made: 0

    readonly property bool loaded: !!base && base.loaded
    readonly property var checking: base ? base.checking : ({})
    readonly property var _saved: base ? base.watches : []

    on_SavedChanged: if (!dirty) watches = _saved.slice()

    function refresh(onDone) { base.refresh(onDone); }
    function takeDraft(onDone) { base.takeDraft(onDone); }
    function isNew(id) { return String(id).indexOf("new-") === 0; }

    function _put(id, cleaned) {
        var list = watches.slice();
        var at = -1;
        for (var i = 0; i < list.length; i++)
            if (list[i].id === id) at = i;
        var item = Object.assign({}, at >= 0 ? list[at] : {"lastStatus": "", "lastText": "", "lastCheckAt": 0}, cleaned, {"id": id});
        if (at >= 0) list[at] = item;
        else list.push(item);
        watches = list;
    }

    // onDone({ok, error?}), like WatchService.add.
    function add(values, onDone) {
        drafts._check("watch_validate", {"watch": values}, function(data) {
            if (data.ok) {
                var id = "new-" + (++drafts._made);
                var adds = Object.assign({}, drafts.pendingAdds);
                adds[id] = values;
                drafts.pendingAdds = adds;
                drafts._put(id, data.watch);
            }
            if (onDone) onDone(data);
        });
    }

    function update(id, fields, onDone) {
        var fresh = isNew(id);
        var payload = fresh ? {"watch": Object.assign({}, pendingAdds[id], fields)}
                            : {"watch": Object.assign({}, pendingUpdates[id] || {}, fields), "id": id};
        drafts._check("watch_validate", payload, function(data) {
            if (data.ok) {
                if (fresh) {
                    var adds = Object.assign({}, drafts.pendingAdds);
                    adds[id] = payload.watch;
                    drafts.pendingAdds = adds;
                } else {
                    var updates = Object.assign({}, drafts.pendingUpdates);
                    updates[id] = payload.watch;
                    drafts.pendingUpdates = updates;
                }
                drafts._put(id, data.watch);
            }
            if (onDone) onDone(data);
        });
    }

    function remove(id, onDone) {
        watches = watches.filter(function(w) { return w.id !== id; });
        var adds = Object.assign({}, pendingAdds);
        var updates = Object.assign({}, pendingUpdates);
        delete adds[id];
        delete updates[id];
        if (!isNew(id) && pendingRemoves.indexOf(id) < 0)
            pendingRemoves = pendingRemoves.concat([id]);
        pendingAdds = adds;
        pendingUpdates = updates;
        if (onDone) onDone({"ok": true});
    }

    function check(id, onDone) {
        if (isNew(id) || pendingUpdates[id]) {
            error = i18n("Press Apply first: Check now checks the saved watch."); // qmllint disable unqualified
            if (onDone) onDone({"ok": false, "error": error});
            return;
        }
        base.check(id, function(data) {
            if (data.ok && !data.off && !drafts.dirty) drafts.watches = drafts._saved.slice();
            if (onDone) onDone(data);
        });
    }

    function _check(command, payload, onDone) {
        _checking += 1;
        base.call(command, payload, function(data) {
            onDone(data);
            drafts._checking -= 1;
            if (drafts._checking === 0 && drafts._flushWanted) {
                drafts._flushWanted = false;
                drafts.flush();
            }
        });
    }

    // Saves the changes; done(ok) runs only while the page is still open (Apply).
    function flush(done) {
        if (_checking > 0) {
            _flushWanted = true;
            if (done) done(true);
            return;
        }
        if (!dirty || !base) {
            if (done) done(true);
            return;
        }
        var payload = {"add": Object.keys(pendingAdds).map(function(id) { return drafts.pendingAdds[id]; }),
                       "update": Object.keys(pendingUpdates).map(function(id) { return Object.assign({"id": id}, drafts.pendingUpdates[id]); }),
                       "remove": pendingRemoves};
        pendingAdds = ({});
        pendingUpdates = ({});
        pendingRemoves = [];
        error = "";
        base.call("watches_apply", payload, function(data) {
            var failed = (data.errors || []).map(function(e) { return (e.name || e.id) + ": " + e.error; });
            if (!data.ok)
                failed.push(data.error || i18n("the helper did not answer")); // qmllint disable unqualified
            drafts.error = failed.length ? i18n("Not saved: %1", failed.join("; ")) : ""; // qmllint disable unqualified
            base.refresh(function() { drafts.watches = drafts._saved.slice(); });
            if (done) done(failed.length === 0);
        });
    }
}
