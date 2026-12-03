// chat/Composer.qml + chat/ComposerTools.qml: Attach, Paste, Screenshot and
// Run as task are separate buttons in a wide composer and fold into one "More"
// menu (same actions, same handlers) in a narrow one.
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 700
    height: 240

    function i18n(text) { return text; }
    function i18np(one, many, n) { return (n === 1 ? one : many).replace("%1", n); }

    FakeChat { id: chat }

    Rectangle {
        anchors.fill: parent
        color: "white"
    }

    Chat.Composer {
        id: composer
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        width: 700
        chat: chat
    }

    SignalSpy { id: attachSpy; target: composer; signalName: "attachRequested" }

    HarnessTestCase {
        name: "ComposerNarrow"

        function find(name) { return findChild(composer, name); }

        function init() {
            chat.plasmoid = {"configuration": {"firstRunDismissed": true, "screenshotEnabled": true}};
            composer.width = 700;
            composer.tools.menu.close();
            tryVerify(() => !composer.tools.menu.visible);
            attachSpy.clear();
        }

        // The menu's entries (they are not children of the composer).
        function menuItem(name) {
            var menu = composer.tools.menu;
            for (var i = 0; i < menu.count; i++)
                if (menu.itemAt(i).objectName === name)
                    return menu.itemAt(i);
            return null;
        }

        function inlineNames() {
            return ["attachButton", "pasteButton", "screenshotButton"];
        }

        function test_1_wide_shows_the_buttons_and_no_overflow() {
            verify(!composer.narrow);
            var names = inlineNames();
            for (var i = 0; i < names.length; i++)
                verify(find(names[i]).visible, names[i] + " visible");
            verify(!find("moreToolsButton").visible, "no More button");
            verify(find("sendButton").visible);
            screenshot(root, "composer-wide");
        }

        function test_1b_the_usual_500px_popup_keeps_its_buttons() {
            composer.width = 500;
            verify(!composer.narrow, "a few tools still fit beside the input at 500 px");
            verify(!composer.tools.moreButton.visible);
        }

        function test_2_narrow_folds_the_tools_into_one_menu() {
            composer.width = 360;
            verify(composer.narrow);
            var names = inlineNames();
            for (var i = 0; i < names.length; i++)
                verify(!find(names[i]).visible, names[i] + " hidden");
            var more = find("moreToolsButton");
            verify(more.visible, "More button");
            compare(more.Accessible.name, "More");
            verify(find("sendButton").visible, "Send stays");
            screenshot(root, "composer-narrow");

            mouseClick(more);
            var menu = composer.tools.menu;
            tryVerify(() => menu.visible, 1000, "menu opens");
            var shown = [];
            for (var j = 0; j < names.length; j++)
                if (menuItem(names[j] + "Item").visible)
                    shown.push(names[j]);
            compare(shown, names, "the same visible actions");
            verify(!menuItem("runAsTaskButtonItem").visible, "hidden action stays hidden in the menu");
            screenshot(root, "composer-narrow-menu");
            menu.close();
        }

        function test_3_menu_attach_does_what_the_button_does() {
            mouseClick(find("attachButton"));
            compare(attachSpy.count, 1, "button");
            composer.width = 360;
            composer.tools.menu.popup(find("moreToolsButton"));
            menuItem("attachButtonItem").triggered();
            compare(attachSpy.count, 2, "menu item");
            composer.tools.menu.close();
        }

        function test_4_hidden_actions_leave_no_empty_overflow() {
            chat.plasmoid = {"configuration": {"firstRunDismissed": true}};
            composer.width = 360;
            verify(find("moreToolsButton").visible, "attach and paste are always there");
            verify(!menuItem("screenshotButtonItem").visible);
        }
    }
}
