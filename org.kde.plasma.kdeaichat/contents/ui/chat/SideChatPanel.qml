// The side chat panel (chat/SideChats.qml holds its state): covers the chat with the open side chat's
// messages, a box and Send/Stop, or with the list of a message's side chats. "Add to chat" under an
// answer puts it into the chat's message box as a quote; Drop (asks first) deletes the side chat.
// Text is shown as plain text. `chat` is the widget root (main.qml).
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "SideChats.js" as SideChats
import "ImageExtract.js" as ImageExtract

// i18n() comes from Plasma (KLocalizedContext), which qmllint cannot see.
// qmllint disable unqualified

Rectangle {
    id: panel
    objectName: "sideChatPanel"

    property var chat: null
    readonly property var side: chat ? chat.sideChats : null
    readonly property alias input: sideInput
    property bool confirmingDrop: false

    visible: !!side && side.open && side.available
    color: Kirigami.Theme.backgroundColor
    Kirigami.Theme.colorSet: Kirigami.Theme.Window
    Kirigami.Theme.inherit: false

    onVisibleChanged: {
        confirmingDrop = false;
        if (visible && side.current)
            sideInput.forceActiveFocus();
        else if (!visible && chat && typeof chat.focusInput === "function")
            chat.focusInput();   // closed: back to the message box
    }

    // Keeps clicks and wheel events away from the chat underneath.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onWheel: wheel => wheel.accepted = true
    }

    Keys.onEscapePressed: panel.side.close()
    // Esc is this panel's: the chat's own Esc shortcut (stop the reply) must not take it first.
    Keys.onShortcutOverride: event => { if (event.key === Qt.Key_Escape) event.accepted = true; }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Kirigami.Units.largeSpacing
        spacing: Kirigami.Units.smallSpacing

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            PC3.Button {
                objectName: "sideBackButton"
                icon.name: "go-previous"
                text: i18n("Back to chat")
                onClicked: panel.side.close()
            }
            Kirigami.Heading {
                level: 4
                text: i18n("Side chat")
                Layout.fillWidth: true
                elide: Text.ElideRight
            }
            PC3.Button {
                objectName: "sideDropButton"
                visible: !!panel.side && !!panel.side.current
                icon.name: "edit-delete"
                text: i18n("Drop")
                onClicked: panel.confirmingDrop = true
            }
        }

        PC3.Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            elide: Text.ElideRight
            maximumLineCount: 3
            opacity: 0.75
            textFormat: Text.PlainText
            text: panel.side && panel.side.anchorMessage
                ? i18n("From: “%1”. The AI sees the chat up to this message and your side messages here. Tools are off and the chat is not changed.", SideChats.anchorLabel(panel.side.anchorMessage))
                : ""
        }

        // Drop asks first.
        RowLayout {
            objectName: "sideDropConfirm"
            visible: panel.confirmingDrop
            Layout.fillWidth: true
            PC3.Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: i18n("Delete this side chat?")
            }
            PC3.Button {
                text: i18n("Cancel")
                onClicked: panel.confirmingDrop = false
            }
            PC3.Button {
                objectName: "sideDropConfirmButton"
                icon.name: "edit-delete"
                text: i18n("Drop")
                onClicked: {
                    panel.confirmingDrop = false;
                    panel.side.drop(panel.side.current.id);
                }
            }
        }

        // The side chats of the message, when it has several.
        ColumnLayout {
            visible: !!panel.side && !panel.side.current
            Layout.fillWidth: true
            Layout.fillHeight: visible
            spacing: Kirigami.Units.smallSpacing

            ListView {
                objectName: "sideList"
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: panel.side ? panel.side.anchorSideChats : []
                delegate: PC3.ItemDelegate {
                    required property var modelData
                    required property int index
                    objectName: "sideListItem"
                    width: ListView.view.width
                    icon.name: "dialog-messages"
                    text: modelData.messages.length > 0
                        ? SideChats.anchorLabel(modelData.messages[0], 50)
                        : i18n("Empty side chat")
                    onClicked: panel.side.show(modelData)
                }
            }
            PC3.Button {
                objectName: "sideNewButton"
                icon.name: "list-add"
                text: i18n("New side chat")
                onClicked: panel.side.startNew()
            }
        }

        // The open side chat.
        ListView {
            id: messageList
            objectName: "sideMessages"
            visible: !!panel.side && !!panel.side.current
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: Kirigami.Units.largeSpacing
            model: panel.side ? panel.side.viewMessages : []
            onCountChanged: positionViewAtEnd()
            onContentHeightChanged: if (atYEnd || panel.side.busy) positionViewAtEnd()
            QQC2.ScrollBar.vertical: PC3.ScrollBar {}

            PC3.Label {
                anchors.centerIn: parent
                visible: messageList.count === 0
                width: parent.width - Kirigami.Units.gridUnit * 2
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                opacity: 0.6
                text: i18n("Ask a side question about this message.")
            }

            delegate: ColumnLayout {
                id: row
                required property var modelData
                objectName: "sideMessage"
                width: ListView.view.width - Kirigami.Units.largeSpacing
                spacing: 0
                readonly property bool mine: modelData.role === "user"

                PC3.Label {
                    text: row.mine ? i18n("You") : i18n("Assistant")
                    font.bold: true
                    opacity: 0.7
                }
                // As in the chat: selectable, links open after a check, right-click copies, the chat's text size.
                MessageText {
                    objectName: "sideMessageText"
                    Layout.fillWidth: true
                    chat: panel.chat
                    // A reply is Markdown, made safe as in the chat (no image or HTML is ever loaded); your own text is plain.
                    plain: row.mine
                    text: row.mine ? String(row.modelData.content || "") : ImageExtract.safeMarkdown(String(row.modelData.content || ""))
                }
                PC3.Label {
                    objectName: "sideUsage"
                    visible: row.modelData.tokens !== undefined && !!panel.chat
                    text: visible ? panel.chat.formatTokensUsage(row.modelData.tokens, row.modelData.tokens.cost) : ""
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                }
                PC3.Button {
                    objectName: "sideAddToChat"
                    visible: !row.mine && !row.modelData.streaming
                    flat: true
                    icon.name: "format-text-blockquote"
                    text: i18n("Add to chat")
                    onClicked: panel.side.addToChat(row.modelData)
                }
            }
        }

        PC3.Label {
            objectName: "sideError"
            visible: !!panel.side && panel.side.errorText !== ""
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Kirigami.Theme.negativeTextColor
            textFormat: Text.PlainText
            text: panel.side ? panel.side.errorText : ""
        }

        RowLayout {
            visible: !!panel.side && !!panel.side.current
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            QQC2.ScrollView {
                Layout.fillWidth: true
                Layout.maximumHeight: Kirigami.Units.gridUnit * 6
                PC3.TextArea {
                    id: sideInput
                    objectName: "sideInput"
                    Accessible.name: i18n("Side question")
                    placeholderText: i18n("Side question…")
                    wrapMode: TextEdit.Wrap
                    font: panel.chat && panel.chat.prefs ? panel.chat.prefs.scaledFont(Kirigami.Theme.defaultFont) : Kirigami.Theme.defaultFont
                    Keys.onPressed: event => {
                        // The send key from Settings (Enter or Ctrl+Enter), as in the message box.
                        var prefs = panel.chat && panel.chat.prefs ? panel.chat.prefs : null;
                        if (prefs ? prefs.sendsMessage(event) : (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) {
                            event.accepted = true;
                            panel.submit();
                        }
                    }
                }
            }
            PrimaryButton {
                objectName: "sideSendButton"
                visible: !panel.side || !panel.side.busy
                enabled: sideInput.text.trim() !== ""
                icon.name: "document-send"
                text: i18n("Send")
                onClicked: panel.submit()
            }
            PC3.Button {
                objectName: "sideStopButton"
                visible: !!panel.side && panel.side.busy
                icon.name: "process-stop"
                text: i18n("Stop")
                onClicked: panel.side.stop()
            }
        }
    }

    function submit() {
        if (panel.side.send(sideInput.text))
            sideInput.text = "";
    }
}
