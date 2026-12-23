.pragma library

// The `chart` code block of a reply: a small JSON spec checked here, drawn by chat/ChartCanvas.qml.
//   {"type": "bar" | "line" | "pie", "title": "…", "labels": ["a", "b"],
//    "series": [{"name": "…", "values": [1, 2]}]}
// Models also write two other shapes, which are read as well (_fromData): Chart.js's
// {"data": {"labels": […], "datasets": [{"label": "…", "data": [1, 2]}]}} and rows,
// {"data": [{"category": "a", "value": 1}]}.
// parse() never throws: {ok: true, spec} with a cleaned copy, or {ok: false, error}. An invalid spec
// is shown as a normal code block. Nothing from the text is evaluated.

// What a direct chat's AI is told while Charts and diagrams is on (DirectRequest.qml directSystemPrompt).
// It goes with every message, so it stays short.
var INSTRUCTION = 'When the user asks for a chart, write a ```chart code block holding only JSON in this form: '
    + '{"type": "bar", "title": "Sales", "labels": ["2024", "2025"], "series": [{"name": "Shop", "values": [3, 5]}]}. '
    + 'type is bar, line or pie; every series has one number per label.';

var MAX_SERIES = 12;
var MAX_POINTS = 200;
var MAX_TEXT = 120;
var MAX_CHARS = 20000;
var TYPES = ["bar", "line", "pie"];

function _text(value, fallback) {
    if (value === undefined || value === null)
        return fallback;
    if (typeof value !== "string" && typeof value !== "number")
        return null;
    return String(value).substring(0, MAX_TEXT);
}

// {labels, series} from `data` in one of the other shapes, or null.
function _fromData(data) {
    if (Array.isArray(data)) {
        var first = data[0];
        if (!first || typeof first !== "object")
            return null;
        var keys = Object.keys(first);
        var numbers = keys.filter(function(k) { return typeof first[k] === "number"; });
        var name = keys.filter(function(k) { return typeof first[k] === "string"; })[0];
        // Rows with only numbers: the first column names the row (a year, say).
        if (name === undefined && numbers.length > 1)
            name = numbers.shift();
        if (name === undefined || numbers.length === 0)
            return null;
        return {"labels": data.map(function(row) { return row ? row[name] : null; }),
                "series": numbers.map(function(k) {
                    return {"name": numbers.length > 1 ? k : "", "values": data.map(function(row) { return row ? row[k] : null; })};
                })};
    }
    if (!data || !Array.isArray(data.datasets))
        return null;
    return {"labels": data.labels, "series": data.datasets.map(function(d) { return d ? {"name": d.label, "values": d.data} : null; })};
}

