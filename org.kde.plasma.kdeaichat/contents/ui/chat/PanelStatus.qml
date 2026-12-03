// Follows what the chats of the widget are doing for the panel icon's badge and tooltip
// (chat/PanelBadge.qml, PanelIcon.qml). The state rules are in PanelStatus.js. Created by
// chat/Notifier.qml, whose hooks the reply code already calls; does nothing while the
// feature is off (Settings › Features › Panel icon status, key panelStatusEnabled).
import QtQuick
import org.kde.plasma.core as PlasmaCore
import "PanelStatus.js" as Logic

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

Item {
    id: status

    // The widget root (main.qml).
    property var chat: null
    property bool featureOn: !chat || !chat.plasmoid || chat.plasmoid.configuration.panelStatusEnabled !== false
    property var tracked: Logic.create()

    readonly property var now: featureOn ? Logic.current(tracked) : {"kind": "idle", "chatId": ""}
    // "needs", "error", "working", "reply" or "idle".
    readonly property string kind: now.kind
    // One line for the tooltip, "" when idle.
    readonly property string line: textFor(now)

    readonly property string openChatId: chat && (chat.expanded || (!!chat.popOut && chat.popOut.shown)) ? String(chat.currentSessionId) : ""

    // While the AI waits for an approval or an answer the widget asks Plasma for attention, so a
    // widget hidden in the system tray shows itself (audit U49). Otherwise the status stays Active.
    Binding {
        when: !!status.chat && !!status.chat.plasmoid && status.chat.plasmoid.status !== undefined
        target: status.chat ? status.chat.plasmoid : null
        property: "status"
        value: status.kind === "needs" ? PlasmaCore.Types.NeedsAttentionStatus : PlasmaCore.Types.ActiveStatus
        restoreMode: Binding.RestoreBindingOrValue
    }

    function titleOf(chatId) {
        if (!chat || typeof chat.sessionIndexById !== "function")
            return "";
        var i = chat.sessionIndexById(chatId);
        return i >= 0 && chat.sessions[i] ? Logic.subject(chatId, chat.sessions[i].title) : "";
    }

    function textFor(s) {
        var name = titleOf(s.chatId);
        if (s.kind === "needs")
            return name ? i18n("Waiting for your approval in %1", name) : i18n("Waiting for your approval");
        if (s.kind === "error")
            return name ? i18n("The last request in %1 failed", name) : i18n("The last request failed");
        if (s.kind === "working")
            return i18n("Writing a reply…");
        if (s.kind === "reply")
            return name ? i18n("New reply in %1", name) : i18n("New reply");
        return "";
    }

    // Called by the reply code (chat/ReplyEvents.qml, SendController.qml).
    // change: "request" (chatId, requestId), "resolved" (requestId), "reply" or "failed" (chatId).
    function track(change, chatId, requestId) {
        if (!featureOn)
            return;
        var seen = String(chatId) === openChatId;
        if (change === "request")
            tracked = Logic.requestOpened(tracked, chatId, requestId);
        else if (change === "resolved")
            tracked = Logic.requestResolved(tracked, requestId);
        else if (change === "reply")
            tracked = Logic.replyFinished(tracked, chatId, seen);
        else if (change === "failed")
            tracked = Logic.failed(tracked, chatId, seen);
    }

    onFeatureOnChanged: if (!featureOn) tracked = Logic.create()
    // Opening the popup, or switching chats while it is open, marks that chat as seen.
    onOpenChatIdChanged: if (openChatId !== "") tracked = Logic.opened(tracked, openChatId)

    Connections {
        target: status.chat
        ignoreUnknownSignals: true
        function onLoadingChanged() {
            if (!status.featureOn)
                return;
            var id = String(status.chat.activeRequestSessionId || status.chat.currentSessionId);
            status.tracked = status.chat.loading ? Logic.runStarted(status.tracked, id) : Logic.runEnded(status.tracked, id);
        }
        function onSessionDeleted(session) {
            status.tracked = Logic.forget(status.tracked, session ? session.id : "");
        }
    }
}
