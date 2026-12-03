// The after-update notice (chat/UpdateRestart.qml): when the helper finds another version installed on
// disk than the one running, one notification asks to restart Plasma; nothing when they match, nothing
// twice for the same version, and "Restart Plasma now" runs the helper's plasma_restart. The helper and
// the notification are stubs: nothing runs and nothing is shown.
import QtQuick
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 200
    height: 200

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }

    property string onDisk: "1.5.1"
    property var helperCalls: []
    property var shown: []
    property bool expanded: false
    readonly property var plasmoid: ({"metaData": {"version": "1.5.0"}})

    function helper(command, payload, done) {
        root.helperCalls.push(command);
        done(command === "package_version" ? JSON.stringify({"version": root.onDisk}) : JSON.stringify({"ok": true}));
    }

    Component {
        id: noticeComponent
        Chat.UpdateRestart {
            chat: root
            runHelper: root.helper
            sender: function(installed, running) { root.shown.push([installed, running]); }
        }
    }

    HarnessTestCase {
        name: "UpdateRestart"

        function init() { root.helperCalls = []; root.shown = []; root.onDisk = "1.5.1"; root.expanded = false; }

        function test_a_newer_version_on_disk_is_announced_once() {
            var notice = createTemporaryObject(noticeComponent, root);
            compare(notice.running, "1.5.0");
            notice.check();
            compare(root.shown.length, 1);
            compare(root.shown[0][0], "1.5.1");
            compare(root.shown[0][1], "1.5.0");
            notice.check();
            root.expanded = true;   // opening the popup checks again, but the same version isn't announced twice
            compare(root.helperCalls.filter(function(c) { return c === "package_version"; }).length, 3);
            compare(root.shown.length, 1);
            root.onDisk = "1.5.2";
            notice.check();
            compare(root.shown.length, 2, "another update is announced");
        }

        function test_nothing_when_the_running_version_is_installed() {
            root.onDisk = "1.5.0";
            var notice = createTemporaryObject(noticeComponent, root);
            notice.check();
            root.onDisk = "";
            notice.check();
            compare(root.shown.length, 0);
        }

        function test_the_text_has_the_command_and_the_button_restarts() {
            var notice = createTemporaryObject(noticeComponent, root);
            compare(notice.command, "systemctl --user restart plasma-plasmashell.service");
            notice.restart();
            compare(root.helperCalls, ["plasma_restart"]);
        }
    }
}
