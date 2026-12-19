// The toolbar above the chat: the history toggle, pin, settings, the chat
// title (with the incognito mark), New chat, New incognito chat, the Chat
// info panel and a "More" menu (rename, jump, export, clear). Every button
// has an accessible name.
//
// Things that live outside the chat (the settings action, dialogs) are
// requested through signals; the parent wires them up.
pragma ComponentBehavior: Bound

import QtCore
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Templates as T
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "ShortcutList.js" as ShortcutList

// i18n() comes from Plasma (KLocalizedContext), which qmllint cannot see.
// qmllint disable unqualified

RowLayout {
    id: header

    property var chat: null
    property string appName: "KDE AI Chat"
    // The history takes the whole view (a narrow popup), so chat actions are
    // hidden and the toggle reads "Back to chat". Set by FullRepresentationContent.
    property bool historyFull: chat ? chat.historyOnlyMode : false
    // Which buttons show (Settings › Appearance, chat/ChatPrefs.qml); all by default.
    readonly property var prefs: chat && chat.prefs ? chat.prefs : null
    readonly property var incognito: chat ? chat.incognito || null : null
    readonly property bool inIncognito: !!incognito && incognito.active
    // A shortcut's keys as set in Settings › Appearance, for the tooltips (t11).
    function keys(id) { return ShortcutList.keysFor(id, prefs ? prefs.chatShortcuts : ""); }

    signal settingsRequested()
    signal chatControlsRequested()
    signal exportRequested(string suggestedFile)
    signal scheduleRequested()
    signal tasksRequested()
    signal acpSessionsRequested()
    signal shortcutsRequested()

    function exportFileName() {
        var cleanTitle = (header.chat.currentSessionTitle || "New Chat").replace(/[\/\?<>\\:\*\|":\s]+/g, "_");
        var now = new Date();
        var year = now.getFullYear();
        var month = String(now.getMonth() + 1).padStart(2, "0");
        var day = String(now.getDate()).padStart(2, "0");
        var hour = String(now.getHours()).padStart(2, "0");
        var min = String(now.getMinutes()).padStart(2, "0");
        var sec = String(now.getSeconds()).padStart(2, "0");
        var timestamp = year + "-" + month + "-" + day + "_" + hour + "-" + min + "-" + sec;
        var docs = String(StandardPaths.writableLocation(StandardPaths.DocumentsLocation)).replace(/\/+$/, "");
        return docs + "/" + encodeURIComponent(cleanTitle + "_" + timestamp + ".md");
    }

    function clearChat() {
        header.chat.messages = [];
        header.chat.editingMessageIndex = -1;
        header.chat.editingDraft = "";
        header.chat.clearCurrentOpenCodeSessionIfNeeded();
        header.chat.saveCurrentSessionState(true);
    }

    Layout.fillWidth: true

    // Disabled buttons get no hover, so the header tracks the pointer to
    // still say why New chat and New incognito chat are off during a reply.
    HoverHandler {
        id: headerHover
    }

    function pointerOver(item) {
        if (!headerHover.hovered || !item.visible)
            return false;
        var p = item.mapFromItem(header, headerHover.point.position.x, headerHover.point.position.y);
        return item.contains(p);
    }

    readonly property alias busyTip: busyTip
    readonly property string busyReason: i18n("Available when the reply is finished")

    // Its own tooltip: Qt (6.12+) doesn't show a disabled control's attached one.
    QQC2.ToolTip {
        id: busyTip
        readonly property Item target: [newChatButton, incognitoButton].filter(function(b) {
            return !b.enabled && header.pointerOver(b);
        })[0] || null
        parent: target || header
        visible: target !== null
        text: target ? target.Accessible.name + "\n" + header.busyReason : ""
        delay: Kirigami.Units.toolTipDelay
    }

    IconToolButton {
        id: historyButton
        objectName: "historyButton"
        // "Back to chat" always shows: it is the way out of the history.
        visible: header.historyFull || !header.prefs || header.prefs.showHistoryButton

        readonly property string label: header.historyFull ? i18n("Back to chat")
            : (header.chat.historyOnlyMode ? i18n("Hide history") : i18n("Show history"))

        icon.name: header.historyFull ? "go-previous-symbolic" : "view-history"
        checkable: !header.historyFull
        checked: !header.historyFull && header.chat.historyOnlyMode
        text: label
        shortcut: header.keys("history")
        onClicked: header.chat.historyOnlyMode = !header.chat.historyOnlyMode
    }

    // In the pop-out window (chat/PopOut.qml) the pin keeps the window above other windows.
    readonly property var popOut: chat && chat.popOut ? chat.popOut : null
    readonly property bool inWindow: !!popOut && popOut.open

    IconToolButton {
        objectName: "pinButton"
        visible: !header.prefs || header.prefs.showPinButton
        icon.name: header.inWindow ? "window-keep-above" : "window-pin"
        checkable: true
        checked: header.inWindow ? header.popOut.keepAbove : !header.chat.hideOnWindowDeactivate
        onToggled: {
            if (header.inWindow)
                header.popOut.setKeepAbove(checked);
            else
                header.chat.hideOnWindowDeactivate = !checked;
        }
        // One fixed name; screen readers announce the state from `checked` (audit U5).
        text: header.inWindow ? i18n("Keep above other windows") : i18n("Keep open")
        toolTip: header.inWindow
            ? (checked ? i18n("Unpin (other windows can cover it)") : i18n("Pin (keep above other windows)"))
            : (checked ? i18n("Unpin (close when clicking away)") : i18n("Pin (keep open)"))
    }


    IconToolButton {
        objectName: "settingsButton"
        visible: !header.prefs || header.prefs.showSettingsButton
        icon.name: "configure"
        text: i18n("Open Settings")
        shortcut: header.keys("settings")
        onClicked: header.settingsRequested()
    }

    // The title takes what the buttons leave and elides. It must never widen
    // the header: a Label's minimum width is its text width unless set to 0.
    PC3.Label {
        textFormat: Text.PlainText
        text: header.historyFull ? i18n("%1 History", header.appName) : (header.chat.currentSessionTitle || i18n("New Chat"))
        font.bold: true
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        clip: true
    }

    // An incognito chat is marked (chat/IncognitoBadge.qml); its text goes in a narrower header.
    IncognitoBadge {
        id: incognitoBadge
        visible: !header.historyFull && header.inIncognito
        chat: header.chat
        compact: header.width < Kirigami.Units.gridUnit * 36
    }

    // New chat: a plain "+" with no menu. It sits away from the More button,
    // whose menu opens on hover and used to hang under this one.
    IconToolButton {
        id: newChatButton
        objectName: "newChatButton"
        visible: !header.prefs || header.prefs.showNewChatButton
        icon.name: "list-add"
        enabled: !header.chat.loading
        text: i18n("New chat")
        shortcut: header.keys("newChat")
        // With the history open, the chat starts in the project it shows.
        onClicked: {
            if (header.chat.historyOnlyMode && header.chat.projects)
                header.chat.projects.newChat();
            else
                header.chat.createSession(true);
        }
    }

    // A chat that is never saved (chat/Incognito.qml); while one is open, its mark has the close button.
    IconToolButton {
        id: incognitoButton
        objectName: "incognitoButton"
        visible: !!header.incognito && !header.inIncognito
        icon.name: "view-private"
        enabled: !header.chat.loading
        text: i18n("New incognito chat (never saved)")
        shortcut: header.keys("incognito")
        onClicked: header.incognito.start()
    }

    // Chat info: this chat's usage and its own settings.
    IconToolButton {
        id: infoButton
        objectName: "infoButton"
        visible: !header.historyFull && (!header.prefs || header.prefs.showInfoButton)
        icon.name: "documentinfo"
        text: i18n("Chat info")
        shortcut: header.keys("info")
        onClicked: header.chatControlsRequested()
    }

    // Everything else that acts on this chat, kept out of the toolbar.
    IconToolButton {
        id: moreButton
        objectName: "moreButton"
        readonly property alias menu: moreMenu
        readonly property alias projectMenu: moreMenu.projectMenu

        visible: !header.historyFull
        icon.name: "overflow-menu"
        text: i18n("More actions")
        QQC2.ToolTip.visible: hovered && !moreMenu.visible
        // A click or the keyboard (Enter/Space) opens the menu and focuses it.
        onClicked: {
            moreHover.hoverOpened = false;
            moreMenu.focus = true;
            moreMenu.popup(moreButton, 0, moreButton.height);
            moreMenu.forceActiveFocus();
        }

        // The menu opens as soon as the pointer is on the button and closes as
        // soon as the pointer is off the button and the menu (and its Move to
        // project submenu, which also opens at once). A menu opened by hover
        // does not take the keyboard focus from the message box; a click or
        // key makes it an ordinary menu that stays until dismissed.
        onHoveredChanged: {
            if (hovered && !moreMenu.opened) {
                moreHover.hoverOpened = true;
                moreMenu.focus = false;
                moreMenu.popup(moreButton, 0, moreButton.height);
            } else if (!hovered) {
                Qt.callLater(moreHover.closeIfLeft);
            }
        }
        QtObject {
            id: moreHover

            property bool hoverOpened: false

            // Checked once the pointer event is handled, so going from the
            // button onto the menu (or the menu onto the submenu) never closes it.
            function closeIfLeft() {
                if (moreHover.hoverOpened && moreMenu.opened && !moreButton.hovered
                        && !menuHover.hovered && !(moreMenu.projectMenu.opened && submenuHover.hovered))
                    moreMenu.close();
            }

            // Its item (made by the menu) opens the submenu without Qt's delay.
            property Connections submenuItem: Connections {
                target: moreMenu.opened ? moreMenu.projectItem() : null
                function onHoveredChanged() {
                    const item = moreMenu.projectItem() as T.MenuItem;
                    if (item && item.hovered && item.enabled && !moreMenu.projectMenu.opened)
                        item.click();
                }
            }
        }

        // The whole menu (padding too), and the submenu. Declared in an Item:
        // Qt crashes moving a handler out of a plain QtObject.
        HoverHandler {
            id: menuHover
            parent: moreMenu.contentItem ? moreMenu.contentItem.parent : moreButton
            onHoveredChanged: if (!hovered) Qt.callLater(moreHover.closeIfLeft)
        }
        HoverHandler {
            id: submenuHover
            parent: moreMenu.projectMenu.contentItem ? moreMenu.projectMenu.contentItem.parent : moreButton
            onHoveredChanged: if (!hovered) Qt.callLater(moreHover.closeIfLeft)
        }

        HeaderMoreMenu {
            id: moreMenu
            header: header
        }    }
}
