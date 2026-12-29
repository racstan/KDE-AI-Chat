// What Pi's extensions show in the open chat (chat/PiExtensions.qml): a status line and a small panel
// of text, such as a plan's to-do list, above the message box. Takes no room while there is nothing.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// i18n() comes from Plasma (KLocalizedContext), which qmllint cannot see.
// qmllint disable unqualified

ColumnLayout {
    id: panel
    objectName: "agentPanel"

    property var chat: null
    readonly property var source: chat && chat.piMode === true && chat.piExtensionsRef ? chat.piExtensionsRef : null
    readonly property string statusText: source ? source.statusFor(chat.currentSessionId) : ""
    readonly property string panelText: source ? source.panelFor(chat.currentSessionId) : ""

    visible: statusText !== "" || panelText !== ""
    Layout.fillWidth: true
    spacing: Kirigami.Units.smallSpacing

    // Up to 6 grid units high; a longer panel scrolls.
    PC3.ScrollView {
        id: scroll
        visible: panel.panelText !== ""
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(lines.implicitHeight, Kirigami.Units.gridUnit * 6)
        // Room for the scroll bar is always kept: a width that follows the bar would loop.
        contentWidth: width - Kirigami.Units.gridUnit
        QQC2.ScrollBar.horizontal.policy: QQC2.ScrollBar.AlwaysOff

        PC3.Label {
            id: lines
            objectName: "agentPanelText"
            width: scroll.contentWidth
            text: panel.panelText
            textFormat: Text.PlainText
            font: Kirigami.Theme.fixedWidthFont
            wrapMode: Text.Wrap
            Accessible.name: i18n("From a Pi extension: %1", text)
        }
    }

    PC3.Label {
        objectName: "agentStatusText"
        visible: panel.statusText !== ""
        Layout.fillWidth: true
        text: panel.statusText
        textFormat: Text.PlainText
        font: Kirigami.Theme.smallFont
        opacity: 0.8
        elide: Text.ElideRight
        Accessible.name: i18n("Pi extension status: %1", text)
    }
}
