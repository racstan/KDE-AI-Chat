// "ACP sessions…" from the chat's ⋮ menu (while Settings › Features › ACP agents is on): the ACP agent's
// earlier sessions, also those started outside the widget (in a terminal or an editor). Open makes one an
// ACP chat with its history (chat/AcpMode.qml openSession); Delete removes it from the agent, after a second
// click. It covers the chat view until closed. `chat` is the widget root; `acp` its chat/AcpMode.qml.
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "TimeFormat.js" as TimeFormat

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

Rectangle {
    id: overlay

    property var chat: null
    property var acp: null
    property var rows: []
    property string cursor: ""
    property bool busy: false
    property bool supported: true
    property bool canDelete: false
    property bool canOpen: false
    property string error: ""
    // Waiting for the second click of "Delete": the session's id.
    property string deleteAsked: ""

    function openList() {
        visible = true;
        forceActiveFocus();
        rows = [];
        cursor = "";
        deleteAsked = "";
        load();
    }

    // more: the next page (cursor) instead of the first.
    function load(more) {
        if (!acp)
            return;
        busy = true;
        error = "";
        acp.sessionsCall("/sessions", {"cursor": more ? cursor : ""}, function(ok, result) {
            overlay.busy = false;
            if (!ok) {
                overlay.error = String(result);
                return;
            }
            overlay.supported = result.supported !== false;
            overlay.canDelete = result.canDelete === true;
            overlay.canOpen = result.canOpen === true;
            overlay.rows = (more ? overlay.rows : []).concat(result.sessions || []);
            overlay.cursor = String(result.nextCursor || "");
        });
    }

    function open(row) {
        busy = true;
        error = "";
        acp.openSession(row, canOpen, function(ok, message) {
            overlay.busy = false;
            if (ok)
                overlay.visible = false;
            else
                overlay.error = message;
        });
    }

    function remove(row) {
        busy = true;
        deleteAsked = "";
        acp.sessionsCall("/sessions/delete", {"sessionId": row.sessionId}, function(ok, result) {
            overlay.busy = false;
            if (ok)
                overlay.rows = overlay.rows.filter(function(r) { return r.sessionId !== row.sessionId; });
            else
                overlay.error = String(result);
        });
    }

    function when(text) {
        var ms = Date.parse(text);
        return isNaN(ms) ? "" : TimeFormat.formatDateTime(ms);
    }

    visible: false
    // Closed: the cursor goes back to the message box (keyboard users keep their place).
    onVisibleChanged: if (!visible && chat && typeof chat.focusInput === "function") chat.focusInput()
    // Esc closes it (and not the chat's own Esc shortcut, which would stop a reply underneath).
    Keys.onShortcutOverride: event => { if (event.key === Qt.Key_Escape) event.accepted = true; }
    Keys.onEscapePressed: visible = false
    color: Kirigami.Theme.backgroundColor
    Kirigami.Theme.colorSet: Kirigami.Theme.Window
    Kirigami.Theme.inherit: false

    // Keeps clicks and wheel events away from the chat underneath.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onWheel: wheel => wheel.accepted = true
    }

    PC3.ScrollView {
        id: scroll
        anchors.fill: parent
        anchors.margins: Kirigami.Units.largeSpacing
        contentWidth: availableWidth

        ColumnLayout {
            width: scroll.availableWidth
            spacing: Kirigami.Units.largeSpacing

            RowLayout {
                Layout.fillWidth: true
                Kirigami.Heading {
                    Layout.fillWidth: true
                    level: 2
                    text: i18n("Sessions of %1", overlay.acp ? overlay.acp.agentName : i18n("the ACP agent"))
                }
                PC3.BusyIndicator {
                    running: overlay.busy
                    visible: overlay.busy
                    Layout.preferredHeight: Kirigami.Units.iconSizes.medium
                    Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                }
                PC3.ToolButton {
                    objectName: "acpSessionsRefresh"
                    icon.name: "view-refresh"
                    enabled: !overlay.busy
                    Accessible.name: i18n("Load the list again")
                    PC3.ToolTip.visible: hovered
                    PC3.ToolTip.text: i18n("Load the list again")
                    onClicked: overlay.openList()
                }
                PC3.ToolButton {
                    objectName: "acpSessionsClose"
                    icon.name: "window-close"
                    Accessible.name: i18n("Close the session list")
                    PC3.ToolTip.visible: hovered
                    PC3.ToolTip.text: i18n("Close the session list")
                    onClicked: overlay.visible = false
                }
            }

            PC3.Label {
                Layout.fillWidth: true
                text: overlay.canOpen ? i18n("The agent's earlier sessions, also those started outside this widget. Open one to continue it here, with what was said.")
                                      : i18n("The agent's earlier sessions, also those started outside this widget. Open one to continue it here (this agent can't show what was said before).")
                wrapMode: Text.Wrap
                opacity: 0.7
            }

            PC3.Label {
                objectName: "acpSessionsError"
                Layout.fillWidth: true
                visible: overlay.error !== ""
                text: overlay.error
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                color: Kirigami.Theme.negativeTextColor
            }

            PC3.Label {
                objectName: "acpSessionsEmpty"
                Layout.fillWidth: true
                visible: !overlay.busy && overlay.error === "" && overlay.rows.length === 0
                text: overlay.supported ? i18n("No sessions yet.") : i18n("This agent can't list its sessions.")
                horizontalAlignment: Text.AlignHCenter
            }

            Repeater {
                model: overlay.rows
                delegate: ColumnLayout {
                    id: item
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    RowLayout {
                        objectName: "acpSessionRow"
                        Layout.fillWidth: true
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            PC3.Label {
                                Layout.fillWidth: true
                                text: item.modelData.title || i18n("Untitled session")
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                                font.bold: true
                            }
                            PC3.Label {
                                Layout.fillWidth: true
                                text: [item.modelData.cwd, overlay.when(item.modelData.updatedAt)].filter(function(t) { return t; }).join(" · ")
                                elide: Text.ElideMiddle
                                textFormat: Text.PlainText
                                opacity: 0.7
                                font: Kirigami.Theme.smallFont
                            }
                        }
                        PC3.Button {
                            objectName: "acpSessionOpen"
                            text: i18n("Open")
                            icon.name: "document-open"
                            enabled: !overlay.busy
                            Accessible.name: i18n("Open the session %1 as a chat", item.modelData.title)
                            onClicked: overlay.open(item.modelData)
                        }
                        PC3.ToolButton {
                            objectName: "acpSessionDelete"
                            visible: overlay.canDelete
                            icon.name: "edit-delete"
                            enabled: !overlay.busy
                            Accessible.name: i18n("Delete the session %1", item.modelData.title)
                            PC3.ToolTip.visible: hovered
                            PC3.ToolTip.text: i18n("Delete the session %1", item.modelData.title)
                            onClicked: overlay.deleteAsked = item.modelData.sessionId
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: overlay.deleteAsked === item.modelData.sessionId
                        PC3.Label {
                            Layout.fillWidth: true
                            text: i18n("Delete this session from the agent? This can't be undone. A chat here that continues it keeps its messages.")
                            wrapMode: Text.Wrap
                        }
                        PC3.Button {
                            objectName: "acpSessionDeleteConfirm"
                            text: i18n("Delete")
                            icon.name: "edit-delete"
                            onClicked: overlay.remove(item.modelData)
                        }
                        PC3.Button {
                            text: i18n("Keep")
                            onClicked: overlay.deleteAsked = ""
                        }
                    }
                }
            }

            PC3.Button {
                objectName: "acpSessionsMore"
                Layout.alignment: Qt.AlignHCenter
                visible: overlay.cursor !== "" && !overlay.busy
                text: i18n("Show more")
                onClicked: overlay.load(true)
            }
        }
    }
}
