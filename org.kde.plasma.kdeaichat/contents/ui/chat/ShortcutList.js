.pragma library

// Every keyboard shortcut of the chat popup, in one place: ChatShortcuts.qml
// binds them and Settings → Appearance lists them. `id` is what
// ChatShortcuts.qml looks the keys up by; `text` is a plain English label
// that the callers pass through i18n() (see ConfigAppearance.qml).
// "/" (templates) is a key of the input itself (Composer.qml); the browsing
// keys are handled by the message list and the input (ChatView.qml), and so is
// Ctrl+Q (a message picked with Up/Down: it only works there).
var shortcuts = [
    {id: "newChat", keys: "Ctrl+N", text: "New chat"},
    {id: "incognito", keys: "Ctrl+Shift+N", text: "New incognito chat (never saved)"},
    {id: "searchChats", keys: "Ctrl+Shift+F", text: "Search all chats"},
    {id: "history", keys: "Ctrl+H", text: "Show or hide the history"},
    {id: "info", keys: "Ctrl+I", text: "Show or hide the chat info panel"},
    {id: "focusInput", keys: "Ctrl+L", text: "Focus the message input"},
    {id: "stop", keys: "Esc", text: "Stop the reply; cancel an edit"},
    {id: "regenerate", keys: "Ctrl+Shift+R", text: "Regenerate the last reply"},
    {id: "copyReply", keys: "Ctrl+Shift+C", text: "Copy the last reply"},
    {id: "nextChat", keys: "Ctrl+PgDown", text: "Next chat"},
    {id: "prevChat", keys: "Ctrl+PgUp", text: "Previous chat"},
    {id: "settings", keys: "Ctrl+,", text: "Open the settings"},
    {id: "editLast", keys: "Ctrl+E", text: "Edit your last message"},
    {id: "quote", keys: "Ctrl+Q", text: "Quote the picked message in your next one"},
    {id: "readAloud", keys: "Ctrl+Shift+S", text: "Read aloud the selected text or the picked message; stop reading"},
    {id: "browseUp", keys: "Up", text: "Previous message (input empty, or after clicking the chat)"},
    {id: "browseDown", keys: "Down", text: "Next message; past the latest, back to the input"},
    {id: "firstMessage", keys: "PgUp", text: "Jump to the first message"},
    {id: "latestMessage", keys: "PgDown", text: "Jump to the latest message"}
];

// `overrides` (the chatShortcuts setting: JSON text or an object of {id: keys}) as an object.
function parseOverrides(overrides) {
    var data = overrides;
    if (typeof overrides === "string") {
        try {
            data = overrides === "" ? {} : JSON.parse(overrides);
        } catch (e) {
            data = {};
        }
    }
    return data && typeof data === "object" && !Array.isArray(data) ? data : {};
}

function defaultFor(id) {
    for (var i = 0; i < shortcuts.length; i++) {
        if (shortcuts[i].id === id)
            return shortcuts[i].keys;
    }
    return "";
}

// The keys in use for `id`: the user's own choice (`overrides`, see parseOverrides), else the default.
function keysFor(id, overrides) {
    var own = parseOverrides(overrides)[id];
    return typeof own === "string" && own !== "" ? own : defaultFor(id);
}

// `overrides` with `id` set to `keys`; a key equal to the default is dropped. Returns JSON text.
function withKeys(overrides, id, keys) {
    var data = parseOverrides(overrides);
    var copy = {};
    for (var k in data)
        copy[k] = data[k];
    if (!keys || normalize(keys) === normalize(defaultFor(id)))
        delete copy[id];
    else
        copy[id] = keys;
    return Object.keys(copy).length === 0 ? "" : JSON.stringify(copy);
}

var _aliases = {"pageup": "PgUp", "pgup": "PgUp", "pagedown": "PgDown", "pgdown": "PgDown", "pgdn": "PgDown",
                "escape": "Esc", "esc": "Esc", "return": "Enter", "enter": "Enter", "del": "Delete", "ins": "Insert",
                "control": "Ctrl", "ctrl": "Ctrl", "alt": "Alt", "shift": "Shift", "meta": "Meta", "super": "Meta",
                "win": "Meta", "space": "Space", "tab": "Tab", "backspace": "Backspace", "up": "Up", "down": "Down",
                "left": "Left", "right": "Right", "home": "Home", "end": "End", "delete": "Delete", "insert": "Insert"};
var _modifierOrder = ["Ctrl", "Alt", "Shift", "Meta"];

