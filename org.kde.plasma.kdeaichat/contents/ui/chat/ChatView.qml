// The list of messages in the current chat.
//
// The one scroll rule: the list follows new content while chat.userScrolledUp
// is false. Scrolling away from the end (wheel, drag, scrollbar) stops
// following; reaching the end again, or pressing "Latest", resumes it.
//
// Browsing by keyboard: list.selectedIndex is the message picked with
// Up/Down (-1: none). The input (Composer.qml) calls browse()/jumpFirst()/
// jumpLatest() through chat.msgListViewRef while it is empty. Clicking the
// chat (a message's text or between messages) gives the list the focus, and
// while it has it Up/Down browse: with nothing picked, Up picks the latest
// message and Down goes back to the input. Not while a message is edited in
// place: its box keeps Up/Down.
import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "MessageContent.js" as MessageContent
import "ShortcutList.js" as ShortcutList
// i18n() comes from Plasma (KLocalizedContext), which qmllint cannot see.
// qmllint disable unqualified

Item {
    id: chatView

    property var chat: null
    readonly property alias list: list
    // The first-run setup is shown instead of the empty chat (the status badge and folder bar step aside).
    readonly property bool settingUp: firstRun.shown
    // True while the model replaces all its rows: the list lets go of it and
    // takes it back afterwards, which builds only the delegates at the end.
    // (Positioning at the end while the list applies a big insert makes it
    // build delegates one by one up from the end.)
    property bool replacing: false
    onReplacingChanged: if (replacing) chatView.list.clearSelection()

    Connections {
        target: chatView.chat ? chatView.chat.messageModel : null
        function onAboutToReplace() { chatView.replacing = true; }
        function onReplaced() { chatView.replacing = false; }
    }

    ListView {
        id: list

        anchors.fill: parent
        model: chatView.chat && !chatView.replacing ? chatView.chat.messageModel : null
        // The gap between messages, at the density from Settings › Appearance.
        spacing: chatView.chat && chatView.chat.prefs ? chatView.chat.prefs.spaced(Kirigami.Units.largeSpacing) : Kirigami.Units.largeSpacing
        clip: true
        // While "Latest" shows, room below the last message so the button never covers its text or buttons.
        bottomMargin: latestButton.visible ? latestButton.height + Kirigami.Units.largeSpacing * 2 : 0
        cacheBuffer: Kirigami.Units.gridUnit * 40
        // No current item: it would keep row 0's delegate alive for nothing.
        currentIndex: -1
        // Delegates build their buttons after the first frame and keep this
        // much room for them.
        readonly property DeferredBuilder builder: DeferredBuilder {}
        readonly property real buttonHeight: buttonMetrics.implicitHeight
        // Smooth touchpad kinetics (issue #3).
        boundsBehavior: Flickable.DragAndOvershootBounds
        flickDeceleration: 1800
        maximumFlickVelocity: 6000
        pixelAligned: false
        keyNavigationEnabled: false

        // The message picked with the keyboard, or -1.
        property int selectedIndex: -1
        function clearSelection() { selectedIndex = -1; }
        function select(i) {
            if (i < 0 || i >= count)
                return;
            selectedIndex = i;
            if (chatView.chat)
                chatView.chat.userScrolledUp = i < count - 1;
            positionViewAtIndex(i, ListView.Contain);
            forceActiveFocus();
        }
        // Whether the key event is the shortcut `id` as set in Settings › Appearance (ShortcutList.js).
        function isKey(event, id) {
            var overrides = chatView.chat && chatView.chat.prefs ? chatView.chat.prefs.chatShortcuts : "";
            return ShortcutList.matches(event.key, event.modifiers, ShortcutList.keysFor(id, overrides));
        }
        // The quote key (Ctrl+Q by default): quotes the picked message for the next one (chips above the
        // input, which gets the focus). Returns whether it did.
        function quoteSelected() {
            var message = chatView.chat && selectedIndex >= 0 ? chatView.chat.messages[selectedIndex] : null;
            if (!message || !chatView.chat.composerRef || !MessageContent.canQuote(message))
                return false;
            chatView.chat.composerRef.addQuote(message);
            return true;
        }
        // Jumps to (picks and shows) the message with this id, e.g. from a
        // quote: false when it is no longer in the chat.
        function jumpToMessage(id) {
            var row = chatView.chat && id !== "" ? chatView.chat.messageModel.indexOfKey(String(id)) : -1;
            if (row < 0)
                return false;
            select(row);
            return true;
        }
        // Shows message `id` (else row `index`) as soon as the chat just
        // opened is in the list: a search result (chat/ChatSearchPanel.qml).
        property var pendingReveal: null
        function reveal(id, index) {
            pendingReveal = {"id": String(id || ""), "index": index, "tries": 0};
            revealTimer.restart();
        }
        function _revealNow() {
            var r = pendingReveal;
            if (!r || ++r.tries > 40)
                return true;
            if (chatView.replacing || count === 0)
                return false;
            pendingReveal = null;
            if (!jumpToMessage(r.id) && r.index >= 0)
                select(Math.min(r.index, count - 1));
            return true;
        }
        // Up (delta -1) or Down (+1) one message. Down past the latest hands
        // focus back to the input. Returns whether it did anything.
        function browse(delta) {
            if (count === 0)
                return false;
            if (selectedIndex < 0) {
                if (delta > 0)
                    return false;
                select(count - 1);
            } else if (selectedIndex + delta >= count) {
                leave();
            } else {
                select(Math.max(0, selectedIndex + delta));
            }
            return true;
        }
        function leave() {
            clearSelection();
            if (chatView.chat)
                chatView.chat.focusInput();
        }
        function jumpFirst() {
            if (count === 0)
                return false;
            select(0);
            return true;
        }
        // The latest message: no selection, and the list follows again.
        function jumpLatest() {
            if (count === 0)
                return false;
            clearSelection();
            if (chatView.chat)
                chatView.chat.scrollToBottom(true);
            return true;
        }

        Keys.onPressed: function(event) {
            var plain = !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier));
            // Not from a field being typed in (an edit in place, a question's answer).
            var focused = list.Window.activeFocusItem;
            var typing = !!focused && focused !== list && list.prop(focused, "cursorPosition") !== undefined && list.prop(focused, "readOnly") === false;
            var editing = typing || (!!chatView.chat && chatView.chat.editingMessageIndex >= 0);
            if (list.isKey(event, "browseUp") && !editing) {
                browse(-1);
            } else if (list.isKey(event, "browseDown") && !editing) {
                if (!browse(1))
                    leave();
            } else if (list.isKey(event, "firstMessage")) {
                jumpFirst();
            } else if (list.isKey(event, "latestMessage")) {
                jumpLatest();
                if (chatView.chat)
                    chatView.chat.focusInput();
            } else if (selectedIndex >= 0 && list.isKey(event, "quote")) {
                if (!quoteSelected())
                    return;
            } else if (event.key === Qt.Key_Escape && selectedIndex >= 0) {
                leave();
            } else if (!editing && plain && event.text.length === 1 && event.text >= " " && event.text !== "\x7f") {
                // Typing goes to the input, with this character.
                clearSelection();
                if (chatView.chat && chatView.chat.composerRef)
                    chatView.chat.composerRef.typeText(event.text);
            } else {
                return;
            }
            event.accepted = true;
        }

        delegate: MessageDelegate {
            width: list.width - (scrollBar.visible ? scrollBar.width : 0)
            chat: chatView.chat
        }

        function follow() {
            // Not while the user drags or flicks: userMoved() decides then.
            if (!chatView.chat || chatView.chat.userScrolledUp || count === 0 || moving || scrollBar.pressed)
                return;
            if (holdsStill()) {
                if (!atYEnd)
                    chatView.chat.userScrolledUp = true;
                return;
            }
            positionViewAtEnd();
        }
        // "Follow the answer" off (Settings › Chat): a reply being written
        // doesn't move the view; "New messages" shows once it goes past the end.
        function holdsStill() {
            return !!chatView.chat && !!chatView.chat.prefs && !chatView.chat.prefs.autoScroll && chatView.chat.loading;
        }
        onAtYEndChanged: if (!atYEnd && !moving && holdsStill()) chatView.chat.userScrolledUp = true
        function userMoved() {
            if (chatView.chat)
                chatView.chat.userScrolledUp = !atYEnd;
        }
        // A flick or drag that started while following and did not go up
        // keeps following, even if it ends short of the end: the content grew
        // while it moved (a picture that loaded, more text), and follow()
        // waits while the list moves.
        property bool followingAtStart: false
        property real startY: 0
        function movedByFlick() {
            if (followingAtStart && !atYEnd && contentY >= startY - 1) {
                if (!moving)
                    positionViewAtEnd();
                return;
            }
            userMoved();
        }

        onContentHeightChanged: follow()
        onHeightChanged: follow()
        onCountChanged: {
            if (selectedIndex >= count)
                selectedIndex = -1;
            follow();
        }
        onMovementStarted: {
            followingAtStart = !!chatView.chat && !chatView.chat.userScrolledUp;
            startY = contentY;
        }
        onMovementEnded: movedByFlick()
        onDraggingChanged: if (!dragging) movedByFlick()
        Component.onCompleted: if (chatView.chat) chatView.chat.msgListViewRef = list

        // A click in the chat gives it the keyboard (for Up/Down), unless
        // something in it (a message's text, an edit box) already took it or
        // it was on a button (the input keeps the focus then, as before).
        // A property of whatever item it is (undefined if it has none).
        function prop(item, name) { return item[name]; }
        function onButton(x, y) {
            var item = list.contentItem.childAt(x + list.contentX, y + list.contentY);
            var at = list.mapToItem(item, x, y);
            while (item) {
                if (list.prop(item, "checkable") !== undefined && list.prop(item, "pressed") !== undefined)
                    return true;
                var inner = item.childAt(at.x, at.y);
                if (inner)
                    at = item.mapToItem(inner, at.x, at.y);
                item = inner;
            }
            return false;
        }
        TapHandler {
            onTapped: function(eventPoint) {
                if (!list.activeFocus && !list.onButton(eventPoint.position.x, eventPoint.position.y))
                    list.forceActiveFocus();
            }
        }

        WheelHandler {
            target: list
            orientation: Qt.Vertical
            onWheel: function(event) {
                var delta = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y / 8;
                if (delta === 0)
                    return;
                var top = list.originY;
                var bottom = Math.max(top, list.originY + list.contentHeight - list.height);
                var target = Math.max(top, Math.min(list.contentY - delta, bottom));
                // Stop following first: moving can build a delegate, change
                // contentHeight and call follow() before userMoved() runs.
                if (chatView.chat && target < bottom)
                    chatView.chat.userScrolledUp = true;
                list.contentY = target;
                list.userMoved();
                event.accepted = true;
            }
        }

        QQC2.ScrollBar.vertical: PC3.ScrollBar {
            id: scrollBar
            onPressedChanged: if (!pressed) list.userMoved()
            onPositionChanged: if (pressed) list.userMoved()
        }
    }

    // After the switch has scrolled to the end (ChatNavigation.qml), not before.
    Timer {
        id: revealTimer
        interval: 50
        repeat: true
        onTriggered: if (list._revealNow()) stop()
    }

    // An empty chat: guidance instead of a blank panel. Decided from the
    // chat's messages, not the list's count, which is 0 for a moment while a
    // chat opens (building this then would slow opening every chat).
    Loader {
        anchors.fill: parent
        active: !!chatView.chat && !chatView.replacing && (chatView.chat.messages || []).length === 0 && !firstRun.shown
        visible: active
        sourceComponent: EmptyState {
            chat: chatView.chat
        }
    }

    // Until a provider works, the empty chat offers to set one up instead (FirstRun.qml).
    FirstRun {
        id: firstRun
        objectName: "firstRun"
        anchors.fill: parent
        chat: chatView.chat
    }

    PC3.ToolButton {
        id: buttonMetrics
        visible: false
        icon.name: "edit-copy"
        display: PC3.AbstractButton.IconOnly
    }

    PC3.Button {
        id: latestButton
        objectName: "latestButton"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Kirigami.Units.largeSpacing
        visible: !!chatView.chat && chatView.chat.userScrolledUp && list.count > 0
        text: chatView.chat && chatView.chat.loading ? i18n("New messages") : i18n("Latest")
        icon.name: "go-down"
        onClicked: chatView.chat.scrollToBottom(true)
    }
}
