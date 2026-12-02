// Direct mode, agent tools (Settings › Features › Agent tools, kdeaichat/workspace_tools.py): a chat with a
// workspace folder is offered the reading tools, and the changing ones only when turned on; reading runs at
// once, changing asks every time (no "Always allow"), and every call carries the chat's workspace. Same
// harness as tst_direct_tool_approval.qml: the real request code against a fake provider and tool bridge.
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
        var cut = Math.floor(json.length / 2);
        return [sse({"choices": [{"delta": {"content": "Let me look. "}}]}),
                sse({"choices": [{"delta": {"tool_calls": [{"index": 0, "id": id || "call_1", "type": "function", "function": {"name": name, "arguments": json.substring(0, cut)}}]}}]}),
                sse({"choices": [{"delta": {"tool_calls": [{"index": 0, "function": {"arguments": json.substring(cut)}}]}}]}),
                sse({"choices": [{"delta": {}, "finish_reason": "tool_calls"}]}), "data: [DONE]\n\n"];
    }
    function textStream(text) {
        return [sse({"choices": [{"delta": {"content": text}}]}), "data: [DONE]\n\n"];
    }

    // --- The tool bridge: a fake loopback server --------------------------------------------------
    property var bridgeCalls: []        // {path, body, auth}
    property var helperCalls: []        // helper commands asked for
    property var bridgeHandler: null    // function(path, body, n) -> {status, data}; n counts the requests so far
    property string bridgeStart: "ok"   // "ok" | "error"
    readonly property var defaultTools: [{"name": "files__read", "server": "files", "description": "Read a file",
                                           "inputSchema": {"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}}]

    readonly property var agentTools: ["list_files:read", "read_file:read", "search_files:read", "write_file:write", "edit_file:write", "run_command:run"].map(function(s) {
        var p = s.split(":");
        return {"name": p[0], "kind": p[1], "description": "Agent " + p[0], "inputSchema": {"type": "object", "properties": {}}};
    })
    property string workspace: "/home/me/project"

    function bridgeAnswer(path, body, n) {
        if (root.bridgeHandler) {
            var custom = root.bridgeHandler(path, body, n);
            if (custom) return custom;
        }
        if (path === "/tools")
            return {"status": 200, "data": {"tools": root.defaultTools, "errors": [], "agentTools": root.agentTools}};
        return {"status": 200, "data": {"output": "file contents", "isError": false}};
    }
    function makeBridgeXhr() {
        var x = {"readyState": 0, "status": 0, "responseText": "", "url": "", "auth": "", "timeout": 0,
            "open": function(method, url) { x.url = url; },
            "setRequestHeader": function(name, value) { if (name === "Authorization") x.auth = value; },
            "send": function(body) {
                var path = x.url.replace(/^http:\/\/127\.0\.0\.1:\d+/, "");
                var parsed = JSON.parse(body);
                root.bridgeCalls.push({"path": path, "body": parsed, "auth": x.auth, "timeout": x.timeout});
                var answer = root.bridgeAnswer(path, parsed, root.bridgeCalls.length);
                if (answer.timeout) {
                    x.ontimeout();
                    return;
                }
                x.status = answer.status;
                x.responseText = JSON.stringify(answer.data || {});
                x.readyState = 4;
                x.onreadystatechange();
            }};
        return x;
    }
    function fakeHelper(command, payload, onDone) {
        root.helperCalls.push(command);
        var port = 40000 + root.helperCalls.length;
        onDone(root.bridgeStart === "ok" ? JSON.stringify({"status": "started", "port": port, "token": "tok" + port})
                                          : JSON.stringify({"status": "error", "message": "No python for the bridge."}));
    }

    // The widget root, as far as these modules use it.
    QtObject {
        id: chat
        property var plasmoid: QtObject { property var configuration: ({"contextRingEnabled": false, "contextMessageLimit": -1, "enableSystemPrompt": false, "disableStreaming": false, "requestTimeout": 0}) }
        property var sessions: [{"value": "s1", "messages": []}]
        property string currentSessionId: "s1"
        property string currentSessionTitle: "Files"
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
        toolXhrFactory: root.makeBridgeXhr
        Component.onCompleted: toolBridge.runHelper = root.fakeHelper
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

    // The newest permission card message.
    readonly property var permissionMessage: {
        var list = chat.messages;
        for (var i = list.length - 1; i >= 0; i--)
            if (list[i].role === "permission_request") return list[i];
        return ({});
    }

    Column {
        width: 400
        Chat.PermissionDetail { id: detail; width: parent.width; message: root.permissionMessage }
        Chat.PermissionButtons {
            id: buttons
            width: parent.width
            message: root.permissionMessage
            onAnswered: (approved, always) => chat.respondToPermission(root.permissionMessage.permissionId, approved, always)
        }
    }

    HarnessTestCase {
        id: tc
        name: "DirectAgentTools"

        function init() {
            root.xhrs = [];
            root.bridgeCalls = [];
            root.helperCalls = [];
            root.bridgeHandler = null;
            root.bridgeStart = "ok";
            chat.messages = [{"id": "u1", "role": "user", "content": "Read my notes", "at": 1}];
            chat.loading = false;
            chat.currentStreamIndex = -1;
            chat.currentStreamText = "";
            chat.currentStreamReasoning = "";
            chat.errors = [];
            chat.sent = 0;
            chat.plasmoid.configuration.allowAskUser = true;
            chat.plasmoid.configuration.clickableAnswersEnabled = false;
            chat.plasmoid.configuration.toolServers = "{\"files\": {\"command\": \"x\"}}";
            chat.plasmoid.configuration.webSearchProvider = "none";
            chat.plasmoid.configuration.searxngUrl = "";
            chat.plasmoid.configuration.webFetchEnabled = false;
            chat.plasmoid.configuration.toolsAlwaysAllowed = "[]";
            chat.plasmoid.configuration.toolServers = "";
            chat.plasmoid.configuration.agentToolsEnabled = true;
            chat.plasmoid.configuration.agentToolsWrite = false;
            chat.plasmoid.configuration.agentToolsRun = false;
            root.workspace = "/home/me/project";
            direct.toolBridge.agentTools = [];
            direct.toolBridge.connection = null;
            direct.toolBridge._loadedKey = "";
            direct.toolBridge.tools = [];
            direct.toolBridge.errors = [];
            direct.toolRounds.pending = null;
            replies.notifierRef.needed = [];
        }

        function start() {
            var generation = sender.beginRequest("s1");
            direct.sendDirectRequest(Object.assign({}, root.cfg), "s1", generation, {});
        }

        function findButton(item, text) {
            if (!item) return null;
            if (item.text === text && item.clicked !== undefined && item.visible) return item;
            var kids = item.children || [];
            for (var i = 0; i < kids.length; i++) {
                var found = findButton(kids[i], text);
                if (found) return found;
            }
            return null;
        }
        function press(text) {
            // The card was just added: let its buttons take their places before clicking.
            wait(50);
            var b = findButton(buttons, text);
            verify(b, "button " + text);
            mouseClick(b);
        }
        function roles() { return chat.messages.map(function(m) { return m.role; }); }
        function callsTo(path) { return root.bridgeCalls.filter(function(c) { return c.path === path; }); }

        // The model calls files__read; the card is up.
        function callAndWait(args, name) {
            start();
            compare(root.xhrs.length, 1);
            root.xhrs[0].play(200, root.toolStream(name || "files__read", args || {"path": "/notes.txt"}));
        }

        function offered() { return root.xhrs[0].sent.tools.map(function(t) { return t.function.name; }); }

        function test_off_or_without_a_folder_no_agent_tools() {
            chat.plasmoid.configuration.agentToolsEnabled = false;
            start();
            compare(root.helperCalls.length, 0);
            compare(offered(), ["ask_user"]);
            root.xhrs = [];
            chat.loading = false;
            chat.plasmoid.configuration.agentToolsEnabled = true;
            root.workspace = "";
            start();
            compare(root.helperCalls.length, 0);
            compare(offered(), ["ask_user"]);
        }

        function test_reading_tools_only_by_default() {
            start();
            compare(root.helperCalls.length, 1);
            // (The fake bridge always lists files__read.)
            compare(offered(), ["ask_user", "list_files", "read_file", "search_files", "files__read"]);
        }

        function test_changing_tools_when_turned_on_and_they_win_over_a_server_tool_of_that_name() {
            chat.plasmoid.configuration.agentToolsWrite = true;
            chat.plasmoid.configuration.agentToolsRun = true;
            chat.plasmoid.configuration.toolServers = "{\"files\": {\"command\": \"x\"}}";
            root.bridgeHandler = function(path) {
                if (path === "/tools")
                    return {"status": 200, "data": {"tools": root.defaultTools.concat([{"name": "read_file", "server": "other", "description": "x", "inputSchema": {"type": "object"}}]),
                                                    "errors": [], "agentTools": root.agentTools}};
                return null;
            };
            start();
            compare(offered(), ["ask_user", "list_files", "read_file", "search_files", "write_file", "edit_file", "run_command", "files__read"]);
        }

        function test_reading_runs_at_once_in_the_workspace() {
            callAndWait({"path": "notes.txt"}, "read_file");
            tryVerify(function() { return root.xhrs.length === 2; });
            var call = callsTo("/call");
            compare(call.length, 1);
            compare(call[0].body.name, "read_file");
            compare(call[0].body.workspace, {"path": "/home/me/project", "write": false, "run": false});
            compare(roles().indexOf("permission_request"), -1);
        }

        function test_writing_asks_every_time_without_always_allow() {
            chat.plasmoid.configuration.agentToolsWrite = true;
            callAndWait({"path": "a.txt", "content": "x"}, "write_file");
            compare(root.permissionMessage.status, "pending");
            compare(root.permissionMessage.canAlways, false);
            compare(findButton(buttons, "Always allow"), null);
            compare(callsTo("/call").length, 0);
            chat.respondToPermission(root.permissionMessage.permissionId, true, true);
            var call = callsTo("/call");
            compare(call.length, 1);
            compare(call[0].body.workspace.write, true);
            compare(chat.plasmoid.configuration.toolsAlwaysAllowed, "[]");
        }

        function test_run_command_gets_the_long_time_limit() {
            chat.plasmoid.configuration.agentToolsRun = true;
            callAndWait({"command": "make test"}, "run_command");
            press("Allow");
            var call = callsTo("/call");
            compare(call.length, 1);
            compare(call[0].timeout, 330000);
            compare(call[0].body.workspace.run, true);
        }
    }
}
