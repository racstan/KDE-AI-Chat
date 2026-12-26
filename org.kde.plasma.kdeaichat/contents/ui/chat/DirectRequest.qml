// Direct mode: builds a provider request (key from KWallet, system prompt,
// context window, attachments, tools) and sends it through backends/DirectBackend.js.
// Its events go to chat.applyBackendEvent; when the model calls a tool,
// chat/DirectToolRounds.qml runs it and the request goes on with the result.
// `chat` is the widget root (main.qml).
import QtQuick
import "../ProviderService.js" as ProviderService
import "../Security.js" as Sec
import "../backends/DirectBackend.js" as DirectBackend
import "../backends/DirectCache.js" as DirectCache
import "../backends/DirectStream.js" as DirectStream
import "../backends/DirectTools.js" as DirectTools
import "MessageContent.js" as MessageContent
import "ImageExtract.js" as ImageExtract
import "Personality.js" as Personality
import "Privacy.js" as Privacy
import "ReplyLimit.js" as ReplyLimit
import "ChartSpec.js" as ChartSpec
import "../backends/HttpDeadline.js" as HttpDeadline
import "../ProviderCheck.js" as ProviderCheck
import "../ProviderVariants.js" as ProviderVariants

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

QtObject {
    id: direct

    property var chat: null
    property var directVariantRef: null  // chat/DirectVariant.qml
    property var spendingRef: null  // chat/SpendingLog.qml, for the sub-agents' requests
    // Replaces XMLHttpRequest in tests.
    property var xhrFactory: null
    // Replaces XMLHttpRequest for the tool bridge in tests.
    property var toolXhrFactory: null
    // The tools of the user's MCP servers and the web tools (chat/ToolBridge.qml).
    readonly property var toolBridge: ToolBridge { chat: direct.chat; xhrFactory: direct.toolXhrFactory }
    readonly property var toolRounds: DirectToolRounds { chat: direct.chat; request: direct; bridge: direct.toolBridge; skills: direct.skills }
    // The skills a chat may load (chat/SkillLibrary.qml), also those in the chat's own folder (agent tools on or not).
    readonly property var skills: SkillLibrary { chat: direct.chat }
    // The next model of the user's fallback list when this one can't answer (chat/DirectFallback.qml).
    readonly property var fallback: DirectFallback { chat: direct.chat; request: direct }

    function getProviderConfig(provider, sessionId) {
        var providerId = provider || chat.getEffectiveProvider(sessionId || chat.currentSessionId);
        var cfg = ProviderService.getProviderConfig(providerId, chat.plasmoid.configuration);
        cfg.providerId = providerId;  // the spending log names the provider (chat/SpendingLog.qml)
        cfg.baseUrl = Sec.validateHttpUrl(cfg.baseUrl);
        cfg.headers = ProviderService.withSessionHeader(cfg.headers, cfg.baseUrl, sessionId || chat.currentSessionId);
        // Keys come from KWallet. A plaintext value left by an older version is
        // only used while KWallet is unavailable, until it can be migrated.
        var walletKey = String(chat.walletApiKeys[providerId] || "").trim();
        cfg.apiKey = walletKey || (chat.wallet.usable ? "" : String(cfg.apiKey || "").trim());
        var eff = chat.effectiveConfig(sessionId || chat.currentSessionId).direct;
        if (eff.model && eff.provider === providerId)
            cfg.model = eff.model;
        return cfg;
    }

    // Memories are not here: they go with the message being answered
    // (chat/Memory.qml withMemories), so this stays the same from message to message.
    function buildEffectiveSystemPrompt(sessionId) {
        var enabled = chat.getSessionProperty(sessionId, "chatSystemPromptEnabled", true) !== false;
        if (!enabled)
            return "";
        // The instructions box (Settings › Personality) is not here: it goes with the
        // personality in every mode (Personality.everyChat), under the chat's personalityOff.
        var parts = [];
        // The chat's project: its instructions come after the main ones, before the chat's own.
        var projectBlock = chat.projects ? chat.projects.instructionsBlock(sessionId) : "";
        if (projectBlock)
            parts.push(projectBlock);
        var chatPrompt = String(chat.getSessionProperty(sessionId, "chatSystemPrompt", "") || "").trim();
        if (chatPrompt)
            parts.push("--- Chat-specific instructions ---\n" + chatPrompt + "\n--- End chat-specific instructions ---");
        var responseLength = Number(chat.getSessionProperty(sessionId, "responseLength", 0)) || 0;
        var instructions = ["", "Keep the response short and focused, around 256 output tokens unless the task requires more.", "Give a balanced response, around 1024 output tokens at most.", "Give a detailed response, around 4096 output tokens at most.", "Give a comprehensive response, up to roughly 8192 output tokens when useful."];
        if (responseLength > 0 && responseLength < instructions.length)
            parts.push("Response length preference: " + instructions[responseLength]);
        return parts.join("\n\n");
    }

    // Direct mode: the Personality block (Settings › Personality) first, then
    // everything above. OpenCode and Pi add the same block themselves
    // (OpenCodeMode.qml, PiMode.qml). A chat can turn it off (personalityOff),
    // independently of its own instructions. Last, while charts are on,
    // the format they are drawn from; never alone, as some models take no system message.
    function directSystemPrompt(sessionId) {
        var rest = direct.buildEffectiveSystemPrompt(sessionId);
        var off = chat.getSessionProperty(sessionId, "personalityOff", false) === true;
        var block = Personality.everyChat(chat.plasmoid.configuration, chat.compiledSystemPrompt, off);
        var text = block && rest ? block + "\n\n" + rest : (block || rest);
        return text && chat.plasmoid.configuration.visualsEnabled !== false ? text + "\n\n" + ChartSpec.INSTRUCTION : text;
    }

    function responseMaxTokens(sessionId, apiType, baseUrl) {
        return ReplyLimit.limitFor(chat.getSessionProperty(sessionId, "responseLength", 0), chat.plasmoid.configuration.replyLimit,
                                   apiType, Privacy.placeOf(baseUrl));
    }

    // What a reply that stopped at a token limit says about it (maxTokens: the limit sent, below 0 for none).
    function cutOffText(maxTokens) {
        return maxTokens > 0 ? i18n("This reply was cut off at the limit of %1 tokens. To allow more, change “Longest reply” in Settings › Chat, or this chat's Response length.", maxTokens)
            : i18n("The server cut this reply off: it reached its own limit, or the model's context is full.");
    }

    function limitContextMessages(messageRoles) {
        var list = Array.isArray(messageRoles) ? messageRoles.slice() : [];
        var configured = Number(chat.plasmoid.configuration.contextMessageLimit);
        var maxMessages = configured >= 0 ? Math.min(100, configured + 1) : 100;
        if (list.length > maxMessages)
            list = list.slice(list.length - maxMessages);
        var totalChars = 0;
        var firstKept = list.length;
        for (var i = list.length - 1; i >= 0; i--) {
            var size = 0;
            try { size = JSON.stringify(list[i]).length; } catch (e) { size = String(list[i].content || "").length; }
            if (totalChars + size > 6000000 && firstKept < list.length)
                break;
            totalChars += size;
            firstKept = i;
        }
        // The request starts with a user message: Anthropic and some others answer 400 to a first assistant message.
        var kept = list.slice(firstKept);
        var firstUser = kept.findIndex(function(m) { return m && m.role === "user"; });
        return firstUser > 0 ? kept.slice(firstUser) : kept;
    }

    // The messages of `sessionId` (not necessarily the chat on screen).
    function sessionMessages(sessionId) {
        if (sessionId === chat.currentSessionId)
            return chat.messages;
        var idx = chat.sessionIndexById(sessionId);
        if (idx >= 0 && chat.sessions[idx].messagesUnloaded)
            chat.messageLoader.ensure(sessionId);
        return idx >= 0 ? (chat.sessions[idx].messages || []) : [];
    }

    // System prompt and conversation for a direct API request. withTools: replies that used
    // tools go back as tool calls and results; otherwise as text. `plain` is the conversation
    // as text, for a model that refuses tools (null when nothing used tools).
    function buildDirectRequestParts(sessionId, apiType, withTools) {
        return direct.buildPartsFrom(sessionId, direct.sessionMessages(sessionId), apiType, withTools);
    }

    // The same for a given list of messages (chat/SideChats.qml sends the chat up to a message and its own messages).
    function buildPartsFrom(sessionId, source, apiType, withTools) {
        var conversation = [];
        for (var i = 0; i < source.length; i++) {
            if (source[i].role === "user" || source[i].role === "assistant")
                conversation.push(source[i]);
        }
        conversation = direct.limitContextMessages(conversation);
        var asText = DirectTools.hasToolRounds(conversation);
        var messages = [], plain = [];
        for (var j = 0; j < conversation.length; j++) {
            var rm = conversation[j];
            var extras = rm.role === "user" && ((rm.attachments && rm.attachments.length > 0) || (rm.quotes && rm.quotes.length > 0));
            if (rm.role === "assistant" && rm.toolRounds && rm.toolRounds.length > 0) {
                messages = messages.concat(DirectTools.historyMessages(apiType, rm, withTools));
                plain = plain.concat(DirectTools.historyMessages(apiType, rm, false));
                continue;
            }
            // A reply that is only a picture goes back as a short note, never as an empty message.
            var said = rm.content || (rm.role === "assistant" && (rm.images || []).length > 0 ? "[image]" : "");
            var item = {"role": rm.role, "content": extras ? MessageContent.build(rm.content, chat.messageLoader ? chat.messageLoader.resolve(rm.attachments) : rm.attachments, apiType, rm.quotes) : said};
            messages.push(item);
            plain.push(item);
        }
        direct.addMemories(sessionId, messages);
        return {"system": direct.directSystemPrompt(sessionId), "messages": messages, "plain": asText ? plain : null};
    }

    // The memories for this request go at the start of the last user message
    // (text, or the first text part of one with pictures). `plain` shares the item.
    function addMemories(sessionId, messages) {
        for (var i = messages.length - 1; i >= 0; i--) {
            if (messages[i].role !== "user")
                continue;
            var content = messages[i].content;
            if (typeof content === "string") {
                messages[i].content = chat.memory ? chat.memory.withMemories(sessionId, content) : content;
            } else if (Array.isArray(content)) {
                var parts = content.slice();
                for (var k = 0; k < parts.length; k++) {
                    if (parts[k] && parts[k].type === "text") {
                        parts[k] = Object.assign({}, parts[k], {"text": chat.memory ? chat.memory.withMemories(sessionId, parts[k].text || "") : parts[k].text});
                        break;
                    }
                }
                messages[i].content = parts;
            }
            return;
        }
    }

    // Sends a direct API request and applies its events to the chat.
    // `tried`: the models (Fallback.key) already asked for this reply, when a fallback model answers.
    function doDirectRequest(cfg, sessionId, generation, tried) {
        chat.loading = true;
        // The chat's variant (reasoning level), if it has one and the model still offers it.
        direct.directVariantRef.resolve(sessionId, cfg, function(variantSend) {
            if (chat.requestIsCurrent(sessionId, generation))
                direct.sendDirectRequest(cfg, sessionId, generation, variantSend, tried);
        });
    }

    // Waits for the bridge's tool list when tools are set up. A bridge that fails never blocks the chat:
    // the request goes without its tools, and one notice names what failed.
    function sendDirectRequest(cfg, sessionId, generation, variantSend, tried) {
        direct.skills.prepare(sessionId, function() {
            if (chat.requestIsCurrent(sessionId, generation))
                direct.sendWithBridge(cfg, sessionId, generation, variantSend, tried);
        });
    }

    function sendWithBridge(cfg, sessionId, generation, variantSend, tried) {
        if (!direct.toolBridge.isEnabled(sessionId)) {
            direct.sendWithTools(cfg, sessionId, generation, variantSend, [], tried);
            return;
        }
        direct.toolBridge.load(function(ok, fresh) {
            if (!chat.requestIsCurrent(sessionId, generation))
                return;
            // Servers that failed to start are named once, when the list was loaded, not on every message.
            if (!ok || (fresh && direct.toolBridge.errors.length > 0))
                chat.applyBackendEvent({"type": "notice", "level": "warn", "message":
                    i18n("Some tools are not available: %1", direct.toolBridge.errorSummary())}, cfg.model || "");
            direct.sendWithTools(cfg, sessionId, generation, variantSend, ok ? direct.toolBridge.toolsFor(sessionId) : [], tried);
        }, sessionId);
    }

    // The model's context size from the provider's /models list (cached per provider, ProviderVariants.js),
    // put on the reply's usage for the circle by the message box (ReplyEvents.qml stores it on the reply).
    function lookUpContextSize(cfg) {
        if (chat.plasmoid.configuration.contextRingEnabled === false || cfg.type === "image")
            return;
        var model = cfg.model || "";
        function apply() {
            var size = ProviderVariants.contextSize(cfg, model);
            var usage = chat.currentStreamUsage || {};
            if (size > 0 && usage.mode === "direct" && usage.model === model && usage.provider === (cfg.providerId || ""))
                chat.currentStreamUsage = Object.assign({}, usage, {"limit": size});
        }
        if (ProviderVariants.contextSize(cfg, model) >= 0)
            apply();
        else
            ProviderVariants.forModel(cfg, cfg.apiKey, model, ProviderCheck.listModels, apply, {"xhrFactory": direct.xhrFactory || HttpDeadline.create});
    }

    function sendWithTools(cfg, sessionId, generation, variantSend, bridgeTools, tried) {
        var apiType = cfg.type === "anthropic" ? "anthropic" : "openai";
        var tools = DirectTools.toolDefinitions(apiType, {"askUser": chat.plasmoid.configuration.allowAskUser !== false, "clickable": chat.plasmoid.configuration.clickableAnswersEnabled !== false,
                                                          "skills": direct.skills.enabledFor(sessionId).length > 0, "tools": bridgeTools,
                                                          "subAgents": direct.toolRounds.subAgents.featureOn()});
        var withTools = tools.length > 0 && !DirectBackend.rejectsTools({"baseUrl": cfg.baseUrl, "model": cfg.model || ""});
        var parts = direct.buildDirectRequestParts(sessionId, apiType, withTools);
        // The skills block goes only with the tool that loads them.
        var skillsBlock = withTools ? direct.skills.block(sessionId) : "";
        if (skillsBlock)
            parts.system = parts.system ? parts.system + "\n\n" + skillsBlock : skillsBlock;
        // Who answers this reply, for the spending log (ReplyEvents.qml copies it along with the usage).
        chat.currentStreamUsage = ({"provider": cfg.providerId || "", "model": cfg.model || "", "mode": "direct"});
        direct.lookUpContextSize(cfg);
        chat.loading = true;
        direct.sendRound({"cfg": cfg, "sessionId": sessionId, "generation": generation, "variantSend": variantSend,
                          "apiType": apiType, "model": cfg.model || "", "system": parts.system, "messages": parts.messages,
                          "plain": parts.plain, "tools": tools, "round": 0, "roundText": "", "sepPending": false,
                          "tried": tried || [], "shown": false, "fallingBack": false,
                          // Working in a workspace folder takes more rounds than looking something up.
                          "maxRounds": direct.toolBridge.workspaceFor(sessionId) ? DirectTools.MAX_WORKSPACE_ROUNDS : DirectTools.MAX_ROUNDS});
    }

    // Sends one request of a reply: the first, or the next after the tools the model called.
    function sendRound(ctx) {
        var collector = ctx.tools.length > 0 ? DirectTools.createCollector(ctx.apiType) : null;
        var toolCalls = null;
        ctx.roundText = "";
        chat.loading = true;
        var options = direct.wireOptions(ctx, collector);
        options.onEvent = function(event) {
            if (!chat.requestIsCurrent(ctx.sessionId, ctx.generation) || direct.fallback.take(ctx, event))
                return;
            if (event.type !== "start" && event.type !== "error" && event.type !== "done")
                ctx.shown = true;  // part of the reply is on screen: no other model takes over now
            if (event.type === "tool_calls") {
                toolCalls = event;
                return;
            }
            if (event.type === "cut_off") {
                // Kept with the reply, and shown above the message box. Once is enough for one reply.
                if (!ctx.cutOff) {
                    ctx.cutOff = true;
                    chat.applyBackendEvent({"type": "notice", "level": "warning", "message": direct.cutOffText(options.maxTokens)}, ctx.model);
                    if (chat.composerRef)
                        chat.composerRef.showNotice(direct.cutOffText(options.maxTokens));
                }
                return;
            }
            if (event.type === "done" && event.reason === "complete" && toolCalls) {
                direct.toolRounds.run(ctx, toolCalls);
                return;
            }
            if (event.type === "text_delta") {
                ctx.roundText += event.delta;
                // A reply that goes on after a tool call continues on a new paragraph.
                if (ctx.sepPending) {
                    ctx.sepPending = false;
                    event = {"type": "text_delta", "delta": "\n\n" + event.delta};
                }
            }
            chat.applyBackendEvent(event, ctx.model);
        };
        chat.activeXhr = DirectBackend.send(options);
    }

    // The options of DirectBackend.send for the request `ctx` describes (all but onEvent): shared with the side chats.
    function wireOptions(ctx, collector) {
        return {
            "type": ctx.apiType,
            "baseUrl": ctx.cfg.baseUrl,
            "apiKey": ctx.cfg.apiKey,
            "model": ctx.model,
            "headers": ctx.cfg.headers,
            "system": ctx.system,
            "messages": ctx.messages,
            "plainMessages": ctx.plain,
            "tools": ctx.tools,
            "collector": collector,
            "maxTokens": direct.responseMaxTokens(ctx.sessionId, ctx.apiType, ctx.cfg.baseUrl),
            "variantSend": ctx.variantSend,
            "images": ImageExtract,
            "cache": DirectCache,
            "stream": chat.plasmoid.configuration.disableStreaming !== true,
            "timeoutMs": chat.plasmoid.configuration.requestTimeout > 0 ? chat.plasmoid.configuration.requestTimeout * 1000 : 0,
            "xhrFactory": direct.xhrFactory || HttpDeadline.create,
            "thinkFactory": DirectStream.createThinkSplitter
        };
    }

    // Ends the reply without asking the model again.
    function finishRequest(ctx) {
        chat.applyBackendEvent({"type": "done", "reason": "complete"}, ctx.model);
    }
}
