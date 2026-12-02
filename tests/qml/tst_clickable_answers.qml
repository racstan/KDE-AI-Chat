// "Clickable answers": the model shows buttons (suggest_replies) and cards (show_cards) under its reply
// in direct mode. The real request code runs against a fake XMLHttpRequest that plays back streamed provider
// replies, with the real chat/AnswerChoices.qml under the reply: a button sends, buttons are off while a request
// runs or after a newer message, cards open only http(s) addresses on a click, and the switch turns the tools off.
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
        property var plasmoid: QtObject { property var configuration: ({"clickableAnswersEnabled": true, "contextRingEnabled": false, "contextMessageLimit": -1, "enableSystemPrompt": false, "disableStreaming": false, "requestTimeout": 0}) }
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
        function processNextQueuedMessage() {}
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
        function getProviderConfig(p, id) { return root.cfg; }
        function providerDisplayName(id) { return "Provider"; }
        function doDirectRequest(c, s, g) { sent++; }
        function sendQuickReply(t) { sender.sendQuickReply(t); }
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
            property var needed: []
            function inputNeeded(chatId, title, message) { needed = needed.concat([message.role + ":" + message.questionId]); }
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
        notifierRef: QtObject { property var status: QtObject { function track() {} }; function failed() {} }
        directToolsRef: direct.toolRounds
    }
    Chat.MessageEdits {
        id: edits
        chat: chat
        directToolsRef: direct.toolRounds
    }

    readonly property var cfg: ({"type": "openai-compat", "baseUrl": "https://api.test/v1", "apiKey": "k", "model": "test-model", "headers": {}})

    function toolStream(name, args, id) {
        var json = JSON.stringify(args);
        return [sse({"choices": [{"delta": {"content": "Here you go. "}}]}),
                sse({"choices": [{"delta": {"tool_calls": [{"index": 0, "id": id || "call_1", "type": "function", "function": {"name": name, "arguments": json}}]}}]}),
                sse({"choices": [{"delta": {}, "finish_reason": "tool_calls"}]}), "data: [DONE]\n\n"];
    }

    property var opened: []

    // Under the newest reply, as the chat view puts it.
    readonly property var lastReply: {
        var list = chat.messages;
        for (var i = list.length - 1; i >= 0; i--)
            if (list[i].role === "assistant") return list[i];
        return ({});
    }
    readonly property int lastReplyIndex: { var m = chat.messages; return m.indexOf(lastReply); }

    Chat.AnswerChoices {
        id: answers
        x: 10
        y: 10
        width: 400
        chat: chat
        message: root.lastReply
        messageIndex: root.lastReplyIndex
        openUrl: function(url) { root.opened = root.opened.concat([url]); }
    }

    HarnessTestCase {
        id: tc
        name: "ClickableAnswers"

        function init() {
            root.xhrs = [];
            root.opened = [];
            chat.messages = [{"id": "u1", "role": "user", "content": "What should I cook?", "at": 1}];
            chat.loading = false;
            chat.currentStreamIndex = -1;
            chat.currentStreamText = "";
            chat.currentStreamReasoning = "";
            chat.errors = [];
            chat.sent = 0;
            chat.plasmoid.configuration.allowAskUser = true;
            chat.plasmoid.configuration.clickableAnswersEnabled = true;
            direct.toolRounds.pending = null;
        }

        function start() {
            var generation = sender.beginRequest("s1");
            direct.sendDirectRequest(root.cfg, "s1", generation, {});
        }

        function findAll(item, objectName, found) {
            found = found || [];
            if (item.objectName === objectName) found.push(item);
            var kids = item.children || [];
            for (var i = 0; i < kids.length; i++) findAll(kids[i], objectName, found);
            return found;
        }

        function offer(name, args) {
            start();
            compare(root.xhrs.length, 1);
            root.xhrs[0].play(200, root.toolStream(name, args));
            // The tool result goes back at once: the next round is already requested.
            compare(root.xhrs.length, 2);
            return root.xhrs[1];
        }

        function finish(x, text) {
            x.play(200, root.textStream(text));
            verify(!chat.loading);
        }

        function test_the_tools_are_offered_next_to_ask_user() {
            start();
            var names = root.xhrs[0].sent.tools.map(function(t) { return t.function.name; });
            compare(names.join(","), "ask_user,suggest_replies,show_cards");
        }

        function test_switch_off_means_the_tools_are_not_offered() {
            chat.plasmoid.configuration.clickableAnswersEnabled = false;
            start();
            var names = root.xhrs[0].sent.tools.map(function(t) { return t.function.name; });
            compare(names.join(","), "ask_user");
            chat.plasmoid.configuration.allowAskUser = false;
            root.xhrs = [];
            chat.loading = false;
            start();
            verify(!("tools" in root.xhrs[0].sent), "no tools at all");
        }

        function test_suggested_replies_show_as_buttons_and_the_model_gets_the_result() {
            var next = offer("suggest_replies", {"options": ["Pasta", "Soup", "Surprise me"]});
            var sent = next.sent.messages;
            compare(sent.map(function(m) { return m.role; }).join(","), "user,assistant,tool");
            compare(sent[2].tool_call_id, "call_1");
            verify(sent[2].content.indexOf("buttons") >= 0);
            finish(next, "Tell me which.");
            compare(chat.messages[1].choices.join(","), "Pasta,Soup,Surprise me");
            compare(chat.messages[1].tools["call_1"].status, "done");
            var buttons = findAll(answers, "choiceButton");
            compare(buttons.length, 3);
            compare(buttons[0].text, "Pasta");
            verify(buttons[0].enabled);
            tc.screenshot(root, "clickable-answers-buttons");
            // Saved and sent again later, the history is valid: call, result, then the text.
            var history = direct.buildDirectRequestParts("s1", "openai", true).messages;
            compare(history.map(function(m) { return m.role; }).join(","), "user,assistant,tool,assistant");
        }

        function test_clicking_a_button_sends_it_as_the_next_message() {
            finish(offer("suggest_replies", {"options": ["Pasta", "Soup"]}), "Pick one.");
            mouseClick(findAll(answers, "choiceButton")[1]);
            var last = chat.messages[chat.messages.length - 1];
            compare(last.role, "user");
            compare(last.content, "Soup");
            compare(chat.sent, 1, "a request was started");
            // A newer message exists: the buttons are off.
            verify(!findAll(answers, "choiceButton")[0].enabled);
        }

        function test_buttons_are_off_while_busy_and_after_a_newer_message() {
            finish(offer("suggest_replies", {"options": ["A", "B"]}), "Pick one.");
            var buttons = findAll(answers, "choiceButton");
            verify(buttons[0].enabled);
            chat.loading = true;
            verify(!buttons[0].enabled, "disabled while a request runs");
            mouseClick(buttons[0]);
            compare(chat.sent, 0);
            chat.loading = false;
            verify(buttons[0].enabled);
            chat.messages = chat.messages.concat([{"id": "u2", "role": "user", "content": "typed", "at": 5}]);
            verify(!buttons[0].enabled, "disabled once a newer message exists");
        }

        function test_cards_show_title_host_and_snippet_as_plain_text() {
            finish(offer("show_cards", {"cards": [
                {"title": "KDE <b>news</b>", "url": "https://kde.org/news", "snippet": "What is new"},
                {"title": "No link here", "snippet": "Plain"}]}), "Those are the results.");
            compare(chat.messages[1].cards.length, 2);
            var titles = findAll(answers, "cardTitle");
            compare(titles.length, 2);
            compare(titles[0].text, "KDE <b>news</b>");
            compare(titles[0].textFormat, Text.PlainText);
            compare(findAll(answers, "cardHost")[0].text, "kde.org");
            compare(findAll(answers, "cardSnippet")[0].text, "What is new");
            tc.screenshot(root, "clickable-answers-cards");
        }

        function test_a_card_opens_only_http_addresses_on_a_click() {
            finish(offer("show_cards", {"cards": [
                {"title": "Good", "url": "https://kde.org/news"},
                {"title": "Bad", "url": "javascript:alert(1)"},
                {"title": "File", "url": "file:///etc/passwd"}]}), "Done.");
            compare(root.opened.length, 0, "nothing opens by itself");
            var cards = findAll(answers, "answerCard");
            compare(cards.length, 3);
            tryVerify(() => cards[0].width > 0 && cards[2].width > 0);
            mouseClick(cards[1]);
            mouseClick(cards[2]);
            compare(root.opened.length, 0);
            mouseClick(cards[0]);
            compare(root.opened.join(","), "https://kde.org/news");
            // An edited or old saved chat is checked again when it is shown.
            chat.messages = [chat.messages[0], Object.assign({}, chat.messages[1], {"cards": [{"title": "Sneaky", "url": "ftp://x.org/a", "host": "x.org"}]})];
            mouseClick(findAll(answers, "answerCard")[0]);
            compare(root.opened.length, 1);
        }

        function test_an_empty_call_gets_an_error_result_and_shows_nothing() {
            var next = offer("suggest_replies", {"options": []});
            verify(next.sent.messages[2].content.indexOf("No usable options") >= 0);
            finish(next, "Fine.");
            verify(!("choices" in chat.messages[1]));
            compare(chat.messages[1].tools["call_1"].status, "error");
            compare(findAll(answers, "choiceButton").length, 0);
        }

        function test_with_the_switch_off_a_called_tool_is_unknown() {
            chat.plasmoid.configuration.clickableAnswersEnabled = false;
            start();
            root.xhrs[0].play(200, root.toolStream("suggest_replies", {"options": ["A", "B"]}));
            verify(root.xhrs[1].sent.messages[2].content.indexOf("Unknown tool") >= 0);
            finish(root.xhrs[1], "ok");
            verify(!("choices" in chat.messages[1]));
        }
    }
}
