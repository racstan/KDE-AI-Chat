// The secondary tools beside the message box (chat/Composer.qml): Attach, Paste,
// Screenshot and Run as background task. Each one is defined once, as an action,
// and shown either as its own button (wide) or inside one "More" menu (narrow).
// Dictation, the context ring, Send and Stop stay in the composer.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// i18n() comes from Plasma (KLocalizedContext), which qmllint cannot see.
// qmllint disable unqualified

RowLayout {
    id: tools

    // The widget root (main.qml), the composer (attachRequested), its input,
    // its command runner (startTask) and its ScreenshotCapture.
    property var chat: null
    property var composer: null
    property var input: null
    property var runner: null
    property var capture: null
    // The composer is too narrow for the buttons side by side: they fold into the menu.
    property bool narrow: false

    readonly property alias moreButton: moreButton
    readonly property alias menu: moreMenu
    readonly property var actions: [attachAction, pasteAction, screenshotAction, taskAction]
    readonly property int visibleCount: [attachAction, pasteAction, screenshotAction, taskAction].filter(function(a) { return a.visible; }).length
    readonly property bool anyVisible: visibleCount > 0

    spacing: Kirigami.Units.smallSpacing

    Kirigami.Action {
        id: attachAction
        objectName: "attachButton"
        icon.name: "mail-attachment"
        text: i18n("Attach files")
        tooltip: i18n("Attach files (images, PDF, CSV, Word documents)")
        onTriggered: tools.composer.attachRequested()
    }

    Kirigami.Action {
        id: pasteAction
        objectName: "pasteButton"
        icon.name: "edit-paste"
        text: i18n("Paste from clipboard")
        tooltip: i18n("Paste file or text from clipboard")
        onTriggered: {
            tools.chat.checkClipboardForAttachments();
            var txt = tools.chat.readClipboardText();
            if (txt && txt.trim() !== "" && !/^(\s*file:\/\/\S+\s*)+$/.test(txt))  // copied files are attached, not pasted as file:// text
                tools.input.insert(tools.input.cursorPosition, txt);
        }
    }

    // A picture of the current window for the message (chat/ScreenshotCapture.qml); only while that feature is on.
    Kirigami.Action {
        id: screenshotAction
        objectName: "screenshotButton"
        visible: !!tools.capture && tools.capture.available
        enabled: !!tools.capture && !tools.capture.busy
        icon.name: "camera-photo"
        text: i18n("Attach a screenshot of the current window")
        tooltip: i18n("Close this chat for a moment and attach a picture of the window you were in. Nothing is sent until you send it.")
        onTriggered: tools.capture.capture()
    }

    // Hands the typed text to a background task instead of sending it (chat/Tasks.qml); only while that feature is on.
    Kirigami.Action {
        id: taskAction
        objectName: "runAsTaskButton"
        visible: !!tools.chat.tasksRef && tools.chat.tasksRef.featureOn && !tools.chat.agUiMode && !tools.chat.acpMode && !(tools.chat.incognito && tools.chat.incognito.active)
        enabled: tools.chat.chatInputText.trim() !== "" && tools.chat.chatInputText.trim().charAt(0) !== "/"
        icon.name: "view-task"
        text: i18n("Run as background task")
        tooltip: i18n("Run this as a background task: it keeps working after you close the chat and the answer comes back here")
        onTriggered: tools.runner.startTask(tools.input.text.trim())
    }

    Repeater {
        model: tools.actions

        PC3.ToolButton {
            required property var modelData

            objectName: modelData.objectName
            visible: !tools.narrow && modelData.visible
            enabled: modelData.enabled
            icon.name: modelData.icon.name
            display: QQC2.AbstractButton.IconOnly
            Layout.preferredHeight: Kirigami.Units.gridUnit * 3
            Layout.preferredWidth: Kirigami.Units.gridUnit * 1.5
            Accessible.name: modelData.text
            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.text: modelData.tooltip
            onClicked: modelData.trigger()
        }
    }

    PC3.ToolButton {
        id: moreButton
        objectName: "moreToolsButton"
        visible: tools.narrow && tools.anyVisible
        icon.name: "overflow-menu"
        display: QQC2.AbstractButton.IconOnly
        Layout.preferredHeight: Kirigami.Units.gridUnit * 3
        Layout.preferredWidth: Kirigami.Units.gridUnit * 1.5
        Accessible.name: i18n("More")
        QQC2.ToolTip.visible: hovered && !moreMenu.visible
        QQC2.ToolTip.text: i18n("More")
        onClicked: moreMenu.popup(moreButton, 0, -moreMenu.implicitHeight)
    }

    PC3.Menu {
        id: moreMenu
        objectName: "moreToolsMenu"

        Repeater {
            model: tools.actions

            PC3.MenuItem {
                required property var modelData

                objectName: modelData.objectName + "Item"
                visible: modelData.visible
                height: visible ? implicitHeight : 0
                enabled: modelData.enabled
                icon.name: modelData.icon.name
                text: modelData.text
                onTriggered: modelData.trigger()
            }
        }
    }
}
