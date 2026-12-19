// "Background tasks…" from the chat's ⋮ menu: the list of tasks over the chat, or one task opened (TaskDetail.qml).
// It covers the chat view until closed. `chat` is the widget root, `tasks` chat/Tasks.qml.
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "Tasks.js" as Logic

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

OverlayPage {
    id: overlay

    property var tasks: null
    property string openTaskId: ""
    // Waiting for the second click of "Remove": the task's id.
    property string removeAsked: ""

    function openList() {
        openTaskId = "";
        removeAsked = "";
        visible = true;
        forceActiveFocus();
        if (tasks)
            tasks.refresh();
    }

    title: i18n("Background tasks")
    // The task view has its own Back (to the list) and heading.
    showHeader: openTaskId === ""
    closeOnBack: false
    // In a task: back to the list; in the list: closed.
    onBack: { if (openTaskId !== "") openTaskId = ""; else visible = false; }

    PC3.ScrollView {
        id: scroll
        anchors.fill: parent
        contentWidth: availableWidth

        ColumnLayout {
            width: scroll.availableWidth
            spacing: Kirigami.Units.largeSpacing

            PC3.Label {
                Layout.fillWidth: true
                visible: overlay.openTaskId === ""
                text: i18n("A task keeps working after you close the chat. Start one with “Run as background task” under the message box, or with /task. Its answer comes back to the chat it started from.")
                wrapMode: Text.Wrap
                opacity: 0.7
            }

            PC3.Label {
                objectName: "tasksEmpty"
                Layout.fillWidth: true
                visible: overlay.openTaskId === "" && !!overlay.tasks && overlay.tasks.list.length === 0
                text: i18n("No tasks yet.")
                horizontalAlignment: Text.AlignHCenter
            }

            Repeater {
                model: overlay.openTaskId === "" && overlay.tasks ? overlay.tasks.list : []
                delegate: ColumnLayout {
                    id: item
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    TaskRow {
                        Layout.fillWidth: true
                        task: item.modelData
                        nowSec: overlay.tasks ? overlay.tasks.nowSec : 0
                        onOpenRequested: overlay.openTaskId = item.modelData.id
                        onStopRequested: overlay.tasks.stop(item.modelData.id)
                        onRetryRequested: overlay.tasks.retry(item.modelData.id, false)
                        onRemoveRequested: overlay.removeAsked = item.modelData.id
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: overlay.removeAsked === item.modelData.id
                        PC3.Label {
                            Layout.fillWidth: true
                            text: i18n("Remove this task, its notes and its log? This can't be undone.")
                            wrapMode: Text.Wrap
                        }
                        PC3.Button {
                            objectName: "taskRemoveConfirm"
                            text: i18n("Remove")
                            icon.name: "edit-delete"
                            Accessible.name: i18n("Remove the task for good")
                            onClicked: { overlay.tasks.remove(item.modelData.id); overlay.removeAsked = ""; }
                        }
                        PC3.Button {
                            text: i18n("Keep")
                            Accessible.name: i18n("Keep the task")
                            onClicked: overlay.removeAsked = ""
                        }
                    }
                }
            }

            TaskDetail {
                id: detail
                Layout.fillWidth: true
                visible: overlay.openTaskId !== ""
                tasks: overlay.tasks
                taskId: overlay.openTaskId
                onCloseRequested: overlay.openTaskId = ""
                onOpenChatRequested: function(chatId) {
                    overlay.visible = false;
                    if (overlay.chat)
                        overlay.chat.switchSession(chatId);
                }
            }
        }
    }
}
