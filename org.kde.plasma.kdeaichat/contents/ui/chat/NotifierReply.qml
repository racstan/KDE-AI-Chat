// Reply from a notification: a finished reply's notification gets Plasma's inline reply box, and the
// typed text is sent as a new message into THAT notification's chat (Settings › Features › Reply from
// a notification, key notificationReplyEnabled). Never for incognito chats or errors.
// The widget then shows that chat. The text is kept (put in the message box, not sent) when it can't go
// out at once: another reply is being written, or the open chat is incognito. The box draft is kept.
// Tests replace nothing here: they give `chat` a fake and call deliver().
import QtQuick
import org.kde.notification

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified
// qmllint disable missing-property

Item {
    id: reply

    // The widget root (main.qml) and the Notifier that opens a chat.
    property var chat: null
    property var host: null
    readonly property bool featureOn: !chat || !chat.plasmoid || chat.plasmoid.configuration.notificationReplyEnabled !== false

    function isIncognito(chatId) {
        return String(chatId).indexOf("s-incognito-") === 0;
    }

    // Whether a notification for this chat gets a reply box.
    function offered(chatId, canReply) {
        return featureOn && canReply === true && chat !== null && String(chatId) !== "" && !isIncognito(chatId);
    }

    // Adds the reply box to a notification `n` (a Notification with a replyAction).
    function attach(n, chatId, canReply) {
        if (!offered(chatId, canReply))
            return;
        n.replyAction.label = i18n("Reply…");
        n.replyAction.placeholderText = i18n("Type your reply…");
        n.replyAction.submitButtonText = i18n("Send");
        n.replyAction.fallbackBehavior = NotificationReplyAction.UseRegularAction;
        n.replyAction.replied.connect(function(text) { reply.deliver(chatId, text); });
        n.replyAction.activated.connect(function() { reply.host.openChat(String(chatId)); });
    }

    // Sends `text` into chat `chatId`. Returns true when it was sent.
    function deliver(chatId, text) {
        var message = String(text || "").trim();
        var id = String(chatId);
        if (message === "" || !featureOn || !chat || isIncognito(id))
            return false;
        var busy = chat.loading || chat.sessionIndexById(id) < 0 || isIncognito(String(chat.currentSessionId));
        if (busy) {
            // Not lost: it waits in the message box of that chat.
            host.openChat(id);
            if (chat.sessionIndexById(id) >= 0 && String(chat.currentSessionId) === id)
                chat.chatInputText = message;
            return false;
        }
        var draft = chat.chatInputText;
        var files = chat.attachedFiles;
        if (String(chat.currentSessionId) !== id)
            chat.switchSession(id);
        if (String(chat.currentSessionId) !== id)
            return false;
        chat.chatInputText = message;
        chat.attachedFiles = [];
        chat.sendMessage();
        chat.chatInputText = draft;
        chat.attachedFiles = files;
        return true;
    }
}
