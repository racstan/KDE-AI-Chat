// Small popups stay inside a narrow panel (about 300 px wide): the KDE Connect
// message (chat/KdeConnect.qml) and the "Regenerate?" question
// (chat/MessageActions.qml) wrap their text instead of running off both sides;
// a long command usage in the "/" list shrinks (chat/TemplateSuggestions.qml);
// the model picker's list stays in the window (components/ModelPicker.qml).
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat
import "../../org.kde.plasma.kdeaichat/contents/ui/components" as Components

Item {
    id: root
    width: 300
    height: 520

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(one, many, n) { return (n === 1 ? one : many).replace("%1", n); }

    FakeChat { id: chat }

    Rectangle {
        anchors.fill: parent
        color: "white"
    }

    Chat.KdeConnect {
        id: kc
        chat: chat
        resultTime: 5000
        runHelper: function(command, payload, onDone) {
            var answers = {
                "kdeconnect_installed": {"installed": true},
                "kdeconnect_devices": {"installed": true, "devices": [{"id": "aaa111", "name": "Pixel 8"}], "error": ""},
                "kdeconnect_share_text": {"ok": false, "error": "that phone is not connected right now, so nothing was sent to it; open KDE Connect on the phone and try again"}
            };
            onDone(JSON.stringify(answers[command] || {}), 0, "");
        }
    }

    Chat.ChatView {
        id: view
        anchors.fill: parent
        chat: chat
    }

    Item {
        id: suggestionsHost
        x: 10
        y: 400
        width: 280
        height: 40
        Chat.TemplateSuggestions {
            id: suggestions
            entries: []
        }
    }

    Components.ModelPicker {
        id: picker
        x: 150
        y: 20
        width: 140
        model: [{"id": "openai/a-model-with-a-long-name", "name": "A model"}]
        value: "openai/a-model-with-a-long-name"
    }

    HarnessTestCase {
        name: "NarrowPopups"

        function inOverlay(name) { return findChild(QQC2.Overlay.overlay, name); }

        // The label lies fully inside the window.
        function verifyInside(item, what) {
            var overlay = QQC2.Overlay.overlay;
            var pos = item.mapToItem(overlay, 0, 0);
            verify(pos.x >= 0, what + " starts inside the window (x " + pos.x + ")");
            verify(pos.x + item.width <= overlay.width, what + " ends inside the window (right " + (pos.x + item.width) + " of " + overlay.width + ")");
        }

        function init() {
            chat.calls = [];
            chat.plasmoid = {"configuration": {"firstRunDismissed": true, "kdeConnectEnabled": true}};
            chat.kdeConnect = kc;
            chat.messages = [{role: "user", content: "Q1", time: "10:00"},
                             {role: "assistant", model: "m", content: "A1", time: "10:00"},
                             {role: "user", content: "Q2", time: "10:01"},
                             {role: "assistant", model: "m", content: "A2", time: "10:01"}];
            wait(50);
        }

        function test_1_kde_connect_message_fits() {
            kc.installed = false;
            kc.check();
            kc.send("A1");
            var label = null;
            tryVerify(() => (label = inOverlay("kdeConnectMessage")) !== null && label.visible && label.text !== "", 2000);
            wait(50);
            verifyInside(label, "the KDE Connect message");
            verify(label.lineCount > 1, "it wraps");
            screenshot(root.Window.window.contentItem, "narrow-kdeconnect-message");
        }

        function test_2_regenerate_question_fits() {
            var delegate = view.list.itemAtIndex(1);
            verify(delegate);
            var actions = findChild(delegate, "messageActions");
            verify(actions);
            actions.regenerate("");
            var label = null;
            tryVerify(() => (label = inOverlay("regenerateConfirmText")) !== null, 2000);
            wait(50);
            verifyInside(label, "the regenerate question");
            verify(label.lineCount > 1, "it wraps");
            verifyInside(inOverlay("regenerateConfirmButton"), "the Regenerate button");
            screenshot(root.Window.window.contentItem, "narrow-regenerate-confirm");
        }

        function test_3_a_long_command_usage_does_not_widen_the_row() {
            suggestions.entries = [{"kind": "command", "name": "watch", "usage": "<url> [changed|below <price>|appears <text>]",
                                    "description": "Watch a web page for a change, a price or a text", "insert": "/watch "}];
            var list = findChild(QQC2.Overlay.overlay, "templateList");
            tryVerify(() => list !== null && list.count === 1, 2000);
            var usage = null;
            tryVerify(() => (usage = findChild(list, "suggestionUsage")) !== null && usage.width > 0, 2000);
            var right = usage.mapToItem(list, usage.width, 0).x;
            verify(right <= list.width, "the usage ends inside the list (" + right + " of " + list.width + ")");
            verify(usage.truncated, "it is shortened with …");
            compare(suggestions.describe(suggestions.entries[0]), "Watch a web page for a change, a price or a text");
            screenshot(root.Window.window.contentItem, "narrow-command-usage");
            suggestions.entries = [];
        }

        function test_4_model_picker_list_stays_in_the_window() {
            picker.open();
            tryVerify(() => picker.popupOpen, 2000);
            wait(50);
            var box = picker.popupItem.contentItem;
            var overlay = QQC2.Overlay.overlay;
            var pos = box.mapToItem(overlay, 0, 0);
            verify(pos.x >= 0, "starts inside (" + pos.x + ")");
            verify(pos.x + box.width <= overlay.width, "ends inside (" + (pos.x + box.width) + " of " + overlay.width + ")");
            picker.close();
        }
    }
}
