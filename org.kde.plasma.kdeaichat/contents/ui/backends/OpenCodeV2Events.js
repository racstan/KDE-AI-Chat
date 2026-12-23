.pragma library

// OpenCode 2.x events (GET /api/event) -> the 1.x-shaped events that
// OpenCodeEvents.createEventMapper already turns into backend events, so
// streaming text, reasoning, tool cards, permission requests, errors and the
// end of a reply stay one code path. A 2.x event is {id, created, type, data};
// the payload fields are under `data` (1.x had them under `properties`).
// Event and field names: docs/plan/08-opencode-v2.md. Anything missing is
// skipped, never a crash.
//
// Plain JavaScript (no QML globals, no .import): the 1.x mapper factory is passed in.

var permissionSessions = {};   // permission request id -> the session it belongs to (for the reply)

// The session a permission request was asked in ("" if unknown).
function permissionSession(requestId) {
    return permissionSessions[requestId] || "";
}

function _message(error, fallback) {
    if (!error) return fallback;
    return typeof error === "string" ? error : String(error.message || error.type || fallback);
}

function _outputText(content) {
    var out = [];
    for (var i = 0; Array.isArray(content) && i < content.length; i++) {
        if (content[i] && content[i].type === "text") out.push(String(content[i].text || ""));
    }
    return out.join("\n");
}

// createInner(sessionId, emit) is OpenCodeEvents.createEventMapper.
function createEventMapper(sessionId, emit, createInner) {
    var inner = createInner(sessionId, emit);
    var assistants = {};   // assistant message id -> true
    var parts = {};        // part id -> true
    var tools = {};        // call id -> tool name
    var busy = {};         // session id -> true once it was reported busy
    var steps = 0;

    function send(type, properties) { inner.handle({"type": type, "properties": properties}); }

    function ensureAssistant(sid, mid) {
        if (!busy[sid]) { busy[sid] = true; send("session.status", {"sessionID": sid, "status": {"type": "busy"}}); }
        if (mid && !assistants[mid]) {
            assistants[mid] = true;
            send("message.updated", {"sessionID": sid, "info": {"id": mid, "role": "assistant"}});
        }
    }

    function ensurePart(sid, mid, kind, ordinal) {
        var id = mid + ":" + kind + ":" + ordinal;
        if (!parts[id]) {
            parts[id] = true;
            ensureAssistant(sid, mid);
            send("message.part.updated", {"sessionID": sid, "part": {"id": id, "messageID": mid, "type": kind, "text": ""}});
        }
        return id;
    }

    function tool(sid, d, state) {
        var callId = String(d.id || "");
        if (callId === "") return;
        var name = d.name || d.tool || d.toolName || tools[callId] || "tool";
        tools[callId] = String(name);
        ensureAssistant(sid, d.assistantMessageID);
        send("message.part.updated", {"sessionID": sid, "part": {"id": callId, "callID": callId, "messageID": d.assistantMessageID,
                                       "type": "tool", "tool": tools[callId], "state": state}});
    }

    function handle(event) {
        if (!event || typeof event !== "object") return;
        var type = String(event.type || "");
        var d = event.data && typeof event.data === "object" ? event.data : {};
        var sid = d.sessionID === undefined ? sessionId : String(d.sessionID);
        if (type === "session.created") {
            send("session.created", {"info": {"id": d.sessionID || d.id, "parentID": d.parentID}});
        } else if (type === "session.text.delta" || type === "session.reasoning.delta") {
            var kind = type === "session.text.delta" ? "text" : "reasoning";
            var partId = ensurePart(sid, d.assistantMessageID, kind, d.ordinal || 0);
            send("message.part.delta", {"sessionID": sid, "messageID": d.assistantMessageID, "partID": partId, "field": "text", "delta": String(d.delta || "")});
        } else if (type === "session.text.started" || type === "session.reasoning.started") {
            ensurePart(sid, d.assistantMessageID, type === "session.text.started" ? "text" : "reasoning", d.ordinal || 0);
        } else if (type === "session.tool.called") {
            tool(sid, d, {"status": "running", "input": d.input || {}});
        } else if (type === "session.tool.progress") {
            tool(sid, d, {"status": "running", "input": d.input || {}, "title": d.title ? String(d.title) : undefined});
        } else if (type === "session.tool.success") {
            tool(sid, d, {"status": "completed", "input": {}, "output": _outputText(d.content), "title": ""});
        } else if (type === "session.tool.failed") {
            tool(sid, d, {"status": "error", "input": {}, "error": _message(d.error, "the tool failed.")});
        } else if (type === "session.step.ended" && d.tokens) {
            ensureAssistant(sid, d.assistantMessageID);
            send("message.part.updated", {"sessionID": sid, "part": {"id": d.assistantMessageID ? d.assistantMessageID + ":usage" : "step-" + (++steps), "messageID": d.assistantMessageID, "type": "step-finish",
                                           "cost": d.cost || 0, "tokens": {"input": d.tokens.input || 0, "output": d.tokens.output || 0, "reasoning": d.tokens.reasoning || 0, "cache": d.tokens.cache}}});
        } else if (type === "permission.asked") {
            permissionSessions[String(d.id || "")] = sid;
            send("permission.asked", d);
        } else if (type === "permission.replied") {
            send("permission.replied", {"sessionID": sid, "requestID": d.requestID, "reply": d.reply});
        } else if (type === "session.execution.started") {
            busy[sid] = true;
            send("session.status", {"sessionID": sid, "status": {"type": "busy"}});
        } else if (type === "session.status") {
            send("session.status", {"sessionID": sid, "status": d.status || {}});
        } else if (type === "session.step.failed" && d.error && d.error.type === "aborted") {
            busy[sid] = true;  // you rejected a tool or stopped the reply: nothing went wrong
        } else if (type === "session.execution.failed" || type === "session.step.failed") {
            busy[sid] = true;
            send("session.error", {"sessionID": sid, "error": {"message": _message(d.error, "the request failed.")}});
            if (type === "session.execution.failed") send("session.idle", {"sessionID": sid});
        } else if (type === "session.execution.succeeded" || type === "session.execution.interrupted" || type === "session.idle") {
            ensureAssistant(sid, "");
            send("session.idle", {"sessionID": sid});
        }
    }

    return {
        "handle": handle,
        "isFinished": inner.isFinished,
        "markAborted": inner.markAborted,
        "replay": inner.replay,
        "syncStatus": inner.syncStatus
    };
}
