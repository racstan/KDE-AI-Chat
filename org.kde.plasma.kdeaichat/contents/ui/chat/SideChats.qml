// Side chats: a small chat opened from one message of a direct chat, with the chat up to that
// message as context (what is kept and how a request is built: chat/SideChats.js). The state of the
// open side chat lives here; chat/SideChatPanel.qml shows it. A side chat uses the same provider, model,
// prompt and settings as its chat (the direct request code, chat/DirectRequest.qml), has no tools, and
// never changes the chat's messages. They are kept on the chat as `sideChats` and written with the chat, in
// its own file (store/SideChatFiles.qml). Replies go in the spending log like any reply.
// `chat` is the widget root (main.qml).
import QtQuick
import "../backends/DirectBackend.js" as DirectBackend
import "SideChats.js" as SideChats

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

QtObject {
    id: side

    property var chat: null
    property var directRef: null  // chat/DirectRequest.qml
    property var spendingRef: null  // chat/SpendingLog.qml
    // How long after messages were cleared or cut back (their Undo is open) side chats of gone messages are dropped (ms).
    property int pruneDelay: 12000

    readonly property var _config: chat && chat.plasmoid ? chat.plasmoid.configuration : ({})
    // Whether side chats are offered in the open chat.
    readonly property bool available: !!chat && SideChats.offered(_config, {
        "openCode": chat.openCodeMode === true, "pi": chat.piMode === true, "agUi": chat.agUiMode === true || chat.acpMode === true,
        "incognito": !!chat.incognito && chat.incognito.active === true})

    // The panel is open: on the list of an anchor's side chats (current null) or on one side chat.
    property bool open: false
    property string sessionId: ""
    property string anchorId: ""
    property var current: null  // {id, anchorId, createdAt, messages}
    property bool saved: false  // the open one is in the chat's list
    property bool busy: false
    property string streamText: ""
    property string errorText: ""
    property int generation: 0
    property var activeXhr: null
    property var usage: ({})  // of the reply being written

    // The open side chat's messages and, while it answers, the reply so far.
    readonly property var viewMessages: {
        var list = current ? current.messages : [];
        return busy && streamText !== "" ? list.concat([{"id": "streaming", "role": "assistant", "content": streamText, "streaming": true}]) : list;
    }
    readonly property var anchorMessage: {
        var messages = chat ? chat.messages : [];
        var at = SideChats.indexOfMessage(messages, anchorId);
        return at >= 0 ? messages[at] : null;
    }
    readonly property var anchorSideChats: SideChats.forAnchor(listOf(sessionId), anchorId)

    function listOf(sid) {
        return chat ? chat.getSessionProperty(sid || chat.currentSessionId, "sideChats", []) : [];
    }

    // How many side chats the message with this id has (shown as "N side chats").
    function countFor(messageId) {
        if (!available || !messageId)
            return 0;
        return SideChats.forAnchor(listOf(""), messageId).length;
    }

    // Opens the panel for a message: a new side chat, or with `existing` the ones it already has.
    function openFor(message, existing) {
        if (!available || !message || !message.id)
            return;
        side.stop();
        side.sessionId = chat.currentSessionId;
        side.anchorId = String(message.id);
        side.errorText = "";
        var have = SideChats.forAnchor(listOf(side.sessionId), side.anchorId);
        if (existing === true && have.length > 1) {
            side.current = null;  // the list
        } else if (existing === true && have.length === 1) {
            side.show(have[0]);
        } else {
            side.startNew();
        }
        side.open = true;
    }

    function startNew() {
        side.current = {"id": SideChats.newId(), "anchorId": side.anchorId, "createdAt": Date.now(), "messages": []};
        side.saved = false;
        side.errorText = "";
    }

    function show(sideChat) {
        side.stop();
        side.current = sideChat;
        side.saved = true;
        side.errorText = "";
    }

    function close() {
        side.stop();
        side.open = false;
        side.current = null;
        side.anchorId = "";
    }

    // Writes the open side chat into its chat's list and the chat (with its messages, so the id of the
    // message it hangs on is stored too).
    function _save() {
        if (!side.current || !chat)
            return;
        side._store(SideChats.upsert(listOf(side.sessionId), side.current));
    }

    function _store(list) {
        chat.setSessionProperty(side.sessionId || chat.currentSessionId, "sideChats", list);
        chat.saveCurrentSessionState(false);
    }

    function _append(role, text, tokens) {
        var message = {"id": SideChats.newId(Date.now(), Math.random()), "role": role, "content": text, "at": Date.now()};
        if (tokens)
            message.tokens = tokens;
        side.current = Object.assign({}, side.current, {"messages": side.current.messages.concat([message])});
        side._save();
    }

    function send(text) {
        text = String(text || "").trim();
        if (!side.open || !side.current || side.busy || text === "" || !side.available)
            return false;
        side._append("user", text);
        side.errorText = "";
        side.streamText = "";
        side.usage = ({});
        side.busy = true;
        var gen = ++side.generation;
        var sid = side.sessionId;
        var cfg = null;
        try {
            cfg = side.directRef.getProviderConfig(chat.getEffectiveProvider(sid), sid);
        } catch (e) {
            side._fail(i18n("The provider is not set up."));
            return true;
        }
        if (cfg.type === "image") {
            side._fail(i18n("This chat uses an image service: a side chat needs a text model."));
            return true;
        }
        var parent = side.directRef.sessionMessages(sid);
        var go = function() {
            if (gen !== side.generation)
                return;
            side.directRef.directVariantRef.resolve(sid, cfg, function(variantSend) {
                if (gen === side.generation)
                    side._request(cfg, sid, gen, variantSend, parent);
            });
        };
        // Files attached earlier in the chat are read back first, as for any request.
        if (chat.messageLoader)
            chat.messageLoader.hydrate(parent, go);
        else
            go();
        return true;
    }

    function _request(cfg, sid, gen, variantSend, parent) {
        var apiType = cfg.type === "anthropic" ? "anthropic" : "openai";
        var parts = side.directRef.buildPartsFrom(sid, SideChats.requestMessages(parent, side.anchorId, side.current.messages), apiType, false);
        var options = side.directRef.wireOptions({"cfg": cfg, "sessionId": sid, "model": cfg.model || "", "apiType": apiType,
                                                  "system": parts.system, "messages": parts.messages, "plain": parts.plain,
                                                  "tools": [], "variantSend": variantSend}, null);
        options.onEvent = function(event) {
            if (gen !== side.generation)
                return;
            if (event.type === "text_delta") {
                side.streamText += event.delta;
            } else if (event.type === "usage") {
                const u = Object.assign({}, side.usage);
                ["input", "output", "cacheRead", "cacheWrite"].forEach(function(k) { if (event[k] !== undefined) u[k] = event[k]; });
                if (event.cost !== undefined) u.cost = (u.cost || 0) + event.cost;
                side.usage = u;
            } else if (event.type === "cut_off") {
                side.errorText = side.directRef.cutOffText(options.maxTokens);
            } else if (event.type === "error") {
                side.errorText = String(event.message || "");
            } else if (event.type === "done") {
                side._finish(event.reason === "complete", cfg, sid);
            }
        };
        side.activeXhr = DirectBackend.send(options);
    }

    function _finish(complete, cfg, sid) {
        side.activeXhr = null;
        side.busy = false;
        var text = side.streamText;
        side.streamText = "";
        var u = side.usage;
        var tokens = u.input !== undefined || u.output !== undefined ? {"input": u.input || 0, "output": u.output || 0} : null;
        if (tokens && u.cost)
            tokens.cost = u.cost;
        if (text !== "")
            side._append("assistant", text, tokens);
        else if (complete && side.errorText === "")
            side.errorText = i18n("The model sent an empty reply.");
        // Counted in the spending log like any reply (when that is on), once it is complete.
        if (complete && cfg && side.spendingRef)
            side.spendingRef.recordReply(Object.assign({"provider": cfg.providerId || "", "model": cfg.model || "", "mode": "direct"}, u), sid);
    }

    function _fail(message) {
        side.busy = false;
        side.errorText = message;
    }

    // Ends the running request; what came so far is kept as the reply.
    function stop() {
        if (!side.busy)
            return;
        side.generation++;
        if (side.activeXhr) {
            try { side.activeXhr.abort(); } catch (e) {}
        }
        side._finish(false, null, "");
    }

    // Deletes a side chat.
    function drop(id) {
        if (!chat)
            return;
        var wasOpen = side.current && side.current.id === id;
        if (wasOpen)
            side.stop();
        var list = listOf(side.sessionId || chat.currentSessionId);
        if (SideChats.find(list, id))
            side._store(SideChats.remove(list, id));
        if (wasOpen) {
            side.current = null;
            side.saved = false;
            if (SideChats.forAnchor(listOf(side.sessionId), side.anchorId).length === 0)
                side.close();
        }
    }

    // Puts a side answer into the chat's message box as a quote; nothing is sent.
    function addToChat(message) {
        if (!chat || !chat.composerRef || !message)
            return;
        chat.composerRef.addQuote(message);
        side.close();
    }

    // Drops the side chats whose message is gone (called after messages are deleted or rewound).
    function prune() {
        if (!chat)
            return;
        var list = listOf("");
        var kept = SideChats.pruneAnchors(list, chat.messages);
        if (kept.length === list.length)
            return;
        if (side.open && side.sessionId === chat.currentSessionId && SideChats.indexOfMessage(chat.messages, side.anchorId) < 0)
            side.close();
        side.sessionId = chat.currentSessionId;
        side._store(kept);
    }

    // Clearing the chat or cutting it back has an Undo: side chats of messages that are still gone
    // after it (chat/UndoNotice.qml's time) are dropped.
    function pruneLater() {
        if (chat && listOf("").length > 0)
            pruneTimer.restart();
    }
    readonly property var _pruneTimer: Timer {
        id: pruneTimer
        interval: side.pruneDelay
        onTriggered: {
            // A chat whose messages are not read yet is left alone.
            if (side.chat && side.chat.getSessionProperty("", "messagesUnloaded", false) !== true)
                side.prune();
        }
    }

    readonly property var _watch: Connections {
        target: side.chat
        function onCurrentSessionIdChanged() {
            if (side.open)
                side.close();
        }
        // The whole chat was cleared (or switched to an empty one: then there is nothing to prune).
        function onMessagesChanged() {
            if (side.chat.messages.length === 0)
                side.pruneLater();
        }
        function onMessagesDropped() { side.pruneLater(); }  // regenerate cut the chat back
    }
}
