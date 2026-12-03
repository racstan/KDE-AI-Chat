// Fixes from docs/plan/ui-ux-audit.md, offscreen: the accent button's text comes from the
// selection colours (#1), the rename row shows the chat's current name each time it opens and
// Esc cancels it (#7), and Esc closes the task list overlay (#8).
import QtQuick
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 560
    height: 700

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(one, many, n) { return (n === 1 ? one : many).replace("%1", n); }

    Item {
        id: selection
        Kirigami.Theme.colorSet: Kirigami.Theme.Selection
        Kirigami.Theme.inherit: false
    }

    Column {
        Chat.PrimaryButton { id: onButton; text: "Send" }
        Chat.PrimaryButton { id: offButton; text: "Send"; enabled: false }
    }

    QtObject {
        id: renameChat
        property bool historyOnlyMode: false
        property bool renamingCurrentChat: false
        property string currentChatRenameDraft: ""
        property string renamed: ""
        function renameCurrentSession(name) { renamed = name; }
    }

    Chat.RenameRow { id: renameRow; y: 100; width: root.width; chat: renameChat }

    QtObject {
        id: taskChat
        property QtObject plasmoid: QtObject {
            property QtObject configuration: QtObject { property bool backgroundTasksEnabled: true }
        }
        function switchSession(id) {}
    }
    Chat.TaskList { id: taskList; width: root.width; height: root.height; chat: taskChat; tasks: null }

    HarnessTestCase {
        name: "UiAuditFixes"

        function startRename(name) {
            renameChat.currentChatRenameDraft = name;
            renameChat.renamingCurrentChat = true;
            wait(10);
            return renameRow.children[0];
        }

        function test_1_accent_button_text_uses_the_selection_colours() {
            compare(String(onButton.foreground), String(selection.Kirigami.Theme.textColor));
            compare(String(offButton.foreground), String(offButton.offText));
            verify(String(offButton.offText) !== String(selection.Kirigami.Theme.textColor));
            verify(String(offButton.fill) !== String(offButton.accent), "disabled is a neutral fill, not a faded accent");
        }

        function test_2_rename_row_shows_the_current_name_each_time() {
            var field = startRename("First chat");
            compare(field.text, "First chat");
            verify(field.activeFocus, "the field takes the focus");
            keyClick(Qt.Key_X);
            compare(renameChat.currentChatRenameDraft, "x", "the selected name is replaced as you type");
            keyClick(Qt.Key_Escape);
            verify(!renameChat.renamingCurrentChat, "Esc cancels");
            compare(renameChat.renamed, "", "nothing was saved");
            field = startRename("Second chat");
            compare(field.text, "Second chat", "not the text typed last time");
            keyClick(Qt.Key_Return);
            compare(renameChat.renamed, "Second chat");
        }

        function test_3_esc_closes_the_task_list() {
            renameChat.renamingCurrentChat = false;
            taskList.openList();
            verify(taskList.visible);
            verify(taskList.activeFocus);
            keyClick(Qt.Key_Escape);
            verify(!taskList.visible);
        }
    }
}
