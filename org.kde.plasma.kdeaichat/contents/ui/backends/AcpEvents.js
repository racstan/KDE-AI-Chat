.pragma library

// ACP mode: turns the ACP bridge's events (kdeaichat/acp_agent.py: session/update payloads, permission
// requests, the prompt's end) into the widget's backend events (see DirectBackend.js and PiBackend.js for the
// shared contract), and the session browser's history replay into chat messages. Checked against the Agent
// Client Protocol schema (protocol version 1) and opencode, gemini and goose in ACP mode.
//
// Plain JavaScript (no QML imports): node tests run it.

var MAX_OUTPUT = 20000;

function _s(value) {
    return value === undefined || value === null ? "" : String(value);
}

// The text of an ACP content block, or of a tool call's content list.
function contentText(content) {
    if (!content)
        return "";
    if (Array.isArray(content))
        return content.map(contentText).filter(function(t) { return t !== ""; }).join("\n");
    if (content.type === "text")
        return _s(content.text);
    if (content.type === "content")
        return contentText(content.content);
    if (content.type === "diff")
        return "Changed " + _s(content.path);
    if (content.type === "terminal")
        return "";
    if (content.type === "resource_link")
        return _s(content.name || content.uri);
    if (content.type === "resource")
        return _s((content.resource || {}).text || (content.resource || {}).uri);
    return "";
}

// Paths a tool call changed (its diff content).
function changedPaths(content) {
    return (Array.isArray(content) ? content : []).filter(function(c) { return c && c.type === "diff" && c.path; })
        .map(function(c) { return _s(c.path); });
}

// A permission request as the widget's permission_request event: the card's Allow / Always allow / Reject
// map to the agent's options (optionFor below), kept in metadata.
function permissionEvent(event) {
    var call = event.toolCall || {};
    var options = (event.options || []).filter(function(o) { return o && o.optionId; }).map(function(o) {
        return {"optionId": _s(o.optionId), "name": _s(o.name), "kind": _s(o.kind)};
    });
    var raw = call.rawInput && typeof call.rawInput === "object" ? call.rawInput : {};
    var detail = _s(raw.command || raw.path || raw.filePath || raw.file_path || raw.url || "");
    var hasAlways = options.some(function(o) { return o.kind === "allow_always"; });
    return {"type": "permission_request", "id": _s(event.requestId), "permission": _s(call.title || call.kind || "Use a tool"),
            "patterns": detail ? [detail] : [], "metadata": {"options": options}, "askEveryTime": !hasAlways};
}

// The agent's option for an answer on the card; "" means cancelled (no option fits).
function optionFor(options, approved, always) {
    var wanted = approved ? (always ? ["allow_always", "allow_once"] : ["allow_once", "allow_always"]) : ["reject_once", "reject_always"];
    for (var w = 0; w < wanted.length; w++)
        for (var i = 0; i < (options || []).length; i++)
            if (options[i].kind === wanted[w])
                return options[i].optionId;
    return "";
}

