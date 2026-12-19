// One task opened from the Tasks list: what it was asked, how it ended, the card for a tool or permission it
// waits on (Allow / Deny), its notes (edit and save) and the last log lines. `tasks` is chat/Tasks.qml.
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "Tasks.js" as Logic

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

ColumnLayout {
    id: detail

    property var tasks: null
    property string taskId: ""
    // {ok, task, notes, pending, log} from task_get.
    property var info: ({})
    property string saveNote: ""
    readonly property var task: tasks && taskId !== "" ? (tasks.taskById(taskId) || info.task || null) : null
    signal closeRequested()
    signal openChatRequested(string chatId)

    spacing: Kirigami.Units.largeSpacing

    function load() {
        if (!tasks || taskId === "")
            return;
        tasks.detail(taskId, function(result) {
            detail.info = result;
            if (!notes.activeFocus && result.notes !== undefined)
                notes.text = String(result.notes);
        });
    }

    onTaskIdChanged: { saveNote = ""; notes.text = ""; info = ({}); load(); }
    // The card and the log follow the task while it runs.
    Connections {
        target: detail.tasks
        function onListChanged() { if (detail.visible) detail.load(); }
    }

    RowLayout {
        Layout.fillWidth: true
        IconToolButton {
            objectName: "taskBack"
            icon.name: "go-previous"
            text: i18n("Back to the tasks")
            onClicked: detail.closeRequested()
        }
        Kirigami.Heading {
            Layout.fillWidth: true
            level: 3
            text: detail.task ? detail.task.title : ""
            elide: Text.ElideRight
        }
        PC3.Button {
            objectName: "taskGoToChat"
            text: i18n("Go to chat")
            icon.name: "go-jump"
            enabled: !!detail.task && detail.task.chatId !== ""
            Accessible.name: i18n("Go to the chat this task came from")
            onClicked: detail.openChatRequested(detail.task.chatId)
        }
    }

    // A tool or permission the task waits for: nothing goes on until the user answers.
    Rectangle {
        id: card
        objectName: "taskApproval"
        Layout.fillWidth: true
        visible: !!detail.info.pending && !!detail.task && detail.task.state === "needs_you"
        implicitHeight: cardColumn.implicitHeight + Kirigami.Units.largeSpacing * 2
        radius: Kirigami.Units.cornerRadius
        color: Qt.rgba(Kirigami.Theme.neutralTextColor.r, Kirigami.Theme.neutralTextColor.g, Kirigami.Theme.neutralTextColor.b, 0.15)
        ColumnLayout {
            id: cardColumn
            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing
            PC3.Label {
                Layout.fillWidth: true
                font.bold: true
                wrapMode: Text.Wrap
                text: detail.info.pending ? i18n("This task wants to use: %1", detail.info.pending.tool) : ""
            }
            PC3.Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                maximumLineCount: 6
                elide: Text.ElideRight
                text: detail.info.pending ? detail.info.pending.summary : ""
            }
            RowLayout {
                PC3.Button {
                    objectName: "taskAllow"
                    text: i18n("Allow")
                    icon.name: "dialog-ok-apply"
                    Accessible.name: i18n("Allow this once")
                    onClicked: detail.tasks.answer(detail.taskId, detail.info.pending.id, true, function() { detail.load(); })
                }
                PC3.Button {
                    objectName: "taskDeny"
                    text: i18n("Deny")
                    icon.name: "dialog-cancel"
                    Accessible.name: i18n("Deny this request")
                    onClicked: detail.tasks.answer(detail.taskId, detail.info.pending.id, false, function() { detail.load(); })
                }
            }
        }
    }

    PC3.Label {
        Layout.fillWidth: true
        text: detail.task ? i18n(Logic.STATE_LABELS[detail.task.state] || detail.task.state) + (Logic.detailLine(detail.task) !== "" ? ": " + Logic.detailLine(detail.task) : "") : ""
        wrapMode: Text.Wrap
        opacity: 0.8
    }

    Kirigami.Heading { level: 4; text: i18n("Request") }
    PC3.Label {
        Layout.fillWidth: true
        text: detail.task ? detail.task.request : ""
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
    }

    Kirigami.Heading { level: 4; text: i18n("Answer"); visible: answer.visible }
    PC3.Label {
        id: answer
        Layout.fillWidth: true
        visible: !!detail.task && String(detail.task.result || "") !== ""
        text: detail.task ? detail.task.result : ""
        wrapMode: Text.Wrap
        textFormat: Text.MarkdownText
    }

    Kirigami.Heading { level: 4; text: i18n("Notes") }
    PC3.Label {
        Layout.fillWidth: true
        text: i18n("The task reads these notes every time it runs, and can add to them. Only the newest 8,000 characters are sent.")
        wrapMode: Text.Wrap
        opacity: 0.7
        font.pointSize: Kirigami.Theme.smallFont.pointSize
    }
    PC3.TextArea {
        id: notes
        objectName: "taskNotes"
        Keys.onTabPressed: nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason)
        Keys.onBacktabPressed: nextItemInFocusChain(false).forceActiveFocus(Qt.BacktabFocusReason)
        Layout.fillWidth: true
        Layout.minimumHeight: Kirigami.Units.gridUnit * 6
        wrapMode: TextEdit.Wrap
        Accessible.name: i18n("Task notes")
    }
    RowLayout {
        PC3.Button {
            objectName: "taskSaveNotes"
            text: i18n("Save notes")
            icon.name: "document-save"
            Accessible.name: i18n("Save the notes")
            onClicked: detail.tasks.saveNotes(detail.taskId, notes.text, function(result) {
                detail.saveNote = result.ok === true ? i18n("Saved.") : String(result.error || i18n("The notes could not be saved."));
            })
        }
        PC3.Label { text: detail.saveNote; opacity: 0.8 }
    }

    Kirigami.Heading { level: 4; text: i18n("Log"); visible: logRepeater.count > 0 }
    Repeater {
        id: logRepeater
        model: (detail.info.log || []).slice(-30).reverse()
        delegate: PC3.Label {
            required property var modelData
            Layout.fillWidth: true
            text: new Date(modelData.t * 1000).toLocaleTimeString(Qt.locale(), Locale.ShortFormat) + "  " + modelData.kind + (modelData.text ? ": " + String(modelData.text).substring(0, 160) : (modelData.tool ? ": " + modelData.tool : (modelData.name ? ": " + modelData.name : "")))
            elide: Text.ElideRight
            font.family: "monospace"
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            opacity: 0.8
        }
    }
}
