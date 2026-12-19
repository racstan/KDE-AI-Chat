// t9: the shared OverlayPage (Back + title, Esc, focus back to the message box) and
// IconToolButton (one name for the screen reader and the tooltip, shortcut in the tooltip).
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 600
    height: 400

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }

    FakeChat { id: chat }

    property int stops: 0
    Shortcut {
        sequence: "Esc"
        context: Qt.WindowShortcut
        onActivated: root.stops++
    }

    Chat.OverlayPage {
        id: page
        anchors.fill: parent
        chat: chat
        title: "Things"
        headerActions: [
            Chat.IconToolButton { objectName: "extra"; icon.name: "view-refresh"; text: "Reload" }
        ]
        Item { objectName: "content"; anchors.fill: parent }
    }

    Chat.OverlayPage {
        id: stepPage
        anchors.fill: parent
        chat: chat
        closeOnBack: false
        property int backs: 0
        onBack: backs++
    }

    Chat.IconToolButton {
        id: plain
        icon.name: "list-add"
        text: "New chat"
    }
    Chat.IconToolButton {
        id: withKeys
        icon.name: "list-add"
        text: "New chat"
        shortcut: "Ctrl+N"
    }
    Chat.IconToolButton {
        id: withTip
        icon.name: "edit-delete"
        text: "Remove task"
        toolTip: "Remove this task and its notes"
    }

    HarnessTestCase {
        name: "OverlayPage"
        when: windowShown

        function init() {
            page.visible = false;
            stepPage.visible = false;
            stepPage.backs = 0;
            root.stops = 0;
            chat.focusInputCount = 0;
        }

        function test_header_has_back_title_and_actions() {
            page.visible = true;
            var back = findChild(page, "overlayBack");
            verify(back);
            compare(back.Accessible.name, "Back to chat");
            verify(findChild(page, "extra").visible);
            verify(findChild(page, "content"));
            compare(page.header.visible, true);
        }

        function test_back_button_closes_and_gives_the_focus_back() {
            page.visible = true;
            findChild(page, "overlayBack").clicked();
            verify(!page.visible);
            compare(chat.focusInputCount, 1);
        }

        function test_esc_closes_and_not_the_reply() {
            page.visible = true;
            page.forceActiveFocus();
            keyClick(Qt.Key_Escape);
            verify(!page.visible);
            compare(root.stops, 0, "the chat's Esc shortcut stayed quiet");
            compare(chat.focusInputCount, 1);
        }

        function test_close_on_back_false_only_tells_the_page() {
            stepPage.visible = true;
            stepPage.forceActiveFocus();
            keyClick(Qt.Key_Escape);
            compare(stepPage.backs, 1);
            verify(stepPage.visible);
        }

        function test_icon_button_names() {
            compare(plain.display, QQC2.AbstractButton.IconOnly);
            compare(plain.Accessible.name, "New chat");
            compare(plain.toolTipText, "New chat");
            compare(withKeys.toolTipText, "New chat (Ctrl+N)");
            compare(withKeys.Accessible.name, "New chat");
            compare(withTip.Accessible.name, "Remove task");
            compare(withTip.toolTipText, "Remove this task and its notes");
            compare(withTip.Accessible.description, "Remove this task and its notes");
        }
    }
}
