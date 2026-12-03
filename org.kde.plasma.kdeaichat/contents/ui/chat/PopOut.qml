// The chat in its own window (Settings › Features › Pop-out window, beta, off by default).
//
// "Pop out" in the chat's header moves the chat from the panel popup into a normal window that can be
// dragged anywhere, also to another monitor. Only one chat view exists at a time: main.qml's popup view
// is unloaded while the window is open, and this window loads the same FullRepresentationContent.qml
// (all state lives in main.qml, so it is the same chat). The pin keeps the window above other windows;
// unpinned, other windows can cover it. Closing the window, or "Back to the panel", returns the chat to
// the popup. The panel icon then shows or hides the window instead of the popup.
//
// Wayland lets an app neither keep its window above others nor place it, so both go through the
// helper's popout_window (kdeaichat/popout_window.py: a short KWin script, the same on X11). The
// window's position is asked from KWin when it loses focus or closes, and restored when it opens.
// Size, position, the pin and whether it was open are kept in the widget's settings (popOut*).
import QtQuick
import QtQuick.Window
import org.kde.kirigami as Kirigami

// i18n() comes from Plasma (KLocalizedContext), which qmllint cannot see.
// qmllint disable unqualified

QtObject {
    id: popOut

    property var chat: null
    readonly property var config: chat && chat.plasmoid ? chat.plasmoid.configuration : null
    readonly property bool enabled: !!config && config.popOutEnabled === true
    // runHelper(command, payload, onDone(stdout)); tests replace it.
    property var runHelper: function(command, payload, onDone) {
        if (popOut.chat && popOut.chat.store)
            popOut.chat.store.runHelper(command, payload, onDone);
    }
    // The chat is in the window, not the popup.
    property bool open: false
    // The window is on screen (not hidden or minimised).
    readonly property bool shown: open && !!win && win.visible && win.visibility !== Window.Minimized
    readonly property bool keepAbove: !!config && config.popOutKeepAbove === true
    readonly property string title: (config && config.appDisplayName) || "KDE AI Chat"
    property Window win: null
    // The chat view the window shows; tests use a stand-in.
    property url contentSource: Qt.resolvedUrl("../FullRepresentationContent.qml")
    // The last answer from KWin (for tests and the status line).
    property var lastPlace: null

    readonly property Component windowComponent: Component {
        Window {
            id: window
            property alias contentActive: content.active
            title: popOut.title
            width: popOut.config && popOut.config.popOutWidth > 0 ? popOut.config.popOutWidth : 520
            height: popOut.config && popOut.config.popOutHeight > 0 ? popOut.config.popOutHeight : 720
            minimumWidth: Kirigami.Units.gridUnit * 18
            minimumHeight: Kirigami.Units.gridUnit * 20
            color: Kirigami.Theme.backgroundColor
            // The window manager's close button: back to the panel.
            onClosing: function(close) {
                close.accepted = false;
                popOut.close(false);
            }
            onActiveChanged: if (!active && visible) rememberTimer.restart()
            onWidthChanged: sizeTimer.restart()
            onHeightChanged: sizeTimer.restart()

            Loader {
                id: content
                anchors.fill: parent
                source: popOut.contentSource
                onStatusChanged: if (status === Loader.Error) console.warn("KDE AI Chat: the pop-out chat view failed to load");
            }
            Timer {
                id: sizeTimer
                interval: 800
                onTriggered: if (popOut.config && window.visible) {
                    popOut.config.popOutWidth = Math.round(window.width);
                    popOut.config.popOutHeight = Math.round(window.height);
                }
            }
            Timer {
                id: rememberTimer
                interval: 1500
                onTriggered: popOut.remember()
            }
        }
    }

    // Moves the chat into the window (from the header's Pop out button).
    function popOutNow() {
        if (!enabled || !chat)
            return;
        chat.expanded = false;
        if (!open) {
            open = true; // unloads the popup's view first: one chat view at a time
            if (config)
                config.popOutOpen = true;
            chat.triggerInitialLoad();
        }
        if (!win)
            win = windowComponent.createObject(popOut);
        present();
        place(true);
    }

    // Brings the window to the front (the panel icon, a notification, KRunner...).
    function present() {
        if (!win)
            return;
        win.showNormal();
        win.raise();
        win.requestActivate();
        if (chat && chat.focusInput)
            Qt.callLater(chat.focusInput);
    }

    // The panel icon: hide the window when it is the active one, else bring it up.
    function toggle() {
        if (win && win.active && win.visibility !== Window.Minimized) {
            remember();
            win.showMinimized();
        } else {
            present();
        }
    }

    // Back to the panel; showPopup opens the popup right away (the header's button).
    function close(showPopup) {
        if (!open)
            return;
        remember();
        var w = win;
        win = null;
        if (w) {
            // The window's view goes before the popup's comes back (one chat view at a time).
            w.contentActive = false; // qmllint disable missing-property
            w.hide();
            w.destroy();
        }
        open = false;
        if (config)
            config.popOutOpen = false;
        if (showPopup && chat)
            chat.expanded = true;
    }

    function setKeepAbove(on) {
        if (config)
            config.popOutKeepAbove = on === true;
        if (open)
            ask({"title": title, "keepAbove": on === true});
    }

    // Sets the pin and the saved position on the window (it may not be there yet: wait for it).
    function place(wait) {
        var payload = {"title": title, "keepAbove": keepAbove, "wait": wait === true};
        var pos = savedPosition();
        if (pos)
            payload.position = pos;
        ask(payload);
    }

    // Asks KWin where the window is, and keeps it.
    function remember() {
        if (open && win && win.visible)
            ask({"title": title});
    }

    function savedPosition() {
        var parts = String(config ? config.popOutPosition || "" : "").split(",");
        if (parts.length !== 2 || !/^-?\d+$/.test(parts[0]) || !/^-?\d+$/.test(parts[1]))
            return null;
        return {"x": parseInt(parts[0], 10), "y": parseInt(parts[1], 10)};
    }

    function ask(payload) {
        runHelper("popout_window", payload, function(stdout) {
            var data = null;
            try {
                data = JSON.parse(String(stdout || "").trim());
            } catch (e) {
                data = null;
            }
            popOut.lastPlace = data;
            if (data && data.found === true && typeof data.x === "number" && typeof data.y === "number" && popOut.config)
                popOut.config.popOutPosition = data.x + "," + data.y;
        });
    }

    // Anything that opens the popup (the activation shortcut, a notification) opens the window instead.
    readonly property Connections expandRedirect: Connections {
        target: popOut.chat
        function onExpandedChanged() {
            if (popOut.open && popOut.chat.expanded) {
                popOut.chat.expanded = false;
                popOut.present();
            }
        }
    }
    // Turning the feature off puts the chat back in the panel.
    onEnabledChanged: if (!enabled && open) close(false)
    // It was open when Plasma last stopped: open it again once the chats are there.
    readonly property Timer restoreTimer: Timer {
        interval: 1500
        running: popOut.enabled && !!popOut.config && popOut.config.popOutOpen === true
        onTriggered: if (!popOut.open) popOut.popOutNow()
    }
}
