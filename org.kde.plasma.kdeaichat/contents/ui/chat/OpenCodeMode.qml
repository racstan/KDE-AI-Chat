// OpenCode mode: sends a chat's prompt to an `opencode serve` (starting a
// local one if needed) through backends/OpenCodeBackend.js, answers
// permission and question cards, loads the agent list, and syncs a chat from
// its OpenCode session. `chat` is the widget root (main.qml).
import QtQuick
import "../backends/AgentEvents.js" as AgentEvents
import "../backends/DirectBackend.js" as DirectBackend
import "../backends/OpenCodeAgents.js" as OpenCodeAgents
import "../backends/OpenCodeBackend.js" as OpenCodeBackend
import "../backends/OpenCodeCatalog.js" as OpenCodeCatalog
import "../backends/OpenCodeEvents.js" as OpenCodeEvents
import "../backends/OpenCodeHistory.js" as OpenCodeHistory
import "../backends/OpenCodeV2Events.js" as OpenCodeV2Events
import "../Variants.js" as Variants
import "EffectiveConfig.js" as EffectiveConfig
import "Personality.js" as Personality
import "../backends/HttpDeadline.js" as HttpDeadline

QtObject {
    id: mode

    property var chat: null
    property int _agentsRequest: 0
    property var _agentWaiters: []
    // Each model's context size in tokens ("provider/model"), from the server's catalog.
    property var contextSizes: ({})
    property Component _timer: Component { Timer {} }
    // Which OpenCode (1.x or 2.x) answers, its password, starting a local one.
    property OpenCodeConnection connection: OpenCodeConnection {
        forcedVersion: typeof plasmoid !== "undefined" && plasmoid ? String(plasmoid.configuration.openCodeVersion || "auto") : "auto"   // qmllint disable unqualified
        walletKeys: mode.chat ? mode.chat.walletApiKeys : ({})
        runHelper: function(command, payload, done) { mode.chat.store.runHelper(command, payload, done); }
        reloadKeys: function(done) { mode.chat.wallet.load(function() { done(); }); }
    }

    // The reply mapper for the server's version.
    function mapperFactory(sessionId, emit) {
        return mode.connection.v2 ? OpenCodeV2Events.createEventMapper(sessionId, emit, OpenCodeEvents.createEventMapper) : OpenCodeEvents.createEventMapper(sessionId, emit);
    }

    // Runs fn after ms (the backend's reconnect delay).
    function later(fn, ms) {
        var timer = mode._timer.createObject(mode, {"interval": ms, "running": true});
        timer.triggered.connect(function() { timer.destroy(); fn(); });
    }

    function _openSession() { return chat.sessions[chat.sessionIndexById(chat.currentSessionId)] || null; }

    // Where a chat's OpenCode requests go.
    function openCodeTarget(sessionId) {
        return {"baseUrl": chat.openCodeBaseUrl(), "xhrFactory": HttpDeadline.create,
                "api": mode.connection.api, "auth": mode.connection.auth(),
                // The chat's own folder, else its project's (chat/Projects.js).
                "directory": chat.projects ? chat.projects.workspaceFor(sessionId).path
                    : String(chat.getSessionProperty(sessionId, "openCodeWorkspaceCwd", chat.openCodeWorkspaceCwd || "") || "").trim()};
    }

    // The memories for this message go at the start of its first text part (chat/Memory.qml).
    function withMemories(sessionId, parts) {
        if (!chat.memory)
            return parts;
        var out = parts.slice();
        for (var i = 0; i < out.length; i++) {
            if (out[i].type === "text") {
                out[i] = Object.assign({}, out[i], {"text": chat.memory.withMemories(sessionId, out[i].text || "")});
                return out;
            }
        }
        var block = chat.memory.blockFor(sessionId);
        return block ? [{"type": "text", "text": block}].concat(out) : out;
    }

    // OpenCode prompt parts for a user message (text, plus images as files).
    function openCodeParts(message) {
        var hasQuotes = !!message.quotes && message.quotes.length > 0;
        if ((!message.attachments || message.attachments.length === 0) && !hasQuotes)
            return [{"type": "text", "text": message.content || ""}];
        var payload = chat.buildMessageContent(message.content || "", message.attachments || [], "openai", message.quotes, true);
        if (typeof payload === "string")
            return [{"type": "text", "text": payload}];
        var parts = [];
        for (var i = 0; i < payload.length; i++) {
            if (payload[i].type === "text")
                parts.push({"type": "text", "text": payload[i].text});
            else if (payload[i].type === "image_url" && payload[i].image_url && payload[i].image_url.url)
                parts.push({"type": "file", "mime": payload[i].image_url.url.split(";")[0].split(":")[1] || "image/jpeg", "url": payload[i].image_url.url});
        }
        return parts;
    }

    // Makes sure an OpenCode server answers at the configured URL; starts one
    // (via the helper) when the URL is local and nothing is running.
    // done(ok, message).
    function ensureOpenCodeServer(baseUrl, directory, done) { mode.connection.ensure(baseUrl, directory, done); }

    function send(sessionId, generation) {
        var target = mode.openCodeTarget(sessionId);
        chat.loading = true;
        chat.modeNotice = "";
        mode.ensureOpenCodeServer(target.baseUrl, target.directory, function(ok, message) {
            if (!chat.requestIsCurrent(sessionId, generation))
                return;
            target = mode.openCodeTarget(sessionId);   // now that the server's version and password are known
            if (!ok) {
                // The chat stays an OpenCode chat; it never falls back to another mode.
                var text = EffectiveConfig.unavailableText("opencode", message);
                chat.modeNotice = text;
                chat.applyBackendEvent({"type": "error", "message": text}, "OpenCode");
                chat.applyBackendEvent({"type": "done", "reason": "error"}, "OpenCode");
                return;
            }
            if (chat.openCodeAgentsList.length === 0)
                mode.fetchAgents();
            // A variant is only sent when the server offers it for the model, so
            // the catalogue is needed once per session when a variant is set.
            if (chat.effectiveConfig(sessionId).variant !== "" && Object.keys(chat.openCodeVariants).length === 0)
                mode.fetchCatalog(function() {
                    if (chat.requestIsCurrent(sessionId, generation))
                        mode.sendOpenCodePrompt(sessionId, generation, target);
                });
            else
                mode.sendOpenCodePrompt(sessionId, generation, target);
        });
    }

    // The variants OpenCode offers for a model, as Variants.js entries.
    function variantsOf(providerId, modelId) {
        return Variants.fromOpenCodeNames(chat.openCodeVariants[providerId + "/" + modelId]);
    }

    // What to send for the chat's variant: {variant: name}, or {} when none is
    // chosen or the server does not offer that name for the model (or its list
    // is not loaded).
    function variantSend(eff) {
        return Variants.sendFor(mode.variantsOf(eff.provider, eff.model), eff.variant);
    }

    // Loads the providers, their models and each model's variant NAMES from the
    // server (/config/providers, else /provider) into the widget's lists. Every
    // refresh is a snapshot: a failed one leaves the lists empty rather than
    // stale. The response carries the user's API keys: only OpenCodeCatalog's
    // reduced result is kept, and the response itself is never stored or logged.
    function fetchCatalog(callback) {
        chat.openCodeProvidersList = [];
        chat.openCodeModelsList = [];
        chat.openCodeVariants = ({});
        var baseUrl = chat.openCodeBaseUrl();
        if (!baseUrl) {
            if (callback) callback();
            return;
        }
        mode.connection.known(baseUrl, function() { mode._fetchCatalogFrom(baseUrl, callback); });
    }

    function _fetchCatalogFrom(baseUrl, callback) {
        var api = mode.connection.api || OpenCodeBackend.V1;
        var endpoints = api.catalogPaths.map(function(path) { return api.url(baseUrl, path, ""); });
        var endpointIndex = 0;
        function requestNext() {
            var xhr = HttpDeadline.create();
            xhr.open("GET", endpoints[endpointIndex], true);
            xhr.timeout = 2000;
            if (mode.connection.auth()) xhr.setRequestHeader("Authorization", mode.connection.auth());
            var requestFinished = false;
            var finish = function(success) {
                if (requestFinished) return; requestFinished = true;
                if (success || endpointIndex >= endpoints.length - 1) {
                    if (callback) callback();
                    return;
                }
                endpointIndex++;
                requestNext();
            };
            xhr.onreadystatechange = function() {
                if (xhr.readyState !== XMLHttpRequest.DONE) return;
                if (xhr.status >= 200 && xhr.status < 300) {
                    try {
                        if (xhr.responseText.length > 2000000) throw new Error("provider response is too large");
                        const catalog = OpenCodeCatalog.parse(api.catalog(JSON.parse(xhr.responseText)));
                        chat.openCodeProvidersList = catalog.providers;
                        chat.openCodeModelsList = catalog.models;
                        chat.openCodeVariants = catalog.variants;
                        mode.contextSizes = catalog.contexts;
                        finish(catalog.providers.length > 0);
                        return;
                    } catch (e) {}
                }
                finish(false);
            };
            xhr.ontimeout = function() { finish(false); };
            xhr.onerror = function() { finish(false); };
            try { xhr.send(); } catch (e) { finish(false); }
        }
        requestNext();
    }

    // The system text sent with each prompt: Settings › Personality first
    // (unless this chat turned it off), as in direct chats, then the rest.
    function systemFor(sessionId) {
        var personality = Personality.everyChat(chat.plasmoid.configuration, chat.compiledSystemPrompt, chat.getSessionProperty(sessionId, "personalityOff", false) === true);
        return [personality, chat.buildEffectiveSystemPrompt(sessionId)].filter(function(t) { return t; }).join("\n\n");
    }

    function sendOpenCodePrompt(sessionId, generation, target) {
        var source = chat.sessionMessages(sessionId);
        var eff = chat.effectiveConfig(sessionId);
        var providerId = eff.provider;
        var modelId = eff.model;
        var label = providerId && modelId ? providerId + "/" + modelId : "OpenCode";
        // Who answers this reply, for the spending log (ReplyEvents.qml copies it along with the usage).
        chat.currentStreamUsage = ({"provider": providerId || "", "model": modelId || "", "mode": "opencode", "limit": mode.contextSizes[providerId + "/" + modelId] || 0});
        chat.loading = true;
        chat.activeXhr = OpenCodeBackend.send({
            "baseUrl": target.baseUrl,
            "directory": target.directory,
            "sessionId": chat.currentOpenCodeSessionId(sessionId),
            "title": chat.currentSessionTitle || "KDE AI Chat",
            "body": OpenCodeBackend.promptBody({
                "parts": mode.withMemories(sessionId, mode.openCodeParts(source[source.length - 1] || {})),
                "providerId": providerId,
                "modelId": modelId,
                "agent": eff.agent,
                "variantSend": mode.variantSend(eff),
                "useAgentModel": chat.getSessionProperty(sessionId, "openCodeUseAgentModel", chat.openCodeUseAgentModel) === true,
                "system": mode.systemFor(sessionId)
            }),
            "xhrFactory": target.xhrFactory,
            "parserFactory": DirectBackend.createSseParser,
            "mapperFactory": mode.mapperFactory,
            "api": target.api,
            "auth": target.auth,
            "later": function(fn, ms) { mode.later(fn, ms); },
            "onEvent": function(event) {
                if (event.type === "session")
                    chat.setCurrentOpenCodeSessionId(event.id, sessionId);
                else if (chat.requestIsCurrent(sessionId, generation))
                    chat.applyBackendEvent(event, label, {"directory": target.directory});
            }
        });
    }

    function respondToPermission(permissionId, approved, always) {
        var index = chat.findRequestMessage("permission_request", "permissionId", permissionId);
        if (index < 0)
            return;
        var target = mode.openCodeTarget(chat.currentSessionId);
        target.directory = chat.messages[index].openCodeDirectory || target.directory;
        target.sessionId = OpenCodeV2Events.permissionSession(permissionId) || chat.currentOpenCodeSessionId(chat.currentSessionId);
        chat.updateMessageAt(index, function(msg) { msg.status = "answering..."; });
        OpenCodeBackend.replyPermission(target, permissionId, !approved ? "reject" : always ? "always" : "once", function(ok, status) {
            chat.updateMessageAt(chat.findRequestMessage("permission_request", "permissionId", permissionId), function(msg) {
                msg.status = ok ? (approved ? "allowed" : "denied") : "pending";
            });
            if (!ok)
                chat.pushErrorMessage(i18n("OpenCode didn't accept the permission answer (HTTP %1).", status));
            chat.saveCurrentSessionState(true);
        });
    }

    // answerValue: one string, or one array of labels per question.
    function respondToQuestion(questionId, answerValue, isReject) {
        var index = chat.findRequestMessage("question_request", "questionId", questionId);
        if (index < 0)
            return;
        var target = mode.openCodeTarget(chat.currentSessionId);
        target.directory = chat.messages[index].openCodeDirectory || target.directory;
        var answers = isReject ? null : (Array.isArray(answerValue) ? answerValue : [[String(answerValue || "")]]);
        chat.updateMessageAt(index, function(msg) { msg.status = isReject ? "dismissing..." : "answering..."; });
        OpenCodeBackend.replyQuestion(target, questionId, answers, function(ok, status) {
            chat.updateMessageAt(chat.findRequestMessage("question_request", "questionId", questionId), function(msg) {
                msg.status = ok ? (isReject ? "dismissed" : "answered") : "pending";
                if (ok && !isReject) msg.submittedAnswer = answerValue;
            });
            if (!ok)
                chat.pushErrorMessage(i18n("OpenCode didn't accept the answer (HTTP %1).", status));
            chat.saveCurrentSessionState(true);
        });
    }

    // Loads the agents that can run the open chat, for its workspace folder
    // (OpenCode also lists the folder's own agents). A failed load keeps the
    // list there was; a newer load replaces an older one still running.
    function fetchAgents(callback) {
        if (callback)
            mode._agentWaiters = mode._agentWaiters.concat([callback]);
        var request = ++mode._agentsRequest;
        var directory = String(chat.openCodeWorkspaceCwd || "").trim();
        var baseUrl = chat.openCodeBaseUrl();
        function finish(list) {
            if (request !== mode._agentsRequest)
                return;
            if (list !== null) {
                chat.openCodeAgentsList = list;
                chat.openCodeAgentsDirectory = directory;
            }
            var waiters = mode._agentWaiters;
            mode._agentWaiters = [];
            for (var i = 0; i < waiters.length; i++)
                waiters[i]();
        }
        if (!baseUrl) {
            finish(null);
            return;
        }
        mode.connection.known(baseUrl, function() { mode._fetchAgentsFrom(baseUrl, directory, finish); });
    }

    function _fetchAgentsFrom(baseUrl, directory, done) {
        var answered = false, finish = function(list) { if (!answered) { answered = true; done(list); } };
        var api = mode.connection.api || OpenCodeBackend.V1;
        var xhr = HttpDeadline.create();
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            var list = null;
            if (xhr.status >= 200 && xhr.status < 300 && xhr.responseText.length < 2000000) {
                try { list = OpenCodeAgents.normalize(JSON.parse(xhr.responseText)); } catch (e) { list = null; }
            }
            finish(list);
        };
        xhr.ontimeout = function() { finish(null); };
        try {
            xhr.open("GET", api.url(baseUrl, api.agentsPath, directory), true);
            xhr.timeout = 5000;
            if (mode.connection.auth()) xhr.setRequestHeader("Authorization", mode.connection.auth());
            xhr.send();
        } catch (e) {
            finish(null);
        }
    }

    // The agent picked above the chat: stored where the open chat takes its
    // agent from (its own settings or the main ones), so it is the one used.
    function chooseAgent(value) {
        if (EffectiveConfig.agentOwner(chat.plasmoid.configuration, mode._openSession()) === "chat")
            chat.setSessionProperty(chat.currentSessionId, "openCodeAgent", value);
        else
            chat.plasmoid.configuration.openCodeAgent = value;
        chat.applySessionSource(mode._openSession());
    }

    // Replaces the open chat's messages with its OpenCode session's history.
    function syncHistory() {
        var baseUrl = chat.openCodeBaseUrl();
        if (!baseUrl || !chat.currentOpenCodeSessionId(chat.currentSessionId))
            return;
        mode.connection.known(baseUrl, function() { mode._syncHistoryNow(); });
    }

    function _syncHistoryNow() {
        var sessionId = chat.currentSessionId;
        var remoteId = chat.currentOpenCodeSessionId(sessionId);
        if (!remoteId)
            return;
        var target = mode.openCodeTarget(sessionId);
        var generation = chat.beginRequest(sessionId);
        var xhr = HttpDeadline.create();
        chat.loading = true;
        chat.activeXhr = xhr;
        function end(error) {
            chat.loading = false;
            chat.activeXhr = null;
            chat.activeRequestSessionId = "";
            chat.requestGeneration++;
            if (error)
                chat.pushErrorMessage(i18n("Sync failed: %1", error)); // qmllint disable unqualified
        }
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE || !chat.requestIsCurrent(sessionId, generation))
                return;
            if (xhr.status < 200 || xhr.status >= 300) {
                end(xhr.status === 0 ? "could not reach OpenCode at " + target.baseUrl + "." : "OpenCode returned HTTP " + xhr.status + ".");
                return;
            }
            var history = null;
            try { history = xhr.responseText.length > 10000000 ? null : (target.api || OpenCodeBackend.V1).history(JSON.parse(xhr.responseText)); } catch (e) { history = null; }
            if (!Array.isArray(history)) {
                end("OpenCode's answer couldn't be read.");
                return;
            }
            end("");
            var messages = OpenCodeHistory.toMessages(history.slice(-500), {
                "createEventMapper": OpenCodeEvents.createEventMapper, "applyToReply": AgentEvents.applyToReply,
                "formatTime": function(ms) { return chat.nowTime(ms); }, "sessionId": remoteId, "maxChars": chat.maxMessageChars, "now": Date.now()});
            if (messages.length === 0)
                return;
            chat.messages = messages;
            chat.saveCurrentSessionState(true);
            chat.scrollToBottom();
        };
        try {
            var api = target.api || OpenCodeBackend.V1;
            xhr.open("GET", api.url(target.baseUrl, api.historyPath(remoteId), target.directory), true);
            if (target.auth) xhr.setRequestHeader("Authorization", target.auth);
            xhr.send();
        } catch (e) {
            end("invalid OpenCode endpoint.");
        }
    }
}
