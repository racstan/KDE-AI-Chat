.pragma library

// OpenCode backend: drives a running `opencode serve` over its HTTP API and
// reports progress as backend events (see DirectBackend.js for the shared
// contract). Checked against OpenCode 1.18 (`/doc`): sessions and prompts use
// the v1 routes with `?directory=`, progress comes from the `/event` stream.
//
// Events, in addition to the shared start/text_delta/reasoning_delta/usage/
// error/done:
//   {type: "session", id}                                 server session id to remember
//   {type: "tool_start", callId, name, input}
//   {type: "tool_update", callId, title}
//   {type: "tool_end", callId, output, title, isError}
//   {type: "file_changed", path}
//   {type: "notice", level: "info", message}
//   {type: "permission_request", id, permission, patterns, metadata}
//   {type: "permission_resolved", id, reply}
//   {type: "question_request", id, questions}
//   {type: "question_resolved", id, status}               "answered" | "dismissed"
//
// OpenCode 2.x has other routes (OpenCodeV2.js); send() takes the flavour as
// options.api (default: the 1.x routes below, V1) and, for a 2.x server that
// wants a password, options.auth (an Authorization header value).
//
// Self-contained (no QML globals, no .import): the SSE parser, the event
// mapper (OpenCodeEvents.createEventMapper) and XMLHttpRequest are passed in,
// so tests run it in node.

function url(baseUrl, path, directory) {
    var base = String(baseUrl || "").replace(/\/+$/, "").replace(/\/v1$/, "");
    return base + path + (directory ? (path.indexOf("?") < 0 ? "?" : "&") + "directory=" + encodeURIComponent(directory) : "");
}

// Body for POST /session/:id/prompt_async.
function promptBody(options) {
    var body = {"parts": options.parts || []};
    if (options.agent)
        body.agent = options.agent;
    // The chosen model wins; an agent's own model (from OpenCode's config) is
    // used only when no model is chosen, or when useAgentModel is true.
    if (options.providerId && options.modelId && (!options.agent || options.useAgentModel !== true))
        body.model = {"providerID": options.providerId, "modelID": options.modelId};
    if (options.system)
        body.system = options.system;
    // The model's variant, by name (Variants.fromOpenCodeNames): OpenCode merges
    // that variant's options itself. Only this one key is taken from the fragment.
    if (options.variantSend && options.variantSend.variant)
        body.variant = String(options.variantSend.variant);
    return body;
}

// The 1.x routes, as the adapter send() works with (see OpenCodeV2.js for the 2.x one).
var V1 = {
    "version": 1,
    "url": url,
    "createSession": function(options) { return {"path": "/session", "body": {"title": options.title || "KDE AI Chat"}}; },
    "sessionId": function(json) { return String((json || {}).id || ""); },
    "beforePrompt": function() { return []; },
    "prompt": function(options) { return {"path": "/session/" + encodeURIComponent(options.sessionId) + "/prompt_async", "body": options.body}; },
    "eventsPath": "/event",
    "historyPath": function(sessionId) { return "/session/" + encodeURIComponent(sessionId) + "/message"; },
    "history": function(json) { return Array.isArray(json) ? json : null; },
    "permissionsPath": "/permission",
    "permissionEvents": function(json) {
        var events = [];
        for (var i = 0; Array.isArray(json) && i < json.length; i++) events.push({"type": "permission.asked", "properties": json[i]});
        return events;
    },
    "questionsPath": "/question",
    "questionEvents": function(json) {
        return (Array.isArray(json) ? json : []).map(function(q) { return {"type": "question.asked", "properties": q}; });
    },
    "questionReply": function(options, requestId, answers) {
        return {"method": "POST", "path": "/question/" + encodeURIComponent(requestId) + (answers === null ? "/reject" : "/reply"),
                "body": answers === null ? null : {"answers": answers}};
    },
    "statusPath": "/session/status",
    "busy": function(json, sessionId) { return !!json && typeof json === "object" && !!json[sessionId] && json[sessionId].type !== "idle"; },
    "abort": function(sessionId) { return {"path": "/session/" + encodeURIComponent(sessionId) + "/abort", "body": null}; },
    "permissionReply": function(sessionId, requestId, reply) {
        return {"path": "/permission/" + encodeURIComponent(requestId) + "/reply", "body": {"reply": reply}};
    },
    "catalogPaths": ["/config/providers", "/provider"],
    "catalog": function(json) { return json; },
    "agentsPath": "/agent"
};

