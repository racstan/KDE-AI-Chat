// The keys the widget's desktop-wide shortcuts have right now, for the texts that name them (Settings → Features
// and Desktop integration). Plasma owns these shortcuts (the user changes them in System Settings → Shortcuts), so
// they are read with the helper's desktop_shortcuts command and never written. Until the helper has answered, or
// if it cannot, the keys the shortcuts are installed with are shown.
//
// ids: "selection", "screenshot", "action1" … "action5", "krunner".
import QtQuick

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

QtObject {
    id: desktopKeys

    // Runs the helper's commands: run(command, payload, onDone(stdout, exitCode, stderr)).
    property var runner: null
    // The helper's answer: {id: {keys, default, changed}}.
    property var live: ({})

    readonly property var defaults: ({
        "selection": "Meta+Alt+A", "screenshot": "Meta+Alt+S", "krunner": "Alt+Space or Alt+F2",
        "action1": "Meta+Alt+1", "action2": "Meta+Alt+2", "action3": "Meta+Alt+3", "action4": "Meta+Alt+4", "action5": "Meta+Alt+5"
    })

    // The key(s) of one shortcut, as text ("no key" when the user removed it).
    function keys(id) {
        var entry = desktopKeys.live[id];
        if (!entry)
            return desktopKeys.defaults[id] || "";
        return entry.keys !== "" ? entry.keys : i18n("no key");
    }

    function refresh() {
        if (!desktopKeys.runner)
            return;
        desktopKeys.runner.run("desktop_shortcuts", {}, function(stdout) {
            try {
                const data = JSON.parse(String(stdout).trim().split("\n").pop());
                if (data && data.shortcuts)
                    desktopKeys.live = data.shortcuts;
            } catch (e) {
                // Keep the defaults.
            }
        });
    }

    // Opens System Settings on its Shortcuts page, where the key is changed.
    function openSettings() {
        if (desktopKeys.runner)
            desktopKeys.runner.run("open_shortcut_settings", {}, function() {});
    }

    Component.onCompleted: refresh()
}
