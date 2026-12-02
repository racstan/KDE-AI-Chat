.pragma library
// A real time limit for an XMLHttpRequest. QML's XMLHttpRequest ignores `timeout` and `ontimeout`
// (Qt 6.11), so a server that accepts the connection and never answers would keep a request open
// forever. arm() starts a Qt Timer instead: when it runs out before the request is done, onTimeout()
// is called and then the request is aborted (the caller's own "finish once" guard ignores the
// abort's readystatechange that follows).
//
// arm(xhr, ms, onTimeout, options) -> {touch(), clear()}
//   ms <= 0           no limit (a no-op handle)
//   options.idle      the limit counts from the last data received, not from the start, so a long
//                     streamed reply isn't cut off while it keeps arriving
// Call it after setting xhr.onreadystatechange (it is wrapped to clear the timer when the request
// is done, and to restart it on new data when idle) and before send(). `xhr.timeout` is set as
// well, which is what the fake requests in the node tests use; there is no Qt there and arm()
// only sets that.

function arm(xhr, ms, onTimeout, options) {
    var none = {"touch": function() {}, "clear": function() {}};
    if (!(ms > 0) || !xhr)
        return none;
    try { xhr.timeout = ms; } catch (e) {}
    if (typeof Qt === "undefined" || !Qt.createQmlObject || !Qt.application)
        return none;
    var idle = !!(options && options.idle);
    var timer = null;
    var over = false;
    try {
        timer = Qt.createQmlObject("import QtQuick; Timer { repeat: false }", Qt.application, "HttpDeadline");
    } catch (e) {
        return none;
    }

    function clear() {
        over = true;
        if (timer) {
            var t = timer;
            timer = null;
            t.running = false;
            t.destroy();
        }
    }

    timer.interval = ms;
    timer.triggered.connect(function() {
        if (over)
            return;
        clear();
        if (xhr.readyState === 4)
            return;
        try { onTimeout(); } catch (e) {}
        try { xhr.abort(); } catch (e) {}
    });

    var previous = xhr.onreadystatechange;
    xhr.onreadystatechange = function() {
        if (xhr.readyState === 4)
            clear();
        else if (idle && timer && !over)
            timer.restart();
        if (previous)
            return previous.apply(this, arguments);
    };

    timer.start();
    return {
        "touch": function() { if (timer && !over) timer.restart(); },
        "clear": clear
    };
}

// A request whose own `timeout` and `ontimeout` work, for the `xhrFactory` of the JS modules (they
// can't import this file: they run under node in the tests). Qt doesn't let send() be replaced on an
// XMLHttpRequest, so this is a thin wrapper with the same members: send() arms the deadline with
// `timeout` (counted from the last data received, so streamed replies aren't cut off) and calls
// `ontimeout` when it runs out, after which the request is aborted.
function create() {
    var real = new XMLHttpRequest();
    var w = {"timeout": 0, "ontimeout": null, "onreadystatechange": null, "onerror": null};
    ["readyState", "status", "statusText", "responseText", "response", "responseXML"].forEach(function(name) {
        Object.defineProperty(w, name, {"get": function() { return real[name]; }});
    });
    Object.defineProperty(w, "responseType", {"get": function() { return real.responseType; },
                                              "set": function(value) { real.responseType = value; }});
    ["open", "setRequestHeader", "getResponseHeader", "getAllResponseHeaders", "abort", "overrideMimeType"].forEach(function(name) {
        w[name] = function() { return real[name].apply(real, arguments); };
    });
    real.onreadystatechange = function() { if (w.onreadystatechange) w.onreadystatechange.apply(w, arguments); };
    real.onerror = function() { if (w.onerror) w.onerror.apply(w, arguments); };
    w.send = function() {
        arm(real, w.timeout, function() { if (w.ontimeout) w.ontimeout(); }, {"idle": true});
        return real.send.apply(real, arguments);
    };
    return w;
}
