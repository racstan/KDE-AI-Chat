// Desktop integration page, "Ask from phone": the command to give KDE Connect's "Run command" plugin, and a
// button that adds it to every paired phone (helper kdeconnect_commands, kdeaichat/kdeconnect_run.py).
// Shown only while the KDE Connect feature is on (`active`). Only our own entry is added or removed; the phone's
// other commands stay. Nothing here is a secret. `runner` has run(command, payload, onDone).
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

ColumnLayout {
    id: setup

    property bool active: false
    property var runner: null
    // What the last kdeconnect_commands answered (null until it arrives).
    property var status: null
    property string errorText: ""
    readonly property string command: status ? String(status.command || "") : ""
    readonly property int added: {
        var count = 0;
        var list = status ? status.devices || [] : [];
        for (let i = 0; i < list.length; i++)
            count += list[i].present === true ? 1 : 0;
        return count;
    }
    readonly property int total: status ? (status.devices || []).length : 0

    spacing: Kirigami.Units.smallSpacing
    visible: active

    function ask(action) {
        if (!runner)
            return;
        runner.run("kdeconnect_commands", {"action": action}, function(stdout) {
            try {
                var data = JSON.parse(String(stdout).trim().split("\n").pop());
                setup.status = data;
                setup.errorText = data.errors && data.errors.length > 0 ? data.errors.join(" ") : "";
            } catch (e) {
                setup.errorText = i18n("Could not reach KDE Connect’s settings. Try again.");
            }
        });
    }

    onActiveChanged: if (active) ask("status")
    Component.onCompleted: if (active) ask("status")

    Kirigami.Heading {
        level: 3
        text: i18n("Ask from phone")
    }

    Kirigami.Separator {
        Layout.fillWidth: true
    }

    QQC2.Label {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        opacity: 0.75
        text: i18n("Copy text on your phone (KDE Connect shares the clipboard), then tap “Ask KDE AI Chat” in the KDE Connect app under Run command. The text opens in a new chat here; nothing is sent until you press Send. “Clipboard” has to be on for that phone in KDE Connect’s plugin settings.")
    }

    QQC2.Label {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        text: i18n("Command to add under Run command, if you add it yourself:")
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing

        QQC2.TextField {
            id: commandField
            objectName: "kdeConnectCommand"
            Layout.fillWidth: true
            readOnly: true
            text: setup.command
            Accessible.name: i18n("Command for KDE Connect")
        }

        QQC2.Button {
            objectName: "kdeConnectCopy"
            text: i18n("Copy")
            icon.name: "edit-copy"
            enabled: setup.command !== ""
            onClicked: {
                commandField.selectAll();
                commandField.copy();
                commandField.deselect();
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing

        QQC2.Button {
            objectName: "kdeConnectAdd"
            text: i18n("Add to my phones")
            icon.name: "list-add"
            enabled: setup.total > 0 && setup.added < setup.total
            onClicked: setup.ask("add")
        }

        QQC2.Button {
            objectName: "kdeConnectRemove"
            text: i18n("Remove from my phones")
            icon.name: "list-remove"
            enabled: setup.added > 0
            onClicked: setup.ask("remove")
        }
    }

    QQC2.Label {
        objectName: "kdeConnectStatus"
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        opacity: 0.75
        visible: setup.status !== null
        text: setup.total === 0 ? i18n("No paired phone was found. Pair one in the KDE Connect app first, or add the command by hand.")
                                : i18n("The command is in the list of %1 of %2 paired phones. Your phone may need to open Run command again to show it.", setup.added, setup.total)
    }

    Kirigami.InlineMessage {
        objectName: "kdeConnectError"
        Layout.fillWidth: true
        visible: setup.errorText !== ""
        type: Kirigami.MessageType.Warning
        text: setup.errorText
    }
}
