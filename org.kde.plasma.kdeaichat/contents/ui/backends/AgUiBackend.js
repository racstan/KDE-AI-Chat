.pragma library

// AG-UI backend: talks to any agent that speaks the AG-UI protocol (docs/plan/10-ag-ui.md).
// One HTTP POST per run with a RunAgentInput as JSON; the answer is an SSE stream of
// events. They are mapped onto the same backend events Pi and OpenCode emit
// (see DirectBackend.js and OpenCodeBackend.js for the shared contract), so tool
// cards and permission cards need nothing new.
//
// Approvals ("interrupts"): a run that needs the user ends with RUN_FINISHED and
// outcome {type: "interrupt", interrupts: [...]}, or (LangGraph servers) with a
// CUSTOM "on_interrupt" event before it. The reply stays open; answer() collects
// the answers and, once every open interrupt has one, starts a new run that
// resumes the thread. Its events go through the same mapper into the same reply.
//
// Self-contained (no QML globals, no .import): the SSE parser, XMLHttpRequest and the event mapper
// (AgUiEvents.js createEventMapper, as options.mapperFactory) are passed in, so tests run it in node.

var STALL_MS = 60000;
var CHECK_MS = 30000;

function _str(value) {
    return value === undefined || value === null ? "" : String(value);
}

