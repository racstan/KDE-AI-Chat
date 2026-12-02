.pragma library

// Pure helpers for the spending log (kdeaichat/usage.py): the budgets setting, the helper's replies, the
// provider lines and the per-day bars of Settings -> Spending. Used by chat/SpendingLog.qml and
// config/ConfigSpending.qml. Plain JavaScript on purpose (tested with node: tests/js/spending.test.js).

var MAX_BUDGET = 1000000000000;

// The budgets setting (spendingBudgets: a JSON object of provider id -> monthly limit in dollars) as an object
// with only the usable entries: positive finite numbers.
function parseBudgets(text) {
    var data = null;
    try { data = JSON.parse(String(text || "{}")); } catch (e) { data = null; }
    return cleanBudgets(data);
}

function cleanBudgets(map) {
    var out = {};
    if (!map || typeof map !== "object" || Array.isArray(map))
        return out;
    Object.keys(map).forEach(function(id) {
        var value = map[id];
        // "__proto__" can't be a key of a plain object (the QML engine throws on it).
        if (id !== "" && id !== "__proto__" && typeof value === "number" && isFinite(value) && value > 0 && value <= MAX_BUDGET)
            out[id] = value;
    });
    return out;
}

// A budget as typed: dollars (0 = no budget, for an empty field), or NaN when it can't be read.
// Takes 12, 12.50, 12,50 (decimal comma), 1,000 and 1,000.50 (thousands commas) and an optional $;
// and 1e3; refuses hex and other forms Number() would take (0x10, 0b1, Infinity), negatives, zero and amounts
// over MAX_BUDGET (stress finding 29).
function parseDollars(text) {
    var typed = String(text === undefined || text === null ? "" : text).trim().replace(/^\$\s*/, "");
    if (typed === "")
        return 0;
    var plain;
    if (/^\d{1,3}(,\d{3})+(\.\d+)?$/.test(typed))
        plain = typed.replace(/,/g, "");
    else if (/^\d+([.,]\d+)?$/.test(typed) || /^[.,]\d+$/.test(typed))
        plain = typed.replace(",", ".");
    else if (/^\d+(\.\d+)?e\d{1,3}$/i.test(typed))
        plain = typed;  // 1e3
    else
        return NaN;
    var dollars = Number(plain);
    return isFinite(dollars) && dollars > 0 && dollars <= MAX_BUDGET ? dollars : NaN;
}

function serializeBudgets(map) {
    return JSON.stringify(cleanBudgets(map));
}

// The helper's answer: its last output line as an object, or null.
function parseReply(stdout) {
    try {
        var data = JSON.parse(String(stdout || "").trim().split("\n").pop());
        return data && typeof data === "object" && !Array.isArray(data) ? data : null;
    } catch (e) {
        return null;
    }
}

// How much of a budget is spent, in whole percent (0 without a usable budget).
function percentUsed(spent, budget) {
    var limit = Number(budget) || 0;
    return limit > 0 ? Math.round((Number(spent) || 0) / limit * 100) : 0;
}

// "YYYY-MM" of a Date, in local time.
function monthOf(date) {
    var month = date.getMonth() + 1;
    return date.getFullYear() + "-" + (month < 10 ? "0" : "") + month;
}

// The months to offer: the helper's list plus `current`, unique, newest first.
function monthList(months, current) {
    var seen = {};
    var out = [];
    (months || []).concat([current]).forEach(function(m) {
        if (typeof m === "string" && /^\d{4}-(0[1-9]|1[0-2])$/.test(m) && !seen[m]) {
            seen[m] = true;
            out.push(m);
        }
    });
    return out.sort().reverse();
}

// One line per provider, in this order: the configured providers, then any other provider with spending
// or a budget. Each line carries the month's totals and its monthly budget (0 = none).
function providerRows(configuredIds, providers, budgets) {
    var seen = {};
    var ids = [];
    function add(id) {
        if (typeof id === "string" && id !== "" && !seen[id]) {
            seen[id] = true;
            ids.push(id);
        }
    }
    (configuredIds || []).forEach(add);
    Object.keys(providers || {}).forEach(add);
    Object.keys(budgets || {}).forEach(add);
    return ids.map(function(id) {
        var totals = (providers || {})[id] || {};
        return {"id": id, "count": totals.count || 0, "input": totals.input || 0, "output": totals.output || 0,
                "cacheRead": totals.cacheRead || 0, "cost": totals.cost || 0, "costCount": totals.costCount || 0,
                "budget": (budgets || {})[id] || 0};
    });
}

// The month's days in date order, each with a bar length (fraction of the busiest day's tokens, 0..1).
function dayRows(days) {
    var keys = Object.keys(days || {}).sort();
    var rows = keys.map(function(key) {
        var totals = days[key] || {};
        var tokens = (totals.input || 0) + (totals.output || 0);
        return {"key": key, "label": String(parseInt(key.slice(8), 10)), "tokens": tokens, "count": totals.count || 0,
                "cost": totals.cost || 0, "costCount": totals.costCount || 0, "fraction": 0};
    });
    var busiest = rows.reduce(function(max, row) { return Math.max(max, row.tokens); }, 0);
    rows.forEach(function(row) { row.fraction = busiest > 0 ? row.tokens / busiest : 0; });
    return rows;
}
