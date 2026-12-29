// Settings › Connection › Through Pi: the extensions Pi loads for every chat. The packages in Pi's own
// settings can be updated and removed, one can be added by its npm name, and the extension files the
// user put in Pi's folder are named. The helper runs Pi's own commands (kdeaichat/pi_extensions.py),
// so unlike the settings around it a change happens at once, not on Apply.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "../chat" as Chat

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

ColumnLayout {
    id: list
    objectName: "piExtensionList"

    property var helper: null        // store/HelperRunner.qml
    property bool active: false      // loads the list when true
    property var packages: []        // [{source, name, kind, version, updatable}]
    property var files: []           // names in Pi's extensions folder
    property bool loaded: false
    property bool busy: false
    property string status: ""
    property bool failed: false

    onActiveChanged: if (active) refresh()
    Component.onCompleted: if (active) refresh()

    function take(reply) {
        packages = Array.isArray(reply.packages) ? reply.packages : packages;
        files = Array.isArray(reply.files) ? reply.files : files;
    }

    function refresh() {
        if (!helper)
            return;
        helper.run("pi_extensions_list", {}, function(stdout) {
            try {
                list.take(JSON.parse(stdout));
                list.loaded = true;
            } catch (e) {
                list.say(i18n("Pi's extensions couldn't be read."), true);
            }
        });
    }

    function say(text, isProblem) {
        status = text;
        failed = isProblem;
    }

    function change(payload, working, done) {
        if (busy || !helper)
            return;
        busy = true;
        say(working, false);
        helper.run("pi_extension_change", payload, function(stdout, exitCode, stderr) {
            var reply = {};
            try { reply = JSON.parse(stdout); } catch (e) { reply = {"ok": false, "code": "failed", "message": stderr || ""}; }
            list.busy = false;
            list.take(reply);
            if (reply.ok) {
                list.say(done, false);
                if (payload.action === "install")
                    nameField.text = "";
                return;
            }
            list.say(reply.code === "name" ? i18n("Type a package name from npm, such as pi-example or @someone/pi-example.")
                : reply.code === "installed" ? i18n("This package is already installed.")
                : reply.code === "unknown" ? i18n("Pi's settings no longer have this package.")
                : reply.code === "nopi" ? i18n("Pi isn't installed (no `pi` command found).")
                : reply.code === "timeout" ? i18n("It took too long and was stopped. Try again.")
                : i18n("Pi couldn't do it: %1", reply.message || i18n("it gave no reason")), true);
            if (reply.code === "unknown")
                list.refresh();
        });
    }

    function install() {
        var name = nameField.text.trim();
        if (name !== "")
            change({"action": "install", "name": name}, i18n("Installing %1…", name), i18n("%1 is installed.", name));
    }

    spacing: Kirigami.Units.smallSpacing

    QQC2.Label {
        objectName: "piNoExtensions"
        visible: list.loaded && list.packages.length === 0
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        opacity: 0.7
        text: i18n("No packages installed.")
    }

    Repeater {
        model: list.packages

        delegate: RowLayout {
            id: row
            required property var modelData
            required property int index
            objectName: "piExtensionRow"
            Layout.fillWidth: true

            QQC2.Label {
                text: (row.index + 1) + "."
                opacity: 0.7
            }
            QQC2.Label {
                objectName: "piExtensionName"
                Layout.fillWidth: true
                text: row.modelData.name + (row.modelData.version !== "" ? " " + row.modelData.version : "")
                textFormat: Text.PlainText
                elide: Text.ElideMiddle
            }
            Chat.IconToolButton {
                objectName: "piExtensionUpdate"
                visible: row.modelData.updatable === true
                enabled: !list.busy
                icon.name: "update-none"
                text: i18n("Update %1", row.modelData.name)
                onClicked: list.change({"action": "update", "source": row.modelData.source}, i18n("Updating %1…", row.modelData.name),
                                       i18n("%1 is up to date.", row.modelData.name))
            }
            Chat.IconToolButton {
                objectName: "piExtensionRemove"
                enabled: !list.busy
                icon.name: "list-remove"
                text: i18n("Remove %1", row.modelData.name)
                onClicked: list.change({"action": "remove", "source": row.modelData.source}, i18n("Removing %1…", row.modelData.name),
                                       i18n("%1 was removed.", row.modelData.name))
            }
        }
    }

    QQC2.Label {
        objectName: "piOwnFiles"
        visible: list.files.length > 0
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        text: i18n("Your own, in Pi's extensions folder: %1", list.files.join(", "))
    }

    RowLayout {
        Layout.fillWidth: true
        QQC2.TextField {
            id: nameField
            objectName: "piExtensionField"
            Layout.fillWidth: true
            placeholderText: i18n("npm package name")
            Accessible.name: i18n("npm package name of a Pi extension")
            onAccepted: list.install()
        }
        QQC2.Button {
            objectName: "piExtensionInstall"
            icon.name: "list-add"
            text: i18n("Install")
            enabled: !list.busy && nameField.text.trim() !== ""
            onClicked: list.install()
        }
        QQC2.BusyIndicator {
            visible: list.busy
            running: visible
            Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
            Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
        }
    }

    QQC2.Label {
        objectName: "piExtensionWarning"
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        font: Kirigami.Theme.smallFont
        text: i18n("An extension is a program that can do everything you can on this computer. Install only ones you trust.")
    }

    QQC2.Label {
        objectName: "piExtensionStatus"
        visible: list.status !== ""
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        color: list.failed ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
        text: list.status
        Accessible.role: Accessible.StatusBar
    }
}
