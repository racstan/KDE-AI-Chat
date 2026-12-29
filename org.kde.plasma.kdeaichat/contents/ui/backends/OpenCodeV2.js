.pragma library

// The OpenCode 2.x HTTP API (everything under /api), as the request/response
// adapter OpenCodeBackend.send uses in place of its 1.x routes. Routes and
// fields: docs/plan/08-opencode-v2.md (from OpenCode's published OpenAPI
// document; not yet run against a live 2.x server).
//
// Differences from 1.x that matter here:
//   - the prompt body has only text/files: the agent and model are set on the
//     session (when it is created, or by POST .../agent and .../model), and
//     the system text goes in front of the message text;
//   - the directory is the `location[directory]` query parameter;
//   - session status is GET /api/session/active, abort is POST .../interrupt;
//   - a permission reply needs the session id and says `decision`.
//
// Plain JavaScript (no QML globals) so tests run it in node.

function url(baseUrl, path, directory) {
    var base = String(baseUrl || "").replace(/\/+$/, "").replace(/\/v1$/, "");
    var full = base + "/api" + path;
    return full + (directory ? (full.indexOf("?") < 0 ? "?" : "&") + "location[directory]=" + encodeURIComponent(directory) : "");
}

function _data(json) {
    return json && typeof json === "object" ? json.data : undefined;
}

function _text(content) {
    var out = [];
    for (var i = 0; Array.isArray(content) && i < content.length; i++) {
        if (content[i] && content[i].type === "text") out.push(String(content[i].text || ""));
    }
    return out.join("\n");
}

// The chosen model as 2.x's Model.Ref, from the 1.x-style prompt body's model.
function _modelRef(body) {
    if (!body.model) return null;
    var ref = {"id": body.model.modelID, "providerID": body.model.providerID};
    if (body.variant) ref.variant = body.variant;
    return ref;
}

// The system text goes in front of the message text, marked as the widget's own.
function _promptText(body) {
    var text = "";
    for (var i = 0; i < (body.parts || []).length; i++) {
        if (body.parts[i].type === "text") text += (text ? "\n\n" : "") + String(body.parts[i].text || "");
    }
    return body.system ? "[Instructions from KDE AI Chat]\n" + body.system + "\n[End of instructions]\n\n" + text : text;
}

function _files(body) {
    var files = [];
    for (var i = 0; i < (body.parts || []).length; i++) {
        var part = body.parts[i];
        if (part.type === "file" && part.url) files.push({"uri": part.url, "name": part.filename || "image"});
    }
    return files;
}

// A 2.x message list (oldest first) in the 1.x history shape [{info, parts}],
// so history sync and the reply catch-up reuse the 1.x code. Part ids are the ones OpenCodeV2Events.js gives the
// same parts of the live stream (text and reasoning are counted separately), so a catch-up repeats nothing.
function toHistory(messages) {
    var out = [];
    for (var i = 0; Array.isArray(messages) && i < messages.length; i++) {
        var m = messages[i] || {};
        var time = {"created": Number((m.time || {}).created) || 0};
        if (m.type === "user") {
            out.push({"info": {"id": m.id, "role": "user", "time": time},
                      "parts": [{"id": m.id + ":text", "messageID": m.id, "type": "text", "text": String(m.text || "")}]});
        } else if (m.type === "assistant") {
            var parts = [], counts = {"text": 0, "reasoning": 0};
            for (var j = 0; j < (m.content || []).length; j++) {
                var c = m.content[j] || {};
                var id = m.id + ":" + j;
                if (c.type === "text" || c.type === "reasoning") {
                    parts.push({"id": m.id + ":" + c.type + ":" + counts[c.type]++, "messageID": m.id, "type": c.type, "text": String(c.text || "")});
                } else if (c.type === "tool") {
                    var s = c.state || {};
                    var failed = s.status === "error";
                    parts.push({"id": id, "messageID": m.id, "type": "tool", "callID": c.id || id, "tool": String(c.name || "tool"),
                                "state": {"status": s.status === "streaming" ? "pending" : s.status, "input": typeof s.input === "object" ? s.input : {},
                                          "output": failed ? "" : _text(s.content), "title": "",
                                          "error": failed ? String((s.error || {}).message || "failed") : undefined}});
                }
            }
            if (m.tokens)
                parts.push({"id": m.id + ":usage", "messageID": m.id, "type": "step-finish", "cost": m.cost || 0,
                            "tokens": {"input": m.tokens.input || 0, "output": m.tokens.output || 0, "reasoning": m.tokens.reasoning || 0, "cache": m.tokens.cache}});
            out.push({"info": {"id": m.id, "role": "assistant", "time": time, "error": m.error && m.error.type !== "aborted" ? {"message": m.error.message} : undefined},
                      "parts": parts});
        }
    }
    return out;
}

// How the last turn ended, as the event the mapper missed; null while it runs. An "idle" entry closes each turn;
// the list of running sessions can't tell, it may be empty between two steps of a reply.
function endEvent(json, sessionId) {
    var list = _data(json);
    for (var i = 0; Array.isArray(list) && i < list.length; i++) {   // newest first
        var m = list[i] || {};
        if (m.type === "idle")
            return {"type": m.error ? "session.execution.failed" : "session.execution.succeeded", "data": {"sessionID": sessionId, "error": m.error}};
        if (m.type === "user")
            return null;
    }
    return null;
}

