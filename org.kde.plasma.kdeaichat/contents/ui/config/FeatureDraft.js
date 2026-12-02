.pragma library

// What the Features page has switched but Plasma has not saved yet, shared with the
// Desktop integration page (`.pragma library` state is one object for the whole settings
// window). Both pages ask the helper to install or remove the KRunner plugin, the Dolphin
// entry and the shortcut when OK/Apply is pressed, and Plasma gives them no fixed order, so
// each one fills what it does not know itself from here: the switches from the Features
// page, the KRunner word from the Desktop integration page. That way whichever runs last
// sends the same, complete answer.

var values = {};

// A page that goes away (the dialog was closed, or cancelled) takes back what it put here, so a draft never
// outlives the dialog it was made in: the next dialog starts from the saved settings. Each page forgets
// only its own keys, because the other page may still be open.
function forget(keys) {
    for (var i = 0; i < keys.length; i++)
        delete values[keys[i]];
}

// Forgets everything (tests).
function reset() {
    values = {};
}

function set(key, value) {
    values[key] = value;
}

// The draft value, or `fallback` (the saved setting) when the page that owns it was never opened.
function get(key, fallback) {
    return values.hasOwnProperty(key) ? values[key] : fallback;
}

// The word KRunner listens for: one word without spaces, quotes or backslashes, at most 24
// characters, else "ai". The same rule as clean_prefix in kdeaichat/desktop_integration.py.
function cleanPrefix(text) {
    var word = String(text === undefined || text === null ? "" : text).trim();
    return word.length > 0 && Array.from(word).length <= 24 && !/[\s\x1c-\x1f\x85"'\\]/.test(word) ? word : "ai";
}

// What desktop_sync takes: the five switches and the KRunner word.
function desktopPayload(saved, restartAsked) {
    return {
        "krunner": get("krunnerEnabled", saved.krunnerEnabled) === true,
        "dolphin": get("dolphinMenuEnabled", saved.dolphinMenuEnabled) === true,
        "selection": get("selectionShortcutEnabled", saved.selectionShortcutEnabled) === true,
        "actions": get("quickActionsEnabled", saved.quickActionsEnabled) === true,
        "screenshot": get("screenshotEnabled", saved.screenshotEnabled) === true,
        "prefix": cleanPrefix(get("krunnerPrefix", saved.krunnerPrefix)),
        "restart_krunner": restartAsked
    };
}
