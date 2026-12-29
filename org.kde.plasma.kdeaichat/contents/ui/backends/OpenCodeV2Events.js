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

// 2.x asks its questions as forms: {id, sessionID, fields: [{key, type, title, description, options, custom}]}.
var forms = {};   // form id -> {session, fields shown} (for the reply)

// The question.asked shape of 1.x for a form; hidden fields are left to their defaults.
function formQuestions(form) {
    var fields = (Array.isArray(form.fields) ? form.fields : []).filter(function(f) { return f && f.key && f.hidden !== true; });
    forms[String(form.id || "")] = {"session": String(form.sessionID || ""), "fields": fields};
    return {"id": String(form.id || ""), "sessionID": form.sessionID, "questions": fields.map(function(f) {
        var options = f.type === "boolean" ? [{"label": "Yes"}, {"label": "No"}] : f.type === "external" ? [{"label": "Done"}] : (f.options || []);
        var text = String(f.description || f.title || form.title || "");
        return {"header": String(f.title || ""), "question": f.type === "external" ? text + "\n" + String(f.url || "") : text,
                "options": options.map(function(o) { return {"label": String(o.label || o.value), "description": String(o.description || "")}; }),
                "multiple": f.type === "multiselect"};
    })};
}

function formSession(id) {
    return forms[id] ? forms[id].session : "";
}

// The body's `answer` for one array of labels (or own text) per question: {field key: value}.
function formAnswer(id, answers) {
    var answer = {};
    var fields = forms[id] ? forms[id].fields : [];
    for (var i = 0; i < fields.length; i++) {
        var f = fields[i];
        var values = (Array.isArray(answers[i]) ? answers[i] : []).map(function(label) {
            var hit = (f.options || []).filter(function(o) { return String(o.label || o.value) === label; })[0];
            return hit ? hit.value : label;
        });
        if (values.length === 0 || f.type === "external") continue;
        if (f.type === "multiselect") answer[f.key] = values;
        else if (f.type === "boolean") answer[f.key] = /^(yes|true|y)$/i.test(values[0]);
        else if (f.type === "number" || f.type === "integer") answer[f.key] = Number(values[0]);
        else answer[f.key] = values.join(", ");
    }
    return answer;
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

// 2.x runs subagents in the background: the reply that started one ends first, and when the subagent is done its
// result is put in the session's inbox and OpenCode answers once more by itself. This keeps track of both.
function createSubagentWatch(sessionId) {
    var running = {};   // subagent session id -> true while it works
    var known = {};     // every session of this reply, also subagents of subagents
    var results = {};   // inbox id -> true: a result the session hasn't read yet
    known[sessionId] = true;
    return {
        "see": function(type, d) {
            var id = String(d.sessionID || "");
            if (type === "session.created" && d.parentID && known[d.parentID]) { known[id] = true; running[id] = true; }
            else if (type === "session.inbox.enqueued" && id === sessionId && (d.item || {}).type === "synthetic") results[d.inboxID] = true;
            else if (type === "session.inbox.delivered") delete results[d.inboxID];
            else if (id !== sessionId && known[id] && type === "session.execution.started") running[id] = true;
            else if (/^session\.(execution\.(succeeded|failed|interrupted)|idle|deleted)$/.test(type)) delete running[id];
        },
        "waiting": function() { return Object.keys(running).length + Object.keys(results).length > 0; },
        "running": function() { return Object.keys(running); },
        // After a lost connection: only what the server still reports as running counts.
        "sync": function(active) {
            results = {};
            for (var id in running) if (!active || !active[id]) delete running[id];
        }
    };
}

// createInner(sessionId, emit) is OpenCodeEvents.createEventMapper.
function createEventMapper(sessionId, emit, createInner) {
    var inner = createInner(sessionId, emit);
    var subagents = createSubagentWatch(sessionId);
    var assistants = {};   // assistant message id -> true
    var parts = {};        // part id -> true
    var tools = {};        // call id -> tool name
    var writes = {};       // call id -> the file its write or edit is about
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
        subagents.see(type, d);
        if (type === "session.created") {
            send("session.created", {"info": {"id": d.sessionID || d.id, "parentID": d.parentID}});
        } else if (type === "session.text.delta" || type === "session.reasoning.delta") {
            var kind = type === "session.text.delta" ? "text" : "reasoning";
            var partId = ensurePart(sid, d.assistantMessageID, kind, d.ordinal || 0);
            send("message.part.delta", {"sessionID": sid, "messageID": d.assistantMessageID, "partID": partId, "field": "text", "delta": String(d.delta || "")});
        } else if (type === "session.text.started" || type === "session.reasoning.started") {
            ensurePart(sid, d.assistantMessageID, type === "session.text.started" ? "text" : "reasoning", d.ordinal || 0);
        } else if (type === "session.tool.input.started") {
            // Only this one carries the tool's name (2.4). The step itself is shown from the call on, with its input.
            if (d.id && d.name) tools[String(d.id)] = String(d.name);
        } else if (type === "session.tool.called") {
            tool(sid, d, {"status": "running", "input": d.input || {}});
            var path = (d.input || {}).path || (d.input || {}).filePath;
            if (typeof path === "string" && /^(write|edit)$/.test(tools[String(d.id)])) writes[String(d.id)] = path;
        } else if (type === "session.tool.progress") {
            tool(sid, d, {"status": "running", "input": d.input || {}, "title": d.title ? String(d.title) : undefined});
        } else if (type === "session.tool.success") {
            // 2.x has no event for a changed file (1.x: file.edited). It counts only while the tool still runs.
            if (writes[String(d.id)]) send("file.edited", {"sessionID": sid, "file": writes[String(d.id)]});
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
        } else if (type === "form.created") {
            if (d.form && d.form.id) send("question.asked", formQuestions(d.form));
        } else if (type === "form.replied" || type === "form.cancelled") {
            send(type === "form.replied" ? "question.replied" : "question.rejected", {"sessionID": sid, "requestID": d.id});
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
            if (sid === sessionId && type !== "session.execution.interrupted" && subagents.waiting()) return;   // it goes on by itself
            send("session.idle", {"sessionID": sid});
        }
    }

    return {
        "handle": handle,
        "subagents": subagents,
        "isFinished": inner.isFinished,
        "markAborted": inner.markAborted,
        "replay": inner.replay,
        "syncStatus": inner.syncStatus
    };
}
