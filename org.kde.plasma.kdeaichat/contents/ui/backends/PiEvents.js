.pragma library

// Turns the events of `pi --mode rpc` into backend events (see DirectBackend.js
// and OpenCodeBackend.js for the shared contract). They come from the Pi bridge
// (kdeaichat/pi_bridge_server.py) through BridgeBackend.js.
// Checked against Pi 0.84 RPC mode (docs/rpc.md in the Pi package).
//
// Pi has no permission system of its own: extensions ask through dialogs.
// A `confirm` dialog becomes a permission_request; `select`, `input` and
// `editor` dialogs become a question_request with one question. Answers go
// back with BridgeBackend.answer(). `notify` dialogs and retries become
//   {type: "notice", message, level}
//
// Self-contained (no QML globals, no .import), so tests run it in node.

var FILE_TOOLS = {"write": true, "edit": true};

function _text(content) {
    var out = [];
    for (var i = 0; i < (content || []).length; i++)
        if (content[i] && content[i].type === "text") out.push(String(content[i].text || ""));
    return out.join("\n");
}

// Turns Pi RPC events (one parsed JSON object each) into backend events.
function createEventMapper(emit) {
    var blocks = {};        // contentIndex -> {kind, emitted} for the current assistant message
    var wroteText = false;  // text was already emitted in an earlier message of this run
    var tools = {};         // toolCallId -> args
    var errored = false;
    var aborted = false;
    var finished = false;

    function delta(index, kind, text, isFull) {
        var block = blocks[index] || (blocks[index] = {"kind": kind, "text": ""});
        if (isFull) {
            // *_end carries the whole block; send only what the deltas missed.
            if (text.indexOf(block.text) !== 0 || text.length <= block.text.length) return;
            text = text.substring(block.text.length);
        }
        if (!text) return;
        if (kind === "text" && block.text === "" && wroteText)
            emit({"type": "text_delta", "delta": "\n\n"});
        block.text += text;
        if (kind === "text") wroteText = true;
        emit({"type": kind === "thinking" ? "reasoning_delta" : "text_delta", "delta": text});
    }

    function finish(reason) {
        if (finished) return;
        finished = true;
        emit({"type": "done", "reason": reason});
    }

    function fail(message) {
        if (errored) return;
        errored = true;
        emit({"type": "error", "message": message, "status": 0});
    }

    function dialog(event) {
        var method = event.method;
        var id = String(event.id || "");
        if (method === "confirm") {
            emit({"type": "permission_request", "id": id, "permission": String(event.title || "Allow?"),
                  "patterns": event.message ? [String(event.message)] : [], "metadata": {}});
        } else if (method === "select" || method === "input" || method === "editor") {
            var options = method === "select" ? (event.options || []).map(function(o) { return {"label": String(o), "description": ""}; }) : [];
            emit({"type": "question_request", "id": id, "questions": [{"header": "", "question": String(event.title || ""),
                  "options": options, "custom": method !== "select", "multiple": false}]});
        } else if (method === "notify") {
            emit({"type": "notice", "message": String(event.message || ""), "level": String(event.notifyType || "info")});
        }
    }

    return {
        "isFinished": function() { return finished; },
        "markAborted": function() { finish("aborted"); },
        "handle": function(event) {
            if (finished || !event) return;
            var type = event.type || "";
            if (type === "response") {
                if (event.command === "prompt" && event.success === false) {
                    fail("Pi refused the message: " + String(event.error || "unknown error"));
                    finish("error");
                }
            } else if (type === "message_start") {
                if ((event.message || {}).role === "assistant") blocks = {};
            } else if (type === "message_update") {
                var e = event.assistantMessageEvent || {};
                if (e.type === "text_delta" || e.type === "thinking_delta")
                    delta(e.contentIndex, e.type === "text_delta" ? "text" : "thinking", String(e.delta || ""), false);
                else if (e.type === "text_end" || e.type === "thinking_end")
                    delta(e.contentIndex, e.type === "text_end" ? "text" : "thinking", String(e.content || ""), true);
            } else if (type === "message_end") {
                var message = event.message || {};
                if (message.role !== "assistant") return;
                var usage = message.usage || {};
                if (usage.input || usage.output) {
                    // The cost only when Pi gives one (a missing cost is unknown, not 0); cache reads when counted.
                    var usageEvent = {"type": "usage", "input": usage.input || 0, "output": usage.output || 0};
                    if (usage.cost && typeof usage.cost.total === "number") usageEvent.cost = usage.cost.total;
                    if (typeof usage.cacheRead === "number") usageEvent.cacheRead = usage.cacheRead;
                    usageEvent.contextUsed = (usage.input || 0) + (usage.output || 0) + (usage.cacheRead || 0) + (usage.cacheWrite || 0);
                    emit(usageEvent);
                }
                if (message.stopReason === "error")
                    fail("Pi: " + String(message.errorMessage || "the request failed."));
                else if (message.stopReason === "aborted")
                    aborted = true;
            } else if (type === "tool_execution_start") {
                tools[event.toolCallId] = event.args || {};
                emit({"type": "tool_start", "callId": String(event.toolCallId || ""), "name": String(event.toolName || "tool"), "input": event.args || {}});
            } else if (type === "tool_execution_end") {
                emit({"type": "tool_end", "callId": String(event.toolCallId || ""), "title": "",
                      "output": _text((event.result || {}).content).substring(0, 20000), "isError": event.isError === true});
                var args = tools[event.toolCallId] || {};
                if (!event.isError && FILE_TOOLS[event.toolName] && args.path)
                    emit({"type": "file_changed", "path": String(args.path)});
            } else if (type === "extension_ui_request") {
                dialog(event);
            } else if (type === "auto_retry_start") {
                emit({"type": "notice", "message": "Pi is retrying (attempt " + event.attempt + " of " + event.maxAttempts + "): "
                      + String(event.errorMessage || "").substring(0, 200), "level": "warning"});
            } else if (type === "extension_error") {
                emit({"type": "notice", "message": "A Pi extension failed: " + String(event.error || ""), "level": "warning"});
            } else if (type === "agent_settled") {
                finish(errored ? "error" : aborted ? "aborted" : "complete");
            } else if (type === "bridge_exit") {
                var detail = String(event.stderr || "").trim().split("\n").slice(-5).join("\n");
                fail("Pi stopped unexpectedly (exit code " + event.code + ")." + (detail ? "\n\n```\n" + detail + "\n```" : ""));
                finish("error");
            }
        }
    };
}
