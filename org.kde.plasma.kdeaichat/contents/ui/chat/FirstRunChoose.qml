// First screen of the first-run setup: where the AI runs. Local servers found
// on this computer first (nothing to enter), then the common online services.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// i18n() and i18np() come from Plasma (KLocalizedContext), which qmllint cannot see.
// qmllint disable unqualified

ColumnLayout {
    id: choose

    // The FirstRun.qml that owns the state.
    property var ctl: null

    spacing: Kirigami.Units.smallSpacing

    RowLayout {
        Layout.fillWidth: true
        Kirigami.Heading {
            level: 4
            text: i18n("Choose where your AI runs")
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
        // The way out, at the top so a narrow popup shows it without scrolling; a real button, so Tab reaches it.
        PC3.ToolButton {
            objectName: "firstRunSkip"
            text: i18n("Skip")
            icon.name: "go-next-skip"
            display: PC3.AbstractButton.TextBesideIcon
            Layout.rightMargin: Kirigami.Units.largeSpacing   // clear of the scroll bar in a narrow popup
            onClicked: choose.ctl.skip()
            Accessible.name: i18n("Skip — I'll set it up in Settings")
            PC3.ToolTip.text: i18n("Skip — I'll set it up in Settings")
            PC3.ToolTip.visible: hovered
            PC3.ToolTip.delay: Kirigami.Units.toolTipDelay
        }
    }

    // ── On this computer ──────────────────────────────────────────────
    RowLayout {
        Layout.fillWidth: true
        visible: choose.ctl.servers.length > 0 || choose.ctl.scanning
        Kirigami.Heading {
            level: 5
            text: i18n("On this computer")
            opacity: 0.8
            Layout.fillWidth: true
        }
        PC3.BusyIndicator {
            visible: choose.ctl.scanning
            running: choose.ctl.scanning
            Layout.preferredHeight: Kirigami.Units.iconSizes.small
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
        }
    }

    Repeater {
        model: choose.ctl.servers
        delegate: FirstRunRow {
            id: serverRow
            required property var modelData
            objectName: "firstRunServer"
            iconName: "computer"
            title: serverRow.modelData.kind === "openai" ? i18n("OpenAI-compatible server") : serverRow.modelData.name
            detail: serverRow.modelData.needsKey ? i18n("Found here · asks for a key")
                : i18np("Found here · %1 model · stays on this computer", "Found here · %1 models · stays on this computer", serverRow.modelData.count)
            enabled: !choose.ctl.busy
            onClicked: choose.ctl.chooseServer(serverRow.modelData)
        }
    }

    // ── Online services ───────────────────────────────────────────────
    Kirigami.Heading {
        level: 5
        text: i18n("Online services")
        opacity: 0.8
        Layout.fillWidth: true
        Layout.topMargin: Kirigami.Units.smallSpacing
    }

    // Said once here, not under every service.
    PC3.Label {
        objectName: "firstRunCloudNote"
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        opacity: 0.7
        font: Kirigami.Theme.smallFont
        text: i18n("Each needs your own key from its website.")
    }

    Repeater {
        model: choose.ctl.cloud
        delegate: FirstRunRow {
            id: cloudRow
            required property var modelData
            objectName: "firstRunCloud"
            iconName: "internet-services"
            title: cloudRow.modelData.name
            onClicked: choose.ctl.chooseCloud(cloudRow.modelData)
        }
    }

    // ── Privacy and the way out ───────────────────────────────────────
    PC3.Label {
        objectName: "firstRunPrivacy"
        Layout.fillWidth: true
        Layout.topMargin: Kirigami.Units.smallSpacing
        wrapMode: Text.Wrap
        opacity: 0.8
        font: Kirigami.Theme.smallFont
        textFormat: Text.PlainText
        text: i18n("Online services see the messages you send them; a program on this computer keeps them here.")
    }

    // A button, not a link in the text, so the keyboard reaches it.
    PC3.ToolButton {
        objectName: "firstRunTerms"
        text: i18n("Read the terms")
        icon.name: "documentinfo"
        display: PC3.AbstractButton.TextBesideIcon
        readonly property string url: choose.ctl.termsUrl
        onClicked: Qt.openUrlExternally(url)
    }
}
