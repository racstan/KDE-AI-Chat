.pragma library

// Background tasks (docs/plan/09-topics.md): the pure parts of chat/Tasks.qml and the Tasks list. A task is
// the object kdeaichat/task_store.py keeps: {id, title, request, chatId, mode, provider, model, state, statusText,
// calls, createdAt, startedAt, endedAt, error, result, ...}. States: queued, running, needs_you, done, failed, stopped.

var ACTIVE = ["queued", "running", "needs_you"];

// Marks text for translation (xgettext -kI18N_NOOP); the QML shows it through i18n().
function I18N_NOOP(text) {
    return text;
}

var STATE_LABELS = {
    "queued": I18N_NOOP("Waiting"),
    "running": I18N_NOOP("Running"),
    "needs_you": I18N_NOOP("Needs you"),
    "done": I18N_NOOP("Done"),
    "failed": I18N_NOOP("Failed"),
    "stopped": I18N_NOOP("Stopped")
};

var MODE_LABELS = {"direct": I18N_NOOP("Direct"), "opencode": I18N_NOOP("OpenCode"), "pi": I18N_NOOP("Pi")};

function isActive(task) {
    return !!task && ACTIVE.indexOf(task.state) >= 0;
}

// Tasks that wait for or can be retried; a finished task can be retried, an active one stopped.
function canStop(task) {
    return isActive(task);
}

function canRetry(task) {
    return !!task && !isActive(task);
}

function canRemove(task) {
    return !!task && !isActive(task);
}

// Active tasks first (needs you, running, waiting), then the others, newest first within a group.
function sorted(tasks) {
    var rank = {"needs_you": 0, "running": 1, "queued": 2, "failed": 3, "done": 4, "stopped": 5};
    return (tasks || []).slice().sort(function(a, b) {
        var ra = rank[a.state] === undefined ? 9 : rank[a.state];
        var rb = rank[b.state] === undefined ? 9 : rank[b.state];
        return ra !== rb ? ra - rb : (b.createdAt || 0) - (a.createdAt || 0);
    });
}

// {active, needs, total}: for the badge on the Tasks entry.
function counts(tasks) {
    var out = {"active": 0, "needs": 0, "total": (tasks || []).length};
    (tasks || []).forEach(function(t) {
        if (isActive(t))
            out.active++;
        if (t.state === "needs_you")
            out.needs++;
    });
    return out;
}

// "3 min", "45 s", "1 h 05 min": how long a task has run (until `now` seconds, or its end).
function elapsed(task, now) {
    if (!task || !task.startedAt)
        return "";
    var end = task.endedAt && !isActive(task) ? task.endedAt : now;
    var s = Math.max(0, Math.floor(end - task.startedAt));
    if (s < 60)
        return s + " s";
    var m = Math.floor(s / 60);
    if (m < 60)
        return m + " min";
    var mm = m % 60;
    return Math.floor(m / 60) + " h " + (mm < 10 ? "0" : "") + mm + " min";
}

// One line under the title: what the task says it is doing, or why it ended.
function detailLine(task) {
    if (!task)
        return "";
    if (task.state === "failed")
        return String(task.error || "");
    if (task.statusText)
        return String(task.statusText);
    if (task.state === "done")
        return String(task.result || "").replace(/\s+/g, " ").trim().substring(0, 140);
    return String(task.lastActivity || "");
}

// What changed between two lists, for the panel icon and the notifications:
// {needs: [task], ended: [task]} where `needs` are tasks now waiting for the user and `ended` tasks that
// were active before and are done or failed now.
function changes(before, after) {
    var old = {};
    (before || []).forEach(function(t) { old[t.id] = t; });
    var out = {"needs": [], "ended": []};
    (after || []).forEach(function(t) {
        if (t.state === "needs_you")
            out.needs.push(t);
        var was = old[t.id];
        if (was && isActive(was) && (t.state === "done" || t.state === "failed"))
            out.ended.push(t);
    });
    return out;
}

// The text after /task: {ok: true, request} or {ok: false}.
function commandArg(arg) {
    var request = String(arg || "").replace(/\s+/g, " ").trim();
    return request === "" ? {"ok": false} : {"ok": true, "request": String(arg).trim()};
}
