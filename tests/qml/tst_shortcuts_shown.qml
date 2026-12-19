// t11: shortcuts are shown where people look for them (tooltips, the More menu and a
// "Keyboard shortcuts" page), and one reduced-motion check (chat/Motion.js).
import QtQuick
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat
import "../../org.kde.plasma.kdeaichat/contents/ui/chat/Motion.js" as Motion
import "../../org.kde.plasma.kdeaichat/contents/ui/chat/ShortcutList.js" as ShortcutList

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

    FakeChat {
        id: chat
        property var prefs: ({"chatShortcuts": "{\"newChat\": \"Ctrl+Alt+N\"}", "showPinButton": true, "showSettingsButton": true,
                              "showNewChatButton": true, "showInfoButton": true})
    }

    Chat.ChatHeader {
        id: header
        chat: chat
        width: parent.width
    }

    Chat.ShortcutsPage {
        id: page
        anchors.fill: parent
        chat: chat
    }

    HarnessTestCase {
        name: "ShortcutsShown"
        when: windowShown

        function test_1_tooltips_carry_the_keys_in_use() {
            compare(findChild(header, "newChatButton").toolTipText, "New chat (Ctrl+Alt+N)", "the changed key");
            compare(findChild(header, "infoButton").toolTipText, "Chat info (Ctrl+I)");
            compare(findChild(header, "newChatButton").Accessible.name, "New chat", "the name stays short");
        }

        function test_2_more_menu_shows_keys_and_has_the_shortcuts_page() {
            var menu = findChild(header, "moreButton").menu;
            var keys = [];
            var shortcutsItem = null;
            for (var i = 0; i < menu.count; i++) {
                var item = menu.itemAt(i);
                if (item && item.shortcut !== undefined && item.shortcut !== "")
                    keys.push(item.shortcut);
                if (item && item.objectName === "shortcutsItem")
                    shortcutsItem = item;
            }
            compare(keys, ["PgUp", "Up", "Down", "PgDown"]);
            verify(shortcutsItem, "Keyboard shortcuts is in the menu");
            var asked = 0;
            header.shortcutsRequested.connect(function() { asked++; });
            shortcutsItem.triggered();
            compare(asked, 1);
        }

        function test_3_the_page_lists_every_shortcut() {
            page.openPage();
            verify(page.visible);
            var rows = findChildren(page, "shortcutRow");
            compare(rows.length, ShortcutList.shortcuts.length);
            compare(rows[0].Accessible.name, "New chat: Ctrl+Alt+N");
            screenshot(root, "shortcuts-page");
            keyClick(Qt.Key_Escape);
            verify(!page.visible);
        }

        function test_4_one_reduced_motion_check() {
            verify(Motion.reduced({"longDuration": 0}));
            verify(Motion.reduced(null));
            verify(!Motion.reduced({"longDuration": 200}));
        }
    }
}
