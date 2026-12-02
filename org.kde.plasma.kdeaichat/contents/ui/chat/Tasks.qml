// Background tasks (docs/plan/09-topics.md): the widget's view of the tasks kdeaichat/task_*.py run in their own
// processes. It lives as long as the widget (not the popup), keeps the list, and tells the panel icon when a
// task needs the user or ended. While no task is active nothing runs here: no timer, no helper call. While one is
// active, the list is read again every few seconds. Does nothing at all while the feature is off
// (Settings › Features › Background tasks, key backgroundTasksEnabled).
// `chat` is the widget root (main.qml); `statusRef` is the PanelStatus.
import QtQuick
import "Tasks.js" as Logic

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

Item {
    id: tasks
    visible: false

    property var chat: null
    property var statusRef: null
    // runHelper(command, payload, onDone(stdout, exitCode, stderr)); tests replace it.
    property var runHelper: function(command, payload, onDone) { tasks.chat.store.runHelper(command, payload, onDone); }
    readonly property bool featureOn: !!chat && !!chat.plasmoid && chat.plasmoid.configuration.backgroundTasksEnabled === true

    // Newest data from task_list, in the order of Logic.sorted.
    property var list: []
    readonly property var counts: Logic.counts(list)
    property real nowSec: Date.now() / 1000
    property int pollMs: 4000
    property var _needs: ({})

    // A task finished (done or failed) while this widget was watching.
    signal ended(var task)

    function _parse(stdout) {
        try {
            return JSON.parse(String(stdout).trim().split("\n").pop());
        } catch (e) {
            return null;
        }
    }

    function _apply(newList) {
        var sorted = Logic.sorted(newList);
        var change = Logic.changes(tasks.list, sorted);
        tasks.list = sorted;
        tasks.nowSec = Date.now() / 1000;
        var needs = {};
        change.needs.forEach(function(t) {
            needs["task-" + t.id] = t.chatId;
            if (tasks.statusRef)
                tasks.statusRef.track("request", t.chatId, "task-" + t.id);
        });
        for (const key in tasks._needs) {
            if (!needs[key] && tasks.statusRef)
                tasks.statusRef.track("resolved", tasks._needs[key], key);
        }
        tasks._needs = needs;
        change.ended.forEach(function(t) {
            if (tasks.statusRef)
                tasks.statusRef.track(t.state === "failed" ? "failed" : "reply", t.chatId, "");
            tasks.ended(t);
        });
    }

    // Reads the list again; done(ok) when given.
    function refresh(done) {
        if (!featureOn) {
            _apply([]);
            if (done)
                done(false);
            return;
        }
        runHelper("task_list", {}, function(stdout) {
            var result = tasks._parse(stdout);
            if (result && result.ok)
                tasks._apply(result.tasks || []);
            if (done)
                done(!!result && result.ok === true);
        });
    }

    function taskById(id) {
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === id)
                return list[i];
        }
        return null;
    }

    // The settings of the chat a task starts from: {mode, provider, model}.
    function _setup(chatId) {
        var eff = chat.effectiveConfig(chatId);
        return {"mode": eff.mode === "provider" ? "direct" : eff.mode, "provider": eff.provider || "", "model": eff.model || ""};
    }

    // Starts a task for `request` from the chat `chatId`; done({ok, error, task, folder}). An incognito chat can't.
    function create(request, chatId, done) {
        if (!featureOn) {
            done({"ok": false, "error": i18n("Background tasks are turned off in Settings › Features.")});
            return;
        }
        var taskMode = chat.effectiveConfig(chatId).mode;
        if (taskMode === "agui" || taskMode === "acp") {
            done({"ok": false, "error": taskMode === "acp" ? i18n("Background tasks aren't available in ACP chats.") : i18n("Background tasks aren't available in AG-UI chats.")});
            return;
        }
        if (String(chatId).indexOf("s-incognito-") === 0 || (chat.incognito && chat.incognito.active)) {
            done({"ok": false, "error": i18n("Incognito chats can't start background tasks.")});
            return;
        }
        var payload = Object.assign({"request": request, "chatId": String(chatId)}, _setup(chatId));
        runHelper("task_add", payload, function(stdout) {
            var added = tasks._parse(stdout);
            if (!added || !added.ok) {
                done({"ok": false, "error": added && added.error ? String(added.error) : i18n("The task could not be created.")});
                return;
            }
            runHelper("task_start", {"id": added.task.id}, function() {
                tasks.refresh(function() { done({"ok": true, "task": added.task, "folder": String(added.folder || "")}); });
            });
        });
    }

    function _act(command, payload, done) {
        runHelper(command, payload, function(stdout) {
            var result = tasks._parse(stdout);
            tasks.refresh(function() { if (done) done(result || {"ok": false}); });
        });
    }

    function stop(id) { _act("task_stop", {"id": id}); }
    function retry(id, fresh) { _act("task_retry", {"id": id, "fresh": fresh === true}); }
    function remove(id) { _act("task_remove", {"id": id}); }

    // The user's answer to a task's request for approval (the card in the task's detail view).
    function answer(id, requestId, allow, done) {
        _act("task_answer", {"id": id, "requestId": requestId, "allow": allow === true}, done);
    }

    // done({ok, task, notes, pending, log}).
    function detail(id, done) {
        runHelper("task_get", {"id": id}, function(stdout) { done(tasks._parse(stdout) || {"ok": false}); });
    }

    function saveNotes(id, text, done) {
        runHelper("task_notes_set", {"id": id, "notes": text}, function(stdout) { done(tasks._parse(stdout) || {"ok": false}); });
    }

    Timer {
        interval: tasks.pollMs
        repeat: true
        running: tasks.featureOn && tasks.counts.active > 0
        onTriggered: tasks.refresh()
    }

    // While a task is active, the "running for" times move on.
    Timer {
        interval: 15000
        repeat: true
        running: tasks.featureOn && tasks.counts.active > 0
        onTriggered: tasks.nowSec = Date.now() / 1000
    }

    onFeatureOnChanged: refresh()

    // At start: tasks that were running when the computer stopped are marked, and waiting ones go on.
    Component.onCompleted: {
        if (featureOn && chat && chat.store)
            runHelper("task_sync", {"enabled": true}, function() { tasks.refresh(); });
    }
}
