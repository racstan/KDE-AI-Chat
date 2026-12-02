.pragma library

// Opens the widget's Settings, but not again while it is still opening.
// Each "configure" trigger makes Plasma build a new Settings window; a burst
// of them (a key held on a focused "Open settings" button, quick clicks) left
// many hidden windows behind and kept hundreds of MB (stress findings 14-15).
// A second request within GAP_MS of the last one is ignored.
// Plain JavaScript, so tests run it in node.

var GAP_MS = 1500;
var _last = {};

// True when a request for `key` (the widget's id) at `now` (ms) may open Settings.
function allow(key, now) {
    var k = String(key);
    var last = Object.prototype.hasOwnProperty.call(_last, k) ? _last[k] : -Infinity;
    if (now >= last && now - last < GAP_MS)
        return false;
    _last[k] = now;
    return true;
}

// Triggers `action` (Plasmoid.internalAction("configure")) unless one was just
// triggered. Returns whether it did.
function open(action, key, now) {
    if (!action || !allow(key, now === undefined ? Date.now() : now))
        return false;
    action.trigger();
    return true;
}