function hostOf(url) {
    var m = /^[a-z][a-z0-9+.-]*:\/\/([^\/?#]*)/i.exec(_str(url));
    return m ? m[1] : _str(url);
}

function _randomId(prefix) {
    var out = prefix + "-";
    for (var i = 0; i < 16; i++)
        out += Math.floor(Math.random() * 16).toString(16);
    return out;
}

// What to tell the user for a failed request: kind is "key", "notfound", "notagui", "http" or "unreachable".
function failureText(kind, status, url) {
    if (kind === "key")
        return "The agent refused the key (HTTP " + status + "). Check the key in Settings → Connection.";
    if (kind === "notfound")
        return "Nothing answers at this address.";
    if (kind === "notagui")
        return "This address doesn't speak AG-UI.";
    if (kind === "http")
        return "The agent answered with an error (HTTP " + status + ").";
    return "Can't reach the agent at " + hostOf(url) + ".";
}

// The text of a message content: a string, or OpenAI-style parts.
function _partsToAgUi(content) {
    if (typeof content === "string" || !Array.isArray(content))
        return _str(content);
    var parts = [];
    for (var i = 0; i < content.length; i++) {
        var part = content[i] || {};
        var match = part.type === "image_url" && part.image_url ? /^data:([^;,]+);base64,(.*)$/.exec(_str(part.image_url.url)) : null;
        if (part.type === "text")
            parts.push({"type": "text", "text": _str(part.text)});
        else if (match)
            parts.push({"type": "image", "source": {"type": "data", "value": match[2], "mimeType": match[1]}});
    }
    return parts;
}

// history: [{id, role, content}] (content: text or OpenAI-style parts). Only user and
// assistant turns with something in them are sent; everything else is dropped.
function buildMessages(history) {
    var out = [];
    for (var i = 0; i < (history || []).length; i++) {
        var item = history[i] || {};
        if (item.role !== "user" && item.role !== "assistant")
            continue;
        var content = item.role === "user" ? _partsToAgUi(item.content) : _str(item.content);
        if (content === "" || (Array.isArray(content) && content.length === 0))
            continue;
        out.push({"id": _str(item.id) || _randomId("msg"), "role": item.role, "content": content});
    }
    return out;
}

// instructions: the personality and project text. No system message: several servers reject or override it.
function buildContext(instructions) {
    var text = _str(instructions).trim();
    return text ? [{"description": "Instructions from the user", "value": text}] : [];
}

// spec: {threadId, runId, messages, context, resume, forwardedProps}
function buildInput(spec) {
    var input = {"threadId": spec.threadId, "runId": spec.runId, "messages": spec.messages || [], "tools": [],
                 "context": spec.context || [], "forwardedProps": spec.forwardedProps || {}};
    if (spec.resume && spec.resume.length > 0)
        input.resume = spec.resume;
    return input;
}

// Opens one run: POSTs the input and feeds the stream to hooks.
//   hooks.onEvent(object), hooks.onFail(kind, status), hooks.onEnd() (stream ended after a good answer).
// options: url, key, xhrFactory(), parserFactory(onMessage). Returns {abort()}.
function _openRun(options, input, hooks) {
    var xhr = options.xhrFactory();
    var offset = 0;
    var over = false;
    var checked = false;
    var parser = options.parserFactory(function(message) {
        var obj;
        try { obj = JSON.parse(message.data); } catch (e) { return; }
        if (!over && obj && typeof obj === "object") hooks.onEvent(obj);
    });
    function stop() {
        if (over) return;
        over = true;
        try { xhr.abort(); } catch (e) {}
    }
    function fail(kind, status) {
        if (over) return;
        over = true;
        try { xhr.abort(); } catch (e) {}
        hooks.onFail(kind, status);
    }
    function headers() {
        if (checked) return true;
        checked = true;
        var status = xhr.status;
        if (status === 401 || status === 403) fail("key", status);
        else if (status === 404) fail("notfound", status);
        else if (status === 0) fail("unreachable", 0);
        else if (status < 200 || status >= 300) fail("http", status);
        else if (!/text\/event-stream/i.test(_str(xhr.getResponseHeader("Content-Type")))) fail("notagui", status);
        return !over;
    }
    try {
        xhr.open("POST", options.url, true);
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.setRequestHeader("Accept", "text/event-stream");
        if (options.key) xhr.setRequestHeader("Authorization", "Bearer " + options.key);
        xhr.onreadystatechange = function() {
            if (over || xhr.readyState < 2) return;
            if (!headers()) return;
            if (xhr.readyState === 2) return;
            var body = xhr.responseText || "";
            parser.push(body.substring(offset));
            offset = body.length;
            if (offset > 50000000) { stop(); hooks.onFail("http", 200); return; }
            if (xhr.readyState === 4 && !over) {
                over = true;
                hooks.onEnd();
            }
        };
        xhr.onerror = function() { fail("unreachable", 0); };
        xhr.send(JSON.stringify(input));
    } catch (e) {
        fail("unreachable", 0);
    }
    return {"abort": stop};
}

// Runs one chat turn. options:
//   url, key (optional), name (the agent's name), threadId, messages (buildMessages), context (buildContext),
//   xhrFactory(), parserFactory(onMessage) (DirectBackend.createSseParser), mapperFactory (AgUiEvents.createEventMapper), onEvent(event),
//   timers ({start(ms, fn) -> handle, clear(handle)}; QML has no setTimeout) and stallMs: the watchdog, below.
//   makeId() -> a fresh run id (default random), now() -> milliseconds (default Date.now).
// Returns {abort(), answer(interruptId, response) -> "ok" | "expired" | "unknown"}. response: {approved: bool},
// {answer: text} or {cancelled: true}.
//
// Watchdog: stallMs without any event (and not waiting for the user's answer) ends the reply with an error.
// One timer per stallMs, not one per delta: when it fires and events came meanwhile it simply starts again.
function send(options) {
    var name = _str(options.name) || "AG-UI agent";
    var run = null;
    var timer = null;
    var stamp = 0;
    var armedAt = 0;
    var closed = false;
    var answers = {};
    var mapper = null;

    function emit(event) {
        if (!closed) options.onEvent(event);
        if (event.type === "done") close();
    }
    function close() {
        if (closed) return;
        closed = true;
        stopTimer();
        if (run) run.abort();
    }
    function stopTimer() {
        if (timer !== null && options.timers) options.timers.clear(timer);
        timer = null;
    }
    function arm() {
        stopTimer();
        if (closed || !options.timers) return;
        armedAt = stamp;
        timer = options.timers.start(options.stallMs || STALL_MS, function() {
            timer = null;
            if (closed) return;
            if (stamp !== armedAt) { arm(); return; }
            mapper.fail("The agent stopped responding.");
        });
    }
    function startRun(extra) {
        var input = buildInput({"threadId": options.threadId, "runId": options.makeId ? options.makeId() : _randomId("run"),
                                "messages": options.messages, "context": options.context,
                                "resume": extra.resume, "forwardedProps": extra.forwardedProps});
        arm();
        run = _openRun(options, input, {
            "onEvent": function(obj) {
                stamp++;
                if (timer === null) arm();
                mapper.handle(obj);
                if (!closed && mapper.openInterrupts().length > 0 && obj.type === "RUN_FINISHED") stopTimer();   // waiting for the user
            },
            "onFail": function(kind, status) {
                var message = failureText(kind, status, options.url);
                emit({"type": "error", "message": message, "status": status});
                emit({"type": "done", "reason": "error"});
            },
            "onEnd": function() {
                if (mapper.isFinished() || mapper.openInterrupts().length > 0) return;
                mapper.fail(name + " closed the connection before finishing.");
            }
        });
    }
    function resumeBody() {
        var resume = [];
        var langgraph = [];
        var open = mapper.openInterrupts();
        for (var i = 0; i < open.length; i++) {
            var item = open[i];
            var a = answers[item.id];
            if (item.source === "langgraph") {
                langgraph.push(a.cancelled ? null : item.kind === "permission" ? a.approved === true : _str(a.answer));
            } else if (a.cancelled) {
                resume.push({"interruptId": item.id, "status": "cancelled"});
            } else {
                var payload = item.kind === "permission" ? {"approved": a.approved === true} : (item.plain ? _str(a.answer) : {"answer": _str(a.answer)});
                resume.push({"interruptId": item.id, "status": "resolved", "payload": payload});
            }
        }
        var forwarded = langgraph.length > 0 ? {"command": {"resume": langgraph.length === 1 ? langgraph[0] : langgraph}} : {};
        return {"resume": resume, "forwardedProps": forwarded};
    }

    mapper = options.mapperFactory(emit, {"name": name});
    emit({"type": "start"});
    startRun({});

    return {
        "abort": function() {
            if (closed) return;
            mapper.markAborted();
        },
        "answer": function(interruptId, response) {
            var open = mapper.openInterrupts();
            var item = null;
            for (var i = 0; i < open.length; i++)
                if (open[i].id === interruptId) item = open[i];
            if (!item || closed) return "unknown";
            if (item.expiresAt && Date.parse(item.expiresAt) < (options.now ? options.now() : Date.now())) {
                mapper.markAborted();
                return "expired";
            }
            answers[interruptId] = response || {};
            for (var j = 0; j < open.length; j++)
                if (!answers[open[j].id]) return "ok";
            var body = resumeBody();
            mapper.clearInterrupts();
            answers = {};
            startRun(body);
            return "ok";
        }
    };
}

// Setup check: a real, tiny run ("Reply with OK."), read until it ends or timeoutMs, then aborted.
// options: url, key, xhrFactory, parserFactory, mapperFactory, timers, timeoutMs, makeId. done({ok, kind, message}), kind is
// (works also has answer: the first words, and asked: it wanted an approval) "works", "key", "notfound", "notagui", "http", "unreachable", "timeout" or "error".
function check(options, done) {
    var reply = "";
    var ended = false;
    var run = null;
    var timer = null;
    function end(result) {
        if (ended) return;
        ended = true;
        if (timer !== null && options.timers) options.timers.clear(timer);
        if (run) run.abort();
        done(result);
    }
    var mapper = options.mapperFactory(function(event) {
        if (event.type === "text_delta") reply += event.delta;
        else if (event.type === "error") end({"ok": false, "kind": "error", "message": event.message});
        else if (event.type === "permission_request" || event.type === "question_request") end({"ok": true, "kind": "works", "asked": true, "answer": "", "message": "The agent answered and asked for an approval."});
        else if (event.type === "done" && event.reason === "complete") {
            var words = reply.trim().replace(/\s+/g, " ").substring(0, 60);
            end({"ok": true, "kind": "works", "asked": false, "answer": words, "message": words ? "The agent answered: " + words : "The agent finished the run."});
        }
    }, {"name": options.name});
    var input = buildInput({"threadId": "check-" + _randomId("t"), "runId": options.makeId ? options.makeId() : _randomId("run"),
                            "messages": [{"id": _randomId("msg"), "role": "user", "content": "Reply with OK."}], "context": []});
    if (options.timers)
        timer = options.timers.start(options.timeoutMs || CHECK_MS, function() { timer = null; end({"ok": false, "kind": "timeout", "message": "The agent didn't finish in time."}); });
    run = _openRun(options, input, {
        "onEvent": function(obj) { mapper.handle(obj); },
        "onFail": function(kind, status) { end({"ok": false, "kind": kind, "message": failureText(kind, status, options.url)}); },
        "onEnd": function() { if (!mapper.isFinished()) end({"ok": false, "kind": "error", "message": "The agent closed the connection before finishing."}); }
    });
    return {"abort": function() { end({"ok": false, "kind": "error", "message": "Cancelled."}); }};
}
