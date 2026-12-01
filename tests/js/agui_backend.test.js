// Tests for backends/AgUiBackend.js, run by tests/test_agui_backend.py. The fixtures are written
// from the AG-UI spec (docs.ag-ui.com), see docs/plan/10-ag-ui.md.
"use strict";
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");
const path = require("path");

function load(file, names) {
    const src = fs.readFileSync(path.join(__dirname, "../../org.kde.plasma.kdeaichat/contents/ui/backends", file), "utf8")
        .replace(/^\s*\.pragma\s+library\s*$/m, "");
    const ctx = {};
    vm.runInNewContext(src + "\nthis.exports = {" + names.join(",") + "};", ctx);
    return ctx.exports;
}
const AG = load("AgUiBackend.js", ["buildMessages", "buildContext", "buildInput", "send", "check", "failureText"]);
AG.createEventMapper = load("AgUiEvents.js", ["createEventMapper"]).createEventMapper;
const DB = load("DirectBackend.js", ["createSseParser"]);
const plain = x => JSON.parse(JSON.stringify(x));
const fixture = name => fs.readFileSync(path.join(__dirname, "../fixtures", name), "utf8")
    .split("\n").filter(Boolean).map(line => JSON.parse(line));
const sse = events => events.map(e => "data: " + JSON.stringify(e) + "\n\n").join("");

function run(events, name) {
    const out = [];
    const m = AG.createEventMapper(e => out.push(plain(e)), {name});
    for (const e of events) m.handle(e);
    return out;
}
const collect = (out, type) => out.filter(e => e.type === type).map(e => e.delta).join("");
const types = out => out.map(e => e.type).filter(t => t !== "text_delta" && t !== "reasoning_delta");

// A fake XMLHttpRequest factory: every request is kept in `requests`; the test answers it.
function rig() {
    const requests = [];
    const timers = [];
    const xhrFactory = () => {
        const x = {readyState: 0, status: 0, responseText: "", headers: {}, resp: {},
            open(m, u) { this.method = m; this.url = u; }, setRequestHeader(k, v) { this.headers[k] = v; },
            getResponseHeader(k) { return this.resp[k] === undefined ? null : this.resp[k]; },
            abort() { this.aborted = true; },
            send(body) { this.body = JSON.parse(body); requests.push(this); },
            // headers arrive (readyState 2), then body chunks (3), then the end (4)
            answer(status, contentType) { this.status = status; this.resp["Content-Type"] = contentType; this.readyState = 2; this.onreadystatechange(); },
            chunk(events) { this.responseText += typeof events === "string" ? events : sse(events); this.readyState = 3; this.onreadystatechange(); },
            end() { this.readyState = 4; this.onreadystatechange(); }};
        return x;
    };
    const clock = {start(ms, fn) { const t = {ms, fn, live: true}; timers.push(t); return t; }, clear(t) { if (t) t.live = false; }};
    return {requests, timers, xhrFactory, clock};
}
function start(extra) {
    const r = rig();
    const events = [];
    let n = 0;
    const handle = AG.send(Object.assign({url: "http://127.0.0.1:8000/agent", name: "Weather agent", threadId: "chat-1",
        messages: AG.buildMessages([{id: "u1", role: "user", content: "hi"}]), context: AG.buildContext("Be brief."),
        xhrFactory: r.xhrFactory, parserFactory: DB.createSseParser, mapperFactory: AG.createEventMapper, timers: r.clock, makeId: () => "run-" + (++n),
        onEvent: e => events.push(plain(e))}, extra || {}));
    return {r, events, handle};
}

