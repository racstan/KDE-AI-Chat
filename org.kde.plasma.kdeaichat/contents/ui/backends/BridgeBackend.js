.pragma library

// Talks to the bridge that runs a chat's agent (kdeaichat/pi_bridge_server.py or acp_bridge_server.py): an SSE
// stream per chat, then the prompt. Progress is reported as backend events (DirectBackend.js has the contract).
//
// The event mapper (options.createMapper: PiEvents.js or AcpEvents.js createEventMapper; a .js file can't
// import another), the SSE parser and XMLHttpRequest are passed in, so tests run it in node.

function chatPath(chatId, action) {
    return "/chats/" + encodeURIComponent(chatId) + "/" + action;
}

// One HTTP request to the bridge; calls done(status, responseText).
function _request(options, method, path, body, timeoutMs, done) {
    // Once: a time-out is followed by the abort's readystatechange, and an error by DONE.
    var answered = false, reply = done;
    done = function(status, text) { if (answered) return; answered = true; reply(status, text); };
    var xhr = options.xhrFactory();
    try {
        xhr.open(method, options.baseUrl + path, true);
        if (timeoutMs > 0) xhr.timeout = timeoutMs;
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.setRequestHeader("Authorization", "Bearer " + options.token);
        xhr.onreadystatechange = function() {
            if (xhr.readyState === 4) done(xhr.status, xhr.responseText || "");
        };
        xhr.onerror = function() { done(0, ""); };
        xhr.ontimeout = function() { done(-1, ""); };
        xhr.send(body === null ? null : JSON.stringify(body));
    } catch (e) {
        done(0, String(e));
    }
    return xhr;
}

function _errorFrom(text) {
    try { return String(JSON.parse(text).error || ""); } catch (e) { return ""; }
}

// Ends an event stream of one of our bridges. Qt 6.12's abort() leaves the connection open, so the bridge is told to
// end it (kdeaichat/bridge_http.py).
function _endStream(options, stream, streamId) {
    try { stream.abort(); } catch (e) {}
    _request(options, "POST", "/streams/close", {"id": streamId}, 10000, function() {});
}

// Runs one prompt. options:
//   baseUrl, token, chatId, agentName, bridgeName ("ACP bridge"), createMapper(emit, name), body (the bridge's /prompt payload),
//   startTimeoutMs (default 30000): how long the bridge may take to accept the prompt; set it for slow starters,
//   xhrFactory(), parserFactory(onMessage) (DirectBackend.createSseParser),
//   onEvent(event),
//   timers ({start(ms, fn) -> handle, clear(handle)}; QML has no setTimeout) and stallMs
//   (default STALL_MS): the watchdog, see below. Without timers there is none.
// Returns {abort()}.
//
// Watchdog: once the bridge has accepted the prompt, a stallMs timer runs; when
// it fires and the agent sent events meanwhile it simply starts again (one timer per
// stallMs), so a slow model that keeps sending is never cut off. With no event at all the agent never
// started; when events stopped, /status is asked: still running means a long tool or an open permission card.
var STALL_MS = 60000;

