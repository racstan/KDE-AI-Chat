.pragma library
// Automatic fallback model (Settings › Features › Fallback models; the list is on Settings › Connection):
// when a direct chat's model can't answer (the service is down, too slow, limiting, out of credit, or the
// model is gone) before anything of the reply showed, the next model of the user's list answers instead,
// in the same direct chat (a chat never changes mode). chat/DirectFallback.qml does the switching.
//
// Plain JavaScript (no QML imports) so tests run it under node.

var MAX_ENTRIES = 5;

// The kinds of chat/ErrorText.js describe() worth trying another model for. A rejected key, a missing
// setting or an empty reply would fail the same way again, or are the user's to fix.
var WORTH_KINDS = ["credit", "rate", "timeout", "network", "server", "model"];

function _s(value) {
    return value === undefined || value === null ? "" : String(value).trim();
}

// The saved list (JSON text) as [{provider, model}], in order, without broken or repeated entries.
function parseList(json) {
    var raw;
    try {
        raw = JSON.parse(json || "[]");
    } catch (e) {
        return [];
    }
    if (!Array.isArray(raw))
        return [];
    var out = [], seen = {};
    for (var i = 0; i < raw.length && out.length < MAX_ENTRIES; i++) {
        var entry = raw[i];
        if (!entry || typeof entry !== "object")
            continue;
        var provider = _s(entry.provider), model = _s(entry.model);
        if (provider === "" || model === "" || seen[key(provider, model)])
            continue;
        seen[key(provider, model)] = true;
        out.push({"provider": provider, "model": model});
    }
    return out;
}

// The list as the setting saves it.
function serialize(list) {
    return JSON.stringify(parseList(JSON.stringify(list || [])));
}

function key(provider, model) {
    return _s(provider) + "\n" + _s(model);
}

function worth(kind) {
    return WORTH_KINDS.indexOf(String(kind || "")) >= 0;
}

// The first entry not tried yet (tried: keys) that usable(entry) accepts, or null.
function next(list, tried, usable) {
    for (var i = 0; i < (list || []).length; i++) {
        var entry = list[i];
        if ((tried || []).indexOf(key(entry.provider, entry.model)) >= 0)
            continue;
        if (!usable || usable(entry))
            return entry;
    }
    return null;
}
