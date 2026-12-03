// chat/ContextRing.qml: the circle by the message box shows the last reply's context numbers, hides
// without them or when Settings › Features › Context use is off.
import QtQuick
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 520
    height: 200

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(one, many, n) { return (n === 1 ? one : many).replace("%1", n); }
    function i18nc(context, text) { return i18n.apply(null, Array.prototype.slice.call(arguments, 1)); }

    FakeChat { id: chat }

    Rectangle { anchors.fill: parent; color: Kirigami.Theme.backgroundColor }

    Chat.Composer {
        id: composer
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        chat: chat
    }

    HarnessTestCase {
        name: "ContextRing"

        function ring() { return findChild(composer, "contextRing"); }
        function reply(used, limit, model) { return {"role": "assistant", "content": "ok", "model": model || "m", "context": {"used": used, "limit": limit}}; }

        function init() {
            chat.plasmoid = {"configuration": {"firstRunDismissed": true}};
            chat.messages = [];
        }

        function test_hidden_until_a_reply_reports_tokens() {
            verify(ring() !== null);
            compare(ring().visible, false);
            chat.messages = [{"role": "user", "content": "hi"}, {"role": "assistant", "content": "x"}];
            compare(ring().visible, false, "a reply without numbers shows nothing");
            chat.messages = [{"role": "user", "content": "hi"}, reply(32000, 128000, "openai/gpt-5")];
            verify(ring().visible);
            compare(ring().share, 0.25);
            compare(ring().summary, "Context: 32k of 128k tokens used (25%).\nAs the service counted it for the last reply, from openai/gpt-5.");
            compare(ring().level, "normal");
            screenshot(root, "context-ring-quarter");
        }

        function test_levels_and_unknown_size() {
            chat.messages = [reply(118000, 128000)];
            compare(ring().level, "full");
            verify(ring().summary.indexOf("Nearly full") >= 0);
            screenshot(root, "context-ring-full");
            chat.messages = [reply(100000, 128000)];
            compare(ring().level, "high");
            chat.messages = [reply(5400, 0)];
            verify(ring().visible);
            compare(ring().share, 0);
            compare(ring().summary.split("\n")[0], "Context: 5.4k tokens used. The model's context size isn't known.");
            compare(findChild(composer, "contextCount").visible, true, "the count shows instead of an empty ring");
            compare(findChild(composer, "contextCount").text, "5.4k tok", "with its unit");
            screenshot(root, "context-ring-unknown-size");
        }

        function test_feature_switch_hides_it() {
            chat.messages = [reply(1000, 8000)];
            verify(ring().visible);
            chat.plasmoid = {"configuration": {"firstRunDismissed": true, "contextRingEnabled": false}};
            compare(ring().visible, false);
        }
    }
}
