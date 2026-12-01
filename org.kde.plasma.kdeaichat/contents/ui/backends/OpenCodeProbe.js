.pragma library

// Which OpenCode is behind an address: 1.x, 2.x, or not an OpenCode API at all.
// The same rules as kdeaichat/opencode_probe.py (see docs/plan/08-opencode-v2.md).
//
// OpenCode 2 removed the 1.x routes; on a 2.x server the old paths answer the
// web UI's index.html with HTTP 200, so a status code alone proves nothing: a
// reply only counts when it is JSON of the expected shape.
//
//   probe({xhrFactory, baseUrl, auth, timeout}, done)  ->  done(result)
//   result.kind: "v1" | "v2" | "v2-auth" (wants a password, none given) |
//     "v2-denied" (password refused) | "not-api" (a web page) | "http" |
//     "down" | "timeout" | "unreachable"; result.version, result.status
//
// 2.x servers use HTTP Basic: user "opencode", the server's OPENCODE_PASSWORD.
// Plain JavaScript (no QML globals) so tests run it in node.

var USERNAME = "opencode";
var B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

function _base64(text) {
    var bytes = [];
    var utf8 = unescape(encodeURIComponent(text));
    for (var i = 0; i < utf8.length; i++) bytes.push(utf8.charCodeAt(i));
    var out = "";
    for (var j = 0; j < bytes.length; j += 3) {
        var n = (bytes[j] << 16) | ((bytes[j + 1] || 0) << 8) | (bytes[j + 2] || 0);
        out += B64.charAt((n >> 18) & 63) + B64.charAt((n >> 12) & 63)
            + (j + 1 < bytes.length ? B64.charAt((n >> 6) & 63) : "=") + (j + 2 < bytes.length ? B64.charAt(n & 63) : "=");
    }
    return out;
}

// The Authorization header value for a password ("" when there is none).
function authHeader(password) {
    return password ? "Basic " + _base64(USERNAME + ":" + password) : "";
}

// One GET: done(outcome, status, data); outcome "ok" | "http" | "down" | "timeout";
// data is the parsed JSON, "html" for any other non-empty body, or null.
function _get(xhrFactory, url, auth, timeout, done) {
    var finished = false;
    function finish(outcome, status, data) {
        if (finished) return;
        finished = true;
        done(outcome, status, data);
    }
    try {
        var xhr = xhrFactory();
        xhr.open("GET", url, true);
        if (timeout > 0) xhr.timeout = timeout;
        xhr.setRequestHeader("Accept", "application/json");
        if (auth) xhr.setRequestHeader("Authorization", auth);
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== 4) return;
            if (xhr.status === 0) { finish("down", 0, null); return; }
            var text = String(xhr.responseText || "");
            var data = null;
            try { data = JSON.parse(text); } catch (e) { data = text.trim() !== "" ? "html" : null; }
            finish(xhr.status >= 200 && xhr.status < 300 ? "ok" : "http", xhr.status, data);
        };
        xhr.ontimeout = function() { finish("timeout", 0, null); };
        xhr.send();
    } catch (e) {
        finish("down", 0, null);
    }
}

function _isObject(value) {
    return value !== null && typeof value === "object" && !Array.isArray(value);
}

function probe(options, done) {
    var base = String(options.baseUrl || "").replace(/\/+$/, "");
    var timeout = options.timeout || 2000;
    _get(options.xhrFactory, base + "/global/health", options.auth, timeout, function(outcome, status, data) {
        if (outcome === "ok" && _isObject(data)) {
            done({"kind": "v1", "version": String(data.version || ""), "status": status});
            return;
        }
        var html = outcome === "ok" && data !== null;
        _get(options.xhrFactory, base + "/api/info", options.auth, timeout, function(outcome2, status2, data2) {
            if (outcome2 === "ok" && _isObject(data2) && typeof data2.version === "string")
                done({"kind": "v2", "version": data2.version, "status": status2});
            else if (outcome2 === "http" && (status2 === 401 || status2 === 403) && data2 !== "html")
                done({"kind": options.auth ? "v2-denied" : "v2-auth", "version": "", "status": status2});
            else if (html || (outcome2 === "ok" && data2 !== null))
                done({"kind": "not-api", "version": "", "status": status2 || status});
            else if ((outcome === "down" || outcome === "timeout") && outcome2 === outcome)
                done({"kind": outcome, "version": "", "status": 0});
            else
                done({"kind": "http", "version": "", "status": status2 || status});
        });
    });
}

// A real OpenCode server answers (even if it wants a password).
function isUp(kind) {
    return kind === "v1" || kind === "v2" || kind === "v2-auth" || kind === "v2-denied";
}
