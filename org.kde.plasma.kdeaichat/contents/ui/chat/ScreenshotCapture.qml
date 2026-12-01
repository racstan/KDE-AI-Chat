// The composer's "Ask about my screen" button (Settings -> Features -> Ask about my screen, key screenshotEnabled).
// Closes the popup so the window you were in is the active one again, waits a moment, asks the helper for a
// picture of that window (screenshot_take, kdeaichat/screenshot.py: Spectacle), reopens the popup and attaches
// the picture like a pasted one. It never sends: you type the question. Problems are shown as a chat note
// (Spectacle missing: how to install it).
// `chat` is the widget root (main.qml).
import QtQuick
// i18n() comes from Plasma (KLocalizedContext), which qmllint cannot see.
// qmllint disable unqualified

Item {
    id: shot
    visible: false

    property var chat: null
    // runHelper(command, payload, onDone(stdout, exitCode, stderr)); tests replace it.
    property var runHelper: function(command, payload, onDone) { shot.chat.store.runHelper(command, payload, onDone); }
    // How long the popup needs to close and give the focus back (milliseconds).
    property int settleDelay: 700
    property bool busy: false

    readonly property bool featureOn: !!chat && !!chat.plasmoid && chat.plasmoid.configuration.screenshotEnabled === true
    readonly property bool available: featureOn && !(chat.incognito && chat.incognito.active)

    function capture() {
        if (!shot.available || shot.busy)
            return;
        shot.busy = true;
        shot.chat.expanded = false;
        settle.interval = shot.settleDelay;
        settle.restart();
    }

    function fileUrl(path) {
        return "file://" + String(path).split("/").map(encodeURIComponent).join("/");
    }

    function _done(stdout) {
        var data = null;
        try {
            data = JSON.parse(String(stdout).trim().split("\n").pop());
        } catch (e) {
            data = null;
        }
        shot.chat.expanded = true;
        shot.busy = false;
        if (data && data.ok === true && data.path) {
            shot.chat.attachFile(shot.fileUrl(data.path));
            shot.chat.focusInput();
        } else {
            shot.chat.pushErrorMessage(data && data.error ? String(data.error) : i18n("Could not take the screenshot."));
        }
    }

    Timer {
        id: settle
        repeat: false
        onTriggered: shot.runHelper("screenshot_take", {"mode": "window"}, function(stdout) { shot._done(stdout); })
    }
}
