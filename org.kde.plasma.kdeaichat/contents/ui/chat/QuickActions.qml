// Quick actions on selected text (Meta+Alt+1 … 5): runs one action of Settings › Desktop integration › Actions
// on a text that kdeaichat-ask --action left in the ask inbox (chat/AskInbox.qml calls run()).
//   - "copy" (the default for most actions): one non-streaming request to the provider and model the open chat
//     uses in direct mode, with the instruction as the system prompt and the selected text as the only user
//     message. Nothing is shown and nothing is saved as a chat. The answer goes to the clipboard through the
//     helper (quick_action_copy, the text in a private payload file) and a notification says so; the
//     notification never shows the text. Without a usable direct-mode provider the notification says so and
//     offers the settings.
//   - "chat": run() returns the first message of a new chat and the inbox sends it there (the popup opens).
// While the Quick actions switch is off this does nothing at all. The selected text goes only to the provider
// the user set up and is never logged. `chat` is the widget root (main.qml), `config` plasmoid.configuration.
import QtQuick
import "../ProviderService.js" as ProviderService
import "../backends/DirectBackend.js" as DirectBackend
import "../backends/DirectStream.js" as DirectStream
import "../config/QuickActions.js" as Actions
import "ImageExtract.js" as ImageExtract
import "../backends/HttpDeadline.js" as HttpDeadline
import "Privacy.js" as Privacy
import "ReplyLimit.js" as ReplyLimit

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

QtObject {
    id: quick

    property var chat: null
    property var config: null
    property var notifierRef: null      // chat/Notifier.qml
    property var runHelper: null
    // Replaces XMLHttpRequest in tests.
    property var xhrFactory: null
    property string localeName: Qt.locale().name

    // function(number, text): "" when nothing more is to be done by the caller, else the first message of a new chat.
    function run(number, text) {
        if (!config || config.quickActionsEnabled !== true)
            return "";
        var action = Actions.find(config.quickActionsJson, number);
        var body = String(text || "");
        if (!action || body.trim() === "")
            return "";
        if (action.mode === "chat")
            return Actions.chatMessage(action, body.trim(), localeName);
        var cfg = quick.providerConfig();
        if (cfg === null) {
            quick.say("noProvider", action.name, "");
            return "";
        }
        quick.ask(action, cfg, body.trim());
        return "";
    }

    // The open chat's direct-mode provider and model, or null when none can be used.
    function providerConfig() {
        try {
            if (ProviderService.getSupportedProviders(config).length === 0)
                return null;
            const cfg = chat.getProviderConfig("", chat.currentSessionId);
            if (!cfg || cfg.found === false || cfg.type === "image" || !String(cfg.model || "").trim())
                return null;
            if (cfg.type !== "anthropic" && !cfg.baseUrl)
                return null;
            if (!cfg.apiKey && !cfg.allowEmptyKey)
                return null;
            return cfg;
        } catch (e) {
            return null;
        }
    }

    function ask(action, cfg, text) {
        var answer = "";
        var failed = "";
        DirectBackend.send({
            "type": cfg.type === "anthropic" ? "anthropic" : "openai",
            "baseUrl": cfg.baseUrl,
            "apiKey": cfg.apiKey,
            "model": cfg.model,
            "headers": cfg.headers,
            "system": Actions.systemPrompt(action, quick.localeName),
            "messages": [{"role": "user", "content": text}],
            "plainMessages": null,
            "tools": [],
            "collector": null,
            "maxTokens": ReplyLimit.limitFor(0, config.replyLimit, cfg.type, Privacy.placeOf(cfg.baseUrl)),
            "variantSend": {},
            "images": ImageExtract,
            "stream": false,
            "timeoutMs": config.requestTimeout > 0 ? config.requestTimeout * 1000 : 0,
            "xhrFactory": quick.xhrFactory || HttpDeadline.create,
            "thinkFactory": DirectStream.createThinkSplitter,
            "onEvent": function(event) {
                if (event.type === "text_delta") {
                    answer += event.delta;
                } else if (event.type === "error") {
                    failed = String(event.message || "");
                } else if (event.type === "done") {
                    if (event.reason === "complete" && failed === "")
                        quick.deliver(action, answer);
                    else if (event.reason !== "aborted")
                        quick.say("failed", action.name, failed);
                }
            }
        });
    }

    function deliver(action, answer) {
        if (answer.trim() === "") {
            quick.say("failed", action.name, i18n("The AI sent back no text."));
            return;
        }
        if (!runHelper) {
            quick.say("failed", action.name, i18n("The helper is not available."));
            return;
        }
        runHelper("quick_action_copy", {"text": answer.trim()}, function(stdout, exitCode, stderr) {
            var ok = false;
            try {
                ok = JSON.parse(String(stdout).trim().split("\n").pop()).ok === true;
            } catch (e) {
                ok = false;
            }
            quick.say(ok ? "copied" : "noClipboard", action.name, "");
        });
    }

    function say(kind, name, detail) {
        if (notifierRef)
            notifierRef.quickAction(kind, name, detail);
    }
}
