// The one base for a page over the chat (audit U38, U39, U40, U47): background tasks,
// ACP sessions, the schedule editor and side chats. It gives:
//  - one header: Back + title (+ `headerActions` on the right), or none with showHeader: false;
//  - Esc goes back, and the chat's own Esc shortcut (stop the reply) never sees it;
//  - clicks and the wheel stay off the chat underneath;
//  - closed: the cursor goes back to the message box.
// The page under it is turned off while this is open (FullRepresentationContent.qml), so
// Tab can't walk into it either. Back and Esc emit back(); with closeOnBack (the default)
// the page then closes itself. `chat` is the widget root.
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

Rectangle {
    id: page

    property var chat: null
    property string title: ""
    property bool showHeader: true
    // false: back() only tells the page, which decides (a step back inside it, a Cancel...).
    property bool closeOnBack: true
    // What the Back button is called for screen readers and its tooltip.
    property string backName: i18n("Back to chat")
    // Items placed at the right end of the header.
    property alias headerActions: actionsRow.data
    // The page's content, below the header.
    default property alias content: body.data
    readonly property alias header: headerRow

    signal back()

    function goBack() {
        back();
        if (closeOnBack)
            visible = false;
    }

    visible: false
    color: Kirigami.Theme.backgroundColor
    Kirigami.Theme.colorSet: Kirigami.Theme.Window
    Kirigami.Theme.inherit: false

    onVisibleChanged: if (!visible && chat && typeof chat.focusInput === "function") chat.focusInput()
    Keys.onShortcutOverride: event => { if (event.key === Qt.Key_Escape) event.accepted = true; }
    Keys.onEscapePressed: goBack()

    // Keeps clicks and wheel events away from the chat underneath.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onWheel: wheel => wheel.accepted = true
    }

    RowLayout {
        id: headerRow
        visible: page.showHeader
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Kirigami.Units.largeSpacing
        spacing: Kirigami.Units.smallSpacing

        IconToolButton {
            objectName: "overlayBack"
            icon.name: page.LayoutMirroring.enabled ? "go-next" : "go-previous"
            text: page.backName
            onClicked: page.goBack()
        }
        Kirigami.Heading {
            Layout.fillWidth: true
            level: 2
            text: page.title
            elide: Text.ElideRight
            textFormat: Text.PlainText
        }
        RowLayout {
            id: actionsRow
            spacing: Kirigami.Units.smallSpacing
        }
    }

    Item {
        id: body
        anchors.top: page.showHeader ? headerRow.bottom : parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Kirigami.Units.largeSpacing
        anchors.topMargin: page.showHeader ? Kirigami.Units.smallSpacing : Kirigami.Units.largeSpacing
    }
}
