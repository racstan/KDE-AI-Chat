// Everything under the header: the conversation with its composer, and the
// history. `chat.historyOnlyMode` is the history toggle. In a wide popup the
// history slides in beside the chat; in a narrow one it takes the whole view
// until a chat is chosen.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "Motion.js" as Motion

Item {
    id: body

    property var chat: null
    // Room to keep free in the bottom corners for the popup's resize grip
    // (chat/ResizeHandle.qml): the composer and the history end short of it.
    property real roomBottomLeft: 0
    property real roomBottomRight: 0

    // From this width the history sits beside the chat.
    readonly property real sideThreshold: Kirigami.Units.gridUnit * 40
    // The side panel: wider in a wide popup, so titles fit, but never more
    // than about a third of it (at least 15 grid units).
    readonly property real panelWidth: Math.round(Math.max(Kirigami.Units.gridUnit * 15, Math.min(Kirigami.Units.gridUnit * 20, width * 0.28)))
    readonly property bool sideHistory: width >= sideThreshold
    // The side panel on the right instead (Settings › Appearance).
    readonly property bool onRight: !!chat && !!chat.prefs && chat.prefs.historyOnRight
    readonly property bool historyOpen: chat.historyOnlyMode
    // The history replaces the chat (narrow popup).
    readonly property bool historyFull: historyOpen && !sideHistory
    readonly property alias chatView: view
    // The first-run setup is on screen (chat/ChatView.qml).
    readonly property bool settingUp: view.settingUp
    readonly property alias composerItem: composer
    readonly property alias historyPane: pane
    // The SessionList, while it exists.
    readonly property var sessionList: historyLoader.item

    signal attachRequested()
    signal chatInfoRequested()

    // Ctrl+Shift+F (chat/ChatShortcuts.qml): the history, with its search field focused.
    function openSearch() {
        chat.historyOnlyMode = true;
        Qt.callLater(function() {
            if (body.sessionList)
                body.sessionList.focusSearch();
        });
    }

    readonly property alias projectEditor: editor

    // Builds the history while nothing else happens, so the first open is quick too.
    Timer {
        interval: 1500
        running: !historyLoader.keep && !!body.chat
        onTriggered: historyLoader.keep = true
    }
    // Once built, the hidden list is shown at zero width for a moment, so its rows are made now
    // and not on the first open.
    Timer {
        id: warmTimer
        interval: 200
        onTriggered: pane.warming = false
    }
    // A closed history starts afresh next time: no old search.
    onHistoryOpenChanged: if (!historyOpen && sessionList)
        sessionList.search.field.text = ""

    // Creating and editing projects, from the history or any chat's menu.
    ProjectEditor {
        id: editor
        chat: body.chat
    }

    // Tells the chat that the history sits beside it, so New chat leaves it open.
    Binding {
        target: body.chat
        property: "historySidePanel"
        value: body.sideHistory
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0
        layoutDirection: body.onRight ? Qt.RightToLeft : Qt.LeftToRight

        Item {
            id: pane

            // The width the history is shown at: nothing, the side panel, or all of it.
            readonly property real shownWidth: !body.historyOpen ? 0 : (body.sideHistory ? body.panelWidth + Kirigami.Units.smallSpacing : body.width)

            Layout.fillHeight: true
            Layout.preferredWidth: shownWidth
            property bool warming: false
            visible: shownWidth > 0 || width > 0 || warming
            clip: true

            Behavior on Layout.preferredWidth {
                enabled: body.sideHistory && !Motion.reduced(Kirigami.Units)
                NumberAnimation {
                    duration: Kirigami.Units.longDuration
                    easing.type: Easing.OutCubic
                }
            }

            Loader {
                id: historyLoader

                // Built once, in the background soon after the chat opens, and kept (hidden while
                // closed), so opening the history only shows it.
                property bool keep: false
                active: keep || body.historyOpen
                asynchronous: !body.historyOpen
                onLoaded: {
                    Qt.callLater(function() { historyLoader.keep = true; });   // not while `active` is being worked out
                    if (!body.historyOpen) {
                        pane.warming = true;
                        warmTimer.restart();
                    }
                }
                // On the side the panel slides in from.
                x: body.onRight && !body.historyFull ? pane.width - width : 0
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: !body.sideHistory ? body.width : body.panelWidth

                sourceComponent: Component {
                    SessionList {
                        chat: body.chat
                        closeOnSelect: body.historyFull
                        bottomRoom: body.historyFull ? Math.max(body.roomBottomLeft, body.roomBottomRight)
                            : (body.onRight ? body.roomBottomRight : body.roomBottomLeft)
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: !body.historyFull
            spacing: Kirigami.Units.smallSpacing

            // The chat's mode (OpenCode / Pi) can't be used right now; the chat stays in it.
            NoticeBanner {
                objectName: "modeNotice"
                isError: true
                dismissible: true
                text: body.chat.modeNotice || ""
                onDismissed: body.chat.modeNotice = ""
            }

            // Settings now select another mode for new chats than this chat's.
            ModeMismatchBanner {
                chat: body.chat
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Kirigami.Units.cornerRadius
                color: Kirigami.Theme.alternateBackgroundColor
                clip: true

                ChatView {
                    id: view
                    anchors.fill: parent
                    anchors.margins: Kirigami.Units.smallSpacing
                    visible: !body.historyFull
                    chat: body.chat
                }
            }

            Composer {
                id: composer
                settingUp: body.settingUp
                Layout.leftMargin: pane.shownWidth > 0 && !body.onRight ? 0 : body.roomBottomLeft
                Layout.rightMargin: pane.shownWidth > 0 && body.onRight ? 0 : body.roomBottomRight
                chat: body.chat
                onAttachRequested: body.attachRequested()
                onChatInfoRequested: body.chatInfoRequested()
            }
        }
    }
}
