// chat/AskInbox.qml: a question left by KRunner, the Dolphin menu or kdeaichat-ask opens the popup, goes
// into the open chat (or a new one), attaches its files and fills (or sends) the message. The helper and
// the widget root are stand-ins; the watched folder is a real one.
import QtQuick
import QtCore
import QtTest
import QtQuick.Controls as QQC2
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

HarnessTestCase {
    id: testCase
    name: "AskInbox"
    when: windowShown

    readonly property string root: decodeURIComponent(String(Qt.resolvedUrl("../../build/test-ask/")).replace(/^file:\/\//, ""))

    QtObject {
        id: fakeChat
        property bool expanded: false
        property string currentSessionId: "open"
        property string chatInputText: ""
        property var attached: []
        property var calls: []
        property bool filesReady: true
        property bool openCodeMode: false
        property bool piMode: false
        function triggerInitialLoad() { calls.push("load"); }
        function createSession(switchToNew) { calls.push("newChat:" + switchToNew); currentSessionId = "fresh"; }
        function attachFile(url) { attached.push(url); calls.push("attach"); }
        function attachmentsReadyToSend() { return filesReady; }
        property bool throwOnSend: false
        function sendMessage() {
            calls.push("send:" + chatInputText);
            chatInputText = "";
            if (throwOnSend) throw new Error("send failed");
        }
        function focusInput() { calls.push("focus"); }
        property var errors: []
        function pushErrorMessage(text) { errors = errors.concat([text]); }
    }

    // i18n() is provided by Plasma at runtime.
    function i18n(text, a) { return text.replace("%1", a); }

    property var queued: []        // what the helper hands out next
    property var helperCalls: []

    // What the message box shows, for the screenshot.
    Component {
        id: boxComponent
        QQC2.TextArea {
            width: 360
            height: 120
            text: fakeChat.chatInputText
            cursorPosition: text.length
            focus: true
        }
    }

    Component {
        id: inboxComponent
        Chat.AskInbox {
            chat: fakeChat
            ready: true
            runHelper: function(command, payload, onDone) {
                testCase.helperCalls = testCase.helperCalls.concat([command]);
                if (command === "ask_inbox_take") {
                    var items = testCase.queued;
                    testCase.queued = [];
                    if (onDone) onDone(JSON.stringify({"type": "ask_items", "directory": "", "items": items}), 0, "");
                } else if (onDone) {
                    onDone("{}", 0, "");
                }
            }
        }
    }

    Component {
        id: fileComponent
        Settings {}
    }

    function item(extra) {
        return Object.assign({"text": "", "files": [], "newChat": false, "send": false}, extra);
    }

    function init() {
        fakeChat.expanded = false;
        fakeChat.currentSessionId = "open";
        fakeChat.chatInputText = "";
        fakeChat.attached = [];
        fakeChat.errors = [];
        fakeChat.calls = [];
        fakeChat.filesReady = true;
        fakeChat.throwOnSend = false;
        fakeChat.openCodeMode = false;
        fakeChat.piMode = false;
        queued = [];
        helperCalls = [];
    }

    function test_nothing_is_sent_by_itself_into_an_agent_chat() {
        var modes = ["openCodeMode", "piMode"];
        for (var i = 0; i < modes.length; i++) {
            init();
            fakeChat[modes[i]] = true;
            var inbox = createTemporaryObject(inboxComponent, testCase);
            queued = [item({"text": "rm -rf the logs", "send": true}), item({"text": "second", "send": true})];
            inbox.take();
            compare(fakeChat.expanded, true, "the popup still opens");
            tryVerify(function() { return fakeChat.chatInputText.indexOf("second") >= 0; }, 3000);
            wait(600);
            compare(fakeChat.calls.filter(function(c) { return c.indexOf("send:") === 0; }).length, 0, modes[i] + ": never sent");
            verify(fakeChat.chatInputText.indexOf("rm -rf the logs") >= 0, "the text waits in the message box");
            inbox.destroy();
        }
    }

    function test_a_question_opens_the_popup_and_is_sent_in_the_open_chat() {
        var inbox = createTemporaryObject(inboxComponent, testCase);
        queued = [item({"text": "why is the sky blue?", "send": true})];
        inbox.take();
        compare(fakeChat.expanded, true, "the widget opens itself");
        tryVerify(function() { return fakeChat.calls.indexOf("send:why is the sky blue?") >= 0; }, 3000);
        compare(fakeChat.calls.indexOf("newChat:true"), -1, "the open chat is used: no mode change, no new chat");
        compare(fakeChat.currentSessionId, "open");
    }

    function test_a_send_that_throws_does_not_leave_the_inbox_busy() {
        var inbox = createTemporaryObject(inboxComponent, testCase);
        fakeChat.throwOnSend = true;
        queued = [item({"text": "first", "send": true})];
        inbox.take();
        tryVerify(function() { return fakeChat.calls.indexOf("send:first") >= 0; }, 3000);
        tryCompare(inbox, "_busy", false);
        fakeChat.throwOnSend = false;
        queued = [item({"text": "second", "send": true})];
        inbox.take();
        tryVerify(function() { return fakeChat.calls.indexOf("send:second") >= 0; }, 3000, "the next request still goes through");
    }

    function test_a_quoted_selection_fills_the_box_and_is_not_sent() {
        queued = [item({"text": "> first line\n> second line\n\n"})];
        var inbox = createTemporaryObject(inboxComponent, testCase);
        inbox.take();
        tryCompare(fakeChat, "chatInputText", "> first line\n> second line\n\n");
        compare(fakeChat.expanded, true, "the popup opens");
        verify(fakeChat.calls.indexOf("focus") >= 0);
        wait(300);
        verify(fakeChat.calls.every(c => c.indexOf("send") !== 0), "never sent by itself");
        var box = createTemporaryObject(boxComponent, testCase);
        wait(100);
        screenshot(box, "ask-inbox-quoted-selection");
    }

    function test_new_chat_is_made_first_and_files_are_attached_with_the_normal_code() {
        var inbox = createTemporaryObject(inboxComponent, testCase);
        queued = [item({"text": "summarise", "newChat": true, "files": ["/home/u/My Docs/a#1.pdf"]})];
        inbox.take();
        compare(fakeChat.calls.indexOf("newChat:true") >= 0, true);
        compare(fakeChat.currentSessionId, "fresh");
        compare(fakeChat.attached, ["file:///home/u/My%20Docs/a%231.pdf"]);
        compare(fakeChat.chatInputText, "summarise");
        compare(fakeChat.calls.indexOf("send:summarise"), -1, "not marked send: the message waits in the box");
        verify(fakeChat.calls.indexOf("focus") >= 0);
    }

    function test_files_never_send_even_when_the_request_says_send() {
        var inbox = createTemporaryObject(inboxComponent, testCase);
        queued = [item({"text": "summarise", "send": true, "files": ["/home/u/a.pdf"]})];
        inbox.take();
        compare(fakeChat.attached, ["file:///home/u/a.pdf"]);
        compare(fakeChat.chatInputText, "summarise");
        wait(500);
        compare(fakeChat.calls.indexOf("send:summarise"), -1, "waits for the user to press Enter");
    }

    function test_refused_files_are_named_in_the_chat() {
        var inbox = createTemporaryObject(inboxComponent, testCase);
        queued = [item({"text": "look", "notes": [{"reason": "hidden", "name": "id_rsa"}, {"reason": "outside", "name": "x.txt"}, {"reason": "unreadable", "name": "gone"}]})];
        inbox.take();
        compare(fakeChat.errors.length, 3);
        verify(fakeChat.errors[0].indexOf("id_rsa") >= 0 && fakeChat.errors[1].indexOf("home folder") >= 0 && fakeChat.errors[2].indexOf("readable") >= 0);
    }

    function test_files_only_open_the_popup_with_the_box_ready() {
        var inbox = createTemporaryObject(inboxComponent, testCase);
        queued = [item({"files": ["/tmp/report.pdf", "/tmp/photo.png"]})];
        inbox.take();
        compare(fakeChat.expanded, true);
        compare(fakeChat.attached.length, 2);
        compare(fakeChat.chatInputText, "");
    }

    function test_text_already_typed_is_kept_and_nothing_is_sent_over_it() {
        var inbox = createTemporaryObject(inboxComponent, testCase);
        fakeChat.chatInputText = "my draft";
        queued = [item({"text": "extra question", "send": true})];
        inbox.take();
        compare(fakeChat.chatInputText, "my draft\nextra question");
        wait(500);
        compare(fakeChat.calls.filter(function(c) { return c.indexOf("send:") === 0; }).length, 0);
    }

    function test_sending_waits_for_the_attached_files() {
        var inbox = createTemporaryObject(inboxComponent, testCase);
        fakeChat.filesReady = false;
        queued = [item({"text": "what is this?", "send": true})];
        inbox.take();
        wait(600);
        compare(fakeChat.calls.indexOf("send:what is this?"), -1, "the file is still loading");
        fakeChat.filesReady = true;
        tryVerify(function() { return fakeChat.calls.indexOf("send:what is this?") >= 0; }, 3000);
    }

    function test_the_text_stays_in_the_box_when_the_user_changes_chat_while_waiting() {
        var inbox = createTemporaryObject(inboxComponent, testCase);
        fakeChat.filesReady = false;
        queued = [item({"text": "hello", "send": true})];
        inbox.take();
        fakeChat.currentSessionId = "elsewhere";
        wait(500);
        fakeChat.filesReady = true;
        wait(500);
        compare(fakeChat.calls.filter(function(c) { return c.indexOf("send:") === 0; }).length, 0);
        compare(fakeChat.chatInputText, "hello");
    }

    function test_several_requests_are_handled_one_after_the_other() {
        var inbox = createTemporaryObject(inboxComponent, testCase);
        queued = [item({"text": "one", "send": true}), item({"text": "two", "send": true})];
        inbox.take();
        tryVerify(function() { return fakeChat.calls.indexOf("send:two") >= 0; }, 3000);
        verify(fakeChat.calls.indexOf("send:one") < fakeChat.calls.indexOf("send:two"));
    }

    function test_a_file_appearing_in_the_watched_folder_is_taken_without_polling() {
        var dir = root + "inbox-" + Date.now();
        var keep = fileComponent.createObject(null, {"location": "file://" + dir + "/keep.cfg"});
        keep.setValue("x", 1);
        keep.sync();
        keep.destroy();
        var inbox = createTemporaryObject(inboxComponent, testCase, {"directory": dir});
        tryVerify(function() { return helperCalls.length >= 1; }, 3000);   // the start-up take
        helperCalls = [];
        queued = [item({"text": "from krunner", "send": true})];
        var request = fileComponent.createObject(null, {"location": "file://" + dir + "/ask-1792998774764-ab12cd34.json"});
        request.setValue("x", 1);
        request.sync();
        request.destroy();
        tryVerify(function() { return fakeChat.calls.indexOf("send:from krunner") >= 0; }, 5000, "the new file was noticed and taken");
        compare(helperCalls[0], "ask_inbox_take");
    }

    function test_the_start_reinstalls_the_desktop_files_only_when_a_switch_is_on() {
        createTemporaryObject(inboxComponent, testCase, {"config": {"krunnerEnabled": false, "dolphinMenuEnabled": false}});
        tryVerify(function() { return helperCalls.indexOf("ask_inbox_take") >= 0; });
        compare(helperCalls.indexOf("desktop_sync"), -1);
        helperCalls = [];
        createTemporaryObject(inboxComponent, testCase, {"config": {"krunnerEnabled": true, "dolphinMenuEnabled": false, "krunnerPrefix": "ask"}});
        tryVerify(function() { return helperCalls.indexOf("desktop_sync") >= 0; });
        helperCalls = [];
        createTemporaryObject(inboxComponent, testCase, {"config": {"selectionShortcutEnabled": true}});
        tryVerify(function() { return helperCalls.indexOf("desktop_sync") >= 0; }, 3000, "only the shortcut switch is on");
    }

    function test_a_quick_action_does_not_touch_the_open_chat() {
        var inbox = createTemporaryObject(inboxComponent, testCase, {"config": {"quickActionsEnabled": false}});
        queued = [item({"text": "some words", "action": 1})];
        inbox.take();
        wait(200);
        compare(fakeChat.expanded, false, "off: nothing happens, the popup stays closed");
        compare(fakeChat.chatInputText, "");
        compare(fakeChat.calls.indexOf("newChat:true"), -1);
        helperCalls = [];
        inbox = createTemporaryObject(inboxComponent, testCase, {"config": {"quickActionsEnabled": true}});
        queued = [item({"text": "some words", "action": 1})];
        inbox.take();
        wait(200);
        compare(fakeChat.expanded, false, "a copy action runs without the popup");
        compare(fakeChat.chatInputText, "", "and never fills the message box");
        compare(fakeChat.calls.indexOf("newChat:true"), -1);
    }

    function test_a_show_in_chat_action_is_sent_in_a_new_chat() {
        var inbox = createTemporaryObject(inboxComponent, testCase, {"config": {"quickActionsEnabled": true}});
        fakeChat.chatInputText = "";
        queued = [item({"text": "a hard sentence", "action": 4})];
        inbox.take();
        compare(fakeChat.expanded, true, "Explain opens the popup");
        compare(fakeChat.calls.indexOf("newChat:true") >= 0, true);
        tryVerify(function() { return fakeChat.calls.some(c => c.indexOf("send:Explain what the text means") === 0 && c.indexOf("a hard sentence") > 0); }, 3000);
    }
}
