// Settings › Schedules' working copy: it offers ScheduleService.qml's API to
// the page and its editor (schedules, preview, save, setEnabled, remove,
// history), but save only checks a schedule with the helper (schedule_check)
// and keeps it here; remove only marks it. Apply or OK (the page's
// saveConfig) sends every change as one command, schedules_apply
// (kdeaichat/schedule_apply.py), which survives OK closing the dialog and
// syncs the timers once. Cancel drops the copy. The chat's own "Schedule a
// message…" editor keeps using ScheduleService directly (no dialog there).
import QtQuick
import "ScheduleDraft.js" as Draft

QtObject {
    id: drafts

    property var base: null            // config/ScheduleService.qml: the saved list and the helper

    // The list as the page shows it (list items: a definition with summary, nextRuns, warnings, runState).
    property var schedules: []
    // id -> checked definition, waiting for Apply; ids to delete.
    property var pendingSaves: ({})
    property var pendingDeletes: []
    // Checks still running; Apply waits for them (flush runs when the last one answers).
    property int _checking: 0
    property bool _flushWanted: false
    readonly property bool dirty: _checking > 0 || Object.keys(pendingSaves).length > 0 || pendingDeletes.length > 0
    property string error: ""

    readonly property bool loaded: !!base && base.loaded
    readonly property bool busy: !!base && base.busy
    readonly property string migrationError: base ? base.migrationError : ""
    readonly property var _saved: base ? base.schedules : []

    on_SavedChanged: if (!dirty) schedules = _saved.slice()

    function refresh(onDone) { if (base) base.refresh(onDone); }
    function preview(schedule, onDone) { base.preview(schedule, onDone); }
    function history(id, onDone) { base.history(id, onDone); }

    function _find(id) {
        for (var i = 0; i < schedules.length; i++)
            if (schedules[i].id === id) return i;
        return -1;
    }

    // onDone({ok, error?, schedule}), like ScheduleService.save.
    function save(schedule, onDone) {
        drafts._check("schedule_check", {"schedule": schedule}, function(data) {
            if (!data.ok) {
                if (onDone) onDone(data);
                return;
            }
            var checked = data.schedule;
            var at = drafts._find(checked.id);
            var item = Object.assign({"runState": at >= 0 ? drafts.schedules[at].runState : {}}, checked,
                                     {"summary": data.summary || "", "nextRuns": data.nextRuns || [], "warnings": data.warnings || []});
            var list = drafts.schedules.slice();
            if (at >= 0) list[at] = item;
            else list.push(item);
            var saves = Object.assign({}, drafts.pendingSaves);
            saves[checked.id] = checked;
            drafts.pendingSaves = saves;
            drafts.schedules = list;
            if (onDone) onDone({"ok": true, "schedule": checked});
        });
    }

    function setEnabled(item, enabled, onDone) {
        var draft = Draft.forSave(Draft.fromListItem(item));
        draft.enabled = enabled;
        save(draft, function(data) {
            if (!data.ok)
                drafts.error = data.error || "";
            if (onDone) onDone(data);
        });
    }

    function remove(id, onDone) {
        var saves = Object.assign({}, pendingSaves);
        delete saves[id];
        var known = _saved.some(function(s) { return s.id === id; });
        schedules = schedules.filter(function(s) { return s.id !== id; });
        pendingSaves = saves;   // set after the list, so the list doesn't follow the saved one again
        if (known && pendingDeletes.indexOf(id) < 0)
            pendingDeletes = pendingDeletes.concat([id]);
        if (onDone) onDone({"ok": true});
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
        var payload = {"save": Object.keys(pendingSaves).map(function(id) { return drafts.pendingSaves[id]; }),
                       "delete": pendingDeletes};
        pendingSaves = ({});
        pendingDeletes = [];
        error = "";
        base.call("schedules_apply", payload, function(data) {
            var failed = (data.errors || []).map(function(e) { return (e.name || e.id) + ": " + e.error; });
            if (!data.ok && failed.length === 0)
                failed.push(data.error || i18n("the helper did not answer")); // qmllint disable unqualified
            drafts.error = failed.length ? i18n("Not saved: %1", failed.join("; ")) : ""; // qmllint disable unqualified
            base.refresh(function() { drafts.schedules = drafts._saved.slice(); });
            if (done) done(data.ok === true);
        });
    }
}
