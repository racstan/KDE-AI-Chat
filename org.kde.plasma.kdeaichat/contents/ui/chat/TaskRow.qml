// One row of the Tasks list: title, state, what the task is doing, and Open / Stop / Retry / Remove.
// The list (TaskList.qml) does the work; this only asks for it through signals.
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "Tasks.js" as Logic

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

Rectangle {
    id: row

    property var task: null
    property real nowSec: 0
    signal openRequested()
    signal stopRequested()
    signal retryRequested()
    signal removeRequested()

    readonly property color stateColor: !task ? Kirigami.Theme.textColor
        : task.state === "needs_you" ? Kirigami.Theme.neutralTextColor
        : task.state === "failed" ? Kirigami.Theme.negativeTextColor
        : task.state === "done" ? Kirigami.Theme.positiveTextColor
        : task.state === "running" ? Kirigami.Theme.highlightColor : Kirigami.Theme.disabledTextColor
    readonly property string stateText: task ? i18n(Logic.STATE_LABELS[task.state] || task.state) : ""
    readonly property string metaText: {
        if (!task)
            return "";
        var bits = [i18n(Logic.MODE_LABELS[task.mode] || task.mode)];
        if (task.model)
            bits.push(task.model);
        var time = Logic.elapsed(task, row.nowSec);
        if (time !== "")
            bits.push(time);
        return bits.join(" · ");
    }

    implicitHeight: content.implicitHeight + Kirigami.Units.largeSpacing * 2
    radius: Kirigami.Units.cornerRadius
    color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.05)
    Accessible.role: Accessible.ListItem
    Accessible.name: task ? i18n("%1, %2", task.title, stateText) : ""

    RowLayout {
        id: content
        anchors.fill: parent
        anchors.margins: Kirigami.Units.largeSpacing
        spacing: Kirigami.Units.largeSpacing

        Rectangle {
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: Kirigami.Units.smallSpacing
            implicitWidth: Kirigami.Units.smallSpacing * 2
            implicitHeight: implicitWidth
            radius: width / 2
            color: row.stateColor
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            PC3.Label {
                Layout.fillWidth: true
                text: row.task ? row.task.title : ""
                font.bold: true
                elide: Text.ElideRight
            }
            PC3.Label {
                Layout.fillWidth: true
                text: row.stateText + (row.metaText !== "" ? " · " + row.metaText : "")
                color: row.stateColor
                elide: Text.ElideRight
                font.pointSize: Kirigami.Theme.smallFont.pointSize
            }
            PC3.Label {
                Layout.fillWidth: true
                visible: text !== ""
                text: Logic.detailLine(row.task)
                opacity: 0.7
                elide: Text.ElideRight
                font.pointSize: Kirigami.Theme.smallFont.pointSize
            }
        }

        PC3.ToolButton {
            objectName: "taskOpen"
            icon.name: "document-open"
            Accessible.name: i18n("Open task")
            PC3.ToolTip.visible: hovered
            PC3.ToolTip.text: i18n("Open this task: its answer, notes and log")
            onClicked: row.openRequested()
        }
        PC3.ToolButton {
            objectName: "taskStop"
            visible: Logic.canStop(row.task)
            icon.name: "media-playback-stop"
            Accessible.name: i18n("Stop task")
            PC3.ToolTip.visible: hovered
            PC3.ToolTip.text: i18n("Stop this task")
            onClicked: row.stopRequested()
        }
        PC3.ToolButton {
            objectName: "taskRetry"
            visible: Logic.canRetry(row.task)
            icon.name: "view-refresh"
            Accessible.name: i18n("Retry task")
            PC3.ToolTip.visible: hovered
            PC3.ToolTip.text: i18n("Run this task again; OpenCode and Pi tasks go on in their session")
            onClicked: row.retryRequested()
        }
        PC3.ToolButton {
            objectName: "taskRemove"
            visible: Logic.canRemove(row.task)
            icon.name: "edit-delete"
            Accessible.name: i18n("Remove task")
            PC3.ToolTip.visible: hovered
            PC3.ToolTip.text: i18n("Remove this task and its notes")
            onClicked: row.removeRequested()
        }
    }
}