// What send() asks of an API flavour; the 1.x one is in OpenCodeBackend.js.
var api = {
    "version": 2,
    "url": url,
    "createSession": function(options) {
        var body = {"title": options.title || "KDE AI Chat"};
        var p = options.body || {};
        if (p.agent) body.agent = p.agent;
        if (_modelRef(p)) body.model = _modelRef(p);
        if (options.directory) body.location = {"directory": options.directory};
        return {"path": "/session", "body": body, "withDirectory": false};
    },
    "sessionId": function(json) { return String(((_data(json) || {}).id) || ""); },
    // Calls before the prompt on a session that already exists: its agent and model.
    "beforePrompt": function(options) {
        var p = options.body || {};
        var calls = [];
        if (p.agent) calls.push({"path": "/session/" + encodeURIComponent(options.sessionId) + "/agent", "body": {"agent": p.agent}});
        if (_modelRef(p)) calls.push({"path": "/session/" + encodeURIComponent(options.sessionId) + "/model", "body": {"model": _modelRef(p)}});
        return calls;
    },
    "prompt": function(options) {
        var p = options.body || {};
        var body = {"text": _promptText(p), "resume": true};
        var files = _files(p);
        if (files.length > 0) body.files = files;
        return {"path": "/session/" + encodeURIComponent(options.sessionId) + "/prompt", "body": body};
    },
    "eventsPath": "/event",
    "historyPath": function(sessionId) { return "/session/" + encodeURIComponent(sessionId) + "/message?order=desc&limit=200"; },   // the newest ones, newest first
    "history": function(json) { var d = _data(json); return Array.isArray(d) ? toHistory(d.slice().reverse()) : null; },
    "endEvent": endEvent,
    "permissionsPath": "/permission/request",
    "permissionEvents": function(json) {
        var list = _data(json);
        var events = [];
        for (var i = 0; Array.isArray(list) && i < list.length; i++) events.push({"type": "permission.asked", "data": list[i]});
        return events;
    },
    "questionsPath": "/form",
    "questionEvents": function(json) {
        var list = _data(json);
        return (Array.isArray(list) ? list : []).map(function(form) { return {"type": "form.created", "data": {"form": form}}; });
    },
    // options.formAnswer: OpenCodeV2Events.formAnswer; answers null cancels the form.
    "questionReply": function(options, requestId, answers) {
        var path = "/session/" + encodeURIComponent(options.sessionId || "") + "/form/" + encodeURIComponent(requestId);
        return answers === null ? {"method": "DELETE", "path": path, "body": null, "withDirectory": false}
            : {"method": "POST", "path": path + "/reply", "body": {"answer": options.formAnswer || {}}, "withDirectory": false};
    },
    "statusPath": "/session/active",
    "running": function(json) { return _data(json) || {}; },
    // true while the session runs (a session missing from the map is idle).
    "busy": function(json, sessionId) {
        var d = _data(json);
        return !!d && typeof d === "object" && !!d[sessionId];
    },
    "abort": function(sessionId) { return {"path": "/session/" + encodeURIComponent(sessionId) + "/interrupt", "body": null}; },
    "permissionReply": function(sessionId, requestId, reply) {
        return {"path": "/session/" + encodeURIComponent(sessionId) + "/permission/" + encodeURIComponent(requestId) + "/reply",
                "body": {"decision": reply}, "withDirectory": false};
    }
};

// GET /api/model (Model.Info: id, providerID, modelID, name, variants, enabled) as the
// {providers: [{id, name, models: {id: {variants}}}]} shape OpenCodeCatalog.parse reads.
// Replies carry no API keys, but only ids, names and variant names are kept anyway.
function catalogAsV1(json) {
    var list = _data(json);
    var order = [];
    var byProvider = {};
    for (var i = 0; Array.isArray(list) && i < list.length; i++) {
        var m = list[i] || {};
        if (m.enabled === false || !m.providerID) continue;
        var provider = String(m.providerID);
        var id = String(m.id || m.modelID || "");   // the id, not the base modelID: "gpt-x-fast" and "gpt-x" are two models
        if (id === "") continue;
        if (!byProvider[provider]) { byProvider[provider] = {"id": provider, "name": provider, "models": {}}; order.push(provider); }
        var names = Array.isArray(m.variants) ? m.variants.map(function(v) { return typeof v === "string" ? v : (v && (v.id || v.name)); })
            : (m.variants && typeof m.variants === "object" ? Object.keys(m.variants) : []);
        var variants = {};
        for (var n = 0; n < names.length; n++) { if (names[n]) variants[String(names[n])] = {}; }
        byProvider[provider].models[id] = {"id": id, "variants": variants};
    }
    return {"providers": order.map(function(k) { return byProvider[k]; })};
}

api.catalogPaths = ["/model"];
api.catalog = catalogAsV1;
api.agentsPath = "/agent";
