// After the widget was updated, Plasma keeps running the code it loaded at login until it restarts,
// while the settings window already opens the new files: chats can then fail in ways the new
// version fixed (issue #14). This asks the helper (a fresh process, so it reads the files now on
// disk: kdeaichat/package_info.py) which version is installed and, when that isn't the version
// running, shows one notification with the restart command and a "Restart Plasma now" button.
// Checked a minute after start, when the popup opens and every hour. No network, nothing stored.
import QtQuick
import org.kde.notification

// i18n() is provided by Plasma at runtime; sendEvent() is on the created Notification.
// qmllint disable unqualified
// qmllint disable missing-property

Item {
    id: notice

    property var chat: null
    // function(command, payload, done(stdout)): runs a helper command. Tests replace it.
    property var runHelper: function(command, payload, done) { notice.chat.store.runHelper(command, payload, done); }
    // function(installed, running): shows the notification. Tests replace it.
    property var sender: notice.showNotification
    readonly property string running: chat && chat.plasmoid && chat.plasmoid.metaData ? String(chat.plasmoid.metaData.version || "") : ""
    property string notified: ""      // the installed version already announced by this running copy
    readonly property string command: "systemctl --user restart plasma-plasmashell.service"

    function check() {
        if (!notice.running || !notice.runHelper)
            return;
        notice.runHelper("package_version", {}, function(stdout) {
            var installed = "";
            try { installed = String(JSON.parse(stdout).version || ""); } catch (e) { installed = ""; }
            if (installed === "" || installed === notice.running || installed === notice.notified)
                return;
            notice.notified = installed;
            notice.sender(installed, notice.running);
        });
    }

    function restart() {
        notice.runHelper("plasma_restart", {}, function() {});
    }

    function showNotification(installed, running) {
        var n = noticeComponent.createObject(notice, {
            "title": i18n("KDE AI Chat was updated to %1", installed),
            "text": i18n("Version %1 is still running. Restart Plasma to use the new version: run %2 or log out and back in. Your chats and settings are kept.", running, notice.command)
        });
        if (!n)
            return;
        var action = actionComponent.createObject(n, {"label": i18n("Restart Plasma now")});
        action.activated.connect(function() { notice.restart(); });
        n.actions = [action];
        n.sendEvent();
    }

    Component {
        id: noticeComponent
        Notification {
            componentName: "plasma_workspace"
            eventId: "notification"
            iconName: "system-software-update"
            flags: Notification.Persistent
            autoDelete: true
        }
    }

    Component {
        id: actionComponent
        NotificationAction {}
    }

    Connections {
        target: notice.chat
        ignoreUnknownSignals: true
        function onExpandedChanged() { if (notice.chat.expanded) notice.check(); }
    }

    Timer { interval: 60 * 1000; running: true; onTriggered: notice.check() }
    Timer { interval: 60 * 60 * 1000; running: true; repeat: true; onTriggered: notice.check() }
}
