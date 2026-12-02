// Automatic fallback model (chat/DirectFallback.qml, chat/Fallback.js): the real direct request code against a
// fake XMLHttpRequest. A model that is rate-limited or down hands over to the next one of the list; a rejected
// key, a reply already on screen or the feature switched off does not.
import QtQuick
import QtTest
import org.kde.kirigami as Kirigami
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
    function askStream(args, id) {
        var json = JSON.stringify(args);
        var cut = Math.floor(json.length / 2);
        return [sse({"choices": [{"delta": {"content": "I need one detail. "}}]}),
                sse({"choices": [{"delta": {"tool_calls": [{"index": 0, "id": id || "call_1", "type": "function", "function": {"name": "ask_user", "arguments": json.substring(0, cut)}}]}}]}),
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
        property string currentSessionTitle: "Pick a thing"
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
        property int sent: 0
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
        function getSessionProperty(id, key, fallback) { return fallback; }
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
        function messagesDropped(id, before) {}
        function sendMessageByIndex(i) { sender.sendMessageByIndex(i); }
        function validateProviderConfig(p, c) { return ""; }
        property bool userScrolledUp: false
        property int editingMessageIndex: -1
        property string editingDraft: ""
        property int queueCounter: 0
        function processNextQueuedMessage() { sender.processNextQueuedMessage(); }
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
        function getProviderConfig(p, id) { return Object.assign({"providerId": p}, root.cfgs[p] || {"found": false, "baseUrl": "", "apiKey": ""}); }
        function providerDisplayName(id) { return "Provider"; }
        function doDirectRequest(c, s, g, t) { sent++; direct.doDirectRequest(c, s, g, t); }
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
            function replyFinished() {}
            function failed() {}
            property var needed: []
            function inputNeeded(chatId, title, message) { needed = needed.concat([message.role + ":" + message.questionId]); }
            function inputResolved() {}
        }
    }
    Chat.DirectRequest {
        id: direct
        chat: chat
        xhrFactory: root.makeXhr
        directVariantRef: Chat.DirectVariant { chat: chat }
    }
    Chat.SendController {
        id: sender
        chat: chat
        notifierRef: QtObject { function failed() {} }
        directToolsRef: direct.toolRounds
    }
    Chat.MessageEdits {
        id: edits
        chat: chat
        directToolsRef: direct.toolRounds
    }

    property var configuration: ({"contextRingEnabled": false, "contextMessageLimit": -1, "enableSystemPrompt": false, "disableStreaming": false,
                                  "requestTimeout": 0, "fallbackModelsEnabled": true,
                                  "fallbackModelsJson": JSON.stringify([{"provider": "q", "model": "backup-model"}, {"provider": "r", "model": "last-model"}])})
    readonly property var cfgs: ({"p": {"type": "openai-compat", "baseUrl": "https://p.test/v1", "apiKey": "k", "model": "main-model", "headers": {}},
                                  "q": {"type": "openai-compat", "baseUrl": "https://q.test/v1", "apiKey": "k2", "model": "q-default", "headers": {}},
                                  "r": {"type": "openai-compat", "baseUrl": "https://r.test/v1", "apiKey": "", "model": "x", "headers": {}}})


    HarnessTestCase {
        name: "DirectFallback"

        function init() {
            root.xhrs = [];
            chat.messages = [{"id": "u1", "role": "user", "content": "Hello", "at": 1}];
            chat.loading = false;
            chat.activeXhr = null;
            chat.currentStreamIndex = -1;
            chat.currentStreamText = "";
            chat.errors = [];
            chat.sent = 0;
            root.configuration = Object.assign({}, root.configuration, {"fallbackModelsEnabled": true});
        }

        function start() {
            chat.loading = true;
            var generation = sender.beginRequest("s1");
            direct.doDirectRequest(Object.assign({"providerId": "p"}, root.cfgs.p), "s1", generation);
            compare(root.xhrs.length, 1);
        }
        function reply() { return chat.messages.filter(function(m) { return m.role === "assistant"; })[0]; }

        function test_a_rate_limited_model_hands_over_to_the_next_one() {
            start();
            root.xhrs[0].play(429, ["{\"error\": {\"message\": \"Rate limit exceeded\"}}"]);
            tryVerify(function() { return root.xhrs.length === 2; }, 1000, "the fallback model is asked");
            compare(root.xhrs[1].sent.model, "backup-model");
            compare(chat.errors.length, 0, "the first error is not shown as a failure");
            root.xhrs[1].play(200, root.textStream("Hi from the backup"));
            var answer = reply();
            verify(answer, "a reply");
            compare(answer.content, "Hi from the backup");
            compare(answer.model, "backup-model", "the reply names the model that answered");
            verify(JSON.stringify(answer.activity || answer).indexOf("couldn't answer") >= 0, "the reply says why another model answered");
            verify(!chat.loading);
        }

        function test_a_rejected_key_is_shown_not_handed_over() {
            start();
            root.xhrs[0].play(401, ["{\"error\": {\"message\": \"Invalid API key\"}}"]);
            wait(50);
            compare(root.xhrs.length, 1, "no fallback for a key problem");
            compare(chat.errors.length, 1);
        }

        function test_no_handover_once_the_reply_showed_or_when_off() {
            start();
            root.xhrs[0].status = 200;
            root.xhrs[0].responseText = root.textStream("Partial")[0];
            root.xhrs[0].readyState = 3;
            root.xhrs[0].onreadystatechange();
            root.xhrs[0].status = 0;
            root.xhrs[0].readyState = 4;
            root.xhrs[0].onreadystatechange();
            wait(50);
            compare(root.xhrs.length, 1, "part of the reply showed: no other model takes over");
            init();
            root.configuration = Object.assign({}, root.configuration, {"fallbackModelsEnabled": false});
            start();
            root.xhrs[0].play(503, ["Service Unavailable"]);
            wait(50);
            compare(root.xhrs.length, 1, "the feature is off");
        }

        function test_each_model_once_and_providers_without_a_key_skipped() {
            start();
            root.xhrs[0].play(503, ["Service Unavailable"]);
            tryVerify(function() { return root.xhrs.length === 2; }, 1000);
            root.xhrs[1].play(503, ["Service Unavailable"]);
            wait(50);
            compare(root.xhrs.length, 2, "r has no key: skipped, and nothing is asked twice");
            compare(chat.errors.length, 1, "the last failure is shown");
            verify(!chat.loading);
        }
    }
}
