.pragma library
// How much of the model's context a chat uses, for the circle by the message box (chat/ContextRing.qml).
// Only numbers the services report are used, nothing is estimated: a finished reply stores
// `context: {used, limit}`, where used is its prompt (cached parts included) plus the reply, as the
// provider counted them, and limit is the model's context size from the provider's model list
// (ProviderVariants.contextSize), the OpenCode catalog or Pi (0 when nobody said).
//
// Plain JavaScript (no QML imports) so tests run it under node.

// The context numbers of a finished reply from its usage (chat.currentStreamUsage), or null when the
// service reported no tokens. usage.contextUsed, when a service gives it (Pi), wins over input + output.
function fromUsage(usage) {
    if (!usage)
        return null;
    var used = Number(usage.contextUsed) > 0 ? Number(usage.contextUsed) : (Number(usage.input) || 0) + (Number(usage.output) || 0);
    if (!(used > 0) || !isFinite(used))
        return null;
    var limit = Number(usage.limit);
    return {"used": Math.round(used), "limit": limit > 0 && isFinite(limit) ? Math.round(limit) : 0};
}

// The usage of a reply that took several requests (tool rounds): tokens and cost are added up over
// the rounds, as the provider counted them. Inside one request the events overwrite each other (Anthropic
// sends the input first and the final output later). The last request alone tells how full the context is.
var _SUM_KEYS = ["input", "output", "cacheRead", "cacheWrite"];

// A new request of the reply starts ("start" event): what the last one used is kept in the total.
function startRound(usage) {
    var u = Object.assign({}, usage);
    var prior = Object.assign({}, u._prior);
    var round = u._round || {};
    _SUM_KEYS.forEach(function(k) { if (round[k] !== undefined) prior[k] = (prior[k] || 0) + round[k]; });
    u._prior = prior;
    u._round = {};
    return u;
}

// `usage` with one "usage" event added. A service that sends the numbers of a whole step with
// contextUsed (OpenCode, Pi) gives one event per step, so each starts a round of its own.
function addUsage(usage, event) {
    var u = event.contextUsed !== undefined ? startRound(usage) : Object.assign({}, usage);
    var round = Object.assign({}, u._round);
    _SUM_KEYS.forEach(function(k) { if (event[k] !== undefined) round[k] = event[k]; });
    var prior = u._prior || {};
    _SUM_KEYS.forEach(function(k) {
        if (round[k] !== undefined || prior[k] !== undefined) u[k] = (prior[k] || 0) + (round[k] || 0);
    });
    u._round = round;
    u._prior = prior;
    if (event.cost !== undefined) u.cost = (u.cost || 0) + event.cost;
    if (event.contextUsed !== undefined) u.contextUsed = event.contextUsed;
    else if (round.input !== undefined || round.output !== undefined) u.contextUsed = (round.input || 0) + (round.output || 0);
    return u;
}

// The numbers of the chat's last reply that has them: {used, limit, model}, or null.
function latest(messages) {
    for (var i = (messages || []).length - 1; i >= 0; i--) {
        var m = messages[i];
        if (!m || m.role !== "assistant")
            continue;
        var c = m.context;
        if (c && Number(c.used) > 0)
            return {"used": Number(c.used), "limit": Number(c.limit) > 0 ? Number(c.limit) : 0, "model": String(m.model || "")};
    }
    return null;
}

// The share of the context used, 0..1 (0 when the size is unknown).
function fraction(context) {
    return context && context.limit > 0 ? Math.min(1, Math.max(0, context.used / context.limit)) : 0;
}

// "normal", "high" (from 75%) or "full" (from 90%): the circle's colour.
function level(context) {
    var f = fraction(context);
    return f >= 0.9 ? "full" : f >= 0.75 ? "high" : "normal";
}

// A short token count: 950, 12.3k, 128k, 1.05M.
function short(n) {
    var v = Math.round(Number(n) || 0);
    if (v < 1000)
        return String(v);
    if (v < 1000000) {
        var k = v / 1000;
        return (k < 100 ? String(Math.round(k * 10) / 10) : String(Math.round(k))) + "k";
    }
    var m = v / 1000000;
    return String(m < 10 ? Math.round(m * 100) / 100 : Math.round(m * 10) / 10) + "M";
}

// The percent shown, a whole number (at least 1 when anything is used).
function percent(context) {
    var f = fraction(context);
    return f > 0 ? Math.max(1, Math.round(f * 100)) : 0;
}
