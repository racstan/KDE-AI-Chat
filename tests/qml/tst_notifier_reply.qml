// Reply from a notification (chat/NotifierReply.qml): who gets the reply box, and where the typed
// text goes. The chat is a recorder: nothing is sent anywhere.
import QtQuick
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 200
    height: 100

    function i18n(text) { return text; }

    property var opened: []
    property var log: []

    QtObject {
        id: fakeChat
        property var plasmoid: QtObject { property var configuration: QtObject { property bool notificationReplyEnabled: true } }
        property string currentSessionId: "c1"
        property bool loading: false
        property string chatInputText: ""
        property var attachedFiles: []
        property var known: ["c1", "c2"]
        function sessionIndexById(id) { return known.indexOf(id); }
        function switchSession(id) { root.log.push("switch " + id); currentSessionId = id; }
        function sendMessage() { root.log.push("send " + currentSessionId + ": " + chatInputText + " / " + attachedFiles.length); }
    }

    Chat.NotifierReply {
        id: reply
        chat: fakeChat
        host: QtObject { function openChat(id) { root.opened.push(id); } }
    }

    // A stand-in for a Notification and its replyAction.
    Component {
        id: fakeNotification
        QtObject {
            property var replyAction: QtObject {
                property string label: ""
                property string placeholderText: ""
                property string submitButtonText: ""
                property int fallbackBehavior: -1
                signal replied(string text)
                signal activated()
            }
        }
    }

    // Records what a finished reply and an error send, with the real Notifier.
    property var sent: []
    Chat.Notifier {
        id: notifier
        sender: function(title, text, chatId, isError, readText, canReply) { root.sent.push({"isError": isError, "canReply": canReply}); }
    }

    TestCase {
        name: "NotifierReply"
        when: windowShown

        function init() {
            root.opened = [];
            root.log = [];
            root.sent = [];
            fakeChat.plasmoid.configuration.notificationReplyEnabled = true;
            fakeChat.currentSessionId = "c1";
            fakeChat.loading = false;
            fakeChat.chatInputText = "my draft";
            fakeChat.attachedFiles = ["a"];
        }

        function test_finished_reply_may_reply_error_may_not() {
            notifier.replyFinished("c1", "Chat", "Hello");
            notifier.failed("c1", "Chat", "boom");
            compare(root.sent.length, 2);
            compare(root.sent[0].canReply, true);
            verify(root.sent[1].canReply !== true);
        }

        function test_attach_adds_the_reply_box() {
            var n = createTemporaryObject(fakeNotification, root);
            reply.attach(n, "c1", true);
            compare(n.replyAction.label, "Reply…");
            compare(n.replyAction.submitButtonText, "Send");
            verify(n.replyAction.fallbackBehavior >= 0);
        }

        function test_no_reply_box_for_incognito_error_or_when_off() {
            var n = createTemporaryObject(fakeNotification, root);
            reply.attach(n, "s-incognito-1", true);
            compare(n.replyAction.label, "");
            reply.attach(n, "c1", false);
            compare(n.replyAction.label, "");
            fakeChat.plasmoid.configuration.notificationReplyEnabled = false;
            reply.attach(n, "c1", true);
            compare(n.replyAction.label, "");
            reply.deliver("c1", "hi");
            compare(root.log.length, 0);
        }

        function test_reply_goes_into_that_chat_and_keeps_the_draft() {
            var n = createTemporaryObject(fakeNotification, root);
            reply.attach(n, "c2", true);
            n.replyAction.replied("  thanks  ");
            compare(root.log, ["switch c2", "send c2: thanks / 0"]);
            compare(fakeChat.chatInputText, "my draft");
            compare(fakeChat.attachedFiles.length, 1);
        }

        function test_reply_in_the_open_chat_does_not_switch() {
            verify(reply.deliver("c1", "ok"));
            compare(root.log, ["send c1: ok / 0"]);
        }

        function test_empty_reply_is_ignored() {
            verify(!reply.deliver("c1", "   "));
            compare(root.log.length, 0);
        }

        function test_busy_chat_keeps_the_text_in_the_box() {
            fakeChat.loading = true;
            verify(!reply.deliver("c1", "later"));
            compare(root.log.length, 0);
            compare(root.opened, ["c1"]);
            compare(fakeChat.chatInputText, "later");
        }

        function test_open_incognito_chat_is_not_left() {
            fakeChat.currentSessionId = "s-incognito-9";
            verify(!reply.deliver("c2", "x"));
            compare(root.log.length, 0);
            compare(root.opened, ["c2"]);
        }

        function test_incognito_target_is_refused() {
            verify(!reply.deliver("s-incognito-1", "x"));
            compare(root.log.length, 0);
            compare(root.opened.length, 0);
        }
    }
}