function send(options) {
    var stream = null;
    var streamId = Date.now().toString(36) + "-" + Math.random().toString(36).substring(2);
    var timer = null;
    var accepted = false;   // the bridge took the prompt
    var gotEvent = false;   // the agent sent something since then
    var name = options.agentName || "The agent";
    var bridge = options.bridgeName || "bridge";
    var stamp = 0;          // counts events, so a late status answer can tell it is stale
    var armedAt = 0;        // stamp when the timer was started
    var mapper = null;
    var started = false;
    var closed = false;

    function emit(event) {
        if (!closed) options.onEvent(event);
        if (event.type === "done") close();
    }
    function close() {
        if (closed) return;
        closed = true;
        stopTimer();
        if (stream) _endStream(options, stream, streamId);
    }
    function stopTimer() {
        if (timer !== null && options.timers) options.timers.clear(timer);
        timer = null;
    }
    function arm() {
        stopTimer();
        if (closed || !accepted || !options.timers) return;
        armedAt = stamp;
        timer = options.timers.start(options.stallMs || STALL_MS, onStall);
    }
    function stalled(why) {
        if (closed) return;
        // Free the chat for Try again: an agent that never answered may still hold it as busy.
        _request(options, "POST", chatPath(options.chatId, "close"), {}, 10000, function() {});
        fail(name + " stopped responding (" + why + ").");
    }
    function onStall() {
        timer = null;
        if (closed) return;
        if (!gotEvent) { stalled("it never started on your message"); return; }
        if (stamp !== armedAt) { arm(); return; }   // the agent is still sending
        var seen = stamp;
        _request(options, "GET", chatPath(options.chatId, "status"), null, 10000, function(status, text) {
            if (closed || seen !== stamp) return;
            var info = {};
            try { info = JSON.parse(text); } catch (e) {}
            if (status === 200 && info.running === true) arm();
            else stalled("it is no longer working on your message");
        });
    }
    function fail(message) {
        if (closed) return;
        options.onEvent({"type": "error", "message": message, "status": 0});
        options.onEvent({"type": "done", "reason": "error"});
        close();
    }
    function prompt() {
        if (started || closed) return;
        started = true;
        _request(options, "POST", chatPath(options.chatId, "prompt"), options.body, options.startTimeoutMs || 30000, function(status, text) {
            if (status < 200 || status >= 300)
                fail(status === 0 ? name + ": lost the connection to the " + bridge + "."
                     : status === -1 && options.startTimeoutMs ? name + " took too long to start."
                     : name + ": " + (_errorFrom(text) || "the bridge refused the message (HTTP " + status + ")."));
            else if (!closed) { accepted = true; arm(); }
        });
    }

    mapper = options.createMapper(emit, name);
    emit({"type": "start"});
    var offset = 0;
    var parser = options.parserFactory(function(message) {
        var obj;
        try { obj = JSON.parse(message.data); } catch (e) { return; }
        if (obj.type === "bridge_connected") prompt();
        else {
            gotEvent = true;
            stamp++;
            if (timer === null) arm();   // the timer is off only while /status is being asked
            mapper.handle(obj);
        }
    });
    stream = options.xhrFactory();
    stream.onreadystatechange = function() {
        if (stream.readyState !== 3 && stream.readyState !== 4) return;
        var text = stream.responseText || "";
        parser.push(text.substring(offset));
        offset = text.length;
        if (offset > 50000000) { close(); fail(name + ": the event stream grew too large."); }
        if (stream.readyState === 4 && !closed)
            fail(stream.status === 401 ? name + ": the bridge didn't accept the widget's token." : name + ": the " + bridge + " closed the event stream.");
    };
    stream.onerror = function() { fail(name + ": lost the connection to the " + bridge + "."); };
    stream.open("GET", options.baseUrl + chatPath(options.chatId, "events"), true);
    stream.setRequestHeader("Authorization", "Bearer " + options.token);
    stream.setRequestHeader("X-Stream-Id", streamId);
    stream.send();

    return {
        "abort": function() {
            if (closed) return;
            _request(options, "POST", chatPath(options.chatId, "abort"), {}, 10000, function() {});
            mapper.markAborted();
        }
    };
}

// Answers a card of the agent: action is the bridge's route ("ui-response" for Pi's dialogs, "permission" for ACP).
// done(ok, status).
function answer(options, chatId, action, body, done) {
    _request(options, "POST", chatPath(chatId, action), body, 15000, function(status) {
        if (done) done(status >= 200 && status < 300, status);
    });
}

// The ACP session browser: path "/sessions", "/sessions/open" or "/sessions/delete" with {command, directory, ...};
// done(ok, result or error text).
function sessionsCall(options, path, body, done) {
    _request(options, "POST", path, body, 120000, function(status, text) {
        var result = null;
        try { result = JSON.parse(text); } catch (e) {}
        if (status >= 200 && status < 300 && result)
            done(true, result);
        else
            done(false, status === 0 ? "lost the connection to the ACP bridge" : status === -1 ? "the agent took too long"
                 : _errorFrom(text) || "HTTP " + status);
    });
}