function parse(source) {
    var raw;
    if (typeof source !== "string" || source.length === 0 || source.length > MAX_CHARS)
        return {"ok": false, "error": "empty or too long"};
    try {
        raw = JSON.parse(source);
    } catch (e) {
        return {"ok": false, "error": "not JSON"};
    }
    if (!raw || typeof raw !== "object" || Array.isArray(raw))
        return {"ok": false, "error": "not an object"};
    if (TYPES.indexOf(raw.type) < 0)
        return {"ok": false, "error": "type must be bar, line or pie"};
    var title = _text(raw.title, "");
    if (title === null)
        return {"ok": false, "error": "bad title"};
    var other = raw.series === undefined ? _fromData(raw.data) : null;
    if (other)
        raw = {"type": raw.type, "labels": other.labels, "series": other.series};
    if (!Array.isArray(raw.series) || raw.series.length < 1 || raw.series.length > MAX_SERIES)
        return {"ok": false, "error": "need 1 to " + MAX_SERIES + " series"};
    var series = [];
    var count = -1;
    for (var i = 0; i < raw.series.length; i++) {
        var item = raw.series[i];
        if (!item || typeof item !== "object" || !Array.isArray(item.values))
            return {"ok": false, "error": "series need values"};
        if (item.values.length < 1 || item.values.length > MAX_POINTS)
            return {"ok": false, "error": "need 1 to " + MAX_POINTS + " values"};
        if (count >= 0 && item.values.length !== count)
            return {"ok": false, "error": "series differ in length"};
        count = item.values.length;
        var values = [];
        for (var j = 0; j < item.values.length; j++) {
            var v = item.values[j];
            if (typeof v !== "number" || !isFinite(v))
                return {"ok": false, "error": "values must be numbers"};
            values.push(v);
        }
        var name = _text(item.name, "");
        if (name === null)
            return {"ok": false, "error": "bad series name"};
        series.push({"name": name, "values": values});
    }
    var labels = [];
    if (raw.labels !== undefined) {
        if (!Array.isArray(raw.labels) || raw.labels.length !== count)
            return {"ok": false, "error": "labels must match the values"};
        for (var k = 0; k < raw.labels.length; k++) {
            var label = _text(raw.labels[k], "");
            if (label === null)
                return {"ok": false, "error": "bad label"};
            labels.push(label);
        }
    } else {
        for (var n = 0; n < count; n++)
            labels.push(String(n + 1));
    }
    if (raw.type === "pie") {
        // One ring: the first series, no negatives, something to show.
        var sum = 0;
        for (var p = 0; p < count; p++) {
            if (series[0].values[p] < 0)
                return {"ok": false, "error": "a pie can't have negative values"};
            sum += series[0].values[p];
        }
        if (!(sum > 0))
            return {"ok": false, "error": "a pie needs a positive total"};
        series = [series[0]];
    }
    return {"ok": true, "spec": {"type": raw.type, "title": title, "labels": labels, "series": series}};
}

// A round axis for the values: {min, max, step, ticks: [..]}. Bars always include 0.
function axis(spec, includeZero) {
    var lo = Infinity, hi = -Infinity;
    for (var i = 0; i < spec.series.length; i++)
        for (var j = 0; j < spec.series[i].values.length; j++) {
            lo = Math.min(lo, spec.series[i].values[j]);
            hi = Math.max(hi, spec.series[i].values[j]);
        }
    if (includeZero) {
        lo = Math.min(lo, 0);
        hi = Math.max(hi, 0);
    }
    if (hi === lo)
        hi = lo + 1;
    var rough = (hi - lo) / 5;
    var magnitude = Math.pow(10, Math.floor(Math.log(rough) / Math.LN10));
    var fraction = rough / magnitude;
    var step = (fraction <= 1 ? 1 : fraction <= 2 ? 2 : fraction <= 5 ? 5 : 10) * magnitude;
    var min = Math.floor(lo / step + 1e-9) * step;
    var max = Math.ceil(hi / step - 1e-9) * step;
    var ticks = [];
    for (var t = min; t <= max + step / 2; t += step)
        ticks.push(Math.round(t / step) * step);
    return {"min": min, "max": max, "step": step, "ticks": ticks};
}

// 1200 -> "1.2k", 0.25 -> "0.25": short numbers for the axis and the tooltip.
function short(value) {
    var abs = Math.abs(value);
    var out;
    if (abs >= 1e9) out = (value / 1e9) + "G";
    else if (abs >= 1e6) out = (value / 1e6) + "M";
    else if (abs >= 1e4) out = (value / 1e3) + "k";
    else out = String(value);
    var m = /^(-?\d+\.\d{2})\d+(.*)$/.exec(out);
    return m ? m[1] + m[2] : out;
}

// Series colours, readable on a light and a dark background (Breeze chart colours).
var palette = ["#3daee9", "#f67400", "#27ae60", "#9b59b6", "#da4453", "#fdbc4b", "#1d99f3", "#16a085", "#c9ce3b", "#7f8c8d", "#e74c8b", "#2c3e50"];
function color(index) {
    return palette[index % palette.length];
}

// The pie's slices as fractions of the whole, in order: [{label, value, fraction}].
function slices(spec) {
    var values = spec.series[0].values;
    var total = 0;
    for (var i = 0; i < values.length; i++)
        total += values[i];
    var out = [];
    for (var j = 0; j < values.length; j++)
        out.push({"label": spec.labels[j], "value": values[j], "fraction": total > 0 ? values[j] / total : 0});
    return out;
}