// One spelling for a key sequence: "ctrl+shift+n" and "Shift+Ctrl+N" are both "Ctrl+Shift+N"; "PageUp" is "PgUp".
function normalize(keys) {
    var parts = String(keys || "").split("+");
    // "Ctrl++" or "Ctrl+": the last key is "+" itself.
    var names = [];
    for (var i = 0; i < parts.length; i++) {
        if (parts[i] === "" && i > 0 && i === parts.length - 1 && names.length > 0)
            names.push("+");
        else if (parts[i] !== "")
            names.push(parts[i].trim());
    }
    var mods = {};
    var key = "";
    names.forEach(function(name) {
        var alias = _aliases[name.toLowerCase()];
        if (alias && _modifierOrder.indexOf(alias) >= 0)
            mods[alias] = true;
        else
            key = alias || (name.length === 1 ? name.toUpperCase() : name.charAt(0).toUpperCase() + name.slice(1).toLowerCase());
    });
    var out = _modifierOrder.filter(function(m) { return mods[m]; });
    if (key !== "")
        out.push(key);
    return out.join("+");
}

var _keyNames = {0x01000000: "Esc", 0x01000001: "Tab", 0x01000003: "Backspace", 0x01000004: "Enter", 0x01000005: "Enter",
                 0x01000006: "Insert", 0x01000007: "Delete", 0x01000010: "Home", 0x01000011: "End", 0x01000012: "Left",
                 0x01000013: "Up", 0x01000014: "Right", 0x01000015: "Down", 0x01000016: "PgUp", 0x01000017: "PgDown",
                 0x20: "Space"};

// The key sequence of a key event, as normalize() spells it ("" for a lone modifier). Qt's numbers are
// used directly so this works without a Qt object (key: event.key, modifiers: event.modifiers).
function eventKeys(key, modifiers) {
    var name = _keyNames[key];
    if (!name) {
        if (key >= 0x01000030 && key <= 0x01000047)
            name = "F" + (key - 0x01000030 + 1);
        else if (key >= 0x21 && key <= 0x7e)
            name = String.fromCharCode(key).toUpperCase();
        else
            return "";
    }
    var out = [];
    if (modifiers & 0x04000000) out.push("Ctrl");
    if (modifiers & 0x08000000) out.push("Alt");
    if (modifiers & 0x02000000) out.push("Shift");
    if (modifiers & 0x10000000) out.push("Meta");
    out.push(name);
    return out.join("+");
}

// Whether the key event (key, modifiers) is the sequence `keys`.
function matches(key, modifiers, keys) {
    // The keypad's modifier flag is not part of the sequence.
    var mods = modifiers & ~0x20000000;
    var own = eventKeys(key, mods);
    return own !== "" && own === normalize(keys);
}

// Keys the chat itself uses in its input and lists: no shortcut may take them (a browsing key may only be one of
// its own kind, which the duplicate check covers).
// The text-editing keys of the input (copy, paste, cut, undo, redo, select all) are reserved too.
var reservedKeys = ["Enter", "Shift+Enter", "Ctrl+Enter", "Up", "Down", "PgUp", "PgDown", "/",
                    "Ctrl+C", "Ctrl+V", "Ctrl+X", "Ctrl+Z", "Ctrl+Shift+Z", "Ctrl+Y", "Ctrl+A"];

// What is wrong with the keys in use: a list of {id, kind: "duplicate"|"reserved", other, key}, one per
// shortcut that shares its key with another (other = the id of the first one) or takes a reserved key
// (other = ""). A key left at its own default is never "reserved".
function clashes(overrides) {
    var seen = {};
    var found = [];
    shortcuts.forEach(function(s) {
        var keys = normalize(keysFor(s.id, overrides));
        if (keys === "")
            return;
        if (seen[keys] !== undefined) {
            found.push({id: s.id, kind: "duplicate", other: seen[keys], key: keys});
        } else {
            seen[keys] = s.id;
            if (keys !== normalize(s.keys) && reservedKeys.indexOf(keys) >= 0)
                found.push({id: s.id, kind: "reserved", other: "", key: keys});
        }
    });
    return found;
}

// Index of the newest assistant reply in `messages`, or -1.
function lastReplyIndex(messages) {
    for (var i = (messages || []).length - 1; i >= 0; i--) {
        var role = messages[i].role || "";
        if ((role === "assistant" || role === "opencode_assistant") && messages[i].content)
            return i;
    }
    return -1;
}

// Id of the chat `delta` places away from the current one in `sessions`
// (archived and incognito chats skipped), wrapping around; "" when there is no other chat.
function neighbourSessionId(sessions, currentId, delta) {
    var ids = [];
    for (var i = 0; i < (sessions || []).length; i++) {
        if ((!sessions[i].archived && sessions[i].incognito !== true) || sessions[i].value === currentId)
            ids.push(sessions[i].value);
    }
    var at = ids.indexOf(currentId);
    if (ids.length < 2 || at < 0)
        return "";
    return ids[(at + delta + ids.length) % ids.length];
}
