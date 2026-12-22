// Direct mode, agent tools (Settings › Features › Agent tools, kdeaichat/workspace_tools.py): a chat with a
// workspace folder is offered the reading tools, and the changing ones only when turned on; reading runs at
// once, changing asks every time (no "Always allow"), and every call carries the chat's workspace. Same
// harness as tst_direct_tool_approval.qml: the real request code against a fake provider and tool bridge.
import QtQuick
import QtTest

DirectToolsFixture {
    id: root

    agentTools: ["list_files:read", "read_file:read", "search_files:read", "write_file:write", "edit_file:write", "run_command:run"].map(function(s) {
        var p = s.split(":");
        return {"name": p[0], "kind": p[1], "description": "Agent " + p[0], "inputSchema": {"type": "object", "properties": {}}};
    })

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
