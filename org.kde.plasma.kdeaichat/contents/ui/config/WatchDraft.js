.pragma library

// The form values of one web-page watch (Settings › Schedules › Watches) and what is sent to the helper
// (kdeaichat/watch_store.py). Plain functions, so tests run them in node.

// Minutes between checks: 15 minutes to a day. The label is shown through i18n() by the QML.
var INTERVALS = [
    {"minutes": 15, "label": "15 minutes"}, {"minutes": 30, "label": "30 minutes"}, {"minutes": 60, "label": "Hour"},
    {"minutes": 180, "label": "3 hours"}, {"minutes": 360, "label": "6 hours"}, {"minutes": 720, "label": "12 hours"},
    {"minutes": 1440, "label": "Day"}
];
var KINDS = ["changed", "below", "appears"];

function blank(chatId) {
    return {"id": "", "name": "", "url": "", "kind": "changed", "anchor": "", "threshold": "", "needle": "",
            "intervalMinutes": 60, "enabled": true, "notify": true, "chatId": String(chatId || "")};
}

// A draft from a saved watch, or from what /watch put in the draft file.
function fromItem(item) {
    var d = blank(item && item.chatId);
    ["id", "name", "url", "anchor", "needle", "intervalMinutes", "enabled", "notify"].forEach(function(k) {
        if (item && item[k] !== undefined && item[k] !== null)
            d[k] = item[k];
    });
    if (item && KINDS.indexOf(item.kind) >= 0)
        d.kind = item.kind;
    if (item && item.threshold !== undefined && item.threshold !== null)
        d.threshold = String(item.threshold);
    return d;
}

// "" when the draft can be saved, else which field is missing: "url", "price" or "text" (the helper checks the rest).
function problem(d) {
    if (!/^https?:\/\/[^\s\/]+/i.test(String(d.url || "").trim()))
        return "url";
    if (d.kind === "below" && !(Number(String(d.threshold).replace(",", ".")) > 0))
        return "price";
    if (d.kind === "appears" && String(d.needle || "").trim() === "")
        return "text";
    return "";
}

function forSave(d) {
    var out = {"name": String(d.name || "").trim(), "url": String(d.url || "").trim(), "kind": d.kind,
               "intervalMinutes": Number(d.intervalMinutes) || 60, "enabled": d.enabled !== false, "notify": d.notify !== false,
               "chatId": String(d.chatId || "")};
    if (d.kind === "below") {
        out.anchor = String(d.anchor || "").trim();
        out.threshold = String(d.threshold).replace(",", ".");
    }
    if (d.kind === "appears")
        out.needle = String(d.needle || "").trim();
    return out;
}

function intervalIndex(minutes) {
    for (var i = 0; i < INTERVALS.length; i++)
        if (INTERVALS[i].minutes === Number(minutes))
            return i;
    return 2;
}

// The same chat keeps the choice; a chat that is gone is "no chat" (index 0 in the editor's list).
function chatIndex(choices, chatId) {
    for (var i = 0; i < choices.length; i++)
        if (choices[i].id === chatId)
            return i + 1;
    return 0;
}
