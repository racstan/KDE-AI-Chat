// Direct mode: the context limit never makes the request start with an assistant message
// (chat/DirectRequest.qml, limitContextMessages).
import QtQuick
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 200
    height: 200

    function i18n(text) { return text; }

    QtObject {
        id: chat
        property var plasmoid: QtObject { property var configuration: ({"contextMessageLimit": 5}) }
        property var sessions: []
        property string currentSessionId: "s1"
        property var messages: []
        function getSessionProperty(id, key, fallback) { return fallback; }
        property var walletApiKeys: ({})
        property var streamBuffer: QtObject {}
        property var imageStore: QtObject {}
        property var wallet: QtObject { property bool usable: true }
    }
    Chat.DirectRequest { id: direct; chat: chat }

    function conversation(n) {
        var list = [];
        for (var i = 0; i < n; i++)
            list.push({"role": i % 2 === 0 ? "user" : "assistant", "content": "m" + i});
        return list;
    }

    HarnessTestCase {
        name: "ContextLimit"

        function test_reply_limit() {
            chat.plasmoid.configuration = {"replyLimit": 0};
            compare(direct.responseMaxTokens("s1", "openai", "http://localhost:1234/v1"), -1, "your own server: no limit");
            compare(direct.responseMaxTokens("s1", "openai", "https://api.example.com/v1"), 4096);
            chat.plasmoid.configuration = {"replyLimit": 32000};
            compare(direct.responseMaxTokens("s1", "openai", "https://api.example.com/v1"), 32000);
            verify(direct.cutOffText(4096) !== direct.cutOffText(-1));
        }
        function test_limit_cuts_on_a_user_message() {
            chat.plasmoid.configuration = {"contextMessageLimit": 5};
            // u,a,u,a,u,a,u with a limit of 5 would keep a,u,a,u,a,u
            var kept = direct.limitContextMessages(root.conversation(7));
            compare(kept[0].role, "user");
            compare(kept[kept.length - 1].content, "m6");
            compare(kept.length, 5);
        }
        function test_all_messages_kept_when_under_the_limit() {
            chat.plasmoid.configuration = {"contextMessageLimit": 50};
            compare(direct.limitContextMessages(root.conversation(7)).length, 7);
        }
        function test_the_size_cut_also_starts_on_a_user_message() {
            chat.plasmoid.configuration = {"contextMessageLimit": -1};
            var list = root.conversation(6);
            var big = new Array(3000001).join("x");
            list[1].content = big;     // 3 MB each: the 6 MB cut lands on an assistant message
            list[3].content = big;
            list[5].content = big;
            var kept = direct.limitContextMessages(list);
            verify(kept.length > 0);
            compare(kept[0].role, "user");
        }
    }
}
