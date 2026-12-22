// Tests for backends/AcpEvents.js and backends/BridgeBackend.js (ACP mode), run by tests/test_js.py.
"use strict";
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");
const path = require("path");

function load(file, names) {
    const src = fs.readFileSync(path.join(__dirname, "../../org.kde.plasma.kdeaichat/contents/ui/backends", file), "utf8")
        .replace(/^\s*\.pragma\s+library\s*$/m, "");
    const ctx = {encodeURIComponent};
    vm.runInNewContext(src + "\nthis.exports = {" + names.join(",") + "};", ctx);
    return ctx.exports;
}
const EV = load("AcpEvents.js", ["createEventMapper", "permissionEvent", "optionFor", "historyMessages", "contentText"]);
const BE = load("BridgeBackend.js", ["send", "answer", "sessionsCall"]);
const DB = load("DirectBackend.js", ["createSseParser"]);
const plain = x => JSON.parse(JSON.stringify(x));
const upd = (u, replay) => ({type: "update", update: u, replay: !!replay});
const chunk = (kind, text) => upd({sessionUpdate: kind, content: {type: "text", text}});

function run(events, name) {
    const out = [];
    const m = EV.createEventMapper(e => out.push(plain(e)), name);
    for (const e of events) m.handle(e);
    return out;
}

