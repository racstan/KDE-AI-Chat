// The buttons under a message, kept calm (audit U18): Copy, one main action
// (Regenerate on a reply, with Longer/Shorter; Edit on your own message) and
// "⋮" for the rest: edit a reply, read aloud, resend, quote (a chip above the
// message box, Composer.qml), remember (RememberPopup.qml), send to phone (KDE
// Connect, while that feature is on), side chat (chat/SideChats.qml, direct
// chats, while that feature is on) and delete. While editing: Save and Cancel;
// while this message is read aloud: Stop.
//
// The "⋮" entries are Actions (`menuActions`, with `shown`); the menu is built when opened.
// The row shows on hover, pick or focus, always with touch (U17), never while streaming;
// it stays in the layout (opacity), so nothing moves and Tab reaches it.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Templates as T
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "Motion.js" as Motion
import org.kde.plasma.components as PC3
import "MessageContent.js" as MessageContent
import "ReadAloudAction.js" as ReadAloudAction
// i18n() comes from Plasma (KLocalizedContext), which qmllint cannot see.
// qmllint disable unqualified

RowLayout {
    id: actions
    objectName: "messageActions"

    property var chat: null
    property var message: ({})
    property int messageIndex: -1
    property bool streaming: false
    property bool editing: false
    // Text the user selected in this message, read aloud or remembered instead of all of it.
    property string selectedText: ""
    // The pointer is over the message.
    property bool hovered: false
    // The message is picked with Up/Down (ChatView.qml).
    property bool selected: false
    // The "⋮" menu while it is open.
    property var openMenu: null
    // Keyboard focus is on one of the buttons.
    readonly property Item focusItem: Window.window ? Window.window.activeFocusItem : null
    readonly property bool focusWithin: {
        var item = focusItem;
        while (item) {
            if (item === actions)
                return true;
            item = item.parent;
        }
        return false;
    }
    readonly property bool shown: !streaming && (hovered || focusWithin || editing || selected || !!openMenu
                                                 || Kirigami.Settings.tabletMode || Kirigami.Settings.hasTransientTouchInput)
    // True while the pointer is on "⋮" or its menu is open (its entries use the selection).
    readonly property bool keepSelection: !!openMenu || ((more.item as PC3.ToolButton)?.hovered ?? false)

    readonly property string role: message.role || ""
    readonly property bool isReply: role === "assistant" || role === "opencode_assistant"
    readonly property bool mine: role === "user" || role === "queued"
    // A reply that is only pictures has their own buttons (MessageImages.qml): only Delete here.
    readonly property bool imageOnly: (message.images || []).length > 0 && !String(message.content || "").trim()
    readonly property var voice: chat ? chat.voiceManagerRef : null
    readonly property bool speakingThis: !!voice && voice.isPlaying && chat.playingMessageIndex === messageIndex
    readonly property string selection: selectedText.trim() ? selectedText : ""

    spacing: 0
    opacity: shown ? 1 : 0
    enabled: !streaming

    Behavior on opacity {
        enabled: !Motion.reduced(Kirigami.Units)
        NumberAnimation {
            duration: Kirigami.Units.shortDuration
        }
    }

    // Small buttons, so the row adds little height under a message.
    readonly property real buttonSize: Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing * 2

    component Button: IconToolButton {
        icon.width: Kirigami.Units.iconSizes.small
        icon.height: Kirigami.Units.iconSizes.small
        padding: Kirigami.Units.smallSpacing
        implicitWidth: actions.buttonSize
        implicitHeight: actions.buttonSize
    }

    // A Plasma ToolButton takes a few ms to build and every message has a
    // row of them, so each button is built only if the message shows it,
    // and, with a `builder` (chat/DeferredBuilder.qml), one at a time after
    // the first frame instead of all while the chat opens.
    property var builder: null
    property int built: builder ? 0 : buttonCount
    readonly property int buttonCount: 6

    // Builds the next button; false once all are built.
    function buildStep() {
        built++;
        return built < buttonCount;
    }
    Component.onCompleted: if (builder) builder.add(actions)
    Component.onDestruction: if (builder) builder.remove(actions)

    component Optional: Loader {
        property int order: 0
        property bool shown: true
        active: shown && actions.built > order
        visible: active
    }

    function startEdit() {
        chat.editingMessageIndex = messageIndex;
        chat.editingDraft = message.content || "";
    }

    Optional {
        order: 1
        shown: actions.editing
        sourceComponent: Button {
            objectName: "saveEditButton"
            icon.name: "dialog-ok-apply"
            text: i18n("Save edit")
            onClicked: actions.chat.saveEditedMessage()
        }
    }

    Optional {
        order: 2
        shown: actions.editing
        sourceComponent: Button {
            objectName: "cancelEditButton"
            icon.name: "dialog-cancel"
            text: i18n("Cancel edit")
            onClicked: {
                actions.chat.editingMessageIndex = -1;
                actions.chat.editingDraft = "";
            }
        }
    }

    // While this message is read aloud, Stop stays in reach.
    Optional {
        order: 3
        shown: actions.speakingThis
        sourceComponent: Button {
            objectName: "stopReadingButton"
            icon.name: "media-playback-stop"
            text: i18n("Stop reading")
            onClicked: ReadAloudAction.toggle(actions.chat, actions.messageIndex, actions.message.content)
        }
    }

    Optional {
        order: 0
        shown: !actions.imageOnly && !actions.editing
        sourceComponent: Button {
            objectName: "copyButton"
            icon.name: "edit-copy"
            text: i18n("Copy")
            onClicked: actions.chat.copyTextToClipboard(actions.message.content || "")
        }
    }

    // The main action: Regenerate (with Longer/Shorter) on a reply, Edit on your own message.
    Optional {
        order: 4
        shown: actions.isReply && !actions.imageOnly && !actions.editing
        sourceComponent: Button {
            id: regenerate
            objectName: "regenerateButton"
            icon.name: "view-refresh"
            text: i18n("Regenerate")
            onClicked: {
                var menu = regenerateMenu.createObject(regenerate) as T.Menu;
                menu.closed.connect(menu.destroy);
                menu.popup(regenerate, 0, regenerate.height);
            }
        }
    }
    Optional {
        order: 4
        shown: actions.mine && !actions.editing
        sourceComponent: Button {
            objectName: "editButton"
            icon.name: "document-edit"
            text: i18n("Edit")
            onClicked: actions.startEdit()
        }
    }

    Optional {
        id: more
        order: 5
        shown: !actions.editing
        sourceComponent: Button {
            id: moreButton
            objectName: "messageMoreButton"
            icon.name: "overflow-menu"
            text: i18n("More actions")
            onClicked: actions.openMoreMenu(moreButton)
        }
    }

    // The "⋮" entries. `shown` decides which are in the menu.
    component MenuAction: QQC2.Action {
        property bool shown: true
    }
    readonly property list<QtObject> menuActions: [
        MenuAction {
            objectName: "editReplyButton"
            shown: !actions.mine && actions.role !== "error" && !actions.imageOnly
            icon.name: "document-edit"
            text: i18n("Edit")
            onTriggered: actions.startEdit()
        },
        MenuAction {
            objectName: "readAloudButton"
            shown: !!actions.chat && actions.chat.voiceTtsEnabled && actions.role !== "error" && !actions.imageOnly && !actions.speakingThis
            icon.name: "audio-speakers"
            text: actions.selection ? i18n("Read selection aloud") : i18n("Read aloud")
            onTriggered: ReadAloudAction.toggle(actions.chat, actions.messageIndex, actions.selection || actions.message.content)
        },
        // Ask again from your own message: its replies are dropped and it is sent anew.
        MenuAction {
            objectName: "resendButton"
            shown: actions.role === "user"
            enabled: !(actions.chat && actions.chat.loading)
            icon.name: "mail-send"
            text: i18n("Resend")
            onTriggered: actions.regenerate("")
        },
        // Quote this message in your next one (also Ctrl+Q on a picked message).
        MenuAction {
            objectName: "quoteButton"
            shown: MessageContent.canQuote(actions.message)
            enabled: !!actions.chat && !!actions.chat.composerRef
            icon.name: "format-text-blockquote"
            text: i18n("Quote")
            onTriggered: actions.chat.composerRef.addQuote(actions.message)
        },
        // Save this message (or the selected part) as a memory; never from an incognito chat (chat/Incognito.qml).
        MenuAction {
            objectName: "rememberButton"
            shown: MessageContent.canQuote(actions.message) && !!actions.chat && !!actions.chat.memory
                   && !(actions.chat.incognito && actions.chat.incognito.active)
            icon.name: "bookmark-new"
            text: actions.selection ? i18n("Remember selection") : i18n("Remember")
            onTriggered: (rememberPopup.createObject(actions, {
                "chat": actions.chat,
                "sessionId": actions.chat.currentSessionId,
                "initialText": actions.selection || actions.message.content || ""
            }) as RememberPopup).open()
        },
        // Share the text to a paired phone (chat/KdeConnect.qml); only while that feature is on.
        MenuAction {
            objectName: "sendToPhoneButton"
            shown: !!actions.chat && !!actions.chat.kdeConnect && actions.chat.kdeConnect.available === true
                   && (actions.role === "user" || actions.isReply) && !actions.imageOnly
            icon.name: "smartphone"
            text: i18n("Send to phone")
            onTriggered: actions.chat.kdeConnect.send(actions.message.content || "")
        },
        // A side question about this message (chat/SideChats.qml); direct chats only.
        MenuAction {
            objectName: "sideChatButton"
            shown: !!actions.chat && !!actions.chat.sideChats && actions.chat.sideChats.available === true
                   && (actions.role === "user" || actions.isReply) && !actions.imageOnly && !!actions.message.id
            icon.name: "dialog-messages"
            text: i18n("Side chat")
            onTriggered: actions.chat.sideChats.openFor(actions.message, false)
        },
        MenuAction {
            objectName: "deleteButton"
            icon.name: "trash-empty"
            text: i18n("Delete")
            onTriggered: actions.chat.deleteMessage(actions.messageIndex)
        }
    ]

    // The ⋮ entries shown now; with a name (objectName), only that entry, or null.
    function shownMenuActions(name) {
        var list = [];
        for (var i = 0; i < menuActions.length; i++)
            if (menuActions[i].shown && (!name || menuActions[i].objectName === name)) list.push(menuActions[i]);
        return name ? (list[0] || null) : list;
    }

    function openMoreMenu(button) {
        var menu = moreMenu.createObject(button) as T.Menu;
        openMenu = menu;
        menu.closed.connect(function() { actions.openMenu = null; menu.destroy(); });
        menu.popup(button, 0, button.height);
    }

    Component {
        id: moreMenu
        PC3.Menu {
            id: menu
            objectName: "messageMoreMenu"
            Instantiator {
                model: actions.shownMenuActions()
                delegate: PC3.MenuItem {
                    required property var modelData
                    action: modelData
                    objectName: modelData.objectName + "Item"
                }
                onObjectAdded: (index, object) => menu.insertItem(index, object)
                onObjectRemoved: (index, object) => menu.removeItem(object)
            }
        }
    }

    Component {
        id: rememberPopup
        RememberPopup {}
    }

    readonly property int laterMessages: chat && chat.messages ? Math.max(0, chat.messages.length - messageIndex - 1) : 0

    function regenerate(modifier) {
        if (laterMessages > 0)
            confirmDrop.createObject(actions, {"modifier": modifier}).open();
        else
            chat.regenerateResponse(messageIndex, modifier);
    }

    Component {
        id: confirmDrop
        QQC2.Popup {
            id: confirm
            property string modifier: ""
            objectName: "regenerateConfirm"
            parent: QQC2.Overlay.overlay
            anchors.centerIn: parent
            modal: true
            focus: true
            closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutside
            padding: Kirigami.Units.largeSpacing
            onClosed: destroy()

            contentItem: ColumnLayout {
                spacing: Kirigami.Units.largeSpacing

                PC3.Label {
                    objectName: "regenerateConfirmText"
                    // Kept inside a narrow panel (about 300 px).
                    Layout.maximumWidth: Math.min(Kirigami.Units.gridUnit * 18, (confirm.parent ? confirm.parent.width : 400) - Kirigami.Units.largeSpacing * 4)
                    wrapMode: Text.Wrap
                    text: actions.isReply
                        ? i18np("Regenerating removes this reply and the %1 message after it.", "Regenerating removes this reply and the %1 messages after it.", actions.laterMessages)
                        : i18np("Resending removes the %1 message after this one.", "Resending removes the %1 messages after this one.", actions.laterMessages)
                }

                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    spacing: Kirigami.Units.smallSpacing

                    PC3.Button {
                        text: i18n("Cancel")
                        icon.name: "dialog-cancel"
                        onClicked: confirm.close()
                    }

                    PrimaryButton {
                        objectName: "regenerateConfirmButton"
                        text: actions.isReply ? i18n("Regenerate") : i18n("Resend")
                        icon.name: "view-refresh"
                        onClicked: {
                            confirm.close();
                            actions.chat.regenerateResponse(actions.messageIndex, confirm.modifier);
                        }
                    }
                }
            }
        }
    }

    Component {
        id: regenerateMenu
        PC3.Menu {
            PC3.MenuItem {
                text: i18n("Regenerate")
                icon.name: "view-refresh"
                onTriggered: actions.regenerate("")
            }
            PC3.MenuItem {
                text: i18n("Longer")
                icon.name: "format-list-ordered"
                onTriggered: actions.regenerate("Please provide a longer, more detailed and comprehensive response.")
            }
            PC3.MenuItem {
                text: i18n("Shorter")
                icon.name: "format-list-unordered"
                onTriggered: actions.regenerate("Please provide a shorter, more concise and brief response.")
            }
        }
    }

}
