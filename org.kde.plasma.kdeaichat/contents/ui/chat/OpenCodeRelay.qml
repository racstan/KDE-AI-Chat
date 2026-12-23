// The relay OpenCode's events are read through (kdeaichat/opencode_bridge_server.py), started through the helper
// the first time a chat needs it and again when it has exited (it does when idle). `chat` is the widget root (main.qml).
import QtQuick
import "../backends/HttpDeadline.js" as HttpDeadline

QtObject {
    id: relay

    property var chat: null
    // {baseUrl, token} of the running relay, once known.
    property var bridge: null

    // done({baseUrl, token}), or done(null) when it can't be started: the events are then read from OpenCode directly.
    function ready(done) {
        if (!relay.bridge) {
            relay._start(done);
            return;
        }
        var known = relay.bridge;
        var answered = false;
        var finish = function(ok) {
            if (answered) return;
            answered = true;
            if (ok) done(known);
            else relay._start(done);
        };
        var xhr = HttpDeadline.create();
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) finish(xhr.status === 200);
        };
        xhr.ontimeout = function() { finish(false); };
        xhr.open("GET", known.baseUrl + "/health", true);
        xhr.timeout = 2000;
        xhr.send();
    }

    function _start(done) {
        chat.store.runHelper("opencode_bridge_start", {}, function(stdout) {
            var result = {};
            try { result = JSON.parse(stdout) || {}; } catch (e) { result = {}; }
            relay.bridge = result.port && result.token ? {"baseUrl": "http://127.0.0.1:" + result.port, "token": result.token} : null;
            done(relay.bridge);
        });
    }
}
