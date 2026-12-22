// ACP mode: sends a chat's prompt to an Agent Client Protocol agent (the command on Settings › Connection,
// such as `opencode acp` or `gemini --acp`) through the ACP bridge (kdeaichat/acp_bridge_server.py, started via
// the helper), keeps the agent's session id with the chat so it continues there, and answers the agent's
// permission requests. `chat` is the widget root (main.qml). Needs Settings › Features › ACP agents; while that
// is off nothing is sent at all.
import QtQuick
import "../backends/BridgeBackend.js" as BridgeBackend
import "../backends/AcpEvents.js" as AcpEvents
import "../backends/DirectBackend.js" as DirectBackend
import "../backends/HttpDeadline.js" as HttpDeadline
import "EffectiveConfig.js" as EffectiveConfig
import "Personality.js" as Personality
// i18n() comes from Plasma (KLocalizedContext), which qmllint cannot see.
// qmllint disable unqualified

QtObject {
    id: mode

    property var chat: null
    // {baseUrl, token} of the running bridge, once known.
    property var bridge: null
    readonly property var timers: WatchdogTimers {}
    readonly property var config: chat && chat.plasmoid ? chat.plasmoid.configuration : null
    readonly property bool enabled: !!config && config.acpEnabled === true
    readonly property string command: config ? String(config.acpCommand || "").trim() : ""
    readonly property string agentName: EffectiveConfig.acpName(config)

    function target() {
        return {"baseUrl": mode.bridge.baseUrl, "token": mode.bridge.token, "xhrFactory": HttpDeadline.create};
    }

    // Starts the bridge if needed; done(ok, message). fresh: ask again even if known.
    function withBridge(fresh, done) {
        if (mode.bridge && !fresh) {
            done(true, "");
            return;
        }
        chat.store.runHelper("acp_bridge_start", {}, function(stdout) {
            var result = {};
            try { result = JSON.parse(stdout); } catch (e) { result = {}; }
            if (result.port && result.token) {
                mode.bridge = {"baseUrl": "http://127.0.0.1:" + result.port, "token": result.token};
                done(true, "");
            } else {
                mode.bridge = null;
                done(false, result.message || i18n("The ACP bridge couldn't be started."));
            }
        });
    }

    // "" when a message can be sent, else why not.
    function validate() {
        if (!mode.enabled)
            return i18n("ACP agents are turned off in Settings › Features.");
        if (mode.command === "")
            return i18n("Set the ACP agent's command in Settings › Connection.");
        return "";
    }

    // The chat's working folder (shared with OpenCode and Pi), else its project's; "" = its own folder.
    function directoryOf(sessionId) {
        return chat.projects ? chat.projects.workspaceFor(sessionId).path
            : String(chat.getSessionProperty(sessionId, "openCodeWorkspaceCwd", chat.openCodeWorkspaceCwd) || "").trim();
    }

    // The prompt body for a user message: text, plus images as base64.
    function promptBody(sessionId, message) {
        var text = String(message.content || "");
        var images = [];
        if ((message.attachments && message.attachments.length > 0) || (message.quotes && message.quotes.length > 0)) {
            const payload = chat.buildMessageContent(text, message.attachments || [], "openai", message.quotes, true);
            if (typeof payload === "string") {
                text = payload;
            } else {
                const parts = [];
                for (let i = 0; i < payload.length; i++) {
                    const url = payload[i].type === "image_url" && payload[i].image_url ? String(payload[i].image_url.url || "") : "";
                    const match = /^data:([^;,]+);base64,(.*)$/.exec(url);
                    if (payload[i].type === "text") parts.push(payload[i].text);
                    else if (match) images.push({"mimeType": match[1], "data": match[2]});
                }
                text = parts.join("\n");
            }
        }
        return {
            "command": mode.command,
            "directory": mode.directoryOf(sessionId),
            "sessionId": String(chat.getSessionProperty(sessionId, "acpSessionId", "") || ""),
            // Settings › Personality (unless this chat turned it off) and the project's instructions: ACP has no
            // system prompt, so they go with the first message of a new session (acp_bridge_server.py).
            "instructions": [Personality.everyChat(chat.plasmoid.configuration, chat.compiledSystemPrompt, chat.getSessionProperty(sessionId, "personalityOff", false) === true),
                             chat.projects ? chat.projects.instructionsFor(sessionId) : ""].filter(function(t) { return t; }).join("\n\n"),
            "message": chat.memory ? chat.memory.withMemories(sessionId, text) : text,
            "images": images
        };
    }

    function reportUnavailable(message) {
        var text = EffectiveConfig.unavailableText("acp", message);
        chat.modeNotice = text;
        chat.applyBackendEvent({"type": "error", "message": text}, mode.agentName);
        chat.applyBackendEvent({"type": "done", "reason": "error"}, mode.agentName);
    }

    function send(sessionId, generation) {
        chat.loading = true;
        chat.modeNotice = "";
        chat.currentStreamUsage = ({"mode": "acp"});
        var problem = mode.validate();
        if (problem !== "") {
            mode.reportUnavailable(problem);
            return;
        }
        mode.withBridge(false, function(ok, message) {
            if (!chat.requestIsCurrent(sessionId, generation))
                return;
            if (!ok) {
                mode.reportUnavailable(message);
                return;
            }
            mode.sendPrompt(sessionId, generation, true);
        });
    }

    // canRetry: if the bridge turns out to be gone (it exits when idle), start it again and resend once.
    function sendPrompt(sessionId, generation, canRetry) {
        var source = chat.sessionMessages(sessionId);
        var label = mode.agentName;
        var retrying = false;
        var progressed = false;
        var options = mode.target();
        options.timers = mode.timers;
        options.chatId = sessionId;
        options.agentName = label;
        options.createMapper = AcpEvents.createEventMapper;
        options.body = mode.promptBody(sessionId, source[source.length - 1] || {});
        options.parserFactory = DirectBackend.createSseParser;
        options.onEvent = function(event) {
            if (event.type === "acp_session") {
                // The session the agent continues next time (kept with the chat, even if this reply is replaced).
                chat.setSessionProperty(sessionId, "acpSessionId", event.sessionId);
                return;
            }
            if (retrying || !chat.requestIsCurrent(sessionId, generation))
                return;
            if (event.type === "error" && canRetry && !progressed && /ACP bridge/.test(event.message)) {
                retrying = true;
                mode.withBridge(true, function(ok, message) {
                    if (!chat.requestIsCurrent(sessionId, generation))
                        return;
                    if (ok)
                        mode.sendPrompt(sessionId, generation, false);
                    else
                        mode.reportUnavailable(message);
                });
                return;
            }
            if (event.type !== "start")
                progressed = true;
            chat.applyBackendEvent(event, label, {"harness": "acp", "chatId": sessionId, "name": label});
            if (event.type === "done")
                mode.expireCards();
        };
        options.bridgeName = "ACP bridge";
        options.startTimeoutMs = 180000;  // starting an agent and opening its session can take a while (npx downloads, logins)
        chat.activeXhr = BridgeBackend.send(options);
    }

    // Cards of this agent still waiting can't be answered any more once its reply ended.
    function expireCards() {
        var list = chat.messages;
        for (let i = 0; i < list.length; i++) {
            const m = list[i];
            if (m.harness === "acp" && m.status === "pending" && m.role === "permission_request")
                chat.updateMessageAt(i, function(msg) { msg.status = "expired"; });
        }
    }

    function cancelPending() {
        mode.expireCards();
        chat.saveCurrentSessionState(true);
    }

    // always: the agent's "allow always" option when it offers one.
    function respondToPermission(permissionId, approved, always) {
        var index = chat.findRequestMessage("permission_request", "permissionId", permissionId);
        if (index < 0 || !mode.bridge)
            return;
        var card = chat.messages[index];
        var option = AcpEvents.optionFor(card.acpOptions || [], approved, always === true);
        var chatId = card.harnessChatId || chat.currentSessionId;
        chat.updateMessageAt(index, function(msg) { msg.status = "answering..."; });
        BridgeBackend.answer(mode.target(), chatId, "permission", {"requestId": permissionId, "optionId": option || null}, function(ok, status) {
            chat.updateMessageAt(chat.findRequestMessage("permission_request", "permissionId", permissionId), function(msg) {
                msg.status = ok ? (approved ? "allowed" : "denied") : "pending";
            });
            if (!ok)
                chat.pushErrorMessage(i18n("The agent didn't take the answer (HTTP %1).", status));
            chat.saveCurrentSessionState(true);
        });
    }

    // ACP agents ask only for permissions.
    function respondToQuestion(questionId, answerValue, isReject) {
    }

    // --- The session browser (chat/AcpSessions.qml) ----------------------------------------------------

    // path: "/sessions", "/sessions/open" or "/sessions/delete"; done(ok, result or error text).
    function sessionsCall(path, body, done) {
        var problem = mode.validate();
        if (problem !== "") {
            done(false, problem);
            return;
        }
        mode.withBridge(false, function(ok, message) {
            if (!ok) {
                done(false, message);
                return;
            }
            BridgeBackend.sessionsCall(mode.target(), path, Object.assign({"command": mode.command}, body), function(okCall, result) {
                if (!okCall && /connection/.test(String(result))) {
                    // The bridge exited while idle: once more with a fresh one.
                    mode.withBridge(true, function(again) {
                        if (again) BridgeBackend.sessionsCall(mode.target(), path, Object.assign({"command": mode.command}, body), done);
                        else done(false, result);
                    });
                    return;
                }
                done(okCall, result);
            });
        });
    }

    // Opens an earlier session of the agent as an ACP chat (or the chat that already continues it): its
    // history (when the agent can replay it) becomes the chat's messages, and the chat continues there.
    // row: {sessionId, cwd, title}; done(ok, error text).
    function openSession(row, canReplay, done) {
        for (let i = 0; i < chat.sessions.length; i++) {
            if (chat.sessions[i].acpSessionId === row.sessionId && !chat.sessions[i].incognito) {
                chat.switchSession(chat.sessions[i].value);
                done(true, "");
                return;
            }
        }
        const make = function(history) {
            const now = Date.now();
            const s = {"value": "s-" + now + "-" + Math.floor(Math.random() * 100000),
                       "text": String(row.title || "").trim().substring(0, 120) || i18n("ACP session"),
                       "createdAt": now, "updatedAt": now, "archived": false, "source": "acp", "projectId": "",
                       "openCodeSessionId": "", "openCodeWorkspaceCwd": String(row.cwd || ""), "acpSessionId": row.sessionId,
                       "messages": history.map(function(m) { return {"role": m.role, "content": m.content, "at": now,
                                                                     "model": m.role === "assistant" ? mode.agentName : ""}; })};
            chat.sessions = [s].concat(chat.sessions);
            chat.persistSessions();
            chat.switchSession(s.value);
            done(true, "");
        };
        if (!canReplay) {
            make([]);
            return;
        }
        mode.sessionsCall("/sessions/open", {"sessionId": row.sessionId, "directory": String(row.cwd || "")}, function(ok, result) {
            if (ok)
                make(AcpEvents.historyMessages(result.updates || []));
            else
                done(false, String(result));
        });
    }
}
