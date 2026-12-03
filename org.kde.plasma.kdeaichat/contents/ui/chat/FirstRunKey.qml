// Second screen of the first-run setup: the key (online services and servers
// that ask for one), then a model from the provider's own list.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// i18n() comes from Plasma (KLocalizedContext), which qmllint cannot see.
// qmllint disable unqualified

ColumnLayout {
    id: keyStep

    // The FirstRun.qml that owns the state.
    property var ctl: null

    spacing: Kirigami.Units.smallSpacing

    Kirigami.Heading {
        level: 4
        text: i18n("Connect to %1", keyStep.ctl.choice ? keyStep.ctl.choice.name : "")
        wrapMode: Text.Wrap
        Layout.fillWidth: true
    }

    PC3.Label {
        textFormat: Text.PlainText
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        text: keyStep.ctl.choice && keyStep.ctl.choice.server
            ? i18n("This program asks for a key. Paste it here; it is kept in KWallet, not in a file.")
            : i18n("Paste your key here. It is kept in KWallet, not in a file, and only sent to %1.", keyStep.ctl.choice ? keyStep.ctl.choice.name : "")
    }

    // A button, not a link in the text, so the keyboard reaches it.
    PC3.ToolButton {
        objectName: "getKeyLink"
        visible: url !== ""
        readonly property string url: keyStep.ctl.choice && keyStep.ctl.choice.keyUrl ? keyStep.ctl.choice.keyUrl : ""
        text: i18n("Get a key")
        icon.name: "internet-services"
        display: PC3.AbstractButton.TextBesideIcon
        onClicked: Qt.openUrlExternally(url)
        Accessible.description: url
        PC3.ToolTip.text: url
        PC3.ToolTip.visible: hovered
        PC3.ToolTip.delay: Kirigami.Units.toolTipDelay
    }

    Kirigami.PasswordField {
        id: keyField
        objectName: "firstRunKey"
        Layout.fillWidth: true
        placeholderText: i18n("API key")
        enabled: !keyStep.ctl.busy
        onTextChanged: keyStep.ctl.keyText = text
        onAccepted: keyStep.ctl.modelsReady ? keyStep.ctl.saveModel() : keyStep.ctl.checkKey()
        Accessible.name: i18n("API key")
        Component.onCompleted: forceActiveFocus()
    }

    PC3.ComboBox {
        id: modelBox
        objectName: "firstRunModel"
        visible: keyStep.ctl.modelsReady
        // Plasma's combo box sizes itself from its items, which loops here;
        // the width comes from the layout and the height from the key field.
        implicitWidth: Kirigami.Units.gridUnit * 12
        implicitHeight: keyField.implicitHeight
        Layout.fillWidth: true
        model: keyStep.ctl.models
        enabled: !keyStep.ctl.busy
        onActivated: keyStep.ctl.model = currentText
        Accessible.name: i18n("Model")
        Connections {
            target: keyStep.ctl
            function onModelsChanged() { modelBox.currentIndex = modelBox.find(keyStep.ctl.model); }
            function onModelChanged() { modelBox.currentIndex = modelBox.find(keyStep.ctl.model); }
        }
    }

    PC3.Label {
        textFormat: Text.PlainText
        objectName: "firstRunStatus"
        visible: keyStep.ctl.status !== ""
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: keyStep.ctl.statusKind === "error" ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
        text: keyStep.ctl.status
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing

        PC3.Button {
            objectName: "firstRunBack"
            text: i18n("Back")
            icon.name: "go-previous"
            enabled: !keyStep.ctl.busy
            onClicked: keyStep.ctl.back()
        }

        // The key can't be kept (KWallet missing or refused): a way out instead of a dead end.
        PC3.Button {
            objectName: "firstRunKeySkip"
            visible: keyStep.ctl.walletFailed
            text: i18n("Skip")
            icon.name: "go-next-skip"
            onClicked: keyStep.ctl.skip()
        }

        Item {
            Layout.fillWidth: true
        }

        PC3.BusyIndicator {
            visible: keyStep.ctl.busy
            running: keyStep.ctl.busy
            Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
            Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
        }

        PrimaryButton {
            objectName: "firstRunContinue"
            text: keyStep.ctl.modelsReady ? i18n("Save and continue") : i18n("Check key")
            enabled: !keyStep.ctl.busy && keyStep.ctl.keyText.trim() !== ""
            onClicked: keyStep.ctl.modelsReady ? keyStep.ctl.saveModel() : keyStep.ctl.checkKey()
        }
    }
}
