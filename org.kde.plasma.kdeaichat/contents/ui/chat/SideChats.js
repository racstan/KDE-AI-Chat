.pragma library

// Side chats: a small chat opened from one message of a direct chat, with the chat up to that message as
// context. They are kept on the parent chat as `sideChats`: [{id, anchorId, createdAt, messages}] where
// `anchorId` is the id of the message it was opened from and `messages` are [{id, role, content, at}] with
// the roles "user" and "assistant". Pure functions only; chat/SideChats.qml holds the state and sends.

var MAX_CONTEXT_CHARS = 200000;

function _isTalk(message) {
    return !!message && (message.role === "user" || message.role === "assistant");
}

// A new id, unique enough within one chat.
function newId(now, salt) {
    return "sc-" + Number(now || Date.now()).toString(36) + "-" + Math.floor((salt === undefined ? Math.random() : salt) * 100000).toString(36);
}

// The index of the message with this id in `messages`, or -1.
function indexOfMessage(messages, anchorId) {
    if (!anchorId)
        return -1;
    for (var i = 0; i < (messages || []).length; i++) {
        if (messages[i] && String(messages[i].id || "") === String(anchorId))
            return i;
    }
    return -1;
}

// The messages of the parent chat the side chat starts from: everything up to and including the
// anchor, only what was said (user and assistant). Empty when the anchor is gone.
function contextUpTo(messages, anchorId) {
    var at = indexOfMessage(messages, anchorId);
    if (at < 0)
        return [];
    return messages.slice(0, at + 1).filter(_isTalk);
}

// The conversation a side request sends: the context, then the side chat's own messages.
// Empty messages (an interrupted reply) are left out.
function requestMessages(messages, anchorId, sideMessages) {
    var own = (sideMessages || []).filter(function(m) {
        return _isTalk(m) && String(m.content || "").trim() !== "";
    });
    return contextUpTo(messages, anchorId).concat(own);
}

// The side chats opened from one message.
function forAnchor(list, anchorId) {
    return (list || []).filter(function(s) { return s && s.anchorId === anchorId; });
}

function find(list, id) {
    var found = (list || []).filter(function(s) { return s && s.id === id; });
    return found.length > 0 ? found[0] : null;
}

// `list` with this side chat added, or replaced when its id is already there.
function upsert(list, sideChat) {
    var out = (list || []).slice();
    for (var i = 0; i < out.length; i++) {
        if (out[i] && out[i].id === sideChat.id) {
            out[i] = sideChat;
            return out;
        }
    }
    out.push(sideChat);
    return out;
}

function remove(list, id) {
    return (list || []).filter(function(s) { return s && s.id !== id; });
}

// The side chats whose message is still in `messages`: deleting a message (or cutting the chat
// there) drops its side chats.
function pruneAnchors(list, messages) {
    return (list || []).filter(function(s) { return s && indexOfMessage(messages, s.anchorId) >= 0; });
}

// A short line naming the anchor message, for the panel's heading.
function anchorLabel(message, max) {
    // Plain words: the Markdown marks (emphasis, headings, list bullets, quotes, code fences) are left out.
    var text = String((message && message.content) || "")
        .replace(/```[^\n]*/g, " ")
        .replace(/^\s{0,3}(#{1,6}|[-*+]|\d+[.)]|>)\s+/gm, "")
        .replace(/(\*\*|__|\*|`)/g, "")
        .replace(/\s+/g, " ").trim();
    var limit = max || 60;
    return text.length > limit ? text.substring(0, limit - 1) + "…" : text;
}

// Whether side chats are offered in a chat: the switch is on, the chat is a direct chat (a chat never
// changes mode, and an agent session cannot be forked) and is not incognito.
function offered(config, state) {
    if (!config || config.sideChatsEnabled === false)
        return false;
    return !(state && (state.openCode || state.pi || state.agUi || state.incognito));
}
