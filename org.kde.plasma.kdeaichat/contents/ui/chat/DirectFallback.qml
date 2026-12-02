// Automatic fallback model for direct chats (chat/Fallback.js has the rules): when a request fails before
// anything of the reply showed, for a reason another model may not have, the next model of the user's list
// is asked instead, with a note in the reply saying so. `chat` is the widget root, `request` the
// chat/DirectRequest.qml that sends. Off unless Settings › Features › Fallback models is on.
import QtQuick
import "../ProviderService.js" as ProviderService
import "ErrorText.js" as ErrorText
import "Fallback.js" as Fallback

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

QtObject {
    id: fallback

    property var chat: null
    property var request: null

    readonly property var configuration: chat && chat.plasmoid ? chat.plasmoid.configuration : null
    readonly property bool featureOn: !!configuration && configuration.fallbackModelsEnabled === true
    readonly property var list: featureOn ? Fallback.parseList(configuration.fallbackModelsJson) : []

    function providerName(providerId) {
        return ProviderService.getProviderDisplayName(providerId, fallback.configuration) || providerId;
    }

    // A fallback model the chat can use: its provider is set up and has a key when it needs one.
    function usable(entry, sessionId) {
        var cfg = fallback.chat.getProviderConfig(entry.provider, sessionId);
        return cfg.found !== false && cfg.type !== "image" && cfg.baseUrl !== "" && (cfg.apiKey !== "" || cfg.allowEmptyKey === true);
    }

    // Called with each event of a request's first round (ctx: chat/DirectRequest.qml's request). True when
    // the event is taken: the failed request's error and end, while the next model is asked instead.
    function take(ctx, event) {
        if (ctx.fallingBack)
            return event.type === "error" || event.type === "done";
        if (event.type !== "error" || ctx.round > 0 || ctx.shown || fallback.list.length === 0)
            return false;
        var info = ErrorText.describe(event.message || "", fallback.providerName(ctx.cfg.providerId));
        if (!Fallback.worth(info.kind))
            return false;
        var tried = (ctx.tried || []).concat([Fallback.key(ctx.cfg.providerId, ctx.model)]);
        var entry = Fallback.next(fallback.list, tried, function(e) { return fallback.usable(e, ctx.sessionId); });
        if (!entry)
            return false;
        ctx.fallingBack = true;
        var cfg = fallback.chat.getProviderConfig(entry.provider, ctx.sessionId);
        cfg.model = entry.model;
        // The note opens the reply, which then carries the fallback model's name.
        fallback.chat.applyBackendEvent({"type": "notice", "level": "warn", "message":
            i18n("%1 · %2 couldn't answer: %3 Trying %4 · %5 instead.", fallback.providerName(ctx.cfg.providerId), ctx.model,
                 ErrorText.translated(info, i18n), fallback.providerName(entry.provider), entry.model)}, entry.model);
        Qt.callLater(function() {
            if (fallback.chat.requestIsCurrent(ctx.sessionId, ctx.generation))
                fallback.request.doDirectRequest(cfg, ctx.sessionId, ctx.generation, tried);
        });
        return true;
    }
}