const tests = {
    text_tool_and_reasoning() {
        const out = run(fixture("agui-text-tool.jsonl"));
        assert.strictEqual(collect(out, "text_delta"), "Let me check.\n\nIt is sunny in Paris.");
        assert.strictEqual(collect(out, "reasoning_delta"), "The user wants the weather.");
        assert.deepStrictEqual(types(out), ["tool_start", "tool_start", "tool_end", "done"]);
        const starts = out.filter(e => e.type === "tool_start");
        assert.deepStrictEqual(starts[0], {type: "tool_start", callId: "c1", name: "get_weather", input: {}});
        assert.deepStrictEqual(starts[1], {type: "tool_start", callId: "c1", name: "get_weather", input: {city: "Paris"}});
        assert.deepStrictEqual(out.find(e => e.type === "tool_end"), {type: "tool_end", callId: "c1", title: "", output: "18 C, sunny", isError: false});
        assert.deepStrictEqual(out[out.length - 1], {type: "done", reason: "complete"});
    },

    unfinished_tool_is_closed_at_run_end_and_unparseable_args_kept() {
        const out = run([
            {type: "TOOL_CALL_START", toolCallId: "a", toolCallName: "x"}, {type: "TOOL_CALL_ARGS", toolCallId: "a", delta: "{oops"},
            {type: "TOOL_CALL_END", toolCallId: "a"}, {type: "RUN_FINISHED"},
        ]);
        assert.deepStrictEqual(out[1].input, {arguments: "{oops"});
        assert.deepStrictEqual(out[2], {type: "tool_end", callId: "a", title: "", output: "", isError: false});
        assert.deepStrictEqual(out[3], {type: "done", reason: "complete"});
    },

    tool_result_errors_and_long_output() {
        const out = run([
            {type: "TOOL_CALL_RESULT", toolCallId: "a", content: '{"error":"boom"}'},
            {type: "TOOL_CALL_RESULT", toolCallId: "b", content: "x".repeat(30000)},
            {type: "TOOL_CALL_RESULT", toolCallId: "c", content: [{type: "text", text: "p"}]},
        ]);
        assert.strictEqual(out[0].isError, true);
        assert.strictEqual(out[1].output.length, 20000);
        assert.strictEqual(out[2].output, '[{"type":"text","text":"p"}]');
    },

    chunks_without_ids_and_other_roles() {
        const out = run([
            {type: "TEXT_MESSAGE_START", messageId: "u", role: "user"}, {type: "TEXT_MESSAGE_CONTENT", messageId: "u", delta: "echo"},
            {type: "TEXT_MESSAGE_CHUNK", messageId: "m", delta: "a"}, {type: "TEXT_MESSAGE_CHUNK", delta: "b"},
            {type: "TOOL_CALL_CHUNK", toolCallId: "t", toolCallName: "n", delta: '{"q":'}, {type: "TOOL_CALL_CHUNK", delta: '1}'},
            {type: "THINKING_TEXT_MESSAGE_CONTENT", delta: "hm"}, {type: "RUN_FINISHED"},
        ]);
        assert.strictEqual(collect(out, "text_delta"), "ab");
        assert.strictEqual(collect(out, "reasoning_delta"), "hm");
        assert.deepStrictEqual(out.filter(e => e.type === "tool_start")[1].input, {q: 1});
    },

    messages_snapshot_is_only_a_fallback() {
        const snap = {type: "MESSAGES_SNAPSHOT", messages: [{role: "user", content: "q"}, {role: "assistant", content: "from snapshot"}]};
        assert.strictEqual(collect(run([snap, {type: "RUN_FINISHED"}]), "text_delta"), "from snapshot");
        assert.strictEqual(collect(run([snap, {type: "TEXT_MESSAGE_CHUNK", messageId: "m", delta: "live"}, {type: "RUN_FINISHED"}]), "text_delta"), "live");
    },

    run_error_names_the_agent() {
        const out = run(fixture("agui-error.jsonl"), "Weather agent");
        assert.deepStrictEqual(out, [{type: "error", message: "Weather agent: model overloaded", status: 0}, {type: "done", reason: "error"}]);
        assert.strictEqual(run(fixture("agui-error.jsonl"))[0].message, "AG-UI agent: model overloaded");
    },

    standard_interrupt_makes_a_permission_card_and_keeps_the_reply_open() {
        const out = run(fixture("agui-interrupt.jsonl"));
        assert.ok(!out.some(e => e.type === "done"));
        assert.deepStrictEqual(out.find(e => e.type === "permission_request"),
            {type: "permission_request", id: "i1", permission: "delete_file", patterns: ["Delete /tmp/a.txt?", '{"path":"/tmp/a.txt"}'], metadata: {}});
    },

    interrupt_reasons_become_cards() {
        const out = run([{type: "RUN_FINISHED", outcome: {type: "interrupt", interrupts: [
            {id: "a", reason: "confirmation", message: "Ok?"},
            {id: "b", reason: "input_required", message: "Pick one", responseSchema: {type: "string", "enum": ["x", "y"]}},
            {id: "c", reason: "input_required", message: "Your name?"},
            {id: "d", reason: "custom_thing"},
        ]}}]);
        assert.strictEqual(out[0].permission, "Allow?");
        assert.deepStrictEqual(out[1].questions[0].options.map(o => o.label), ["x", "y"]);
        assert.strictEqual(out[1].questions[0].custom, false);
        assert.strictEqual(out[2].questions[0].custom, true);
        assert.strictEqual(out[3].questions[0].question, "custom_thing");
        assert.ok(!out.some(e => e.type === "done"));
    },

    langgraph_on_interrupt_values() {
        const out = run(fixture("agui-langgraph-interrupt.jsonl"));
        assert.strictEqual(out[0].type, "question_request");
        assert.strictEqual(out[0].questions[0].question, "Which city do you mean?");
        assert.ok(!out.some(e => e.type === "done"));
        const obj = run([{type: "CUSTOM", name: "on_interrupt", value: {message: "Pick", options: [{label: "A"}, "B"]}}, {type: "RUN_FINISHED"}]);
        assert.deepStrictEqual(obj[0].questions[0].options.map(o => o.label), ["A", "B"]);
        const other = run([{type: "CUSTOM", name: "on_interrupt", value: {action: "send"}}, {type: "RUN_FINISHED"}]);
        assert.deepStrictEqual(other[0], {type: "permission_request", id: other[0].id, permission: "Allow?", patterns: ['{"action":"send"}'], metadata: {}});
        assert.strictEqual(run([{type: "CUSTOM", name: "other", value: 1}]).length, 0);
    },

    request_body_and_headers() {
        const {r, events} = start({key: "sekret"});
        const req = r.requests[0];
        assert.strictEqual(req.method, "POST");
        assert.strictEqual(req.url, "http://127.0.0.1:8000/agent");
        assert.strictEqual(req.headers.Accept, "text/event-stream");
        assert.strictEqual(req.headers["Content-Type"], "application/json");
        assert.strictEqual(req.headers.Authorization, "Bearer sekret");
        assert.deepStrictEqual(req.body, {threadId: "chat-1", runId: "run-1", messages: [{id: "u1", role: "user", content: "hi"}], tools: [],
            context: [{description: "Instructions from the user", value: "Be brief."}], forwardedProps: {}});
        assert.deepStrictEqual(events, [{type: "start"}]);
        assert.strictEqual(start().r.requests[0].headers.Authorization, undefined, "no key, no header");
    },

    history_images_and_filtering() {
        const messages = AG.buildMessages([
            {id: "1", role: "user", content: [{type: "text", text: "look"}, {type: "image_url", image_url: {url: "data:image/png;base64,QUJD"}}]},
            {id: "2", role: "assistant", content: "ok"}, {id: "3", role: "permission_request", content: "x"},
            {id: "4", role: "assistant", content: ""}, {id: "5", role: "error", content: "e"},
        ]);
        assert.deepStrictEqual(plain(messages), [
            {id: "1", role: "user", content: [{type: "text", text: "look"}, {type: "image", source: {type: "data", value: "QUJD", mimeType: "image/png"}}]},
            {id: "2", role: "assistant", content: "ok"}]);
        assert.deepStrictEqual(plain(AG.buildContext("  ")), []);
    },

    streams_a_whole_run() {
        const {r, events} = start();
        const x = r.requests[0];
        x.answer(200, "text/event-stream; charset=utf-8");
        const lines = fixture("agui-text-tool.jsonl");
        x.chunk(sse(lines.slice(0, 9)) + 'data: {"type":"TEXT_MESS');   // a record cut in the middle
        x.chunk('AGE_CONTENT","messageId":"m1","delta":" more"}\n\n' + sse(lines.slice(9)));
        x.end();
        assert.strictEqual(collect(events, "text_delta"), "Let me check. more\n\nIt is sunny in Paris.");
        assert.deepStrictEqual(events[events.length - 1], {type: "done", reason: "complete"});
        assert.ok(r.timers.every(t => !t.live), "the watchdog is cleared");
    },

    stream_cut_without_finish() {
        const {r, events} = start();
        r.requests[0].answer(200, "text/event-stream");
        r.requests[0].chunk([{type: "RUN_STARTED"}]);
        r.requests[0].end();
        assert.deepStrictEqual(events.slice(1), [{type: "error", message: "Weather agent closed the connection before finishing.", status: 0}, {type: "done", reason: "error"}]);
    },

    http_failures() {
        const cases = [[401, "text/plain", "The agent refused the key (HTTP 401). Check the key in Settings → Connection."],
                       [403, "text/plain", "The agent refused the key (HTTP 403). Check the key in Settings → Connection."],
                       [404, "text/html", "Nothing answers at this address."],
                       [200, "text/html", "This address doesn't speak AG-UI."],
                       [500, "text/plain", "The agent answered with an error (HTTP 500)."],
                       [0, "", "Can't reach the agent at 127.0.0.1:8000."]];
        for (const [status, type, message] of cases) {
            const {r, events} = start();
            r.requests[0].answer(status, type);
            assert.deepStrictEqual(events.slice(1), [{type: "error", message, status}, {type: "done", reason: "error"}], String(status));
        }
        const {r, events} = start();
        r.requests[0].onerror();
        assert.strictEqual(events[1].message, "Can't reach the agent at 127.0.0.1:8000.");
    },

    stall_watchdog() {
        const {r, events} = start();
        r.requests[0].answer(200, "text/event-stream");
        assert.strictEqual(r.timers.length, 1);
        assert.strictEqual(r.timers[0].ms, 60000);
        r.requests[0].chunk([{type: "RUN_STARTED"}]);
        r.timers[0].live = false; r.timers[0].fn();            // events came meanwhile: just starts again
        assert.strictEqual(r.timers.length, 2);
        assert.ok(!events.some(e => e.type === "error"));
        r.timers[1].live = false; r.timers[1].fn();            // silence for a whole period
        assert.deepStrictEqual(events.slice(-2), [{type: "error", message: "The agent stopped responding.", status: 0}, {type: "done", reason: "error"}]);
        assert.ok(r.requests[0].aborted);
    },

    no_watchdog_while_waiting_for_the_user() {
        const {r} = start();
        r.requests[0].answer(200, "text/event-stream");
        r.requests[0].chunk(fixture("agui-interrupt.jsonl"));
        r.requests[0].end();
        assert.ok(r.timers.every(t => !t.live));
    },

    abort() {
        const {r, events, handle} = start();
        r.requests[0].answer(200, "text/event-stream");
        handle.abort();
        assert.ok(r.requests[0].aborted);
        assert.deepStrictEqual(events[events.length - 1], {type: "done", reason: "aborted"});
        assert.strictEqual(handle.answer("i1", {approved: true}), "unknown");
    },

    standard_resume_goes_into_the_same_reply() {
        const {r, events, handle} = start();
        let x = r.requests[0];
        x.answer(200, "text/event-stream");
        x.chunk(fixture("agui-interrupt.jsonl"));
        x.end();
        assert.ok(!events.some(e => e.type === "done"));
        assert.strictEqual(handle.answer("nope", {approved: true}), "unknown");
        assert.strictEqual(handle.answer("i1", {approved: false}), "ok");
        assert.strictEqual(r.requests.length, 2);
        const body = r.requests[1].body;
        assert.strictEqual(body.threadId, "chat-1");
        assert.strictEqual(body.runId, "run-2");
        assert.deepStrictEqual(body.messages, r.requests[0].body.messages);
        assert.deepStrictEqual(body.resume, [{interruptId: "i1", status: "resolved", payload: {approved: false}}]);
        x = r.requests[1];
        x.answer(200, "text/event-stream");
        x.chunk(fixture("agui-interrupt-resume.jsonl"));
        x.end();
        assert.strictEqual(collect(events, "text_delta"), "I will delete the file.\n\nOkay, I left it alone.");
        assert.strictEqual(events.find(e => e.type === "tool_end").isError, true);
        assert.deepStrictEqual(events[events.length - 1], {type: "done", reason: "complete"});
    },

    resume_waits_for_every_interrupt_and_shapes_answers() {
        const {r, handle} = start();
        r.requests[0].answer(200, "text/event-stream");
        r.requests[0].chunk([{type: "RUN_FINISHED", outcome: {type: "interrupt", interrupts: [
            {id: "q1", reason: "input_required", message: "Name?"},
            {id: "q2", reason: "input_required", message: "Pick", responseSchema: {type: "string", "enum": ["x"]}},
            {id: "q3", reason: "input_required", message: "Skip me"}]}}]);
        assert.strictEqual(handle.answer("q1", {answer: "Ada"}), "ok");
        assert.strictEqual(r.requests.length, 1, "one answer is not enough");
        handle.answer("q2", {answer: "x"});
        handle.answer("q3", {cancelled: true});
        assert.deepStrictEqual(r.requests[1].body.resume, [
            {interruptId: "q1", status: "resolved", payload: {answer: "Ada"}},
            {interruptId: "q2", status: "resolved", payload: "x"},
            {interruptId: "q3", status: "cancelled"}]);
    },

    langgraph_resume_uses_forwarded_props() {
        const {r, handle} = start();
        r.requests[0].answer(200, "text/event-stream");
        r.requests[0].chunk(fixture("agui-langgraph-interrupt.jsonl"));
        r.requests[0].end();
        assert.strictEqual(handle.answer(r.requests[0] && "langgraph-1", {answer: "Paris"}), "ok");
        assert.deepStrictEqual(r.requests[1].body.forwardedProps, {command: {resume: "Paris"}});
        assert.strictEqual(r.requests[1].body.resume, undefined);
    },

    expired_interrupt_ends_the_reply() {
        const {r, events, handle} = start({now: () => Date.parse("2026-12-01T12:00:00Z")});
        r.requests[0].answer(200, "text/event-stream");
        r.requests[0].chunk([{type: "RUN_FINISHED", outcome: {type: "interrupt", interrupts: [{id: "i", reason: "confirmation", expiresAt: "2026-12-01T11:00:00Z"}]}}]);
        assert.strictEqual(handle.answer("i", {approved: true}), "expired");
        assert.deepStrictEqual(events[events.length - 1], {type: "done", reason: "aborted"});
        assert.strictEqual(r.requests.length, 1);
    },

    check_setup() {
        const results = [];
        const r = rig();
        const opts = () => ({url: "https://a.example/agent", key: "k", xhrFactory: r.xhrFactory, parserFactory: DB.createSseParser, mapperFactory: AG.createEventMapper, timers: r.clock});
        AG.check(opts(), x => results.push(plain(x)));
        let x = r.requests[0];
        assert.strictEqual(x.body.messages[0].content, "Reply with OK.");
        x.answer(200, "text/event-stream");
        x.chunk([{type: "RUN_STARTED"}, {type: "TEXT_MESSAGE_CHUNK", messageId: "m", delta: "OK"}, {type: "RUN_FINISHED"}]);
        assert.deepStrictEqual(results, [{ok: true, kind: "works", asked: false, answer: "OK", message: "The agent answered: OK"}]);
        assert.ok(x.aborted);
        AG.check(opts(), x => results.push(plain(x)));
        r.requests[1].answer(401, "text/plain");
        assert.strictEqual(results[1].kind, "key");
        AG.check(opts(), x => results.push(plain(x)));
        r.requests[2].answer(200, "text/event-stream");
        const live = r.timers.filter(t => t.live);
        live[live.length - 1].fn();
        assert.strictEqual(results[2].kind, "timeout");
        AG.check(opts(), x => results.push(plain(x)));
        r.requests[3].answer(200, "text/event-stream");
        r.requests[3].chunk([{type: "RUN_ERROR", message: "bad"}]);
        assert.deepStrictEqual(results[3], {ok: false, kind: "error", message: "AG-UI agent: bad"});
    },
};

let failed = 0;
for (const [name, fn] of Object.entries(tests)) {
    try { fn(); console.log("ok   " + name); } catch (e) { failed++; console.log("FAIL " + name + "\n" + e.stack); }
}
process.exit(failed ? 1 : 0);
