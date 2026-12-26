// chat/Composer.qml: chat.focusInput() reaches the input (problem 9), and
// typing then Enter or the Send button sends the text.
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 520
    height: 240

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

    QQC2.TextField {
        id: elsewhere
        width: 100
    }

    Chat.Composer {
        id: composer
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        chat: chat
    }

    HarnessTestCase {
        name: "Composer"

        function findSend(item) {
            if (item.objectName === "sendButton")
                return item;
            for (var i = 0; i < item.children.length; i++) {
                var found = findSend(item.children[i]);
                if (found)
                    return found;
            }
            return null;
        }

        function find(name) { return findChild(composer, name); }

        function init() {
            chat.calls = [];
            chat.loading = false;
            chat.currentStreamIndex = -1;
            chat.chatInputText = "";
            chat.messages = [];
            elsewhere.forceActiveFocus();
            tryVerify(() => elsewhere.activeFocus);
        }

        function test_1_registers_with_the_chat() {
            verify(chat.composerRef === composer);
        }

        function test_2_focusInput_focuses_the_input() {
            verify(!composer.input.activeFocus);
            chat.focusInput();
            tryVerify(() => composer.input.activeFocus, 1000, "the composer input has focus");
        }

        function test_3_type_and_enter_sends() {
            chat.focusInput();
            tryVerify(() => composer.input.activeFocus);
            keyClick("h");
            keyClick("i");
            compare(chat.chatInputText, "hi");
            keyClick(Qt.Key_Return);
            compare(chat.calls.length, 1);
            compare(chat.calls[0].name, "send");
            compare(chat.calls[0].args[0], "hi");
            compare(composer.input.text, "", "the input is cleared after sending");
        }

        function test_3b_long_text_scrolls() {
            var box = find("composerScroll");
            var lines = [];
            for (var i = 0; i < 40; i++)
                lines.push("line " + i);
            composer.input.text = lines.join("\n");
            tryVerify(() => composer.input.height > box.height, 1000, "the text is taller than the box");
            verify(box.height <= Kirigami.Units.gridUnit * 7 + 1, "the box stops growing");
            composer.input.cursorPosition = 0;
            tryCompare(box.contentItem, "contentY", 0);
            mouseWheel(box, box.width / 2, box.height / 2, 0, -240);
            tryVerify(() => box.contentItem.contentY > 0, 1000, "the wheel scrolls the text");
            wait(500);  // the wheel scrolls smoothly: let it finish, or it goes on into the next tests
            composer.input.cursorPosition = composer.input.text.length;
            tryVerify(() => box.contentItem.contentY >= composer.input.height - box.height - 2, 1000, "the box follows the cursor");
            screenshot(root, "composer-long-text");
            composer.input.text = "";
            tryCompare(box.contentItem, "contentY", 0);
        }

        function test_4_send_button_sends() {
            var send = findSend(composer);
            verify(send, "send button found");
            verify(!send.enabled, "nothing to send yet");
            chat.focusInput();
            tryVerify(() => composer.input.activeFocus);
            keyClick("o");
            keyClick("k");
            tryVerify(() => send.enabled);
            screenshot(root, "composer-typed");
            mouseClick(send);
            compare(chat.calls.length, 1);
            compare(chat.calls[0].args[0], "ok");
            compare(composer.input.text, "");
        }

        function test_5_while_a_reply_is_written_send_says_queue_and_stop_is_a_labelled_button() {
            var send = find("sendButton");
            var stop = find("stopButton");
            compare(send.text, "Send");
            verify(!stop.visible);
            chat.loading = true;
            compare(send.text, "Queue");
            verify(stop.visible);
            compare(stop.text, "Stop");
            compare(String(stop.icon.name), "media-playback-stop");
            verify(stop.Accessible.name !== "");
            chat.focusInput();
            tryVerify(() => composer.input.activeFocus);
            keyClick("a");
            tryVerify(() => send.enabled, 1000);
            mouseClick(send);
            compare(chat.calls[0].name, "send", "Queue sends (the widget queues it)");
            chat.calls = [];
            mouseClick(stop);
            compare(chat.calls.length, 1);
            compare(chat.calls[0].name, "stop");
            screenshot(root, "composer-streaming");
        }

        function test_6_the_composer_does_not_move_when_a_reply_starts() {
            var before = composer.height;
            var inputY = composer.input.mapToItem(root, 0, 0).y;
            chat.loading = true;
            wait(50);
            compare(composer.height, before, "same height while thinking");
            compare(composer.input.mapToItem(root, 0, 0).y, inputY, "the input stays where it was");
            chat.currentStreamIndex = 3;
            chat.streamingResponse = true;
            wait(50);
            compare(composer.input.mapToItem(root, 0, 0).y, inputY);
            chat.loading = false;
            chat.currentStreamIndex = -1;
            chat.streamingResponse = false;
            wait(50);
            compare(composer.input.mapToItem(root, 0, 0).y, inputY);
        }

        function test_7_the_status_line_says_what_is_going_on() {
            var text = find("statusText");
            var spinner = find("statusSpinner");
            verify(text.text.indexOf("Enter sends") === 0, "idle: the keys that work");
            verify(!spinner.running);
            chat.loading = true;
            verify(text.text.indexOf("Thinking") === 0, text.text);
            verify(text.text.indexOf("Esc") > 0, "says how to stop");
            verify(spinner.running, "a spinner before the reply has started");
            chat.currentStreamIndex = 1;
            verify(text.text.indexOf("Writing") === 0, text.text);
            verify(!spinner.running, "the reply has its own spinner next to its name");
        }

        function test_7b_the_key_hint_is_only_in_a_new_empty_chat() {
            var text = find("statusText");
            verify(text.text.indexOf("Enter sends") === 0, "a new chat explains the keys");
            chat.messages = [{role: "user", content: "hi"}];
            compare(text.text, "", "never in a chat that has messages");
            chat.loading = true;
            verify(text.text.indexOf("Thinking") === 0, "the other statuses still show");
            chat.loading = false;
            chat.messages = [];
            verify(text.text.indexOf("Enter sends") === 0, "back in an empty chat");
        }

        function test_7c_there_is_no_model_line_above_the_message_box() {
            verify(!find("composerBar"), "the model line lives in the Chat info panel now");
            var text = find("statusText");
            var input = composer.input;
            var statusBottom = text.mapToItem(root, 0, text.height).y;
            var inputTop = input.mapToItem(root, 0, 0).y;
            verify(inputTop >= statusBottom - 1, "the input follows the status line");
            verify(inputTop - statusBottom < Kirigami.Units.gridUnit * 1.5, "with no extra row between them");
            screenshot(root, "composer-no-model-line");
            chat.loading = true;
            verify(text.text.indexOf("Thinking") === 0);
        }

        function test_8_icon_buttons_have_accessible_names() {
            var names = [];
            function walk(item) {
                if (item.icon !== undefined && item.icon.name !== undefined && (item.text === "" || item.display === 0 /* IconOnly */))
                    names.push(item);
                for (var i = 0; i < item.children.length; i++) walk(item.children[i]);
            }
            walk(composer);
            verify(names.length >= 2, "found the icon-only buttons");
            for (var i = 0; i < names.length; i++)
                verify(names[i].Accessible.name !== "", "icon button " + names[i].icon.name + " has an accessible name");
        }
    }
}
