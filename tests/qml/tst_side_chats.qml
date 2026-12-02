// Side chats (chat/SideChats.qml, SideChatPanel.qml, the button in MessageActions.qml and the link under a
// message): opened from a message in a direct chat, the request carries the chat up to that message and the
// side question, the chat's own messages stay as they are, the answer is saved with the chat (also through
// the chat store, also for a chat still on disk) and reopens, "Add to chat" quotes it in the composer, Drop
// removes it, and nothing is offered in agent or incognito chats or while the switch is off. The request
// goes through the real direct request code against a fake XMLHttpRequest: nothing is sent anywhere.
import QtQuick
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat
import "../../org.kde.plasma.kdeaichat/contents/ui/store" as Store

Item {
    id: root
    width: 520
    height: 480

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(one, many, n) { return (n === 1 ? one : many).replace("%1", n); }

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
    function answer(text) {
        return [sse({"choices": [{"delta": {"content": text}}]}), "data: [DONE]\n\n"];
    }

    FakeChat { id: chat }

    // The real direct request code; the provider is fixed (no settings, no wallet).
    Chat.DirectRequest {
        id: realDirect
        chat: chat
        xhrFactory: root.makeXhr
    }
    QtObject {
        id: direct
        property var directVariantRef: QtObject { function resolve(sessionId, cfg, cb) { cb({}); } }
        function getProviderConfig() { return {"type": "openai-compat", "baseUrl": "https://api.test/v1", "apiKey": "k", "model": "test-model", "headers": {}}; }
        function sessionMessages(sid) { return realDirect.sessionMessages(sid); }
        function buildPartsFrom(sid, list, apiType, withTools) { return realDirect.buildPartsFrom(sid, list, apiType, withTools); }
        function wireOptions(ctx, collector) { return realDirect.wireOptions(ctx, collector); }
    }

    Chat.SideChats {
        id: side
        chat: chat
        directRef: direct
    }

    // The composer, as far as "Add to chat" needs it.
    QtObject {
        id: composerStub
        property var quoted: []
        function addQuote(message) { quoted = quoted.concat([message]); }
    }

    Rectangle {
        anchors.fill: parent
        color: "white"
    }

    Chat.ChatView {
        id: view
        anchors.fill: parent
        chat: chat
    }

    Chat.SideChatPanel {
        id: panel
        anchors.fill: parent
        chat: chat
    }

    Component {
        id: storeComponent
        Store.ChatStore { saveDelay: 10 }
    }

    HarnessTestCase {
        id: tc
        name: "SideChats"

        readonly property var conversation: [
            {id: "m1", role: "user", content: "First question", time: "10:00"},
            {id: "m2", role: "assistant", model: "m", content: "First answer", time: "10:00"},
            {id: "m3", role: "user", content: "Second question", time: "10:01"},
            {id: "m4", role: "assistant", model: "m", content: "Second answer", time: "10:01"}
        ]

        function init() {
            root.xhrs = [];
            composerStub.quoted = [];
            side.close();
            chat.sideChats = side;
            chat.composerRef = null;
            chat.wallet = {"usable": true};
            chat.openCodeMode = false;
            chat.piMode = false;
            chat.agUiMode = false;
            chat.plasmoid = {"configuration": {"firstRunDismissed": true, "contextMessageLimit": -1, "enableSystemPrompt": false,
                                               "disableStreaming": false, "requestTimeout": 0, "sideChatsEnabled": true}};
            chat.sessions = [{"value": "a", "text": "Trip", "source": "provider", "messages": []}];
            chat.currentSessionId = "a";
            chat.messages = conversation;
            chat.loading = false;
            chat.calls = [];
            wait(50);
            mouseMove(root, 5, 5);
        }

        function actionsOf(index) {
            var delegate = view.list.itemAtIndex(index);
            verify(delegate, "delegate " + index);
            var actions = findChild(delegate, "messageActions");
            verify(actions);
            tryCompare(actions, "built", actions.buttonCount, 3000);
            return actions;
        }

        function sideButton(index) { return findChild(actionsOf(index), "sideChatButton"); }

        function sent() { return root.xhrs.length > 0 ? root.xhrs[root.xhrs.length - 1].sent : null; }
        function texts(body) { return body.messages.map(function(m) { return m.content; }); }

        function ask(text) {
            verify(side.send(text), "sent");
            tryVerify(function() { return root.xhrs.length > 0; });
        }

        function sideChatsOfSession() { return chat.sessions[0].sideChats || []; }

        function test_1_button_opens_the_panel_and_hides_in_agent_and_incognito_chats() {
            var button = sideButton(1);
            verify(button, "the button is there in a direct chat");
            verify(!panel.visible);
            button.clicked();
            verify(panel.visible);
            compare(side.anchorId, "m2");
            compare(side.current.messages.length, 0, "a new side chat, nothing saved yet");
            compare(sideChatsOfSession().length, 0);
            findChild(panel, "sideBackButton").clicked();
            verify(!panel.visible);
            for (var mode of ["openCodeMode", "piMode", "agUiMode"]) {
                chat[mode] = true;
                verify(!side.available, mode);
                compare(sideButton(1), null, mode + ": no button");
                chat[mode] = false;
            }
            chat.currentSessionId = "s-incognito-1";
            chat.sessions = [{"value": "s-incognito-1", "text": "Secret", "source": "provider", "messages": []}];
            verify(!side.available, "incognito");
            compare(sideButton(1), null, "incognito: no button");
        }

        function test_2_switch_off_hides_everything_and_keeps_stored_side_chats() {
            side.openFor(chat.messages[1], false);
            ask("Why?");
            root.xhrs[0].play(200, root.answer("Because."));
            tryCompare(side, "busy", false);
            side.close();
            verify(findChild(view.list.itemAtIndex(1), "sideChatLink"), "the link shows");
            chat.plasmoid = {"configuration": {"firstRunDismissed": true, "sideChatsEnabled": false}};
            verify(!side.available);
            compare(sideButton(1), null);
            compare(findChild(view.list.itemAtIndex(1), "sideChatLink"), null, "no link while off");
            side.openFor(chat.messages[1], false);
            verify(!panel.visible, "no panel while off");
            compare(sideChatsOfSession().length, 1, "the stored side chat is kept");
            chat.plasmoid = {"configuration": {"firstRunDismissed": true, "contextMessageLimit": -1, "sideChatsEnabled": true}};
            verify(findChild(view.list.itemAtIndex(1), "sideChatLink"), "and back when on again");
        }

        function test_3_request_has_context_up_to_the_message_and_the_chat_is_unchanged() {
            var before = JSON.stringify(chat.messages);
            side.openFor(chat.messages[1], false);  // m2: the first answer
            ask("Can you explain that more?");
            var body = sent();
            compare(texts(body), ["First question", "First answer", "Can you explain that more?"]);
            compare(body.model, "test-model");
            compare(body.tools, undefined, "no tools in a side chat");
            verify(side.busy);
            // A second send while one runs is refused.
            verify(!side.send("again"));
            root.xhrs[0].play(200, root.answer("Sure: more detail."));
            tryCompare(side, "busy", false);
            compare(side.current.messages.length, 2);
            compare(side.current.messages[1].content, "Sure: more detail.");
            compare(JSON.stringify(chat.messages), before, "the chat's messages are unchanged");
            compare(chat.calls.filter(function(c) { return c.name === "error"; }).length, 0);
            // A follow-up carries the side messages after the context.
            ask("And briefly?");
            compare(texts(sent()), ["First question", "First answer", "Can you explain that more?", "Sure: more detail.", "And briefly?"]);
            root.xhrs[1].play(200, root.answer("Short."));
            tryCompare(side, "busy", false);
        }

        function test_4_answer_is_saved_with_the_chat_and_reopens_from_the_link() {
            side.openFor(chat.messages[3], false);
            ask("Is that right?");
            root.xhrs[0].play(200, root.answer("Yes."));
            tryCompare(side, "busy", false);
            var stored = sideChatsOfSession();
            compare(stored.length, 1);
            compare(stored[0].anchorId, "m4");
            compare(stored[0].messages.map(function(m) { return m.role + ":" + m.content; }), ["user:Is that right?", "assistant:Yes."]);
            side.close();
            verify(!panel.visible);
            var link = findChild(view.list.itemAtIndex(3), "sideChatLink");
            verify(link, "the message shows its side chat link");
            compare(link.text, "1 side chat");
            link.clicked();
            verify(panel.visible);
            compare(side.current.messages.length, 2);
            compare(findChild(panel, "sideMessages").count, 2);
            // The other messages have none.
            compare(findChild(view.list.itemAtIndex(1), "sideChatLink"), null);
        }

        function test_5_add_to_chat_quotes_the_answer_without_sending() {
            chat.composerRef = composerStub;
            side.openFor(chat.messages[1], false);
            ask("Why?");
            root.xhrs[0].play(200, root.answer("Because of X."));
            tryCompare(side, "busy", false);
            var messageList = findChild(panel, "sideMessages");
            tryVerify(function() { return messageList.itemAtIndex(1) !== null; });
            verify(!findChild(messageList.itemAtIndex(0), "sideAddToChat").visible, "not under your own message");
            findChild(messageList.itemAtIndex(1), "sideAddToChat").clicked();
            compare(composerStub.quoted.length, 1);
            compare(composerStub.quoted[0].content, "Because of X.");
            compare(composerStub.quoted[0].role, "assistant");
            verify(!panel.visible, "back at the chat, to write the message");
            compare(root.xhrs.length, 1, "nothing was sent");
            compare(chat.calls.filter(function(c) { return c.name === "send"; }).length, 0);
            compare(sideChatsOfSession().length, 1, "the side chat is kept");
        }

        function test_6_drop_asks_then_removes_the_side_chat() {
            side.openFor(chat.messages[1], false);
            ask("Why?");
            root.xhrs[0].play(200, root.answer("Because."));
            tryCompare(side, "busy", false);
            compare(sideChatsOfSession().length, 1);
            findChild(panel, "sideDropButton").clicked();
            verify(findChild(panel, "sideDropConfirm").visible, "asks first");
            compare(sideChatsOfSession().length, 1);
            findChild(panel, "sideDropConfirmButton").clicked();
            compare(sideChatsOfSession().length, 0);
            verify(!panel.visible);
            compare(findChild(view.list.itemAtIndex(1), "sideChatLink"), null);
        }

        function test_7_stop_keeps_the_partial_answer_and_the_next_question_goes() {
            side.openFor(chat.messages[1], false);
            ask("Tell me a long story");
            root.xhrs[0].x = 0;
            root.xhrs[0].responseText = root.sse({"choices": [{"delta": {"content": "Once upon"}}]});
            root.xhrs[0].status = 200;
            root.xhrs[0].readyState = 3;
            root.xhrs[0].onreadystatechange();
            compare(side.streamText, "Once upon");
            side.stop();
            verify(root.xhrs[0].aborted);
            verify(!side.busy);
            compare(side.current.messages[1].content, "Once upon");
            ask("Never mind");
            compare(root.xhrs.length, 2);
            root.xhrs[1].play(200, root.answer("OK."));
            tryCompare(side, "busy", false);
        }

        function test_8_an_error_is_shown_in_the_panel_not_in_the_chat() {
            side.openFor(chat.messages[1], false);
            ask("Hello?");
            root.xhrs[0].play(500, ["{\"error\": {\"message\": \"overloaded\"}}"]);
            tryCompare(side, "busy", false);
            verify(side.errorText !== "");
            verify(findChild(panel, "sideError").visible);
            compare(chat.calls.filter(function(c) { return c.name === "error"; }).length, 0);
            compare(chat.messages.length, 4);
        }

        function test_9_deleting_the_message_drops_its_side_chats() {
            side.openFor(chat.messages[1], false);
            ask("Why?");
            root.xhrs[0].play(200, root.answer("Because."));
            tryCompare(side, "busy", false);
            side.close();
            side.openFor(chat.messages[3], false);
            ask("And?");
            root.xhrs[1].play(200, root.answer("Also."));
            tryCompare(side, "busy", false);
            side.close();
            compare(sideChatsOfSession().length, 2);
            chat.messages = chat.messages.filter(function(m) { return m.id !== "m2"; });
            side.prune();
            compare(sideChatsOfSession().map(function(s) { return s.anchorId; }), ["m4"]);
        }

        function test_10_several_side_chats_on_one_message_are_listed() {
            side.openFor(chat.messages[1], false);
            ask("One?");
            root.xhrs[0].play(200, root.answer("1."));
            tryCompare(side, "busy", false);
            side.close();
            side.openFor(chat.messages[1], false);
            ask("Two?");
            root.xhrs[1].play(200, root.answer("2."));
            tryCompare(side, "busy", false);
            side.close();
            compare(sideChatsOfSession().length, 2);
            compare(findChild(view.list.itemAtIndex(1), "sideChatLink").text, "2 side chats");
            side.openFor(chat.messages[1], true);
            verify(panel.visible);
            compare(side.current, null, "the list of the two");
            compare(findChild(panel, "sideList").count, 2);
            side.show(side.anchorSideChats[1]);
            compare(side.current.messages[0].content, "Two?");
        }

        function test_11_side_chats_survive_the_chat_store_also_for_a_chat_still_on_disk() {
            var dir = decodeURIComponent(String(Qt.resolvedUrl("../../build/test-side-chats/")).replace(/^file:\/\//, "")) + "applet-" + Date.now();
            var s = createTemporaryObject(storeComponent, tc, {"directory": dir});
            s.runHelper = function(command, payload, onDone) { if (onDone) onDone(""); };
            var prepared = false;
            s.prepare(function() { prepared = true; });
            verify(prepared);
            var sideChats = [{"id": "sc-1", "anchorId": "m2", "createdAt": 5, "messages": [{"id": "x", "role": "user", "content": "Why?", "at": 6}]}];
            var session = {"value": "a", "text": "Trip", "updatedAt": 1, "source": "provider", "sideChats": sideChats, "messages": conversation.slice()};
            s.save([session], true);
            var reader = createTemporaryObject(storeComponent, tc, {"directory": dir});
            reader.runHelper = s.runHelper;
            var lazy = reader.loadAll(true);
            verify(lazy[0].messagesUnloaded === true, "the messages are still on disk");
            compare(lazy[0].sideChats, sideChats, "but the side chats are there");
            // Saving the chat list again (a lazy chat is not touched) keeps them, and the message ids too.
            reader.save(lazy, true);
            var again = createTemporaryObject(storeComponent, tc, {"directory": dir});
            again.runHelper = s.runHelper;
            var back = again.loadAll(false);
            compare(back[0].sideChats, sideChats);
            compare(back[0].messages.map(function(m) { return m.id; }), ["m1", "m2", "m3", "m4"], "the anchor's id is stored with the message");
        }
    }
}
