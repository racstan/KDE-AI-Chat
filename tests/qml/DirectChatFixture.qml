// The set-up the tst_direct_*, tst_edit_queue and tst_clickable_answers tests share: the real request code
// (chat/DirectRequest.qml, DirectToolRounds.qml, ReplyEvents.qml, SendController.qml, MessageEdits.qml) on a
// stand-in for the widget root, against a fake XMLHttpRequest that plays back streamed provider replies.
import QtQuick
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 480
    height: 360

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }

    function i18np(singular, plural, count) {
        return (count === 1 ? singular : plural).replace("%1", count);
    }

    // What the test files use, and what they may change.
    property alias chat: chat
    property alias replies: replies
    property alias direct: direct
    property alias sender: sender
    property alias edits: edits
    property alias notice: notice
    property var configuration: ({"contextRingEnabled": false, "contextMessageLimit": -1, "enableSystemPrompt": false, "disableStreaming": false, "requestTimeout": 0})
    readonly property var cfg: ({"type": "openai-compat", "baseUrl": "https://api.test/v1", "apiKey": "k", "model": "test-model", "headers": {}})
    property var providerConfig: function(provider) { return root.cfg; }
    property string workspace: ""
    // Called for a request the chat starts by itself (a queued message, a retry): counted in chat.sent, sent only if a test does so.
    property var onRequest: function(cfg, sessionId, generation, tried) {}
    property bool sendsQueued: false

    // The newest message with this role, or {}.
    function newest(role) {
        var list = chat.messages;
        for (var i = list.length - 1; i >= 0; i--)
            if (list[i].role === role) return list[i];
        return ({});
    }

    property var xhrs: []
    function makeXhr() {
        var x = {"readyState": 0, "status": 0, "responseText": "", "sent": null, "aborted": false,
            "open": function() {}, "setRequestHeader": function() {},
            "send": function(body) { x.sent = JSON.parse(body); },
            "abort": function() { x.aborted = true; },
            "play": function(status, chunks) {
                x.status = status;
                for (var i = 0; i < chunks.length; i++) {
                    x.responseText += chunks[i];
                    x.readyState = 3;
                    x.onreadystatechange();
                }
                x.readyState = 4;
                x.onreadystatechange();
            }};
        root.xhrs.push(x);
        return x;
    }

    function sse(obj) { return "data: " + JSON.stringify(obj) + "\n\n"; }
    // A reply that says `text` and calls one tool, its arguments split over two events.
    function toolStream(name, args, id, text) {
        var json = JSON.stringify(args);
        var cut = Math.floor(json.length / 2);
        return [sse({"choices": [{"delta": {"content": text || "Let me look. "}}]}),
                sse({"choices": [{"delta": {"tool_calls": [{"index": 0, "id": id || "call_1", "type": "function", "function": {"name": name, "arguments": json.substring(0, cut)}}]}}]}),
                sse({"choices": [{"delta": {"tool_calls": [{"index": 0, "function": {"arguments": json.substring(cut)}}]}}]}),
                sse({"choices": [{"delta": {}, "finish_reason": "tool_calls"}]}), "data: [DONE]\n\n"];
    }
    function textStream(text) {
        return [sse({"choices": [{"delta": {"content": text}}]}), "data: [DONE]\n\n"];
    }

    // The widget root, as far as these modules use it.
    QtObject {
        id: chat
        property var plasmoid: QtObject { property var configuration: root.configuration }
        property var sessions: [{"value": "s1", "messages": []}]
        property string currentSessionId: "s1"
        property string currentSessionTitle: "Test chat"
        property var messages: []
        property bool loading: false
        property var activeXhr: null
        property int requestGeneration: 0
        property string activeRequestSessionId: ""
        property string compiledSystemPrompt: ""
        property string currentStreamKey: ""
        property int currentStreamIndex: -1
        property string currentStreamText: ""
        property string currentStreamReasoning: ""
        property string currentStreamExtractedReasoning: ""
        property bool streamingResponse: false
        property var currentStreamUsage: ({})
        property var walletApiKeys: ({})
        property var wallet: QtObject { property bool usable: true }
        property string chatInputText: ""
        property var attachedFiles: []
        property var promptTemplates: []
        property var projects: null
        property int sent: 0
        property int dropped: 0
        property bool userScrolledUp: false
        property int editingMessageIndex: -1
        property string editingDraft: ""
        property int queueCounter: 0
        property int saves: 0
        property var errors: []
        property var streamBuffer: Chat.StreamBuffer { target: chat; maxChars: 2000000 }
        // No pictures in these replies (chat/ImageStore.qml is tested in tst_image_store.qml).
        property var imageStore: QtObject {
            function hasImages(message) { return false; }
            function takeInlineImages(sessionId, reply) { return reply; }
            function addFromReply() {}
        }
        signal clearChatInput()
        onMessagesChanged: {
            if (chat.currentStreamIndex >= 0)
                chat.currentStreamIndex = indexOfId(chat.currentStreamKey);
        }
        function indexOfId(id) {
            for (var i = 0; i < messages.length; i++)
                if (messages[i].id === id) return i;
            return -1;
        }
        function sessionIndexById(id) { return 0; }
        function switchSession(id) {}
        function getSessionProperty(id, key, fallback) { return key === "openCodeWorkspaceCwd" ? root.workspace : fallback; }
        function effectiveConfig(id) { return {"mode": "provider", "variant": "", "direct": {"provider": "p", "model": ""}}; }
        function requestIsCurrent(s, g) { return sender.requestIsCurrent(s, g); }
        function applyBackendEvent(e, m, x) { replies.applyBackendEvent(e, m, x); }
        function updateMessageAt(i, f) { replies.updateMessageAt(i, f); }
        function findRequestMessage(r, f, id) { return replies.findRequestMessage(r, f, id); }
        function resetProviderStreamingState() { replies.resetProviderStreamingState(); }
        function saveCurrentSessionState(t) { saves++; }
        function pushErrorMessage(t) { errors = errors.concat([t]); }
        function triggerNotificationSound() {}
        function maybeGenerateChatTitle() {}
        function clearCurrentOpenCodeSessionIfNeeded() {}
        function messagesDropped(id, before) { dropped++; }
        function sendMessageByIndex(i) { sender.sendMessageByIndex(i); }
        function validateProviderConfig(p, c) { return ""; }
        function processNextQueuedMessage() { if (root.sendsQueued) sender.processNextQueuedMessage(); }
        function invalidateActiveRequest(p) { sender.invalidateActiveRequest(p); }
        function stopStreaming() { sender.stopStreaming(); }
        function scrollToBottom() {}
        function ensureWalletLoaded() {}
        function attachmentsReadyToSend() { return true; }
        function cleanupTemporaryAttachment(p) {}
        function nameChatFromFirstMessage(t) {}
        property bool openCodeMode: false
        property bool piMode: false
        function applySessionSource(s) {}
        function setCurrentSessionSource() {}
        function getEffectiveProvider(id) { return "p"; }
        function getProviderConfig(p, id) { return root.providerConfig(p); }
        function providerDisplayName(id) { return "Provider"; }
        function doDirectRequest(c, s, g, t) { sent++; root.onRequest(c, s, g, t); }
        function sendQuickReply(t) { sender.sendQuickReply(t); }
        function respondToPermission(id, approved, always) { edits.respondToPermission(id, approved, always); }
        function respondToQuestion(id, v, reject) { edits.respondToQuestion(id, v, reject); }
        function questionOptionSelected(id, q, l) { return edits.questionOptionSelected(id, q, l); }
        function toggleQuestionOption(id, q, l, m) { edits.toggleQuestionOption(id, q, l, m); }
        function submitQuestionAnswer(id, q, f) { edits.submitQuestionAnswer(id, q, f); }
    }

    Chat.ReplyEvents {
        id: replies
        chat: chat
        notifierRef: QtObject {
            id: notice
            property var status: QtObject { function track() {} }
            function replyFinished() {}
            function failed() {}
            property var needed: []   // the messages it was asked to notify about
            function inputNeeded(chatId, title, message) { needed = needed.concat([message]); }
            function inputResolved() {}
        }
    }
    Chat.DirectRequest {
        id: direct
        chat: chat
        xhrFactory: root.makeXhr
    }
    Chat.SendController {
        id: sender
        chat: chat
        notifierRef: notice
        directToolsRef: direct.toolRounds
    }
    Chat.MessageEdits {
        id: edits
        chat: chat
        directToolsRef: direct.toolRounds
    }
}
