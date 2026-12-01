// The web-page watches through the helper's commands (kdeaichat/watch_store.py, watch_check.py):
// watch_list, watch_add, watch_update, watch_remove, watch_check, watch_draft_take. Used by
// config/WatchesSection.qml. Every address and text goes through HelperRunner's private payload file.
import QtQuick
import "../store" as Store

Item {
    id: service
    visible: false

    property string helperPath: {
        var path = decodeURIComponent(String(Qt.resolvedUrl("../kde_ai_helper.py")).replace(/^file:\/\//, ""));
        return path.endsWith("/contents/ui/kde_ai_helper.py") ? path : "";
    }
    // run(command, payload, onDone(stdout, exitCode, stderr)); tests give `override` (the section's runHelper),
    // which is read at each call, so it is in use from the first one.
    property var override: null
    property var run: function(command, payload, onDone) {
        if (service.override)
            service.override(command, payload, onDone);
        else
            runner.run(command, payload, onDone);
    }

    property var watches: []
    property bool loaded: false
    property string error: ""
    // Ids being checked right now.
    property var checking: ({})

    Store.HelperRunner {
        id: runner
        helperPath: service.helperPath
    }

    function _parse(stdout, stderr) {
        const lines = String(stdout || "").trim().split("\n");
        for (let i = lines.length - 1; i >= 0; i--) {
            try {
                const data = JSON.parse(lines[i]);
                if (data && typeof data === "object")
                    return data;
            } catch (e) {
            }
        }
        return {"ok": false, "error": String(stderr || "").trim().split("\n").pop() || "the helper did not answer"};
    }

    function call(command, payload, onDone) {
        run(command, payload, function(stdout, code, stderr) {
            var data = service._parse(stdout, stderr);
            if (onDone)
                onDone(data);
        });
    }

    function refresh(onDone) {
        call("watch_list", {}, function(data) {
            loaded = true;
            if (data.ok) {
                watches = data.watches || [];
                error = "";
            } else {
                error = data.error || "";
            }
            if (onDone)
                onDone(data);
        });
    }

    // onDone({ok, error?, watch?}); the list is reloaded after a change.
    function _change(command, payload, onDone) {
        call(command, payload, function(data) {
            if (data.ok)
                service.refresh();
            if (onDone)
                onDone(data);
        });
    }

    function add(draft, onDone) {
        _change("watch_add", {"watch": draft}, onDone);
    }

    function update(id, fields, onDone) {
        _change("watch_update", Object.assign({"id": id}, fields), onDone);
    }

    function remove(id, onDone) {
        _change("watch_remove", {"id": id}, onDone);
    }

    function check(id, onDone) {
        var busy = Object.assign({}, checking);
        busy[id] = true;
        checking = busy;
        call("watch_check", {"id": id}, function(data) {
            var done = Object.assign({}, service.checking);
            delete done[id];
            service.checking = done;
            if (data.ok && !data.off)
                service.watches = data.watches || service.watches;
            else if (!data.ok)
                service.error = data.error || "";
            if (onDone)
                onDone(data);
        });
    }

    // The values /watch left for the form, or null.
    function takeDraft(onDone) {
        call("watch_draft_take", {}, function(data) {
            onDone(data.ok && data.draft ? data.draft : null);
        });
    }
}
