// One watch in the list: name, what it waits for, the address, last result and next check, a pause switch,
// Check now, Edit and Remove (asks first, in the row).
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

QQC2.Frame {
    id: row

    property var item: ({})
    property bool checking: false
    property bool confirming: false
    // Seconds since 1970 "now"; tests set it.
    property real nowSeconds: Date.now() / 1000

    signal editRequested()
    signal removeRequested()
    signal checkRequested()
    signal enabledToggled(bool enabled)

    function number(value) {
        return Number(value).toString();
    }

    function what() {
        var i = row.item;
        if (i.kind === "below")
            return i.anchor ? i18n("Price near “%1” below %2", i.anchor, number(i.threshold)) : i18n("Price below %1", number(i.threshold));
        if (i.kind === "appears")
            return i18n("“%1” appears", i.needle);
        return i18n("The page changes");
    }

    function when(seconds) {
        return new Date(seconds * 1000).toLocaleString(Qt.locale(), Locale.ShortFormat);
    }

    function last() {
        if (!row.item.lastCheckAt)
            return i18n("Not checked yet");
        return (row.item.lastStatus === "error" ? i18n("Failed: %1", row.item.lastText) : row.item.lastText) + "  ·  " + when(row.item.lastCheckAt);
    }

    function next() {
        if (row.item.enabled === false)
            return i18n("Paused");
        return row.item.nextCheckAt <= row.nowSeconds ? i18n("Next check: soon") : i18n("Next check: %1", when(row.item.nextCheckAt));
    }

    Layout.fillWidth: true

    contentItem: ColumnLayout {
        spacing: Kirigami.Units.smallSpacing

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            QQC2.Switch {
                objectName: "watchEnabled"
                Accessible.name: i18n("Watch active")
                checked: row.item.enabled !== false
                onToggled: row.enabledToggled(checked)
                QQC2.ToolTip.visible: hovered
                QQC2.ToolTip.text: checked ? i18n("Active: checked on schedule") : i18n("Paused: never checked")
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Kirigami.Heading {
                    objectName: "watchName"
                    level: 4
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: row.item.name || i18n("Untitled watch")
                }
                QQC2.Label {
                    objectName: "watchWhat"
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    opacity: 0.75
                    text: row.what()
                }
            }
            QQC2.ToolButton {
                objectName: "watchCheckNow"
                text: i18n("Check now")
                icon.name: "view-refresh"
                enabled: !row.checking
                onClicked: row.checkRequested()
            }
            QQC2.ToolButton {
                objectName: "watchEdit"
                Accessible.name: i18n("Edit")
                icon.name: "document-edit"
                display: QQC2.AbstractButton.IconOnly
                onClicked: row.editRequested()
                QQC2.ToolTip.visible: hovered
                QQC2.ToolTip.text: i18n("Edit")
            }
            QQC2.ToolButton {
                objectName: "watchRemove"
                Accessible.name: i18n("Remove")
                icon.name: "edit-delete"
                display: QQC2.AbstractButton.IconOnly
                onClicked: row.confirming = true
                QQC2.ToolTip.visible: hovered
                QQC2.ToolTip.text: i18n("Remove")
            }
        }

        QQC2.Label {
            objectName: "watchUrl"
            Layout.fillWidth: true
            elide: Text.ElideMiddle
            textFormat: Text.PlainText
            opacity: 0.75
            font: Kirigami.Theme.smallFont
            text: row.item.url || ""
        }

        QQC2.Label {
            objectName: "watchLast"
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            font: Kirigami.Theme.smallFont
            text: row.checking ? i18n("Checking…") : row.last() + "  ·  " + row.next()
            color: row.item.lastStatus === "error" && !row.checking ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
        }

        RowLayout {
            objectName: "watchConfirm"
            visible: row.confirming
            Layout.fillWidth: true
            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: i18n("Remove this watch?")
            }
            QQC2.Button {
                objectName: "watchConfirmRemove"
                text: i18n("Remove")
                icon.name: "edit-delete"
                onClicked: {
                    row.confirming = false;
                    row.removeRequested();
                }
            }
            QQC2.Button {
                text: i18n("Cancel")
                onClicked: row.confirming = false
            }
        }
    }
}
