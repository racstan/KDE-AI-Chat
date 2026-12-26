// Direct mode, sub-agents (Settings › Features › Sub-agents, chat/SubAgents.qml): the run_subagent tool. Off, it is
// not offered. On, each call is a side request with only its task, several run at once, their results go back in the
// order of the calls, they use only tools that run without asking, and Stop ends them all. Same harness as
// tst_direct_agent_tools.qml: the real request code against a fake provider and tool bridge.
// i18n() is provided by the fixture.
// qmllint disable unqualified
import QtQuick
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

DirectToolsFixture {
    id: root

    agentTools: ["read_file:read", "write_file:write"].map(function(s) {
        var p = s.split(":");
        return {"name": p[0], "kind": p[1], "description": "Agent " + p[0], "inputSchema": {"type": "object", "properties": {}}};
    })

    property var spent: []
    readonly property var spendingLog: QtObject {
        function recordReply(usage, sessionId) { root.spent = root.spent.concat([{"usage": usage, "sessionId": sessionId}]); }
    }

    // The reply's activity box, for the screenshot.
    Rectangle {
        id: shot
        width: parent.width
        height: column.implicitHeight + 20
        color: "white"
        visible: false
        z: 10
        Column {
            id: column
            x: 10
            y: 10
            width: parent.width - 20
            Chat.ThinkingSlot {
                id: slot
                width: parent.width
                chat: root.chat
                message: root.newest("assistant")
            }
        }
    }

    HarnessTestCase {
        id: tc
        name: "DirectSubAgents"

        function init() {
            direct.toolRounds.cancelPending();
            root.xhrs = [];
            root.bridgeCalls = [];
            root.helperCalls = [];
            root.bridgeStart = "ok";
            root.spent = [];
            root.bridgeHandler = function(path) {
                if (path !== "/tools")
                    return null;
                return {"status": 200, "data": {"errors": [], "agentTools": root.agentTools, "tools": ["files__read", "files__send", "files__drop"].map(function(n) {
                    return {"name": n, "server": "files", "description": n, "inputSchema": {"type": "object"}};
                })}};
            };
            chat.messages = [{"id": "u0", "role": "user", "content": "An earlier secret question", "at": 1},
                             {"id": "a0", "role": "assistant", "content": "An earlier answer", "at": 2},
                             {"id": "u1", "role": "user", "content": "Compare two fonts", "at": 3}];
            chat.loading = false;
            chat.currentStreamIndex = -1;
            chat.currentStreamText = "";
            chat.currentStreamReasoning = "";
            chat.currentStreamUsage = ({});
            chat.errors = [];
            chat.sent = 0;
            var cfg = chat.plasmoid.configuration;
            cfg.subAgentsEnabled = true;
            cfg.allowAskUser = true;
            cfg.clickableAnswersEnabled = true;
            cfg.toolServers = "{\"files\": {\"command\": \"x\"}}";
            cfg.webSearchProvider = "none";
            cfg.webFetchEnabled = false;
            cfg.toolsAlwaysAllowed = "[\"files__read\", \"write_file\"]";
            cfg.toolRulesJson = "{\"deny\": [\"files__drop\"]}";
            cfg.agentToolsEnabled = true;
            cfg.agentToolsWrite = true;
            cfg.agentToolsRun = false;
            root.workspace = "/home/me/project";
            root.providerConfig = function() { return root.cfg; };
            direct.spendingRef = root.spendingLog;
            direct.toolBridge.agentTools = [];
            direct.toolBridge.connection = null;
            direct.toolBridge._loadedKey = "";
            direct.toolBridge.tools = [];
            direct.toolBridge.errors = [];
            direct.toolRounds.pending = null;
            replies.notifierRef.needed = [];
        }

        function start(config, variant) {
            var generation = sender.beginRequest("s1");
            direct.sendDirectRequest(Object.assign({}, config || root.cfg), "s1", generation, variant || {});
        }
        // One reply that calls several tools: list of [name, args, id].
        function callStream(list) {
            var calls = list.map(function(c, i) {
                return {"index": i, "id": c[2], "type": "function", "function": {"name": c[0], "arguments": JSON.stringify(c[1])}};
            });
            return [root.sse({"choices": [{"delta": {"content": "On it."}}]}),
                    root.sse({"choices": [{"delta": {"tool_calls": calls}}]}), "data: [DONE]\n\n"];
        }
        function sub(n) { return ["run_subagent", {"title": "Job " + n, "task": "Do job " + n}, "call_" + n]; }
        function subs(count) {
            var list = [];
            for (var i = 1; i <= count; i++)
                list.push(sub(i));
            return list;
        }
        // The model starts `count` sub-agents.
        function launch(count) {
            start();
            root.xhrs[0].play(200, callStream(subs(count)));
        }
        function answer(at, text) { root.xhrs[at].play(200, root.textStream(text)); }
        function names(at) { return (root.xhrs[at].sent.tools || []).map(function(t) { return t.function.name; }); }
        function toolMessages(at) { return root.xhrs[at].sent.messages.filter(function(m) { return m.role === "tool"; }); }
        function card(id) {
            for (var i = chat.messages.length - 1; i >= 0; i--)
                if (chat.messages[i].tools && chat.messages[i].tools[id])
                    return chat.messages[i].tools[id];
            return null;
        }
        function callsTo(path) { return root.bridgeCalls.filter(function(c) { return c.path === path; }); }

        function test_off_it_is_not_offered_and_is_unknown() {
            chat.plasmoid.configuration.subAgentsEnabled = false;
            start();
            verify(names(0).indexOf("run_subagent") < 0);
            root.xhrs[0].play(200, callStream([sub(1)]));
            compare(root.xhrs.length, 2);  // no sub request: only the next round
            var result = toolMessages(1)[0].content;
            verify(result.indexOf("Unknown tool: run_subagent") >= 0, result);
            verify(result.indexOf("load_skill") < 0 && result.indexOf("Available: ask_user") >= 0, result);
        }

        function test_on_the_sub_agent_sees_only_its_task() {
            start(null, {"reasoning_effort": "low"});
            verify(names(0).indexOf("run_subagent") >= 0);
            root.xhrs[0].play(200, callStream([sub(1)]));
            compare(root.xhrs.length, 2);
            var sent = root.xhrs[1].sent;
            compare(sent.model, "test-model");
            compare(sent.reasoning_effort, "low");
            compare(sent.messages.length, 2);
            compare(sent.messages[0].role, "system");
            compare(sent.messages[0].content, direct.toolRounds.subAgents.systemPrompt);
            compare(sent.messages[1], {"role": "user", "content": "Do job 1"});
            verify(JSON.stringify(sent).indexOf("earlier") < 0);
            compare(chat.activeXhr === null || chat.activeXhr !== root.xhrs[1], true);
            answer(1, "Font A.");
            compare(card("call_1").status, "done");
            compare(card("call_1").detail, "Job 1 · 1 step");
            compare(toolMessages(2)[0].content, "Font A.");
            answer(2, "Done.");
            compare(chat.loading, false);
            compare(root.newest("assistant").content, "On it.\n\nDone.");
        }

        function test_parallel_and_the_results_keep_the_order_of_the_calls() {
            launch(2);
            compare(root.xhrs.length, 3);  // both started
            answer(2, "Second.");
            compare(root.xhrs.length, 3);  // waits for the first
            compare(card("call_2").status, "done");
            compare(card("call_1").status, "running");
            answer(1, "First.");
            compare(root.xhrs.length, 4);
            compare(toolMessages(3).map(function(m) { return [m.tool_call_id, m.content]; }), [["call_1", "First."], ["call_2", "Second."]]);
            answer(3, "Both done.");
            // A later Stop must not overwrite finished cards.
            compare(direct.toolRounds._subCards.length, 0);
            sender.invalidateActiveRequest(false);
            compare(card("call_1").output, "First.");
        }

        function test_the_fourth_waits_its_turn() {
            launch(4);
            compare(root.xhrs.length, 4);
            compare(card("call_4").detail, "Job 4 · waiting");
            answer(2, "Two.");
            compare(root.xhrs.length, 5);
            compare(root.xhrs[4].sent.messages[1].content, "Do job 4");
            compare(card("call_4").detail, "Job 4");
        }

        function test_the_seventh_of_a_reply_is_refused() {
            launch(7);
            compare(card("call_7").status, "error");
            for (var i = 1; i <= 6; i++)
                answer(i, "A" + i);
            compare(root.xhrs.length, 8);  // main, six sub-agents, the next round
            var results = toolMessages(7);
            compare(results.length, 7);
            compare(results[5].content, "A6");
            verify(results[6].content.indexOf("at most 6") >= 0, results[6].content);
            // A later round of the same reply gets no more either.
            root.xhrs[7].play(200, callStream([sub(8)]));
            compare(root.xhrs.length, 9);
            verify(toolMessages(8).pop().content.indexOf("at most 6") >= 0);
        }

        function test_only_tools_that_run_without_asking() {
            launch(1);
            // read_file reads, files__read is always allowed; files__send asks, files__drop is turned off,
            // write_file changes files (asks every time, whatever the list says).
            compare(names(1), ["read_file", "files__read"]);
            var refused = ["files__send", "files__drop", "write_file", "ask_user", "run_subagent", "load_skill", "show_cards"];
            root.xhrs[1].play(200, callStream(refused.map(function(n, i) { return [n, {"task": "x", "question": "x"}, "s" + i]; })));
            compare(callsTo("/call").length, 0);
            compare(root.xhrs.length, 3);
            var results = toolMessages(2);
            compare(results.length, refused.length);
            results.forEach(function(m, i) {
                compare(m.content, "A sub-agent may not use the tool \"" + refused[i] + "\". Go on without it.");
            });
            compare(root.newest("permission_request").permissionId, undefined);
            compare(root.newest("question_request").questionId, undefined);
        }

        function test_permissions_are_checked_again_when_a_tool_is_called() {
            launch(1);
            chat.plasmoid.configuration.toolsAlwaysAllowed = "[]";
            root.xhrs[1].play(200, root.toolStream("files__read", {}, "s1"));
            compare(callsTo("/call").length, 0);
            verify(toolMessages(2)[0].content.indexOf("may not use") >= 0);
        }

        function test_uses_a_tool_and_goes_on() {
            launch(1);
            root.xhrs[1].play(200, root.toolStream("files__read", {"path": "a"}, "s1"));
            compare(callsTo("/call").length, 1);
            compare(root.xhrs.length, 3);
            compare(toolMessages(2)[0].content, "file contents");
            compare(card("call_1").detail, "Job 1 · step 2");
            answer(2, "The file says so.");
            compare(card("call_1").detail, "Job 1 · 2 steps");
            compare(toolMessages(3)[0].content, "The file says so.");
        }

        function test_anthropic_keeps_the_thinking_blocks() {
            var config = Object.assign({}, root.cfg, {"type": "anthropic"});
            function blocks(list) {
                var out = [];
                list.forEach(function(b, i) {
                    out.push(root.sse({"type": "content_block_start", "index": i, "content_block": b}));
                });
                out.push(root.sse({"type": "message_stop"}));
                return out;
            }
            start(config);
            root.xhrs[0].play(200, blocks([{"type": "tool_use", "id": "t1", "name": "run_subagent", "input": {}}]));
            // (No arguments arrived: an empty task is refused without a request.)
            compare(root.xhrs.length, 2);
            verify(JSON.stringify(root.xhrs[1].sent.messages).indexOf("The task was empty") >= 0);
            root.xhrs[1].play(200, [root.sse({"type": "content_block_start", "index": 0, "content_block": {"type": "tool_use", "id": "t2", "name": "run_subagent"}}),
                                    root.sse({"type": "content_block_delta", "index": 0, "delta": {"type": "input_json_delta", "partial_json": "{\"title\":\"J\",\"task\":\"Look\"}"}}),
                                    root.sse({"type": "message_stop"})]);
            compare(root.xhrs.length, 3);
            compare(root.xhrs[2].sent.system[0].text, direct.toolRounds.subAgents.systemPrompt);  // (marked for the prompt cache)
            compare(root.xhrs[2].sent.messages, [{"role": "user", "content": "Look"}]);
            root.xhrs[2].play(200, blocks([{"type": "thinking", "thinking": "hm", "signature": "sig"},
                                           {"type": "tool_use", "id": "t3", "name": "read_file", "input": {}}]));
            compare(root.xhrs.length, 4);
            var messages = root.xhrs[3].sent.messages;
            compare(messages[1].content[0].type, "thinking");
            compare(messages[1].content[0].signature, "sig");
            compare(messages[2].content[0].tool_use_id, "t3");
        }

        function test_provider_error() {
            launch(1);
            root.xhrs[1].play(500, ["{\"error\": {\"message\": \"boom\"}}"]);
            compare(card("call_1").status, "error");
            var result = toolMessages(2)[0].content;
            verify(result.indexOf("The sub-agent failed: ") === 0 && result.indexOf("boom") >= 0, result);
            compare(chat.errors.length, 0);
        }

        function test_empty_reply() {
            launch(1);
            answer(1, "  ");
            compare(card("call_1").status, "error");
            compare(toolMessages(2)[0].content, "The sub-agent failed: the model sent an empty reply.");
        }

        function test_long_and_cut_off_answers() {
            launch(1);
            var long = new Array(30001).join("x");
            root.xhrs[1].play(200, [root.sse({"choices": [{"delta": {"content": long}, "finish_reason": "length"}]}), "data: [DONE]\n\n"]);
            var result = toolMessages(2)[0].content;
            verify(result.indexOf("(shortened)") > 0);
            verify(result.indexOf("cut off at the token limit") > 0);
            verify(result.length < 20100, result.length);
        }

        function test_round_limit_data() {
            return [{"tag": "answers", "last": "From what I have.", "error": false}, {"tag": "stays silent", "last": "", "error": true}];
        }
        function test_round_limit(data) {
            launch(1);
            for (var round = 1; round < 12; round++) {
                verify(names(round).length > 0, "round " + round + " has tools");
                root.xhrs[round].play(200, root.toolStream("read_file", {"path": "a"}, "r" + round));
            }
            compare(root.xhrs.length, 13);
            var sent = root.xhrs[12].sent;
            compare(sent.tools, undefined);
            compare(sent.messages.length, 2);
            verify(sent.messages[1].content.indexOf("Do job 1") === 0);
            verify(sent.messages[1].content.indexOf("file contents") > 0);
            answer(12, data.last);
            compare(card("call_1").status, data.error ? "error" : "done");
            compare(card("call_1").detail, "Job 1 · 12 steps");
            compare(root.xhrs.length, 14);
        }

        function test_stop_ends_them_all() {
            launch(4);
            sender.stopStreaming();
            for (var i = 1; i <= 3; i++)
                verify(root.xhrs[i].aborted, "sub-agent " + i);
            for (var n = 1; n <= 4; n++) {
                compare(card("call_" + n).status, "error");
                compare(card("call_" + n).output, "Stopped.");
            }
            var before = JSON.stringify(chat.messages);
            answer(1, "Too late.");
            compare(root.xhrs.length, 4);  // the waiting one never starts
            compare(JSON.stringify(chat.messages), before);
            compare(chat.loading, false);
        }

        function test_a_reply_that_is_no_longer_current_is_dropped() {
            launch(4);
            sender.beginRequest("s1");  // without cancelPending: the next event notices
            answer(1, "Too late.");
            verify(card("call_1").status === "running");
            compare(root.xhrs.length, 4);
            compare(direct.toolRounds.subAgents._running.length, 2);
            sender.invalidateActiveRequest(false);
            compare(direct.toolRounds.subAgents._running.length, 0);
            compare(card("call_1").status, "error");
        }

        function test_a_permission_card_in_the_same_round() {
            start();
            root.xhrs[0].play(200, callStream([["files__send", {"to": "x"}, "call_w"], sub(1)]));
            compare(root.permissionMessage.status, "pending");
            compare(direct.toolRounds.hasPendingQuestion(), true);
            compare(root.xhrs.length, 2);
            answer(1, "Sub answer.");
            compare(card("call_1").status, "done");
            compare(card("call_1").detail, "Job 1 · 1 step");
            compare(root.xhrs.length, 2);
            chat.respondToPermission(root.permissionMessage.permissionId, true, false);
            compare(root.xhrs.length, 3);
            compare(toolMessages(2).map(function(m) { return [m.tool_call_id, m.content]; }), [["call_w", "file contents"], ["call_1", "Sub answer."]]);
        }

        function test_requests_go_in_the_spending_log() {
            launch(1);
            root.xhrs[1].play(200, [root.sse({"choices": [{"delta": {"content": "Ok."}}]}),
                                    root.sse({"choices": [], "usage": {"prompt_tokens": 10, "completion_tokens": 5}}), "data: [DONE]\n\n"]);
            compare(root.spent.length, 1);
            compare(root.spent[0].sessionId, "s1");
            compare(root.spent[0].usage, {"provider": "", "model": "test-model", "mode": "direct", "input": 10, "output": 5});
            compare(chat.currentStreamUsage.input, undefined);
        }

        function test_the_finished_card() {
            launch(2);
            root.xhrs[1].play(200, root.toolStream("read_file", {"path": "a"}, "s1"));
            answer(3, "A.");
            answer(2, "B.");
            answer(4, "Both compared.");
            shot.visible = true;
            slot.item.expanded = true;
            wait(100);
            screenshot(shot, "sub-agents-card");
            shot.visible = false;
        }
    }
}
