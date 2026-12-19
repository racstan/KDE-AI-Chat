// AG-UI mode: sends a chat's messages to an AG-UI agent straight from here
// (backends/AgUiBackend.js, no helper process) and answers its approvals and
// questions. `chat` is the widget root (main.qml). Needs Settings › Features ›
// AG-UI agents; while that is off nothing is sent at all.
import QtQuick
import "../backends/AgUiBackend.js" as AgUiBackend
import "../backends/AgUiEvents.js" as AgUiEvents
import "../backends/DirectBackend.js" as DirectBackend
import "EffectiveConfig.js" as EffectiveConfig
import "Personality.js" as Personality
// i18n() comes from Plasma (KLocalizedContext), which qmllint cannot see.
// qmllint disable unqualified

QtObject {
    id: mode

    property var chat: null
    // {abort(), answer(interruptId, response)} of the run in progress (or waiting for answers).
    property var run: null
    readonly property var timers: WatchdogTimers {}
    readonly property var config: chat && chat.plasmoid ? chat.plasmoid.configuration : null
    readonly property bool enabled: !!config && config.agUiEnabled === true
    readonly property string agentName: EffectiveConfig.agUiName(config)

    function address() {
        var url = config ? String(config.agUiUrl || "").trim() : "";
        return /^https?:\/\/[^\s\/?#]+/i.test(url) ? url : "";
    }

    // "" when a message can be sent, else why not (shown as an error in the chat).
    function validate() {
        if (!mode.enabled)
            return i18n("AG-UI agents are turned off in Settings › Features.");
        if (mode.address() === "")
            return i18n("Set the address of the AG-UI agent in Settings › Connection.");
        return "";
    }

    // One chat message as the backend wants it: {id, role, content (text or OpenAI-style parts)}.
    // The last message of the chat also carries the memories that fit it.
    function historyItem(sessionId, message, index, last) {
        var text = String(message.content || "");
        if (last && message.role === "user" && chat.memory)
            text = chat.memory.withMemories(sessionId, text);
        var content = text;
        if (message.role === "user" && ((message.attachments && message.attachments.length > 0) || (message.quotes && message.quotes.length > 0)))
            content = chat.buildMessageContent(text, message.attachments || [], "openai", message.quotes, true);
        return {"id": String(message.id || (message.at ? "m" + message.at : "m" + index)), "role": message.role, "content": content};
    }

    function history(sessionId) {
        var source = chat.sessionMessages(sessionId);
        var items = [];
        for (let i = 0; i < source.length; i++)
            items.push(mode.historyItem(sessionId, source[i], i, i === source.length - 1));
        return items;
    }

    // Settings › Personality (unless this chat turned it off) and the project's instructions.
    function instructions(sessionId) {
        return [Personality.everyChat(chat.plasmoid.configuration, chat.compiledSystemPrompt, chat.getSessionProperty(sessionId, "personalityOff", false) === true),
                chat.projects ? chat.projects.instructionsFor(sessionId) : ""].filter(function(t) { return t; }).join("\n\n");
    }

    function reportUnavailable(message) {
        chat.applyBackendEvent({"type": "error", "message": message}, mode.agentName);
        chat.applyBackendEvent({"type": "done", "reason": "error"}, mode.agentName);
    }

    function send(sessionId, generation) {
        chat.loading = true;
        chat.currentStreamUsage = ({});
        var problem = mode.validate();
        if (problem !== "") {
            mode.reportUnavailable(problem);
            return;
        }
        // The key (if any) is read from KWallet; wait for it if the wallet is still loading.
        if (chat.wallet && chat.wallet.status === "unknown" && typeof chat.wallet.load === "function")
            chat.wallet.load(function() { mode.start(sessionId, generation); });
        else
            mode.start(sessionId, generation);
    }

    function start(sessionId, generation) {
        if (!chat.requestIsCurrent(sessionId, generation))
            return;
        var label = mode.agentName;
        var extra = {"harness": "agui", "chatId": sessionId, "name": label};
        mode.run = null;
        var handle = AgUiBackend.send({
            "url": mode.address(),
            "key": chat.walletApiKeys ? String(chat.walletApiKeys["ag-ui"] || "") : "",
            "name": label,
            "threadId": sessionId,
            "messages": AgUiBackend.buildMessages(mode.history(sessionId)),
            "context": AgUiBackend.buildContext(mode.instructions(sessionId)),
            "xhrFactory": function() { return new XMLHttpRequest(); },
            "parserFactory": DirectBackend.createSseParser,
            "mapperFactory": AgUiEvents.createEventMapper,
            "timers": mode.timers,
            "onEvent": function(event) {
                if (!chat.requestIsCurrent(sessionId, generation))
                    return;
                chat.applyBackendEvent(event, label, extra);
                if (event.type === "done") {
                    mode.expireCards();
                    mode.run = null;
                }
            }
        });
        if (chat.requestIsCurrent(sessionId, generation)) {
            mode.run = handle;
            chat.activeXhr = handle;
        }
    }

    // Cards of this agent still waiting for the user can't be answered any more: mark them.
    function expireCards() {
        var list = chat.messages;
        for (let i = 0; i < list.length; i++) {
            const m = list[i];
            if (m.harness === "agui" && m.status === "pending" && (m.role === "permission_request" || m.role === "question_request"))
                chat.updateMessageAt(i, function(msg) { msg.status = "expired"; });
        }
    }

    // The request was stopped or replaced: nobody can answer its cards now.
    function cancelPending() {
        mode.run = null;
        mode.expireCards();
        chat.saveCurrentSessionState(true);
    }

    function reply(role, idField, requestId, response, doneStatus) {
        var index = chat.findRequestMessage(role, idField, requestId);
        if (index < 0)
            return;
        // No run any more (the widget was restarted, or the run ended): the card is too old.
        var result = mode.run ? mode.run.answer(requestId, response) : "unknown";
        if (result === "ok") {
            chat.updateMessageAt(index, function(msg) {
                msg.status = doneStatus;
                if (response.answer !== undefined) msg.submittedAnswer = response.answer;
            });
        } else {
            chat.updateMessageAt(index, function(msg) { msg.status = "expired"; });
            if (result === "unknown")
                chat.pushErrorMessage(i18n("This question can't be answered any more. Send your message again.")); // qmllint disable unqualified
        }
        chat.saveCurrentSessionState(true);
    }

    function respondToPermission(permissionId, approved) {
        mode.reply("permission_request", "permissionId", permissionId, {"approved": approved}, approved ? "allowed" : "denied");
    }

    // answerValue: one string, or one array of labels per question (AG-UI asks one at a time).
    function respondToQuestion(questionId, answerValue, isReject) {
        if (isReject) {
            mode.reply("question_request", "questionId", questionId, {"cancelled": true}, "dismissed");
            return;
        }
        var value = Array.isArray(answerValue) ? answerValue[0] : answerValue;
        if (Array.isArray(value)) value = value[0];
        mode.reply("question_request", "questionId", questionId, {"answer": String(value || "")}, "answered");
    }
}
