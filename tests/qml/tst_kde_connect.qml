// KDE Connect "Send to phone" (chat/KdeConnect.qml and its button in chat/MessageActions.qml): the button is
// hidden while the switch is off or kdeconnect-cli is missing; one phone gets the text at once, several are offered
// in a chooser, none gives a plain message. The helper is a stub: nothing is shared.
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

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

    FakeChat { id: chat }

    Chat.KdeConnect {
        id: kc
        chat: chat
        resultTime: 200
        runHelper: function(command, payload, onDone) {
            tester.calls.push({"command": command, "payload": payload});
            onDone(JSON.stringify(tester.answers[command] || {}), 0, "");
        }
    }

    Chat.ChatView {
        id: view
        anchors.fill: parent
        chat: chat
    }

    HarnessTestCase {
        id: tester
        name: "KdeConnect"

        property var calls: []
        property var answers: ({})
        readonly property var phone1: ({"id": "aaa111", "name": "Pixel 8"})
        readonly property var phone2: ({"id": "bbb_222", "name": "Tablet"})

        function configure(on, installed, devices) {
            answers = {"kdeconnect_installed": {"installed": installed},
                       "kdeconnect_devices": {"installed": installed, "devices": devices, "error": ""},
                       "kdeconnect_share_text": {"ok": true, "error": ""}};
            calls = [];
            chat.plasmoid = {"configuration": {"firstRunDismissed": true, "kdeConnectEnabled": on}};
            kc.installed = false;
            kc.check();
        }

        function init() {
            chat.kdeConnect = kc;
            chat.messages = [{role: "user", content: "Question", time: "10:00"},
                             {role: "assistant", model: "m", content: "The answer", time: "10:00"}];
            wait(50);
        }

        // The popup's items hang under the window's overlay, not under the component.
        function inPopup(name) { return findChild(QQC2.Overlay.overlay, name); }

        function button(index) {
            var delegate = view.list.itemAtIndex(index);
            verify(delegate, "delegate " + index);
            var actions = findChild(delegate, "messageActions");
            verify(actions);
            tryCompare(actions, "built", actions.buttonCount, 3000);
            return actions.shownMenuActions("sendToPhoneButton");  // a ⋮ entry (t8)
        }

        function test_1_hidden_while_off_and_without_the_binary() {
            configure(false, true, []);
            verify(!kc.available);
            compare(button(1), null, "off: no button");
            compare(tester.calls.length, 0, "off: the helper is not even asked");
            configure(true, false, []);
            verify(!kc.available);
            compare(button(1), null, "no kdeconnect-cli: no button");
        }

        function test_2_shown_on_replies_and_own_messages_when_on() {
            configure(true, true, []);
            tryVerify(() => kc.available);
            tryVerify(() => button(1) !== null);
            verify(button(0) !== null, "also on your own message");
            verify(button(1).text !== "");
        }

        function test_3_one_phone_gets_it_at_once() {
            configure(true, true, [phone1]);
            tryVerify(() => button(1) !== null);
            button(1).trigger();
            compare(calls.map(c => c.command), ["kdeconnect_installed", "kdeconnect_devices", "kdeconnect_share_text"]);
            compare(calls[2].payload, {"device": "aaa111", "text": "The answer"});
            var label = inPopup("kdeConnectMessage");
            tryCompare(label, "text", "Sent to Pixel 8.");
            tryCompare(kc, "mode", "", 3000);
        }

        function test_4_several_phones_are_offered_a_choice() {
            configure(true, true, [phone1, phone2]);
            tryVerify(() => button(0) !== null);
            button(0).trigger();
            compare(calls.length, 2, "nothing is shared before a phone is chosen");
            tryCompare(kc, "mode", "choose");
            var first = inPopup("kdeConnectDevice-aaa111");
            var second = inPopup("kdeConnectDevice-bbb_222");
            verify(first && second);
            compare(second.text, "Tablet");
            screenshot(root, "kde-connect-chooser");
            second.clicked();
            compare(calls[2], {"command": "kdeconnect_share_text", "payload": {"device": "bbb_222", "text": "Question"}});
            tryCompare(inPopup("kdeConnectMessage"), "text", "Sent to Tablet.");
        }

        function test_5_no_phone_says_so() {
            configure(true, true, []);
            tryVerify(() => button(1) !== null);
            button(1).trigger();
            tryCompare(inPopup("kdeConnectMessage"), "text", "No phone is connected. Pair one in the KDE Connect app.");
            verify(!calls.some(c => c.command === "kdeconnect_share_text"));
        }

        function test_6_a_failure_is_shown() {
            configure(true, true, [phone1]);
            answers["kdeconnect_share_text"] = {"ok": false, "error": "that phone is not connected right now"};
            tryVerify(() => button(1) !== null);
            button(1).trigger();
            tryCompare(inPopup("kdeConnectMessage"), "text", "that phone is not connected right now");
        }
    }
}
