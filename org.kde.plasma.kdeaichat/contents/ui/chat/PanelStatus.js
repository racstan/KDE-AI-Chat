.pragma library

// What the panel icon shows (chat/PanelStatus.qml, chat/PanelBadge.qml): one state for all chats of
// this widget, by priority:
//   needs   a permission or question card is waiting
//   error   the last run of a chat failed and that chat has not been opened since
//   working a reply is being written or a tool is running
//   reply   a reply finished while that chat was not on screen and it has not been opened since
//   idle    nothing
// A state is a plain object {requests: {requestId: chatId}, replies: {chatId: true}, errors: {chatId: true},
// working: chatId or ""}; every function returns a new state. Incognito chats are tracked like the others;
// only their name is left out of the text (see subject()).

var KINDS = ["needs", "error", "working", "reply", "idle"];

function create() {
    return {"requests": {}, "replies": {}, "errors": {}, "working": ""};
}

function copy(s) {
    return {"requests": Object.assign({}, s.requests), "replies": Object.assign({}, s.replies),
            "errors": Object.assign({}, s.errors), "working": s.working};
}

// A permission or question card appeared in chat `chatId`.
function requestOpened(s, chatId, requestId) {
    var n = copy(s);
    n.requests[String(requestId)] = String(chatId);
    return n;
}

function requestResolved(s, requestId) {
    var n = copy(s);
    delete n.requests[String(requestId)];
    return n;
}

// A run started in `chatId` (an earlier unseen error of that chat is over).
function runStarted(s, chatId) {
    var n = copy(s);
    n.working = String(chatId);
    delete n.errors[String(chatId)];
    return n;
}

// The run ended: cards that are still open can no longer be answered.
function runEnded(s, chatId) {
    var n = copy(s);
    n.working = "";
    for (var id in n.requests) {
        if (n.requests[id] === String(chatId))
            delete n.requests[id];
    }
    return n;
}

// `seen`: the popup is open on that chat, so there is nothing to come back for.
function replyFinished(s, chatId, seen) {
    var n = copy(s);
    if (!seen)
        n.replies[String(chatId)] = true;
    return n;
}

function failed(s, chatId, seen) {
    var n = copy(s);
    if (!seen)
        n.errors[String(chatId)] = true;
    return n;
}

// The popup shows `chatId` now: its "new reply" and "error" are seen.
function opened(s, chatId) {
    var n = copy(s);
    delete n.replies[String(chatId)];
    delete n.errors[String(chatId)];
    return n;
}

// The chat was deleted.
function forget(s, chatId) {
    var n = copy(s);
    var id = String(chatId);
    delete n.replies[id];
    delete n.errors[id];
    if (n.working === id)
        n.working = "";
    for (var r in n.requests) {
        if (n.requests[r] === id)
            delete n.requests[r];
    }
    return n;
}

// {kind, chatId}: the state to show, with the chat it is about ("" for none).
function current(s) {
    var ids = Object.keys(s.requests);
    if (ids.length > 0)
        return {"kind": "needs", "chatId": s.requests[ids[0]]};
    var errs = Object.keys(s.errors);
    if (errs.length > 0)
        return {"kind": "error", "chatId": errs[0]};
    if (s.working !== "")
        return {"kind": "working", "chatId": s.working};
    var reps = Object.keys(s.replies);
    if (reps.length > 0)
        return {"kind": "reply", "chatId": reps[0]};
    return {"kind": "idle", "chatId": ""};
}

function isIncognito(chatId) {
    return String(chatId).indexOf("s-incognito-") === 0;
}

// The chat's name for the tooltip, or "" when it must not be shown (an incognito chat or no name).
function subject(chatId, title) {
    return isIncognito(chatId) ? "" : String(title || "").trim();
}
