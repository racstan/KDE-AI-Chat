// Pi mode: sends a chat's prompt to its own `pi --mode rpc` process through
// the Pi bridge (kdeaichat/pi_bridge_server.py, started via the helper) and
// answers Pi's dialogs. `chat` is the widget root (main.qml).
import QtQuick
import "../backends/DirectBackend.js" as DirectBackend
import "../backends/BridgeBackend.js" as BridgeBackend
import "../backends/PiEvents.js" as PiEvents
import "../Variants.js" as Variants
import "EffectiveConfig.js" as EffectiveConfig
import "Personality.js" as Personality
import "../backends/HttpDeadline.js" as HttpDeadline

QtObject {
    id: mode

    property var chat: null
    // {baseUrl, token} of the running bridge, once known.
    property var bridge: null
    readonly property PiExtensions extensions: PiExtensions { chat: mode.chat }
    // Each model's context size in tokens ("provider/model"), from `pi --list-models` (applyDiscovery).
    property var contextSizes: ({})

    // Timers for BridgeBackend's watchdog (QML has no setTimeout).
    readonly property var timers: ({
        "start": function(ms, fn) {
            var t = Qt.createQmlObject("import QtQuick; Timer { repeat: false }", mode);
            t.interval = ms;
            t.triggered.connect(function() { t.destroy(); fn(); });
            t.running = true;
            return t;
        },
        "clear": function(t) {
            if (t) {
                t.running = false;
                t.destroy();
            }
        }
    })

    function target() {
        return {"baseUrl": mode.bridge.baseUrl, "token": mode.bridge.token, "xhrFactory": HttpDeadline.create};
    }

    // Starts the bridge if needed; done(ok, message). fresh: ask again even if known.
    function withBridge(fresh, done) {
        if (mode.bridge && !fresh) {
            done(true, "");
            return;
        }
        chat.store.runHelper("pi_bridge_start", {}, function(stdout) {
            var result = {};
            try { result = JSON.parse(stdout); } catch (e) { result = {}; }
            if (result.port && result.token) {
                mode.bridge = {"baseUrl": "http://127.0.0.1:" + result.port, "token": result.token};
                done(true, "");
            } else {
                mode.bridge = null;
                done(false, "Pi: " + (result.message || "the Pi bridge couldn't be started."));
            }
        });
    }

    // Takes the output of the helper's get_pi_models (`pi --list-models`): the
    // providers and their models for the pickers, and which models Pi marks as
    // thinking (only those get a thinking-level picker, see Variants.fromPi).
    function applyDiscovery(stdout) {
        var providers = [];
        var modelMap = {};
        var thinking = {};
        var sizes = {};
        try {
            var rows = JSON.parse(stdout).providers || [];
            for (var i = 0; i < rows.length; i++) {
                var row = rows[i] || {};
                var id = row.id || row.provider || "";
                if (!id) continue;
                providers.push({"text": id, "value": id});
                modelMap[id] = Array.isArray(row.models) ? row.models : [];
                for (var t = 0; Array.isArray(row.thinking) && t < row.thinking.length; t++)
                    thinking[id + "/" + row.thinking[t]] = true;
                for (var model in (row.contexts || {}))
                    sizes[id + "/" + model] = Number(row.contexts[model]) || 0;
            }
        } catch (e) {}
        chat.piProviderCandidates = providers;
        chat.piProviderModelMap = modelMap;
        chat.piThinkingModels = thinking;
        mode.contextSizes = sizes;
        var usage = chat.currentStreamUsage || {};
        if (usage.mode === "pi" && !usage.limit && sizes[usage.provider + "/" + usage.model])  // a reply under way
            chat.currentStreamUsage = Object.assign({}, usage, {"limit": sizes[usage.provider + "/" + usage.model]});
        chat.piModelsFetching = false;
        var waiters = chat.piModelFetchWaiters || [];
        chat.piModelFetchWaiters = [];
        for (var w = 0; w < waiters.length; w++)
            if (waiters[w]) waiters[w](providers, modelMap);
    }

    // The Pi thinking-level variants of a model (Variants.js): none unless Pi marks it as thinking.
    function variantsOf(providerId, modelId) {
        return Variants.fromPi(EffectiveConfig.PI_THINKING_LEVELS, chat.piThinkingModels[providerId + "/" + modelId] === true);
    }

    // The level to pass to Pi: one of Pi's own levels, and nothing for a model
    // that Pi's list says does not think (when the list is not loaded, as stored).
    function thinkingFor(eff) {
        var known = Object.keys(chat.piThinkingModels).length > 0;
        var levels = known ? mode.variantsOf(eff.provider, eff.model) : Variants.fromPi(EffectiveConfig.PI_THINKING_LEVELS, true);
        return Variants.sendFor(levels, eff.thinking).thinking || "";
    }

    // The prompt body for a user message: text, plus images as base64.
    function promptBody(sessionId, message) {
        var eff = chat.effectiveConfig(sessionId);
        var text = String(message.content || "");
        var images = [];
        if ((message.attachments && message.attachments.length > 0) || (message.quotes && message.quotes.length > 0)) {
            var payload = chat.buildMessageContent(text, message.attachments || [], "openai", message.quotes, true);
            if (typeof payload === "string") {
                text = payload;
            } else {
                var parts = [];
                for (var i = 0; i < payload.length; i++) {
                    var url = payload[i].type === "image_url" && payload[i].image_url ? String(payload[i].image_url.url || "") : "";
                    var match = /^data:([^;,]+);base64,(.*)$/.exec(url);
                    if (payload[i].type === "text") parts.push(payload[i].text);
                    else if (match) images.push({"mimeType": match[1], "data": match[2]});
                }
                text = parts.join("\n");
            }
        }
        return {
            // The chat's working folder (shared with OpenCode mode, hence the key), else its project's.
            "directory": chat.projects ? chat.projects.workspaceFor(sessionId).path
                : String(chat.getSessionProperty(sessionId, "openCodeWorkspaceCwd", chat.openCodeWorkspaceCwd) || "").trim(),
            // Settings › Personality (unless this chat turned it off) and the project's
            // instructions, added to Pi's system prompt. Memories go with the message
            // instead (below): instructions that change restart Pi (pi_bridge_server.py).
            "instructions": [Personality.everyChat(chat.plasmoid.configuration, chat.compiledSystemPrompt, chat.getSessionProperty(sessionId, "personalityOff", false) === true),
                             chat.projects ? chat.projects.instructionsFor(sessionId) : ""].filter(function(t) { return t; }).join("\n\n"),
            // Provider, model and thinking: the main settings or the chat's own (EffectiveConfig.js).
            "provider": eff.provider,
            "model": eff.model,
            "thinking": mode.thinkingFor(eff),
            "message": chat.memory && !mode.extensions.isCommand(sessionId, text) ? chat.memory.withMemories(sessionId, text) : text,
            "images": images,
            // An incognito chat (chat/Incognito.qml): Pi keeps no session file of it.
            "ephemeral": !!chat.incognito && chat.incognito.isIncognito(sessionId)
        };
    }

    // The Pi bridge can't be reached: say so, and stay in Pi mode (no fallback to another mode).
    function reportUnavailable(message, label) {
        var text = EffectiveConfig.unavailableText("pi", message);
        chat.modeNotice = text;
        chat.applyBackendEvent({"type": "error", "message": text}, label);
        chat.applyBackendEvent({"type": "done", "reason": "error"}, label);
    }

    function send(sessionId, generation) {
        chat.loading = true;
        chat.modeNotice = "";
        chat.currentStreamUsage = ({});
        mode.withBridge(false, function(ok, message) {
            if (!chat.requestIsCurrent(sessionId, generation))
                return;
            if (!ok) {
                mode.reportUnavailable(message, "Pi");
                return;
            }
            mode.sendPrompt(sessionId, generation, true);
        });
    }

    // canRetry: if the bridge turns out to be gone (it exits when idle),
    // start it again and resend once.
    function sendPrompt(sessionId, generation, canRetry) {
        var source = chat.sessionMessages(sessionId);
        var body = mode.promptBody(sessionId, source[source.length - 1] || {});
        // Who answers this reply, for the spending log: the provider and model the request carries (ReplyEvents.qml).
        chat.currentStreamUsage = Object.assign({}, chat.currentStreamUsage, {"provider": body.provider || "", "model": body.model || "", "mode": "pi",
                                                                               "limit": mode.contextSizes[(body.provider || "") + "/" + (body.model || "")] || 0});
        if (Object.keys(mode.contextSizes).length === 0 && !chat.piModelsFetching)
            chat.fetchPiModels(null);  // the model's context size, for the circle by the message box
        var label = body.model ? "Pi · " + body.model : "Pi";
        var retrying = false;
        var progressed = false;
        var options = mode.target();
        options.timers = mode.timers;
        options.chatId = sessionId;
        options.body = body;
        options.parserFactory = DirectBackend.createSseParser;
        options.onEvent = function(event) {
            if (retrying || !chat.requestIsCurrent(sessionId, generation))
                return;
            if (event.type === "error" && canRetry && !progressed && /bridge/.test(event.message)) {
                retrying = true;
                mode.withBridge(true, function(ok, message) {
                    if (!chat.requestIsCurrent(sessionId, generation))
                        return;
                    if (ok) {
                        mode.sendPrompt(sessionId, generation, false);
                    } else {
                        mode.reportUnavailable(message, label);
                    }
                });
                return;
            }
            if (mode.extensions.take(event, sessionId))
                return;
            if (event.type !== "start")
                progressed = true;
            chat.applyBackendEvent(event, label, {"harness": "pi", "chatId": sessionId});
        };
        options.agentName = "Pi";
        options.bridgeName = "Pi bridge";
        options.createMapper = PiEvents.createEventMapper;
        chat.activeXhr = BridgeBackend.send(options);
    }

    function reply(role, idField, requestId, response, doneStatus) {
        var index = chat.findRequestMessage(role, idField, requestId);
        if (index < 0 || !mode.bridge)
            return;
        var chatId = chat.messages[index].harnessChatId || chat.currentSessionId;
        chat.updateMessageAt(index, function(msg) { msg.status = "answering..."; });
        BridgeBackend.answer(mode.target(), chatId, "ui-response", Object.assign({"id": requestId}, response), function(ok, status) {
            chat.updateMessageAt(chat.findRequestMessage(role, idField, requestId), function(msg) {
                msg.status = ok ? doneStatus : "pending";
                if (ok && response.value !== undefined) msg.submittedAnswer = response.value;
            });
            if (!ok)
                chat.pushErrorMessage(i18n("Pi didn't accept the answer (HTTP %1).", status)); // qmllint disable unqualified
            chat.saveCurrentSessionState(true);
        });
    }

    function respondToPermission(permissionId, approved) {
        mode.reply("permission_request", "permissionId", permissionId, {"confirmed": approved}, approved ? "allowed" : "denied");
    }

    // answerValue: one string, or one array of labels per question (Pi asks one).
    function respondToQuestion(questionId, answerValue, isReject) {
        if (isReject) {
            mode.reply("question_request", "questionId", questionId, {"cancelled": true}, "dismissed");
            return;
        }
        var value = Array.isArray(answerValue) ? answerValue[0] : answerValue;
        if (Array.isArray(value)) value = value[0];
        mode.reply("question_request", "questionId", questionId, {"value": String(value || "")}, "answered");
    }
}