// One HTTP request; calls done(status, responseText).
function _request(xhrFactory, method, target, body, timeoutMs, done, auth) {
    // Once: a time-out is followed by the abort's readystatechange, and an error by DONE.
    var answered = false, reply = done;
    done = function(status, text) { if (answered) return; answered = true; reply(status, text); };
    var xhr = xhrFactory();
    try {
        xhr.open(method, target, true);
        if (timeoutMs > 0) xhr.timeout = timeoutMs;
        xhr.setRequestHeader("Content-Type", "application/json");
        if (auth) xhr.setRequestHeader("Authorization", auth);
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

function _json(status, text, fallback) {
    if (status < 200 || status >= 300) return fallback;
    try { return JSON.parse(text); } catch (e) { return fallback; }
}

// Runs one prompt. options:
//   baseUrl, directory, sessionId ("" = create one), title, body (promptBody),
//   xhrFactory(), parserFactory(onMessage) (DirectBackend.createSseParser),
//   mapperFactory(sessionId, emit) (OpenCodeEvents.createEventMapper),
//   onEvent(event), later(fn, ms) (runs fn after ms; default: right away),
//   maxReconnects (default 5),
//   relay(done) (done({baseUrl, token}) or done(null)): the event relay to read the events through
//   (kdeaichat/opencode_bridge_server.py); without one they are read from OpenCode directly
// A lost event stream is reopened (the reply goes on on the server) and the
// reply caught up from the session's messages. A session the server doesn't
// know any more (HTTP 404) is replaced by a new one, once.
// Returns {abort()}.
function send(options) {
    var directory = options.directory || "";
    var api = options.api || V1;
    var auth = options.auth || "";
    var later = options.later || function(fn) { fn(); };
    var maxReconnects = options.maxReconnects === undefined ? 5 : options.maxReconnects;
    var stream = null;
    var sessionId = options.sessionId || "";
    var mapper = null;
    var started = false;
    var accepted = false;
    var renewed = false;
    var closed = false;
    var reconnects = 0;

    function emit(event) {
        if (!closed) options.onEvent(event);
        if (event.type === "done") close();
    }
    // Qt 6.12's abort() leaves the connection open, and it allows six per server: the relay ends it for good.
    function endStream() {
        var old = stream;
        stream = null;
        if (!old) return;
        try { old.xhr.abort(); } catch (e) {}
        if (old.relay)
            _request(options.xhrFactory, "POST", old.relay.baseUrl + "/streams/close", {"id": old.id}, 10000, function() {}, "Bearer " + old.relay.token);
    }
    function close() {
        if (closed) return;
        closed = true;
        endStream();
    }
    function fail(message) {
        if (closed) return;
        options.onEvent({"type": "error", "message": message, "status": 0});
        options.onEvent({"type": "done", "reason": "error"});
        close();
    }
    function call(method, path, body, timeout, done, withDirectory) {
        return _request(options.xhrFactory, method, api.url(options.baseUrl, path, withDirectory === false ? "" : directory), body, timeout, done, auth);
    }
    function createSession(done) {
        var request = api.createSession({"title": options.title, "directory": directory, "body": options.body});
        call("POST", request.path, request.body, 15000, function(status, text) {
            if (closed) return;
            var id = api.sessionId(_json(status, text, {}));
            if (!id) {
                fail(status === 0 ? "OpenCode: could not reach the server at " + options.baseUrl + ". Is `opencode serve` running?"
                     : status === 401 || status === 403 ? "OpenCode: the server refused the password (HTTP " + status + "). Check Server password in Settings."
                     : "OpenCode: could not create a session (HTTP " + status + ").");
                return;
            }
            sessionId = id;
            mapper = options.mapperFactory(sessionId, emit);
            options.onEvent({"type": "session", "id": id});
            done();
        }, request.withDirectory);
    }
    // 2.x: the agent and model are set on a session that already exists, one call at a time.
    function prepare(calls, done) {
        if (calls.length === 0) { done(); return; }
        call("POST", calls[0].path, calls[0].body, 15000, function() { if (!closed) prepare(calls.slice(1), done); });
    }
    function prompt() {
        if (started || closed) return;
        started = true;
        var fresh = renewed || !options.sessionId;
        prepare(fresh ? [] : api.beforePrompt({"sessionId": sessionId, "body": options.body}), function() {
            var request = api.prompt({"sessionId": sessionId, "body": options.body});
            call("POST", request.path, request.body, 30000, function(status, text) {
                if (closed) return;
                if (status >= 200 && status < 300) {
                    accepted = true;
                } else if (status === 404 && !renewed) {
                    renewed = true;
                    createSession(function() {
                        emit({"type": "notice", "level": "info", "message": "OpenCode no longer had this chat's session; continuing in a new one."});
                        started = false;
                        prompt();
                    });
                } else {
                    fail(status === 0 ? "OpenCode: could not reach the server at " + options.baseUrl + "."
                         : "OpenCode: the server refused the prompt (HTTP " + status + ")." + (text ? " " + text.substring(0, 300) : ""));
                }
            });
        });
    }
    // After a reconnect: the reply's messages and open requests, then whether it still runs.
    function catchUp() {
        var m = mapper;
        var get = function(path, done) {
            call("GET", path, null, 15000, function(status, text) {
                if (!closed && m === mapper) done(status, text);
            });
        };
        var messages = null;
        function finishWithStatus() {
            if (messages && api.endEvent) {
                var end = api.endEvent(messages, sessionId);
                if (!end) { m.syncStatus(true); return; }
                if (!m.subagents || !m.subagents.waiting()) { m.handle(end); return; }
                get(api.statusPath, function(s4, t4) {   // subagents worked when the connection was lost: do they still?
                    var states = _json(s4, t4, null);
                    m.subagents.sync(api.running(states));
                    if (api.busy(states, sessionId)) m.syncStatus(true);
                    else m.handle(end);
                });
                return;
            }
            get(api.statusPath, function(s3, t3) {
                var states = _json(s3, t3, null);
                if (states && typeof states === "object")
                    m.syncStatus(api.busy(states, sessionId));
            });
        }
        get(api.historyPath(sessionId), function(status, text) {
            messages = _json(status, text, null);
            var history = api.history(messages);
            if (history) m.replay(history);
            get(api.permissionsPath, function(s1, t1) {
                var asked = api.permissionEvents(_json(s1, t1, null));
                for (var i = 0; i < asked.length; i++) m.handle(asked[i]);
                get(api.questionsPath, function(s2, t2) {
                    var questions = api.questionEvents(_json(s2, t2, null));
                    for (var j = 0; j < questions.length; j++) m.handle(questions[j]);
                    finishWithStatus();
                });
            });
        });
    }
    function lost() {
        if (closed || (mapper && mapper.isFinished())) return;
        endStream();
        if (reconnects >= maxReconnects) {
            fail("OpenCode: lost the connection to the server's event stream.");
            return;
        }
        reconnects++;
        later(function() { if (!closed) openStream(); }, 500 * Math.pow(2, reconnects - 1));
    }
    function openStream() {
        if (!options.relay) { readStream(null); return; }
        options.relay(function(relay) { if (!closed && !stream) readStream(relay); });
    }
    function readStream(relay) {
        var offset = 0;
        var xhr = options.xhrFactory();
        var resumed = started;
        var parser = options.parserFactory(function(message) {
            if (closed || !stream || stream.xhr !== xhr) return;
            var obj;
            try { obj = JSON.parse(message.data); } catch (e) { return; }
            var type = (obj.payload || obj).type;
            if (type === "server.connected") {
                reconnects = 0;
                if (!started) prompt();
                else if (resumed && accepted) catchUp();
            } else if (mapper) {
                mapper.handle(obj);
            }
        });
        stream = {"xhr": xhr, "relay": relay, "id": Date.now().toString(36) + "-" + Math.random().toString(36).substring(2)};
        var current = function() { return !closed && stream !== null && stream.xhr === xhr; };
        xhr.onreadystatechange = function() {
            if (!current() || (xhr.readyState !== 3 && xhr.readyState !== 4)) return;
            var text = xhr.responseText || "";
            parser.push(text.substring(offset));
            offset = text.length;
            if (current() && (xhr.readyState === 4 || offset > 50000000)) lost();
        };
        xhr.onerror = function() { if (current()) lost(); };
        var target = api.url(options.baseUrl, api.eventsPath, directory);
        xhr.open("GET", relay ? relay.baseUrl + "/events" : target, true);
        if (relay) {
            xhr.setRequestHeader("Authorization", "Bearer " + relay.token);
            xhr.setRequestHeader("X-Stream-Id", stream.id);
            xhr.setRequestHeader("X-Target", target);
        }
        if (auth) xhr.setRequestHeader(relay ? "X-Target-Authorization" : "Authorization", auth);
        xhr.send();
    }
    function begin() {
        emit({"type": "start"});
        openStream();
    }

    if (sessionId) {
        mapper = options.mapperFactory(sessionId, emit);
        begin();
    } else {
        createSession(begin);
    }

    return {
        "abort": function() {
            if (closed) return;
            if (sessionId) {
                var stopSession = function(id, done) {
                    var stop = api.abort(id);
                    call("POST", stop.path, stop.body, 10000, done);
                };
                stopSession(sessionId, function() {});
                // A stopped subagent reports back, which wakes the session a moment later: stop that as well.
                (mapper && mapper.subagents ? mapper.subagents.running() : []).forEach(function(id) {
                    stopSession(id, function() { later(function() { stopSession(sessionId, function() {}); }, 300); });
                });
            }
            if (mapper) mapper.markAborted();
            else { options.onEvent({"type": "done", "reason": "aborted"}); close(); }
        }
    };
}

// Answers a permission request: reply is "once" | "always" | "reject".
// options: baseUrl, directory, xhrFactory, and for 2.x api, auth and sessionId
// (the request's own session is used when the event stream told which).
function replyPermission(options, requestId, reply, done) {
    var api = options.api || V1;
    var request = api.permissionReply(options.sessionId || "", requestId, reply);
    _request(options.xhrFactory, "POST", api.url(options.baseUrl, request.path, request.withDirectory === false ? "" : options.directory),
             request.body, 15000, function(status) { if (done) done(status >= 200 && status < 300, status); }, options.auth);
}

// Answers a question: answers is one array of selected labels per question;
// null rejects it.
function replyQuestion(options, requestId, answers, done) {
    var api = options.api || V1;
    var request = api.questionReply(options, requestId, answers);
    _request(options.xhrFactory, request.method, api.url(options.baseUrl, request.path, request.withDirectory === false ? "" : options.directory),
             request.body, 15000, function(status) { if (done) done(status >= 200 && status < 300, status); }, options.auth);
}
