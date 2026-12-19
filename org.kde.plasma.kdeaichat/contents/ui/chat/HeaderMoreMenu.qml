// The toolbar's "More" menu (chat/ChatHeader.qml): rename, move to a project, jump (with the
// keys), schedule, background tasks, ACP sessions, pop out, keyboard shortcuts, export, clear.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import org.kde.plasma.components as PC3
import "ShortcutList.js" as ShortcutList

// i18n() comes from Plasma (KLocalizedContext), which qmllint cannot see.
// qmllint disable unqualified

PC3.Menu {
    id: moreMenu
    objectName: "headerMoreMenu"

    // The toolbar (chat/ChatHeader.qml): its chat, signals and helpers.
    required property var header
    readonly property alias projectMenu: projectMenu
    readonly property string overrides: !!moreMenu.header.chat && !!moreMenu.header.chat.prefs ? moreMenu.header.chat.prefs.chatShortcuts : ""
    // No fade: it is there (and gone) at once.
    enter: null
    exit: null
    // The item that opens "Move to project" (found by its submenu, not by position).
    function projectItem() {
        for (let i = 0; i < count; i++) {
            const item = itemAt(i) as T.MenuItem;
            if (item && item.subMenu === projectMenu)
                return item;
        }
        return null;
    }

    PC3.MenuItem {
        text: i18n("Rename chat")
        icon.name: "document-edit"
        onTriggered: {
            // The draft first: the rename row's field reads it when it appears.
            moreMenu.header.chat.currentChatRenameDraft = moreMenu.header.chat.currentSessionTitle || "";
            moreMenu.header.chat.renamingCurrentChat = !moreMenu.header.chat.renamingCurrentChat;
        }
    }
    // Puts the open chat in a project (or none); its mode stays.
    ProjectMenu {
        id: projectMenu
        objectName: "moveToProjectMenu"
        enter: null
        exit: null
        chat: moreMenu.header.chat
        enabled: !moreMenu.header.inIncognito
    }
    PC3.MenuSeparator {
    }
    ShortcutMenuItem {
        text: i18n("Jump to first message")
        shortcut: ShortcutList.keysFor("firstMessage", moreMenu.overrides)
        icon.name: "go-top"
        onTriggered: {
            var list = moreMenu.header.chat.msgListViewRef;
            if (list && list.count > 0) {
                moreMenu.header.chat.userScrolledUp = true;
                list.positionViewAtBeginning();
            }
        }
    }
    ShortcutMenuItem {
        text: i18n("Jump to previous message")
        shortcut: ShortcutList.keysFor("browseUp", moreMenu.overrides)
        icon.name: "go-up"
        onTriggered: moreMenu.header.chat.jumpOneMessageAbove()
    }
    ShortcutMenuItem {
        text: i18n("Jump to next message")
        shortcut: ShortcutList.keysFor("browseDown", moreMenu.overrides)
        icon.name: "go-down"
        onTriggered: moreMenu.header.chat.jumpOneMessageBelow()
    }
    ShortcutMenuItem {
        text: i18n("Jump to latest message")
        shortcut: ShortcutList.keysFor("latestMessage", moreMenu.overrides)
        icon.name: "go-bottom"
        onTriggered: {
            moreMenu.header.chat.userScrolledUp = false;
            moreMenu.header.chat.scrollToBottom(true);
        }
    }
    PC3.MenuSeparator {
    }
    PC3.MenuItem {
        objectName: "scheduleMessageItem"
        text: i18n("Schedule a message…")
        icon.name: "view-calendar"
        enabled: !moreMenu.header.inIncognito  // nothing can be scheduled into an incognito chat
        onTriggered: moreMenu.header.scheduleRequested()
    }
    PC3.MenuItem {
        objectName: "tasksItem"
        visible: !!moreMenu.header.chat.tasksRef && moreMenu.header.chat.tasksRef.featureOn
        height: visible ? implicitHeight : 0
        text: moreMenu.header.chat.tasksRef && moreMenu.header.chat.tasksRef.counts.active > 0 ? i18n("Background tasks (%1 running)…", moreMenu.header.chat.tasksRef.counts.active) : i18n("Background tasks…")
        icon.name: "view-task"
        onTriggered: moreMenu.header.tasksRequested()
    }
    PC3.MenuItem {
        objectName: "acpSessionsItem"
        visible: !!moreMenu.header.chat.plasmoid && moreMenu.header.chat.plasmoid.configuration.acpEnabled === true
        height: visible ? implicitHeight : 0
        text: i18n("ACP agent sessions…")
        icon.name: "view-list-details"
        onTriggered: moreMenu.header.acpSessionsRequested()
    }
    // The chat in its own window, or back in the panel (chat/PopOut.qml).
    PC3.MenuItem {
        objectName: "popOutItem"
        visible: !!moreMenu.header.popOut
        height: visible ? implicitHeight : 0
        text: moreMenu.header.inWindow ? i18n("Back to the panel") : i18n("Pop out into a window (beta)")
        icon.name: moreMenu.header.inWindow ? "window-minimize-pip" : "tab-detach"
        onTriggered: moreMenu.header.inWindow ? moreMenu.header.popOut.close(true) : moreMenu.header.popOut.popOutNow()
    }
    // Every chat shortcut and its keys (chat/ShortcutsPage.qml).
    PC3.MenuItem {
        objectName: "shortcutsItem"
        text: i18n("Keyboard shortcuts")
        icon.name: "input-keyboard"
        onTriggered: moreMenu.header.shortcutsRequested()
    }
    PC3.MenuItem {
        text: i18n("Export chat…")
        icon.name: "document-export"
        enabled: !moreMenu.header.chat.loading && moreMenu.header.chat.messages.length > 0
        onTriggered: moreMenu.header.exportRequested(moreMenu.header.exportFileName())
    }
    PC3.MenuItem {
        text: i18n("Clear chat")
        icon.name: "edit-clear-all"
        enabled: !moreMenu.header.chat.loading && moreMenu.header.chat.messages.length > 0
        onTriggered: moreMenu.header.clearChat()
    }
}
