// chat/PopOut.qml: the chat in its own window (Settings › Features › Pop-out window, beta).
// Pop out opens one window and closes the popup, asks KWin (helper popout_window) for the pin and the
// saved place; the pin and the window's place are kept; anything that opens the popup brings the window
// instead; closing returns the chat to the panel; with the switch off nothing happens.
import QtQuick
import QtQuick.Window
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 200
    height: 120

    function i18n(text) { return text; }

    QtObject {
        id: fakeChat
        property bool expanded: false
        property int loads: 0
        property int focused: 0
        function triggerInitialLoad() { loads += 1; }
        function focusInput() { focused += 1; }
        property QtObject plasmoid: QtObject {
            property QtObject configuration: QtObject {
                property bool popOutEnabled: true
                property bool popOutOpen: false
                property bool popOutKeepAbove: false
                property int popOutWidth: 0
                property int popOutHeight: 0
                property string popOutPosition: ""
                property string appDisplayName: ""
            }
        }
    }
    readonly property var config: fakeChat.plasmoid.configuration
    property var calls: []
    property string answer: '{"ok": true, "found": true, "x": -1500, "y": 40, "width": 520, "height": 720, "keepAbove": false}'

    Chat.PopOut {
        id: popOut
        chat: fakeChat
        contentSource: ""
        runHelper: function(command, payload, onDone) {
            root.calls = root.calls.concat([{"command": command, "payload": payload}]);
            onDone(root.answer);
        }
    }

    TestCase {
        name: "PopOut"
        when: windowShown

        function init() {
            popOut.close(false);
            root.calls = [];
            config.popOutEnabled = true;
            config.popOutOpen = false;
            config.popOutKeepAbove = false;
            config.popOutPosition = "";
            fakeChat.expanded = false;
        }

        function test_pop_out_opens_one_window_and_closes_the_popup() {
            fakeChat.expanded = true;
            popOut.popOutNow();
            verify(popOut.open);
            verify(!fakeChat.expanded);
            verify(popOut.win !== null);
            verify(popOut.win.visible);
            compare(popOut.win.title, "KDE AI Chat");
            verify(config.popOutOpen);
            compare(calls.length, 1);
            compare(calls[0].command, "popout_window");
            compare(calls[0].payload.keepAbove, false);
            compare(calls[0].payload.wait, true);
            verify(calls[0].payload.position === undefined);
            // KWin's answer is kept as the place for next time.
            compare(config.popOutPosition, "-1500,40");
            var first = popOut.win;
            popOut.popOutNow();
            compare(popOut.win, first);
        }

        function test_saved_place_and_pin_go_to_kwin() {
            config.popOutPosition = "-1500,40";
            config.popOutKeepAbove = true;
            popOut.popOutNow();
            compare(calls[0].payload.position.x, -1500);
            compare(calls[0].payload.position.y, 40);
            compare(calls[0].payload.keepAbove, true);
        }

        function test_bad_saved_place_is_ignored() {
            config.popOutPosition = "12,abc";
            compare(popOut.savedPosition(), null);
            config.popOutPosition = "1,2,3";
            compare(popOut.savedPosition(), null);
        }

        function test_pin_keeps_above_and_is_saved() {
            popOut.popOutNow();
            calls = [];
            popOut.setKeepAbove(true);
            verify(config.popOutKeepAbove);
            compare(calls.length, 1);
            compare(calls[0].payload.keepAbove, true);
            verify(calls[0].payload.position === undefined);
            popOut.setKeepAbove(false);
            verify(!config.popOutKeepAbove);
            compare(calls[1].payload.keepAbove, false);
        }

        function test_opening_the_popup_brings_the_window_instead() {
            popOut.popOutNow();
            fakeChat.expanded = true;
            verify(!fakeChat.expanded);
            verify(popOut.open);
        }

        function test_close_returns_to_the_panel() {
            popOut.popOutNow();
            calls = [];
            popOut.close(true);
            verify(!popOut.open);
            compare(popOut.win, null);
            verify(!config.popOutOpen);
            verify(fakeChat.expanded);
            // The place was asked for before the window went.
            compare(calls.length, 1);
            verify(calls[0].payload.keepAbove === undefined);
        }

        function test_window_close_button_returns_to_the_panel() {
            popOut.popOutNow();
            popOut.win.close();
            verify(!popOut.open);
            verify(!fakeChat.expanded);
        }

        function test_switch_off_does_nothing_and_closes() {
            config.popOutEnabled = false;
            popOut.popOutNow();
            verify(!popOut.open);
            compare(calls.length, 0);
            config.popOutEnabled = true;
            popOut.popOutNow();
            verify(popOut.open);
            config.popOutEnabled = false;
            verify(!popOut.open);
        }

        function test_a_failed_answer_keeps_the_old_place() {
            config.popOutPosition = "5,6";
            root.answer = "not json";
            popOut.popOutNow();
            compare(config.popOutPosition, "5,6");
            root.answer = '{"ok": true, "found": false}';
            popOut.remember();
            compare(config.popOutPosition, "5,6");
            root.answer = '{"ok": true, "found": true, "x": -1500, "y": 40, "width": 520, "height": 720, "keepAbove": false}';
        }
    }
}
