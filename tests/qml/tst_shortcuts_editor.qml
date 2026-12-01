// Settings → Appearance, the keyboard shortcuts editor (config/ShortcutsEditor.qml): one row each, a changed key
// is saved as JSON and shows a Reset button, Reset puts the default back, and a key that two shortcuts share or
// that the chat itself uses gets a warning.
import QtQuick
import QtTest

Item {
    id: root
    width: 820
    height: 1400

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }

    Rectangle {
        anchors.fill: parent
        color: "white"
    }

    HarnessTestCase {
        id: testCase
        name: "ShortcutsEditor"

        readonly property url uiDir: Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/")
        property var editor: null

        function open(value) {
            var component = Qt.createComponent(uiDir + "config/ShortcutsEditor.qml");
            verify(component.status === Component.Ready, component.errorString());
            editor = component.createObject(root, {"width": 700, "value": value || ""});
            verify(editor !== null);
            return editor;
        }

        function cleanup() {
            if (editor)
                editor.destroy();
            editor = null;
        }

        function keysItem(id) { return findChild(editor, "shortcutKeys_" + id); }
        function resetButton(id) { return findChild(editor, "shortcutReset_" + id); }
        function warning(id) { return findChild(editor, "shortcutWarning_" + id); }

        // What the user does: press new keys in the key button.
        function pressKeys(id, keys) {
            keysItem(id).keySequence = keys;
            keysItem(id).keySequenceModified();
        }

        function test_01_one_row_for_each_shortcut_with_its_key() {
            open();
            compare(findChildren(editor, "shortcutRow").length, 19);
            compare(String(keysItem("newChat").keySequence), "Ctrl+N");
            compare(String(keysItem("browseUp").keySequence), "Up");
            compare(editor.value, "");
            compare(resetButton("newChat").visible, false, "no Reset while at the default");
            compare(warning("newChat").visible, false);
        }

        function test_02_a_changed_key_is_saved_and_can_be_reset() {
            open();
            pressKeys("newChat", "Ctrl+Alt+N");
            compare(editor.value, '{"newChat":"Ctrl+Alt+N"}');
            compare(resetButton("newChat").visible, true);
            compare(resetButton("history").visible, false);
            compare(warning("newChat").visible, false);
            mouseClick(resetButton("newChat"));
            compare(editor.value, "");
            compare(String(keysItem("newChat").keySequence), "Ctrl+N", "the item shows the default again");
            compare(resetButton("newChat").visible, false);
        }

        function test_03_saved_keys_are_shown() {
            open('{"history":"Ctrl+K"}');
            compare(String(keysItem("history").keySequence), "Ctrl+K");
            compare(resetButton("history").visible, true);
        }

        function test_04_a_shared_key_warns_on_both() {
            open();
            pressKeys("history", "Ctrl+N");
            compare(warning("history").visible, true);
            compare(warning("newChat").visible, true);
            verify(warning("history").text.indexOf("New chat") >= 0, warning("history").text);
            verify(warning("newChat").text.indexOf("Show or hide the history") >= 0, warning("newChat").text);
            compare(warning("info").visible, false);
            pressKeys("history", "Ctrl+H");
            compare(warning("history").visible, false);
            compare(warning("newChat").visible, false);
        }

        function test_05_a_key_the_chat_uses_warns() {
            open();
            pressKeys("settings", "Shift+Return");
            compare(warning("settings").visible, true);
            verify(warning("settings").text.indexOf("Shift+Enter") >= 0, warning("settings").text);
            pressKeys("settings", "Ctrl+,");
            compare(warning("settings").visible, false);
        }
    }
}
