.pragma library

// Maps AG-UI events (docs/plan/10-ag-ui.md, section 4) onto the backend events Pi and OpenCode emit
// (see DirectBackend.js and OpenCodeBackend.js for the shared contract). AgUiBackend.js runs it; it
// is passed in there (no .import), as the other backends do. Plain JavaScript: tests run it in node.

var MAX_OUTPUT = 20000;

function _str(value) {
    return value === undefined || value === null ? "" : String(value);
}

function _outputOf(content) {
    var text = typeof content === "string" ? content : JSON.stringify(content === undefined ? "" : content);
    return text.substring(0, MAX_OUTPUT);
}

function _hasError(content) {
    var value = content;
    if (typeof value === "string") {
        if (value.charAt(0) !== "{")
            return false;
        try { value = JSON.parse(value); } catch (e) { return false; }
    }
    return !!value && typeof value === "object" && !Array.isArray(value) && value.error !== undefined && value.error !== null && value.error !== false;
}

function _parseArgs(text) {
    if (text === "")
        return {};
    try {
        var value = JSON.parse(text);
        return value && typeof value === "object" && !Array.isArray(value) ? value : {"arguments": text};
    } catch (e) {
        return {"arguments": text};
    }
}

// Turns AG-UI events (one parsed JSON object each) into backend events. options: {name: the agent's name}.
function createEventMapper(emit, options) {
    var name = _str((options || {}).name) || "AG-UI agent";
    var tools = {};          // toolCallId -> {name, args, input, state: "open"|"called"|"done"}
    var lastTool = "";       // for chunks without an id
    var roles = {};          // messageId -> role
    var lastText = "";       // messageId of the text being written
    var wroteText = false;
    var snapshotText = "";   // MESSAGES_SNAPSHOT fallback
    var open = [];           // interrupts waiting for the user
    var finished = false;
    var errored = false;
    var seq = 0;

    function finish(reason) {
        if (finished) return;
        finished = true;
        emit({"type": "done", "reason": reason});
    }
    function fail(message) {
        if (errored) return;
        errored = true;
        emit({"type": "error", "message": message, "status": 0});
        finish("error");
    }
    function text(messageId, delta) {
        if (!delta) return;
        if (wroteText && messageId !== lastText)
            emit({"type": "text_delta", "delta": "\n\n"});
        lastText = messageId;
        wroteText = true;
        emit({"type": "text_delta", "delta": delta});
    }
    function toolStart(id, toolName) {
        if (tools[id]) return tools[id];
        tools[id] = {"name": toolName || "tool", "args": "", "input": {}, "state": "open"};
        lastTool = id;
        emit({"type": "tool_start", "callId": id, "name": tools[id].name, "input": {}});
        return tools[id];
    }
    function toolEnd(id) {
        var tool = tools[id];
        if (!tool || tool.state !== "open") return;
        tool.state = "called";
        tool.input = _parseArgs(tool.args);
        emit({"type": "tool_start", "callId": id, "name": tool.name, "input": tool.input});
    }
    function toolResult(id, content) {
        if (tools[id]) tools[id].state = "done";
        emit({"type": "tool_end", "callId": id, "title": "", "output": _outputOf(content), "isError": _hasError(content)});
    }

    function question(id, message, options2, source, extra) {
        emit({"type": "question_request", "id": id, "questions": [{"header": "", "question": message, "multiple": false,
              "options": (options2 || []).map(function(o) { return {"label": _str(o), "description": ""}; }),
              "custom": !options2 || options2.length === 0}]});
        open.push(Object.assign({"id": id, "kind": "question", "source": source, "expiresAt": ""}, extra || {}));
    }
    function permission(id, title, patterns, source, extra) {
        emit({"type": "permission_request", "id": id, "permission": title, "patterns": patterns, "metadata": {}});
        open.push(Object.assign({"id": id, "kind": "permission", "source": source, "expiresAt": ""}, extra || {}));
    }

    function interrupt(it) {
        it = it || {};
        var id = _str(it.id) || "interrupt-" + (++seq);
        var reason = _str(it.reason);
        var message = _str(it.message);
        var schema = it.responseSchema && typeof it.responseSchema === "object" ? it.responseSchema : null;
        var extra = {"expiresAt": _str(it.expiresAt)};
        if (reason === "confirmation" || reason === "tool_call") {
            var tool = tools[_str(it.toolCallId)];
            var patterns = [];
            if (message) patterns.push(message);
            if (tool && tool.args) patterns.push(tool.args.substring(0, 2000));
            permission(id, tool ? tool.name : "Allow?", patterns, "standard", extra);
        } else {
            var choices = schema && Array.isArray(schema["enum"]) ? schema["enum"] : [];
            extra.plain = !!schema && (schema.type === "string" || choices.length > 0);
            question(id, message || reason || "The agent needs an answer.", choices, "standard", extra);
        }
    }

    function langgraph(value) {
        var id = "langgraph-" + (++seq);
        var extra = {"expiresAt": ""};
        if (typeof value === "string") {
            question(id, value, [], "langgraph", extra);
        } else if (value && typeof value === "object" && (value.message || value.question) && Array.isArray(value.options)) {
            question(id, _str(value.question || value.message), value.options.map(function(o) { return _str(o && o.label !== undefined ? o.label : o); }), "langgraph", extra);
        } else {
            permission(id, "Allow?", [JSON.stringify(value === undefined ? null : value).substring(0, 2000)], "langgraph", extra);
        }
    }

    function runFinished(event) {
        var outcome = event.outcome || {};
        if (outcome.type === "interrupt" && Array.isArray(outcome.interrupts)) {
            for (var i = 0; i < outcome.interrupts.length; i++) interrupt(outcome.interrupts[i]);
        }
        if (open.length > 0)
            return;   // the reply stays open until the user answers
        for (var id in tools)
            if (tools[id].state !== "done") toolResult(id, "");
        if (!wroteText && snapshotText) text("snapshot", snapshotText);
        finish("complete");
    }

    return {
        "isFinished": function() { return finished; },
        "markAborted": function() { finish("aborted"); },
        "fail": fail,
        "openInterrupts": function() { return open.slice(); },
        "clearInterrupts": function() { open = []; },
        "handle": function(event) {
            if (finished || !event) return;
            var type = _str(event.type);
            if (type === "TEXT_MESSAGE_START") {
                roles[_str(event.messageId)] = _str(event.role) || "assistant";
            } else if (type === "TEXT_MESSAGE_CONTENT" || type === "TEXT_MESSAGE_CHUNK") {
                var mid = _str(event.messageId) || lastText || "message";
                var role = _str(event.role) || roles[mid] || "assistant";
                if (event.messageId && event.role) roles[mid] = role;
                if (role === "assistant") text(mid, _str(event.delta));
            } else if (type === "REASONING_MESSAGE_CONTENT" || type === "REASONING_MESSAGE_CHUNK" || type === "THINKING_TEXT_MESSAGE_CONTENT") {
                if (event.delta) emit({"type": "reasoning_delta", "delta": _str(event.delta)});
            } else if (type === "TOOL_CALL_START") {
                toolStart(_str(event.toolCallId), _str(event.toolCallName));
            } else if (type === "TOOL_CALL_ARGS" || type === "TOOL_CALL_CHUNK") {
                var cid = _str(event.toolCallId) || lastTool;
                var tool = cid ? (tools[cid] || (type === "TOOL_CALL_CHUNK" ? toolStart(cid, _str(event.toolCallName)) : null)) : null;
                if (!tool && type === "TOOL_CALL_CHUNK" && event.toolCallName) {
                    cid = "call-" + (++seq);
                    tool = toolStart(cid, _str(event.toolCallName));
                }
                if (tool && tool.state === "open") tool.args += _str(event.delta);
            } else if (type === "TOOL_CALL_END") {
                toolEnd(_str(event.toolCallId));
            } else if (type === "TOOL_CALL_RESULT") {
                toolEnd(_str(event.toolCallId));
                toolResult(_str(event.toolCallId), event.content);
            } else if (type === "MESSAGES_SNAPSHOT") {
                var list = Array.isArray(event.messages) ? event.messages : [];
                for (var i = list.length - 1; i >= 0; i--) {
                    if (list[i] && list[i].role === "assistant" && typeof list[i].content === "string" && list[i].content) {
                        snapshotText = list[i].content;
                        break;
                    }
                }
            } else if (type === "CUSTOM") {
                if (event.name === "on_interrupt") langgraph(event.value);
            } else if (type === "RUN_FINISHED") {
                for (var t in tools) toolEnd(t);
                runFinished(event);
            } else if (type === "RUN_ERROR") {
                fail(name + ": " + (_str(event.message) || "the run failed."));
            }
        }
    };
}

