// Ask about my screen (chat/ScreenshotCapture.qml and its button in chat/Composer.qml): the button is hidden while
// the switch is off, closes the popup, asks the helper for a picture of the window and attaches it without sending.
import QtQuick
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 700
    height: 240

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(one, many, n) { return (n === 1 ? one : many).replace("%1", n); }

    FakeChat { id: chat }

    Chat.Composer {
        id: composer
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        chat: chat
    }

    HarnessTestCase {
        name: "Screenshot"

        property var helperCalls: []
        property string answer: ""

        function init() {
            chat.calls = [];
            chat.expanded = true;
            chat.plasmoid = {"configuration": {"firstRunDismissed": true, "screenshotEnabled": true}};
            helperCalls = [];
            composer.screenshotCapture.settleDelay = 10;
            composer.screenshotCapture.runHelper = function(command, payload, onDone) {
                helperCalls.push(command + ":" + payload.mode);
                onDone(answer, 0, "");
            };
        }

        function test_1_button_follows_the_switch_and_is_named() {
            var button = findChild(composer, "screenshotButton");
            verify(button, "button exists");
            verify(button.visible);
            verify(button.Accessible.name !== "");
            chat.plasmoid = {"configuration": {"firstRunDismissed": true, "screenshotEnabled": false}};
            verify(!button.visible, "hidden when the switch is off");
            chat.plasmoid = {"configuration": {"firstRunDismissed": true}};
            verify(!button.visible, "hidden by default");
        }

        function test_2_picture_is_attached_and_nothing_is_sent() {
            answer = JSON.stringify({"type": "screenshot", "ok": true, "path": "/run/user/1000/kdeaichat_shot_1-ab.png", "error": "", "code": ""});
            composer.screenshotCapture.capture();
            verify(!chat.expanded, "the popup closes first");
            tryVerify(() => chat.expanded, 2000, "and opens again");
            compare(helperCalls, ["screenshot_take:window"]);
            var attach = chat.calls.filter(c => c.name === "attach");
            compare(attach.length, 1);
            compare(attach[0].args[0], "file:///run/user/1000/kdeaichat_shot_1-ab.png");
            compare(chat.calls.filter(c => c.name === "send").length, 0);
            verify(!composer.screenshotCapture.busy);
        }

        function test_3_a_failure_is_shown_not_swallowed() {
            answer = JSON.stringify({"type": "screenshot", "ok": false, "path": "", "error": "Spectacle is not installed.", "code": "no-spectacle"});
            composer.screenshotCapture.capture();
            tryVerify(() => chat.calls.some(c => c.name === "error"), 2000);
            compare(chat.calls.filter(c => c.name === "error")[0].args[0], "Spectacle is not installed.");
            compare(chat.calls.filter(c => c.name === "attach").length, 0);
            verify(chat.expanded);
        }

        function test_4_switch_off_does_nothing() {
            chat.plasmoid = {"configuration": {"firstRunDismissed": true, "screenshotEnabled": false}};
            composer.screenshotCapture.capture();
            wait(100);
            compare(helperCalls.length, 0);
            verify(chat.expanded);
        }
    }
}
