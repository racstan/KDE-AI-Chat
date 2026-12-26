// Direct mode: what happens when the model asks for tools (ask_user, suggest_replies, show_cards and the bridge tools of
// chat/ToolBridge.qml, each after the user allows it on a permission card). Shows each call as a
// tool card on the reply, runs it (ask_user shows a question card and waits for
// the answer), keeps the calls with the reply so the chat can be sent again, and
// asks chat/DirectRequest.qml for the next round with the results.
// `chat` is the widget root (main.qml).
import QtQuick
import "../backends/AgentEvents.js" as AgentEvents
import "../backends/DirectTools.js" as DirectTools
import "../backends/ClickableAnswers.js" as ClickableAnswers
import "ToolRules.js" as ToolRules

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified
QtObject {
    id: rounds

    property var chat: null
    property var request: null   // chat/DirectRequest.qml: sendRound(ctx), finishRequest(ctx)

    property var bridge: null    // chat/ToolBridge.qml: tools, call(name, args, callback)
    property var skills: null    // chat/SkillLibrary.qml: load_skill
    // run_subagent (chat/SubAgents.qml), and the cards of the sub-agents still working.
    readonly property var subAgents: SubAgents {
        chat: rounds.chat
        request: rounds.request
        toolRounds: rounds
        bridge: rounds.bridge
        spendingRef: rounds.request ? rounds.request.spendingRef : null
    }
    property var _subCards: []

    // What the model is waiting on: a question {kind: "question", questionId, bubbleId, callId, done(output)}
    // or a permission {kind: "permission", permissionId, bubbleId, callId, call, done(output, isError)}.
    property var pending: null

    function hasPendingQuestion() {
        return rounds.pending !== null;
    }

    function _indexOfId(id) {
        for (var i = chat.messages.length - 1; i >= 0; i--)
            if (chat.messages[i].id === id)
                return i;
        return -1;
    }

    // Puts a call's outcome on its tool card (the reply is found by id: a question may have split the reply).
    function _setResult(bubbleId, callId, output, isError) {
        chat.updateMessageAt(rounds._indexOfId(bubbleId), function(msg) {
            AgentEvents.applyToReply(msg, {"type": "tool_end", "callId": callId, "output": output, "isError": isError});
        });
    }

    // A round of tool calls from the model: ctx is the request (DirectRequest.sendRound), ev the "tool_calls" event.
    function run(ctx, ev) {
        ctx.round++;
        if (ctx.round > (ctx.maxRounds || DirectTools.MAX_ROUNDS)) {
            chat.applyBackendEvent({"type": "text_delta", "delta": (chat.currentStreamText !== "" ? "\n\n" : "") + i18n("Stopped: the AI asked for too many tools in a row.")}, ctx.model);
            request.finishRequest(ctx);
            return;
        }
        chat.streamBuffer.flush();
        var calls = ev.calls;
        for (var i = 0; i < calls.length; i++)
            chat.applyBackendEvent({"type": "tool_start", "callId": calls[i].id, "name": calls[i].name, "input": calls[i].args}, ctx.model);
        var bubbleId = chat.currentStreamKey;
        var roundText = ctx.roundText;
        chat.updateMessageAt(rounds._indexOfId(bubbleId), function(msg) {
            msg.toolRounds = (msg.toolRounds || []).concat([{"text": roundText, "calls": calls}]);
        });
        chat.saveCurrentSessionState(true);
        // Sub-agents start together; the other calls run one after another. The results keep the calls' order.
        var results = new Array(calls.length);
        var left = calls.length;
        function settle(n, output, isError) {
            if (!chat.requestIsCurrent(ctx.sessionId, ctx.generation))
                return;
            results[n] = {"id": calls[n].id, "output": output, "isError": isError};
            rounds._setResult(bubbleId, calls[n].id, output, isError);
            if (--left === 0)
                rounds._continue(ctx, calls, ev.thinking || [], results, roundText);
        }
        var others = [];
        calls.forEach(function(call, n) {
            if (call.name === DirectTools.RUN_SUBAGENT && rounds.subAgents.featureOn())
                rounds._runSubAgent(ctx, call, bubbleId, function(output, isError) { settle(n, output, isError); });
            else
                others.push(n);
        });
        function next(at) {
            if (at >= others.length)
                return;
            rounds._execute(ctx, calls[others[at]], bubbleId, function(output, isError) {
                if (!chat.requestIsCurrent(ctx.sessionId, ctx.generation))
                    return;
                settle(others[at], output, isError);
                next(at + 1);
            });
        }
        next(0);
    }

    function _runSubAgent(ctx, call, bubbleId, done) {
        var card = {"bubbleId": bubbleId, "callId": call.id};
        rounds._subCards = rounds._subCards.concat([card]);
        rounds.subAgents.run(ctx, call, function(title) { rounds._setTitle(bubbleId, call.id, title); }, function(output, isError) {
            rounds._subCards = rounds._subCards.filter(function(other) { return other !== card; });
            done(output, isError);
        });
    }

    function _setTitle(bubbleId, callId, title) {
        chat.updateMessageAt(rounds._indexOfId(bubbleId), function(msg) {
            AgentEvents.applyToReply(msg, {"type": "tool_update", "callId": callId, "title": title});
        });
    }

    // The results are in: the next round of the request carries the calls and their results.
    function _continue(ctx, calls, thinking, results, roundText) {
        if (!chat.requestIsCurrent(ctx.sessionId, ctx.generation))
            return;
        ctx.messages = ctx.messages.concat([DirectTools.assistantMessage(ctx.apiType, roundText, calls, thinking)],
                                           DirectTools.resultMessages(ctx.apiType, results));
        ctx.plain = null;
        chat.streamBuffer.flush();
        ctx.sepPending = chat.currentStreamText !== "";
        chat.saveCurrentSessionState(true);
        request.sendRound(ctx);
    }

    function _execute(ctx, call, bubbleId, done) {
        if (ClickableAnswers.isClickableTool(call.name) && chat.plasmoid.configuration.clickableAnswersEnabled !== false) {
            rounds._showAnswers(call, bubbleId, done);
            return;
        }
        if (call.name === DirectTools.LOAD_SKILL && rounds.skills && rounds.skills.enabledFor(ctx.sessionId).length > 0) {
            rounds._loadSkill(ctx, call, bubbleId, done);
            return;
        }
        if (call.name !== DirectTools.ASK_USER) {
            if (rounds._isBridgeTool(ctx, call.name))
                rounds._useBridgeTool(ctx, call, bubbleId, done);
            else
                done("Unknown tool: " + call.name + ". Available: " + rounds._availableTools().join(", ") + ".", true);
            return;
        }
        var q = DirectTools.askUserQuestion(call.args);
        if (q.question === "") {
            done("The question was empty. Call ask_user again with a question.", true);
            return;
        }
        // The question is its own card below the reply; what the model writes after the answer starts a new reply.
        chat.resetProviderStreamingState();
        var questionId = "ask-" + Date.now() + "-" + call.id;
        rounds.pending = {"kind": "question", "questionId": questionId, "bubbleId": bubbleId, "callId": call.id, "model": ctx.model, "done": done};
        chat.applyBackendEvent({"type": "question_request", "id": questionId, "questions": [{
            "header": "", "question": q.question, "multiple": false, "custom": q.allowTyped,
            "options": q.options.map(function(label) { return {"label": label, "description": ""}; })}]},
            ctx.model, {"harness": "direct", "name": ctx.model});
        // DEV_AUTO_ANSWER (scripts/dev-run.sh replaces this line in its staged copy only)
    }

    // suggest_replies and show_cards do not wait: what is shown is kept on the reply (choices / cards),
    // and the model gets its result at once.
    function _showAnswers(call, bubbleId, done) {
        var result = ClickableAnswers.resultFor(call.name, call.args);
        if (result.ok) {
            chat.updateMessageAt(rounds._indexOfId(bubbleId), function(msg) {
                if (result.choices)
                    msg.choices = result.choices;
                else
                    msg.cards = (msg.cards || []).concat(result.cards).slice(0, ClickableAnswers.MAX_CARDS);
            });
        }
        done(result.output, result.isError);
    }

    // load_skill reads a SKILL.md the user switched on, so it needs no permission card. The card says which skill.
    function _loadSkill(ctx, call, bubbleId, done) {
        rounds.skills.load(ctx.sessionId, call.args, function(output, isError, title) {
            if (title)
                rounds._setTitle(bubbleId, call.id, title);
            done(output, isError);
        });
    }

    // An answer from the question card or the notification: one string, or one array of labels per question.
    function respondToQuestion(questionId, answerValue, isReject) {
        var p = rounds.pending;
        if (!p || p.kind !== "question" || p.questionId !== questionId) {
            // Left over from an earlier run (the widget was restarted): nothing is waiting for it.
            rounds._finishQuestion(questionId, "dismissed", "");
            return;
        }
        var text = isReject ? "" : rounds._answerText(answerValue);
        if (!isReject && text === "")
            return;
        rounds.pending = null;
        rounds._finishQuestion(questionId, isReject ? "dismissed" : "answered", text);
        p.done(isReject ? i18n("The user closed the question without answering.") : text, false);
    }

    // The request is stopped or the user wrote something else: the question or permission is not answered.
    function cancelPending() {
        rounds.subAgents.stopAll();
        var cards = rounds._subCards;
        rounds._subCards = [];
        cards.forEach(function(card) { rounds._setResult(card.bubbleId, card.callId, i18n("Stopped."), true); });
        if (cards.length > 0)
            chat.saveCurrentSessionState(true);
        var p = rounds.pending;
        if (!p)
            return;
        rounds.pending = null;
        if (p.kind === "permission")
            rounds._finishPermission(p.permissionId, "denied");
        else
            rounds._finishQuestion(p.questionId, "dismissed", "");
        rounds._setResult(p.bubbleId, p.callId, "The user did not answer.", false);
    }

    // --- Tools of the tool bridge (MCP servers, web_search, fetch_url) -----------

    function _isBridgeTool(ctx, name) {
        var list = rounds.bridge ? rounds.bridge.toolsFor(ctx.sessionId) : [];
        for (var i = 0; i < list.length; i++)
            if (list[i].name === name)
                return true;
        return false;
    }

    // Names for the "Unknown tool" error.
    function _availableTools() {
        var names = chat.plasmoid.configuration.allowAskUser !== false ? [DirectTools.ASK_USER] : [];
        if (chat.plasmoid.configuration.clickableAnswersEnabled !== false)
            names.push(ClickableAnswers.SUGGEST_REPLIES, ClickableAnswers.SHOW_CARDS);
        if (rounds.skills && rounds.skills.featureOn())
            names.push(DirectTools.LOAD_SKILL);
        if (rounds.subAgents.featureOn())
            names.push(DirectTools.RUN_SUBAGENT);
        var list = rounds.bridge ? rounds.bridge.tools : [];
        for (var i = 0; i < list.length && names.length < 30; i++)
            names.push(list[i].name);
        return names;
    }

    // Settings › Tools › Tool permissions (chat/ToolRules.js).
    function _rules() {
        var cfg = chat.plasmoid.configuration;
        return ToolRules.parse(cfg.toolsAlwaysAllowed, cfg.toolRulesJson);
    }

    function _projectOf(sessionId) {
        var p = chat.projects ? chat.projects.ofChat(sessionId) : null;
        return p ? String(p.id || "") : "";
    }

    // "Always allow" on a card: for the chat's project when it has one, else for all chats.
    function _allowAlways(sessionId, name) {
        var saved = ToolRules.serialize(ToolRules.set(rounds._rules(), rounds._projectOf(sessionId), name, "allow"));
        chat.plasmoid.configuration.toolsAlwaysAllowed = saved.allowedJson;
        chat.plasmoid.configuration.toolRulesJson = saved.rulesJson;
    }

    // An agent tool (workspace_tools.py) runs in the chat's workspace folder; others go to the servers.
    function _runTool(sessionId, call, done) {
        var agent = rounds.bridge.kindOf(call.name) !== "";
        rounds.bridge.call(call.name, call.args, done, agent ? rounds.bridge.workspaceFor(sessionId) : undefined);
    }

    // Whether a call of this tool "run"s without asking, is turned off ("deny") or has to "ask" first. Also what a
    // sub-agent may use (chat/SubAgents.qml).
    function gate(sessionId, name) {
        var kind = rounds.bridge.kindOf(name);
        var verdict = ToolRules.decide(rounds._rules(), rounds._projectOf(sessionId), name, kind === "write" || kind === "run");
        if (verdict === "deny")
            return "deny";
        return verdict === "allow" || kind === "read" ? "run" : "ask";
    }

    // A tool the user allowed always runs at once; any other shows a permission card and waits. Agent tools
    // that read run at once; those that change files or run commands ask every time.
    function _useBridgeTool(ctx, call, bubbleId, done) {
        var kind = rounds.bridge.kindOf(call.name);
        var askEveryTime = kind === "write" || kind === "run";
        var verdict = rounds.gate(ctx.sessionId, call.name);
        if (verdict === "deny") {
            done("This tool is turned off in Settings › Tools › Tool permissions. Continue without it.", true);
            return;
        }
        if (verdict === "run") {
            rounds._runTool(ctx.sessionId, call, done);
            return;
        }
        // The card is its own message below the reply, like a question.
        chat.resetProviderStreamingState();
        var described = DirectTools.describeCall(call.name, call.args);
        var permissionId = "direct-" + Date.now() + "-" + call.id;
        rounds.pending = {"kind": "permission", "permissionId": permissionId, "bubbleId": bubbleId, "callId": call.id, "call": call, "done": done,
                          "sessionId": ctx.sessionId, "askEveryTime": askEveryTime};
        // A short call is one line, so the notification can show it whole and offer Allow / Deny.
        chat.applyBackendEvent({"type": "permission_request", "id": permissionId, "permission": described.tool, "patterns": [described.short || described.arguments],
                                "askEveryTime": askEveryTime},
                               ctx.model, {"harness": "direct", "name": ctx.model});
        // DEV_AUTO_ALLOW (scripts/dev-run.sh replaces this line in its staged copy only)
    }

    // An answer from the permission card or the notification. always: allow this tool from now on.
    function respondToPermission(permissionId, approved, always) {
        var p = rounds.pending;
        if (!p || p.kind !== "permission" || p.permissionId !== permissionId) {
            // Left over from an earlier run (the widget was restarted): nothing is waiting for it.
            // A card that already has its answer keeps it.
            var at = chat.findRequestMessage("permission_request", "permissionId", permissionId);
            if (at >= 0 && chat.messages[at].status === "pending")
                rounds._finishPermission(permissionId, "denied");
            return;
        }
        rounds.pending = null;
        rounds._finishPermission(permissionId, approved ? "allowed" : "denied");
        if (!approved) {
            p.done("The user rejected this tool call.", true);
            return;
        }
        if (always === true && !p.askEveryTime)
            rounds._allowAlways(p.sessionId, p.call.name);
        rounds._runTool(p.sessionId, p.call, p.done);
    }

    function _finishPermission(permissionId, status) {
        chat.updateMessageAt(chat.findRequestMessage("permission_request", "permissionId", permissionId), function(msg) {
            msg.status = status;
        });
        chat.saveCurrentSessionState(true);
    }

    function _finishQuestion(questionId, status, text) {
        chat.updateMessageAt(chat.findRequestMessage("question_request", "questionId", questionId), function(msg) {
            msg.status = status;
            if (status === "answered")
                msg.submittedAnswer = text;
        });
        chat.applyBackendEvent({"type": "question_resolved", "id": questionId, "status": status}, "");
        chat.saveCurrentSessionState(true);
    }

    function _answerText(value) {
        var parts = [];
        (Array.isArray(value) ? value : [value]).forEach(function(item) {
            (Array.isArray(item) ? item : [item]).forEach(function(label) {
                if (String(label || "").trim() !== "") parts.push(String(label).trim());
            });
        });
        return parts.join(", ");
    }
}
