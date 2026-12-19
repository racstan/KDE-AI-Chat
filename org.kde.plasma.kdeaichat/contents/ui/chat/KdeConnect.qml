// "Send to phone" (Settings -> Features -> KDE Connect, key kdeConnectEnabled): shares the text of a message
// to a paired, reachable phone through KDE Connect (helper kdeconnect_share_text, kdeaichat/kdeconnect.py).
//
// `available` is what the message buttons read: the switch is on and kdeconnect-cli is installed (checked once
// the switch is on). send(text) asks the helper for the phones that are available now: one is used at once,
// several are offered in a small chooser, none gives a plain message. The result (sent or the problem) is shown in the
// same popup for a moment; nothing is added to the chat. `chat` is the widget root (main.qml).
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
// i18n() comes from Plasma (KLocalizedContext), which qmllint cannot see.
// qmllint disable unqualified

Item {
    id: kc
    objectName: "kdeConnect"
    visible: false

    property var chat: null
    // runHelper(command, payload, onDone(stdout, exitCode, stderr)); tests replace it.
    property var runHelper: function(command, payload, onDone) { kc.chat.store.runHelper(command, payload, onDone); }
    // How long the result stays on screen (milliseconds); tests shorten it.
    property int resultTime: 2500

    readonly property bool featureOn: !!chat && !!chat.plasmoid && chat.plasmoid.configuration.kdeConnectEnabled === true
    property bool installed: false
    readonly property bool available: featureOn && installed
    // What the popup shows: "" (closed), "choose", "message".
    property string mode: ""
    property string message: ""
    property var devices: []
    property string pendingText: ""
    property bool busy: false

    function check() {
        if (!kc.featureOn || !kc.runHelper)
            return;
        kc.runHelper("kdeconnect_installed", {}, function(stdout) {
            var data = kc._parse(stdout);
            kc.installed = !!data && data.installed === true;
        });
    }

    onFeatureOnChanged: {
        if (featureOn)
            check();
        else
            installed = false;
    }
    Component.onCompleted: check()

    function _parse(stdout) {
        try {
            return JSON.parse(String(stdout).trim().split("\n").pop());
        } catch (e) {
            return null;
        }
    }

    function _show(text) {
        kc.mode = "message";
        kc.message = text;
        popup.open();
        autoClose.interval = kc.resultTime;
        autoClose.restart();
    }

    // Shares `text`: to the one phone, a chosen one, or tells why not.
    function send(text) {
        var body = String(text || "");
        if (!kc.available || kc.busy || body.trim() === "")
            return;
        kc.busy = true;
        kc.pendingText = body;
        kc.runHelper("kdeconnect_devices", {}, function(stdout) {
            kc.busy = false;
            var data = kc._parse(stdout);
            if (!data) {
                kc._show(i18n("Could not ask KDE Connect for your phones."));
            } else if (data.error) {
                kc._show(data.error);
            } else if (!data.devices || data.devices.length === 0) {
                kc._show(i18n("No phone is connected. Pair one in the KDE Connect app."));
            } else if (data.devices.length === 1) {
                kc.sendTo(data.devices[0]);
            } else {
                kc.devices = data.devices;
                kc.mode = "choose";
                autoClose.stop();
                popup.open();
            }
        });
    }

    function sendTo(device) {
        var text = kc.pendingText;
        kc.pendingText = "";
        kc.busy = true;
        kc._show(i18n("Sending to %1…", device.name));
        kc.runHelper("kdeconnect_share_text", {"device": device.id, "text": text}, function(stdout) {
            kc.busy = false;
            var data = kc._parse(stdout);
            if (data && data.ok === true)
                kc._show(i18n("Sent to %1.", device.name));
            else
                kc._show(data && data.error ? String(data.error) : i18n("Could not send it to %1.", device.name));
        });
    }

    Timer {
        id: autoClose
        repeat: false
        onTriggered: popup.close()
    }

    QQC2.Popup {
        id: popup
        objectName: "kdeConnectPopup"
        parent: QQC2.Overlay.overlay
        anchors.centerIn: parent
        modal: kc.mode === "choose"
        focus: true
        closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutside
        padding: Kirigami.Units.largeSpacing
        onClosed: {
            kc.mode = "";
            kc.pendingText = "";
        }

        contentItem: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing

            PC3.Label {
                objectName: "kdeConnectMessage"
                visible: kc.mode === "message"
                // Kept inside a narrow panel (about 300 px), like the delete confirmations.
                Layout.maximumWidth: Math.min(Kirigami.Units.gridUnit * 18, (popup.parent ? popup.parent.width : 400) - Kirigami.Units.largeSpacing * 4)
                wrapMode: Text.Wrap
                text: kc.message
            }

            PC3.Label {
                visible: kc.mode === "choose"
                font.bold: true
                text: i18n("Send to which phone?")
            }

            Repeater {
                model: kc.mode === "choose" ? kc.devices : []

                delegate: PC3.Button {
                    required property var modelData
                    objectName: "kdeConnectDevice-" + modelData.id
                    Layout.fillWidth: true
                    icon.name: "smartphone"
                    text: modelData.name
                    onClicked: kc.sendTo(modelData)
                }
            }
        }
    }
}
