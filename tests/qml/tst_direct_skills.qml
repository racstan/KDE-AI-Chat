// Direct mode, skills (Settings › Features › Skills, kdeaichat/skills.py): with the switch on and a skill switched
// on, the request carries the skills block in the system prompt and the load_skill tool, which the widget answers
// itself (no permission card, no tool bridge call). Off, or with no skill on, nothing is added. Same harness as
// tst_direct_agent_tools.qml: the real request code against a fake provider; the helper is a stand-in.
import QtQuick
import QtTest

DirectChatFixture {
    id: root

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

    Component.onCompleted: {
        direct.toolBridge.runHelper = root.fakeBridgeHelper;
        direct.skills.runHelper = root.fakeSkillsHelper;
    }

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