// Turns bridge events into backend events. Replayed updates (a session being loaded) are skipped.
function createEventMapper(emit, agentName) {
    var name = agentName || "The agent";
    var lastKind = "";      // "text" | "thinking" | "" of the last streamed chunk
    var wroteText = false;
    var tools = {};         // toolCallId -> true while running
    var finished = false;
    var errored = false;

    function finish(reason) {
        if (finished)
            return;
        finished = true;
        for (var id in tools)
            if (tools[id]) emit({"type": "tool_end", "callId": id, "title": "", "output": "", "isError": reason !== "complete"});
        tools = {};
        emit({"type": "done", "reason": reason});
    }

    function fail(message) {
        if (errored)
            return;
        errored = true;
        emit({"type": "error", "message": message, "status": 0});
    }

    function tool(update, first) {
        var id = _s(update.toolCallId);
        if (!id)
            return;
        var input = update.rawInput && typeof update.rawInput === "object" ? update.rawInput : null;
        if (first || update.title || input) {
            var event = {"type": "tool_start", "callId": id, "name": _s(update.title || update.kind || "tool"), "input": input || {}};
            if (first || !tools[id])
                emit(event);
            else if (update.title)
                emit({"type": "tool_update", "callId": id, "title": _s(update.title)});
            tools[id] = true;
        }
        var status = _s(update.status);
        if (status === "completed" || status === "failed") {
            var output = contentText(update.content);
            if (!output && update.rawOutput !== undefined)
                output = typeof update.rawOutput === "string" ? update.rawOutput : JSON.stringify(update.rawOutput);
            emit({"type": "tool_end", "callId": id, "title": "", "output": output.substring(0, MAX_OUTPUT), "isError": status === "failed"});
            tools[id] = false;
            changedPaths(update.content).forEach(function(path) { emit({"type": "file_changed", "path": path}); });
        }
    }

    function update(u) {
        var kind = _s(u.sessionUpdate);
        if (kind === "agent_message_chunk" || kind === "agent_thought_chunk") {
            var text = contentText(u.content);
            if (!text)
                return;
            var isText = kind === "agent_message_chunk";
            if (isText && wroteText && lastKind !== "text")
                emit({"type": "text_delta", "delta": "\n\n"});
            lastKind = isText ? "text" : "thinking";
            if (isText)
                wroteText = true;
            emit({"type": isText ? "text_delta" : "reasoning_delta", "delta": text});
        } else if (kind === "tool_call") {
            lastKind = "";
            tool(u, true);
        } else if (kind === "tool_call_update") {
            lastKind = "";
            tool(u, false);
        } else if (kind === "plan") {
            var entries = (u.entries || []).map(function(e) {
                return (e.status === "completed" ? "✓ " : e.status === "in_progress" ? "… " : "· ") + _s(e.content);
            });
            if (entries.length)
                emit({"type": "notice", "message": "Plan:\n" + entries.join("\n"), "level": "info"});
        } else if (kind === "usage_update" && u.used !== undefined) {
            emit({"type": "context", "used": Number(u.used) || 0, "limit": Number(u.size) || 0});
        }
        // user_message_chunk (our own prompt), available_commands_update, current_mode_update,
        // config_option_update, session_info_update and anything newer: nothing to show.
    }

    return {
        "isFinished": function() { return finished; },
        "markAborted": function() { finish("aborted"); },
        "handle": function(event) {
            if (finished || !event)
                return;
            var type = _s(event.type);
            if (type === "update" && event.update && event.replay !== true) {
                update(event.update);
            } else if (type === "permission") {
                emit(permissionEvent(event));
            } else if (type === "session") {
                emit({"type": "acp_session", "sessionId": _s(event.sessionId)});
            } else if (type === "session_lost") {
                emit({"type": "notice", "level": "warning",
                      "message": name + " no longer has this chat's earlier session, so it started a new one: it doesn't remember what was said before."});
            } else if (type === "prompt_done") {
                var reason = _s(event.stopReason);
                var used = event.usage || {};
                if (used.inputTokens || used.outputTokens) {
                    var usage = {"type": "usage", "input": Number(used.inputTokens) || 0, "output": Number(used.outputTokens) || 0};
                    if (used.cachedReadTokens !== undefined)
                        usage.cacheRead = Number(used.cachedReadTokens) || 0;
                    emit(usage);
                }
                if (reason === "refusal")
                    fail(name + " refused to answer.");
                else if (reason === "max_tokens" || reason === "max_turn_requests")
                    emit({"type": "notice", "level": "warning", "message": name + " stopped early: it reached its limit (" + reason + ")."});
                finish(reason === "cancelled" ? "aborted" : reason === "refusal" ? "error" : "complete");
            } else if (type === "prompt_error") {
                fail(name + ": " + _s(event.message || "the request failed."));
                finish("error");
            } else if (type === "bridge_exit") {
                var detail = _s(event.stderr).trim().split("\n").slice(-5).join("\n");
                fail(name + " stopped unexpectedly (exit code " + event.code + ")." + (detail ? "\n\n```\n" + detail + "\n```" : ""));
                finish("error");
            }
        }
    };
}

// A session's replayed history (the session browser's /sessions/open) as chat messages: [{role, content}],
// consecutive chunks of one side joined; tool calls and thoughts are left out.
function historyMessages(updates) {
    var out = [];
    (updates || []).forEach(function(u) {
        var kind = u && u.sessionUpdate;
        var role = kind === "user_message_chunk" ? "user" : kind === "agent_message_chunk" ? "assistant" : "";
        var text = role ? contentText(u.content) : "";
        if (!text)
            return;
        var last = out[out.length - 1];
        if (last && last.role === role)
            last.content += text;
        else
            out.push({"role": role, "content": text});
    });
    return out;
}
