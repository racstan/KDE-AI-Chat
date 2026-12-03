// Audit U38/U40: closing an overlay (background tasks, ACP sessions, Chat info) gives the
// keyboard focus back to the message box, and Esc in Chat info closes it without reaching the chat's
// own Esc shortcut (which stops a running reply).
import QtQuick
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui" as Ui
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 760
    height: 600

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(one, many, n) { return (n === 1 ? one : many).replace("%1", n); }

    FakeChat { id: chat }

    // The chat's own Esc shortcut, as chat/ChatShortcuts.qml has it: it must not fire while Chat info has the focus.
    property int stops: 0
    Shortcut {
        sequence: "Esc"
        context: Qt.WindowShortcut
        onActivated: root.stops++
    }

    Chat.TaskList { id: taskList; anchors.fill: parent; chat: chat }
    Chat.AcpSessionList { id: acpList; anchors.fill: parent; chat: chat }
    Ui.ChatSettingsDialog { id: dialog; rootRef: chat; hostItem: root }

    HarnessTestCase {
        name: "OverlayFocus"
        when: windowShown

        function init() {
            taskList.visible = false;
            acpList.visible = false;
            dialog.close();
            root.stops = 0;
            chat.focusInputCount = 0;
        }

        function test_task_list_gives_the_focus_back() {
            taskList.openList();
            verify(taskList.activeFocus);
            keyClick(Qt.Key_Escape);
            verify(!taskList.visible);
            compare(chat.focusInputCount, 1);
            compare(root.stops, 0);
        }

        function test_acp_list_gives_the_focus_back() {
            acpList.visible = true;
            acpList.forceActiveFocus();
            keyClick(Qt.Key_Escape);
            verify(!acpList.visible);
            compare(chat.focusInputCount, 1);
        }

        function test_chat_info_esc_closes_it_and_not_the_reply() {
            dialog.toggleForSession("a");
            tryVerify(function() { return dialog.visible; });
            dialog.forceActiveFocus();
            keyClick(Qt.Key_Escape);
            verify(!dialog.visible);
            compare(root.stops, 0, "the chat's Esc shortcut stayed quiet");
            verify(chat.focusInputCount >= 1);
        }
    }
}
