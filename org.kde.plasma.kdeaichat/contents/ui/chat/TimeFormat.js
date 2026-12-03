.pragma library
// Times and dates as the chat shows them.

function pad2(v) {
    return v < 10 ? ("0" + v) : String(v);
}

// "HH:MM" of `ts` (now when ts is empty).
function nowTime(ts) {
    var d = ts ? new Date(ts) : new Date();
    return pad2(d.getHours()) + ":" + pad2(d.getMinutes());
}

function formatDateTime(ts) {
    return new Date(ts).toLocaleString(undefined, {
        "year": "numeric",
        "month": "short",
        "day": "2-digit",
        "hour": "2-digit",
        "minute": "2-digit"
    });
}

// Which day `ms` is, for "Today" / "Yesterday" / a date label (the QML side translates):
// "today", "yesterday", "date", or "" for no time. `nowMs` is for tests (default: now).
function dayKind(ms, nowMs) {
    if (!(ms > 0))
        return "";
    var now = new Date(nowMs || Date.now());
    var startOfToday = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    if (ms >= startOfToday)
        return "today";
    // The previous calendar day (also across a daylight-saving change).
    var startOfYesterday = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1).getTime();
    return ms >= startOfYesterday ? "yesterday" : "date";
}