const tests = {
    text_thoughts_and_tools() {
        const out = run([
            {type: "session", sessionId: "s1"},
            chunk("user_message_chunk", "my own words"),
            chunk("agent_thought_chunk", "hmm"),
            chunk("agent_message_chunk", "Hel"), chunk("agent_message_chunk", "lo"),
            upd({sessionUpdate: "tool_call", toolCallId: "t1", title: "Edit a.txt", kind: "edit", status: "pending", rawInput: {path: "a.txt"}}),
            upd({sessionUpdate: "tool_call_update", toolCallId: "t1", status: "completed",
                 content: [{type: "diff", path: "/w/a.txt", oldText: "a", newText: "b"}, {type: "content", content: {type: "text", text: "ok"}}]}),
            chunk("agent_message_chunk", "Done."),
            {type: "prompt_done", stopReason: "end_turn", usage: {inputTokens: 10, outputTokens: 5, cachedReadTokens: 2}},
        ]);
        assert.deepStrictEqual(out, [
            {type: "acp_session", sessionId: "s1"},
            {type: "reasoning_delta", delta: "hmm"},
            {type: "text_delta", delta: "Hel"}, {type: "text_delta", delta: "lo"},
            {type: "tool_start", callId: "t1", name: "Edit a.txt", input: {path: "a.txt"}},
            {type: "tool_end", callId: "t1", title: "", output: "Changed /w/a.txt\nok", isError: false},
            {type: "file_changed", path: "/w/a.txt"},
            {type: "text_delta", delta: "\n\n"}, {type: "text_delta", delta: "Done."},
            {type: "usage", input: 10, output: 5, cacheRead: 2},
            {type: "done", reason: "complete"},
        ]);
    },
    replayed_updates_are_not_shown() {
        assert.deepStrictEqual(run([upd({sessionUpdate: "agent_message_chunk", content: {type: "text", text: "old"}}, true)]), []);
    },
    stop_reasons_and_failures() {
        assert.deepStrictEqual(run([{type: "prompt_done", stopReason: "cancelled"}]), [{type: "done", reason: "aborted"}]);
        const refused = run([{type: "prompt_done", stopReason: "refusal"}], "Gemini");
        assert.deepStrictEqual(refused.map(e => e.type), ["error", "done"]);
        assert.ok(refused[0].message.startsWith("Gemini refused"));
        assert.deepStrictEqual(run([{type: "prompt_done", stopReason: "max_tokens"}]).map(e => e.type), ["notice", "done"]);
        const err = run([{type: "prompt_error", message: "Authentication required"}], "OpenCode");
        assert.strictEqual(err[0].message, "OpenCode: Authentication required");
        const died = run([upd({sessionUpdate: "tool_call", toolCallId: "x", title: "Run", status: "in_progress"}),
                          {type: "bridge_exit", code: 2, stderr: "a\nboom"}]);
        assert.deepStrictEqual(died.map(e => e.type), ["tool_start", "error", "tool_end", "done"]);
        assert.ok(died[1].message.includes("exit code 2") && died[1].message.includes("boom"));
        assert.strictEqual(died[2].isError, true);
        const lost = run([{type: "session_lost", sessionId: "old"}]);
        assert.strictEqual(lost[0].type, "notice");
    },
    plan_and_context() {
        const out = run([upd({sessionUpdate: "plan", entries: [{content: "Read", status: "completed"}, {content: "Write", status: "pending"}]}),
                         upd({sessionUpdate: "usage_update", used: 1200, size: 200000}),
                         upd({sessionUpdate: "available_commands_update", availableCommands: []})]);
        assert.deepStrictEqual(out, [{type: "notice", message: "Plan:\n✓ Read\n· Write", level: "info"}, {type: "context", used: 1200, limit: 200000}]);
    },
    permissions_map_to_the_agents_options() {
        const options = [{optionId: "a", name: "Allow", kind: "allow_once"}, {optionId: "aa", name: "Always", kind: "allow_always"},
                         {optionId: "r", name: "Reject", kind: "reject_once"}];
        const ev = plain(EV.permissionEvent({requestId: "p1", toolCall: {title: "Run make", rawInput: {command: "make"}}, options}));
        assert.deepStrictEqual(ev, {type: "permission_request", id: "p1", permission: "Run make", patterns: ["make"],
                                    metadata: {options}, askEveryTime: false});
        assert.strictEqual(EV.optionFor(options, true, false), "a");
        assert.strictEqual(EV.optionFor(options, true, true), "aa");
        assert.strictEqual(EV.optionFor(options, false, false), "r");
        assert.strictEqual(EV.optionFor([options[0]], false, false), "");
        assert.strictEqual(EV.permissionEvent({requestId: "p", options: [options[0]]}).askEveryTime, true);
    },
    history_from_a_replay() {
        assert.deepStrictEqual(plain(EV.historyMessages([
            {sessionUpdate: "user_message_chunk", content: {type: "text", text: "Hi "}},
            {sessionUpdate: "user_message_chunk", content: {type: "text", text: "there"}},
            {sessionUpdate: "agent_thought_chunk", content: {type: "text", text: "secret"}},
            {sessionUpdate: "tool_call", toolCallId: "t"},
            {sessionUpdate: "agent_message_chunk", content: {type: "text", text: "Hello"}},
            {sessionUpdate: "user_message_chunk", content: {type: "image", data: "x"}},
        ])), [{role: "user", content: "Hi there"}, {role: "assistant", content: "Hello"}]);
    },
    send_prompts_after_connecting_and_answers_permissions() {
        const requests = [];
        let stream = null;
        function xhrFactory() {
            return {readyState: 0, status: 0, responseText: "", headers: {},
                open(m, u) { this.method = m; this.url = u; }, setRequestHeader(k, v) { this.headers[k] = v; },
                abort() { this.aborted = true; },
                send(body) {
                    this.body = body ? JSON.parse(body) : null;
                    if (this.method === "GET") { stream = this; return; }
                    requests.push(this);
                    this.readyState = 4; this.status = 202; this.responseText = '{"ok":true}';
                    this.onreadystatechange();
                }};
        }
        const events = [];
        const opts = {baseUrl: "http://b", token: "tok", chatId: "c 1", agentName: "Goose", createMapper: EV.createEventMapper,
                      body: {command: "goose acp", message: "hi"}, xhrFactory, parserFactory: DB.createSseParser, onEvent: e => events.push(plain(e))};
        const handle = BE.send(opts);
        assert.strictEqual(stream.url, "http://b/chats/c%201/events");
        assert.strictEqual(requests.length, 0);
        stream.readyState = 3; stream.status = 200;
        stream.responseText = 'data: {"type":"bridge_connected"}\n\n';
        stream.onreadystatechange();
        assert.strictEqual(requests[0].url, "http://b/chats/c%201/prompt");
        assert.deepStrictEqual(requests[0].body, {command: "goose acp", message: "hi"});
        stream.responseText += 'data: {"type":"update","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"Yo"}}}\n\n';
        stream.onreadystatechange();
        assert.deepStrictEqual(events[1], {type: "text_delta", delta: "Yo"});
        let answered = null;
        BE.answer(opts, "c 1", "permission", {requestId: "p1", optionId: "a"}, ok => { answered = ok; });
        assert.strictEqual(requests[1].url, "http://b/chats/c%201/permission");
        assert.deepStrictEqual(requests[1].body, {requestId: "p1", optionId: "a"});
        assert.strictEqual(answered, true);
        BE.answer(opts, "c 1", "permission", {requestId: "p2", optionId: null}, () => {});
        assert.deepStrictEqual(requests[2].body, {requestId: "p2", optionId: null});
        handle.abort();
        assert.strictEqual(requests[3].url, "http://b/chats/c%201/abort");
        assert.deepStrictEqual(events[events.length - 1], {type: "done", reason: "aborted"});
    },
    a_refused_prompt_says_why() {
        let stream = null;
        const xhrFactory = () => ({open(m, u) { this.method = m; }, setRequestHeader() {}, abort() {},
            send() {
                if (this.method === "GET") { stream = this; return; }
                this.readyState = 4; this.status = 400; this.responseText = '{"error":"The program “goose” isn\'t installed (or not on PATH)."}';
                this.onreadystatechange();
            }});
        const events = [];
        BE.send({baseUrl: "http://b", token: "t", chatId: "c", agentName: "Goose", createMapper: EV.createEventMapper, body: {}, xhrFactory,
                 parserFactory: DB.createSseParser, onEvent: e => events.push(plain(e))});
        stream.readyState = 3; stream.responseText = 'data: {"type":"bridge_connected"}\n\n';
        stream.onreadystatechange();
        assert.strictEqual(events[1].message, "Goose: The program “goose” isn't installed (or not on PATH).");
        assert.deepStrictEqual(events[2], {type: "done", reason: "error"});
    },
    sessions_call_reports_errors() {
        const xhrFactory = () => ({open() {}, setRequestHeader() {}, send() { this.readyState = 4; this.status = 400; this.responseText = '{"error":"nope"}'; this.onreadystatechange(); }});
        let got = null;
        BE.sessionsCall({baseUrl: "http://b", token: "t", xhrFactory}, "/sessions", {}, (ok, r) => { got = [ok, r]; });
        assert.deepStrictEqual(got, [false, "nope"]);
    },
};

let failed = 0;
for (const [name, fn] of Object.entries(tests)) {
    try { fn(); console.log("ok", name); } catch (e) { failed++; console.log("FAIL", name, e.stack); }
}
process.exit(failed ? 1 : 0);
