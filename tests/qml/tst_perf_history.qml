// Performance budget: opening the history (the ⏲ button, chat/ChatBody.qml + chat/SessionList.qml)
// with 80 chats. Measured from setting chat.historyOnlyMode until the first frame at which the list
// is on screen at its full width (in a wide popup the panel slides in; that slide counts too).
// Budget: 120 ms in a narrow popup (the list replaces the chat), 250 ms in a wide one (with the slide).
// The list is built in the background 1.5 s after the chat opens (chat/ChatBody.qml), so the test waits
// for that first. Numbers are printed as "PERF ..." lines.
import QtQuick
import QtQuick.Layouts
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 760
    height: 640

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(one, many, n) { return (n === 1 ? one : many).replace("%1", n); }

    FakeChat { id: chat }

    Rectangle {
        anchors.fill: parent
        color: Kirigami.Theme.backgroundColor
    }

    Chat.ChatBody {
        id: body
        chat: chat
        anchors.fill: parent
    }

    property var settledCheck: null
    property real settledAt: 0

    Connections {
        target: root.Window.window
        function onFrameSwapped() {
            if (root.settledCheck && root.settledAt === 0 && root.settledCheck())
                root.settledAt = Date.now();
        }
    }

    TestCase {
        name: "PerfHistory"
        when: windowShown

        function initTestCase() {
            var now = Date.now();
            var list = [];
            for (var i = 0; i < 80; i++)
                list.push({"value": "c" + i, "text": "Chat number " + i + " about something long enough to elide", "count": 10 + i,
                           "updatedAt": now - i * 3600000 * 9, "source": i % 5 === 0 ? "opencode" : ""});
            chat.sessions = list;
            chat.currentSessionId = "c3";
            chat.messages = [{"role": "user", "content": "Hi", "time": "10:00"}];
            wait(2000); // the history is built in the background (chat/ChatBody.qml)
        }

        function measure(label, width, budget) {
            chat.historyOnlyMode = false;
            root.width = width;
            wait(400);
            settledAt = 0;
            settledCheck = function() {
                var list = body.sessionList;
                return !!list && list.visible && body.historyPane.width >= body.historyPane.Layout.preferredWidth - 0.5 && list.width > 0;
            };
            var start = Date.now();
            chat.historyOnlyMode = true;
            tryVerify(function() { return root.settledAt > 0; }, 3000);
            var ms = root.settledAt - start;
            console.warn("PERF history-open " + label + " " + ms + " ms");
            settledCheck = null;
            chat.historyOnlyMode = false;
            wait(400);
            verify(ms <= budget, label + ": " + ms + " ms > " + budget + " ms");
        }

        function test_narrow() { measure("narrow", 520, 120); }
        function test_narrow_again() { measure("narrow again", 520, 120); }
        function test_wide() { measure("wide", 900, 250); }
    }
}
