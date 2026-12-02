// Direct mode, skills (Settings › Features › Skills, kdeaichat/skills.py): with the switch on and a skill switched
// on, the request carries the skills block in the system prompt and the load_skill tool, which the widget answers
// itself (no permission card, no tool bridge call). Off, or with no skill on, nothing is added. Same harness as
// tst_direct_agent_tools.qml: the real request code against a fake provider; the helper is a stand-in.
import QtQuick
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 480
    height: 360

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(singular, plural, count) {
        return (count === 1 ? singular : plural).replace("%1", count);
    }

    // --- Provider: a fake XMLHttpRequest that plays streamed replies -----------------------------
    property var xhrs: []
    function makeXhr() {
        var x = {"readyState": 0, "status": 0, "responseText": "", "sent": null, "aborted": false,
            "open": function() {}, "setRequestHeader": function() {},
            "send": function(body) { x.sent = JSON.parse(body); },
            "abort": function() { x.aborted = true; },
            "play": function(status, chunks) {
                x.status = status;
                for (var i = 0; i < chunks.length; i++) {
                    x.responseText += chunks[i];
                    x.readyState = 3;
                    x.onreadystatechange();
                }
                x.readyState = 4;
                x.onreadystatechange();
            }};
        root.xhrs.push(x);
        return x;
    }

    function sse(obj) { return "data: " + JSON.stringify(obj) + "\n\n"; }
    function toolStream(name, args, id) {
        var json = JSON.stringify(args);
        return [sse({"choices": [{"delta": {"content": "Let me check. "}}]}),
                sse({"choices": [{"delta": {"tool_calls": [{"index": 0, "id": id || "call_1", "type": "function", "function": {"name": name, "arguments": json}}]}}]}),
                sse({"choices": [{"delta": {}, "finish_reason": "tool_calls"}]}), "data: [DONE]\n\n"];
    }
    function textStream(text) {
        return [sse({"choices": [{"delta": {"content": text}}]}), "data: [DONE]\n\n"];
    }

    // --- The helper: finds skills and reads one ----------------------------------------------------
    property var skillCalls: []     // {command, payload}
    property var found: []
    property var readAnswer: ({"id": "user:pdf", "name": "pdf", "instructions": "# PDF\nAlways use pdftotext.", "files": ["SKILL.md", "notes.md"]})
    function fakeSkillsHelper(command, payload, onDone) {
        root.skillCalls.push({"command": command, "payload": payload});
        onDone(JSON.stringify(command === "skills_list" ? {"folder": "/x/skills", "skills": root.found} : root.readAnswer));
    }
    property var bridgeHelperCalls: []
    function fakeBridgeHelper(command, payload, onDone) {
        root.bridgeHelperCalls.push(command);
        onDone(JSON.stringify({"status": "error", "message": "no bridge in this test"}));
    }

    QtObject {
        id: chat
        property var plasmoid: QtObject { property var configuration: ({"contextRingEnabled": false, "contextMessageLimit": -1, "enableSystemPrompt": false, "disableStreaming": false, "requestTimeout": 0}) }
        property var sessions: [{"value": "s1", "messages": []}]
        property string currentSessionId: "s1"
        property string currentSessionTitle: "Skills"
        property var messages: []
        property bool loading: false
        property var activeXhr: null
        property int requestGeneration: 0
        property string activeRequestSessionId: ""
        property string compiledSystemPrompt: ""
        property string currentStreamKey: ""
        property int currentStreamIndex: -1
        property string currentStreamText: ""
        property string currentStreamReasoning: ""
        property string currentStreamExtractedReasoning: ""
        property bool streamingResponse: false
        property var currentStreamUsage: ({})
        property var walletApiKeys: ({})
        property var wallet: QtObject { property bool usable: true }
        property string chatInputText: ""
        property var attachedFiles: []
        property var promptTemplates: []
        property int sent: 0
        property int saves: 0
        property var errors: []
        property var streamBuffer: Chat.StreamBuffer { target: chat; maxChars: 2000000 }
        property var imageStore: QtObject {
            function hasImages(message) { return false; }
            function takeInlineImages(sessionId, reply) { return reply; }
            function addFromReply() {}
        }
        signal clearChatInput()
        onMessagesChanged: {
            if (chat.currentStreamIndex >= 0)
                chat.currentStreamIndex = indexOfId(chat.currentStreamKey);
        }
        function indexOfId(id) {
            for (var i = 0; i < messages.length; i++)
                if (messages[i].id === id) return i;
            return -1;
        }
        function sessionIndexById(id) { return 0; }
        function switchSession(id) {}
        function getSessionProperty(id, key, fallback) { return key === "openCodeWorkspaceCwd" ? root.workspace : fallback; }
        function effectiveConfig(id) { return {"mode": "provider", "variant": "", "direct": {"provider": "p", "model": ""}}; }
        function requestIsCurrent(s, g) { return sender.requestIsCurrent(s, g); }
        function applyBackendEvent(e, m, x) { replies.applyBackendEvent(e, m, x); }
        function updateMessageAt(i, f) { replies.updateMessageAt(i, f); }
        function findRequestMessage(r, f, id) { return replies.findRequestMessage(r, f, id); }
        function resetProviderStreamingState() { replies.resetProviderStreamingState(); }
        function saveCurrentSessionState(t) { saves++; }
        function pushErrorMessage(t) { errors = errors.concat([t]); }
        function triggerNotificationSound() {}
        function maybeGenerateChatTitle() {}
        function processNextQueuedMessage() {}
        function invalidateActiveRequest(p) { sender.invalidateActiveRequest(p); }
        function stopStreaming() { sender.stopStreaming(); }
        function scrollToBottom() {}
        function ensureWalletLoaded() {}
        function attachmentsReadyToSend() { return true; }
        function cleanupTemporaryAttachment(p) {}
        function nameChatFromFirstMessage(t) {}
        property bool openCodeMode: false
        property bool piMode: false
        function applySessionSource(s) {}
        function setCurrentSessionSource() {}
        function getEffectiveProvider(id) { return "p"; }
        function getProviderConfig(p, id) { return root.cfg; }
        function providerDisplayName(id) { return "Provider"; }
        function doDirectRequest(c, s, g) { sent++; }
        function respondToPermission(id, approved, always) { edits.respondToPermission(id, approved, always); }
        function respondToQuestion(id, v, reject) { edits.respondToQuestion(id, v, reject); }
    }
    property string workspace: ""

    Chat.ReplyEvents {
        id: replies
        chat: chat
        notifierRef: QtObject {
            property var needed: []
            function replyFinished() {}
            function failed() {}
            function inputNeeded(chatId, title, message) { needed = needed.concat([message]); }
            function inputResolved() {}
        }
    }
    Chat.DirectRequest {
        id: direct
        chat: chat
        xhrFactory: root.makeXhr
        Component.onCompleted: {
            toolBridge.runHelper = root.fakeBridgeHelper;
            skills.runHelper = root.fakeSkillsHelper;
        }
    }
    Chat.SendController {
        id: sender
        chat: chat
        notifierRef: QtObject { function failed() {} }
        directToolsRef: direct.toolRounds
    }
    Chat.MessageEdits {
        id: edits
        chat: chat
        directToolsRef: direct.toolRounds
    }
    Chat.Notifier { id: notifier }

    readonly property var cfg: ({"type": "openai-compat", "baseUrl": "https://api.test/v1", "apiKey": "k", "model": "test-model", "headers": {}})

    HarnessTestCase {
        id: tc
        name: "DirectSkills"

        function init() {
            root.xhrs = [];
            root.skillCalls = [];
            root.bridgeHelperCalls = [];
            root.workspace = "";
            root.found = [{"id": "user:pdf", "source": "user", "name": "pdf", "description": "Work with PDF files"},
                          {"id": "claude:other", "source": "claude", "name": "other", "description": "Not switched on"}];
            chat.messages = [{"id": "u1", "role": "user", "content": "Summarize my PDF", "at": 1}];
            chat.loading = false;
            chat.currentStreamIndex = -1;
            chat.currentStreamText = "";
            chat.currentStreamReasoning = "";
            chat.errors = [];
            chat.sent = 0;
            var cfg = chat.plasmoid.configuration;
            cfg.allowAskUser = true;
            cfg.clickableAnswersEnabled = false;
            cfg.toolServers = "";
            cfg.webSearchProvider = "none";
            cfg.webFetchEnabled = false;
            cfg.toolsAlwaysAllowed = "[]";
            cfg.agentToolsEnabled = false;
            cfg.skillsEnabled = true;
            cfg.skillsOnJson = "[\"user:pdf\"]";
            direct.toolRounds.pending = null;
            replies.notifierRef.needed = [];
        }

        function start() {
            var generation = sender.beginRequest("s1");
            direct.sendDirectRequest(Object.assign({}, root.cfg), "s1", generation, {});
        }
        function offered() { return (root.xhrs[0].sent.tools || []).map(function(t) { return t.function.name; }); }
        function systemText() {
            var sent = root.xhrs[0].sent;
            return (sent.messages || []).filter(function(m) { return m.role === "system"; }).map(function(m) { return String(m.content); }).join("\n");
        }
        function roles() { return chat.messages.map(function(m) { return m.role; }); }

        function test_off_adds_nothing_and_does_not_look_for_skills() {
            chat.plasmoid.configuration.skillsEnabled = false;
            start();
            compare(root.skillCalls.length, 0);
            compare(offered(), ["ask_user"]);
            verify(systemText().indexOf("load_skill") < 0);
        }

        function test_on_lists_the_enabled_skills_and_offers_the_tool() {
            start();
            compare(root.skillCalls.length, 1);
            compare(root.skillCalls[0].command, "skills_list");
            compare(offered(), ["ask_user", "load_skill"]);
            var system = systemText();
            verify(system.indexOf("pdf: Work with PDF files") >= 0, system);
            verify(system.indexOf("load_skill") >= 0);
            verify(system.indexOf("Not switched on") < 0, "a skill that is not switched on is not listed");
        }

        function test_no_skill_on_adds_nothing() {
            chat.plasmoid.configuration.skillsOnJson = "[]";
            start();
            compare(offered(), ["ask_user"]);
            verify(systemText().indexOf("Work with PDF") < 0);
        }

        function test_the_chats_workspace_is_passed_with_agent_tools_on() {
            chat.plasmoid.configuration.agentToolsEnabled = true;
            root.workspace = "/home/me/project";
            root.found = root.found.concat([{"id": "workspace:rules", "source": "workspace", "name": "rules", "description": "Project rules"}]);
            start();
            compare(root.skillCalls[0].payload.workspace, "/home/me/project");
            verify(systemText().indexOf("rules: Project rules") >= 0);
        }

        // Found live (1.5.0 test run): workspace skills came only with agent tools on.
        function test_the_chats_workspace_is_passed_with_agent_tools_off() {
            chat.plasmoid.configuration.agentToolsEnabled = false;
            root.workspace = "/home/me/project";
            root.found = root.found.concat([{"id": "workspace:rules", "source": "workspace", "name": "rules", "description": "Project rules"}]);
            start();
            compare(root.skillCalls[0].payload.workspace, "/home/me/project");
            verify(systemText().indexOf("rules: Project rules") >= 0);
        }

        function test_load_skill_is_answered_here_without_a_card() {
            start();
            root.xhrs[0].play(200, root.toolStream("load_skill", {"name": "pdf"}));
            // The result goes back to the model in the next round, with no permission card and no bridge.
            compare(root.xhrs.length, 2);
            compare(root.skillCalls.map(function(c) { return c.command; }), ["skills_list", "skills_read"]);
            compare(root.skillCalls[1].payload.id, "user:pdf");
            compare(root.bridgeHelperCalls.length, 0);
            compare(roles().indexOf("permission_request"), -1);
            var tool = JSON.stringify(root.xhrs[1].sent.messages);
            verify(tool.indexOf("Always use pdftotext.") >= 0, tool);
            verify(tool.indexOf("notes.md") >= 0);
            var reply = chat.messages.filter(function(m) { return m.role === "assistant"; })[0];
            var shown = reply.tools["call_1"];
            compare(shown.status, "done");
            compare(shown.detail, "Loaded skill pdf");
            root.xhrs[1].play(200, root.textStream("Done."));
        }

        function test_an_unknown_skill_is_an_error_result_not_a_crash() {
            start();
            root.xhrs[0].play(200, root.toolStream("load_skill", {"name": "nothing"}));
            compare(root.xhrs.length, 2);
            compare(root.skillCalls.length, 1);  // nothing was read
            verify(JSON.stringify(root.xhrs[1].sent.messages).indexOf("No skill with that name is on. Available: pdf.") >= 0);
        }

        function test_a_skill_that_is_off_cannot_be_loaded_by_asking() {
            start();
            root.xhrs[0].play(200, root.toolStream("load_skill", {"name": "other"}));
            compare(root.skillCalls.length, 1);
            verify(JSON.stringify(root.xhrs[1].sent.messages).indexOf("No skill with that name is on") >= 0);
        }

        function test_turned_off_after_listing_the_tool_is_unknown() {
            start();
            chat.plasmoid.configuration.skillsEnabled = false;
            root.xhrs[0].play(200, root.toolStream("load_skill", {"name": "pdf"}));
            compare(root.skillCalls.length, 1);
            verify(JSON.stringify(root.xhrs[1].sent.messages).indexOf("Unknown tool: load_skill") >= 0);
        }
    }
}
