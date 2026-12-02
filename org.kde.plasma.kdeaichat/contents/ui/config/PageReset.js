.pragma library

// "Reset this page to defaults" (config/ResetPage.qml): which settings of a settings page differ from their
// defaults (config/ConfigDefaults.js), and putting them back. Only cfg_ properties go back: lists the user built
// (providers, fallback models, tool rules, quick actions, prices) stay, and keys, chats and memories are never
// settings. Plain JavaScript (no QML imports): node tests run it.

var KEEP = ["chatSessionsJson", "providersJson", "customProvidersJson", "toolRulesJson", "fallbackModelsJson",
            "quickActionsJson", "spendingPricesJson", "hooksJson",
            // Also what the user built up: prompt templates, MCP servers, budgets, always-allowed tools, chosen skills.
            "promptTemplates", "toolServers", "spendingBudgets", "toolsAlwaysAllowed", "skillsOnJson"];

function _same(a, b) {
    if (typeof b === "number")
        return Number(a) === b;
    if (typeof b === "boolean")
        return a === b || String(a) === String(b);
    return String(a === undefined || a === null ? "" : a) === b;
}

// Names (without cfg_) of the page's settings that differ from their defaults. keep: more names to leave alone.
function changed(page, defaults, keep) {
    var out = [];
    var skip = KEEP.concat(keep || []);
    for (var prop in page) {
        if (prop.indexOf("cfg_") !== 0)
            continue;
        var name = prop.substring(4);
        if (!Object.prototype.hasOwnProperty.call(defaults, name) || skip.indexOf(name) >= 0)
            continue;
        if (typeof page[prop] === "function")
            continue;
        if (!_same(page[prop], defaults[name]))
            out.push(name);
    }
    return out.sort();
}

// Whether the page has any setting the button could reset.
function hasSettings(page, defaults, keep) {
    var skip = KEEP.concat(keep || []);
    for (var prop in page)
        if (prop.indexOf("cfg_") === 0 && Object.prototype.hasOwnProperty.call(defaults, prop.substring(4))
                && skip.indexOf(prop.substring(4)) < 0 && typeof page[prop] !== "function")
            return true;
    return false;
}

// Sets the given settings back to their defaults; returns how many.
function reset(page, defaults, names) {
    (names || []).forEach(function(name) { page["cfg_" + name] = defaults[name]; });
    return (names || []).length;
}
