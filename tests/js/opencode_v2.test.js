// Tests for OpenCode 2.x support (backends/OpenCodeProbe.js, OpenCodeV2.js, OpenCodeV2Events.js and
// OpenCodeBackend.send with the 2.x routes), run by tests/test_js.py.
"use strict";
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");
const path = require("path");

function load(file, names) {
    const src = fs.readFileSync(path.join(__dirname, "../../org.kde.plasma.kdeaichat/contents/ui/backends", file), "utf8")
        .replace(/^\s*\.pragma\s+library\s*$/m, "");
    const ctx = {encodeURIComponent, unescape};
    vm.runInNewContext(src + "\nthis.exports = {" + names.join(",") + "};", ctx);
    return ctx.exports;
}
const Probe = load("OpenCodeProbe.js", ["probe", "authHeader"]);
const V2 = load("OpenCodeV2.js", ["api", "toHistory", "catalogAsV1"]);
const V2E = load("OpenCodeV2Events.js", ["createEventMapper", "permissionSession", "formAnswer", "formSession"]);
const OC = load("OpenCodeBackend.js", ["send", "replyPermission", "V1"]);
const createInner = load("OpenCodeEvents.js", ["createEventMapper"]).createEventMapper;
const DB = load("DirectBackend.js", ["createSseParser"]);
const plain = x => JSON.parse(JSON.stringify(x));
const SID = "ses_2";

// A fake server: routes maps "path" -> [status, body] (a string body is sent as is, an object as JSON).
function fakeXhr(routes, seen) {
    return () => ({
        readyState: 0, status: 0, responseText: "", headers: {},
        open(m, u) { this.method = m; this.url = u; },
        setRequestHeader(k, v) { this.headers[k] = v; },
        send() {
            const p = this.url.replace(/^https?:\/\/[^/]+/, "").split("?")[0];
            seen.push({method: this.method, path: p, auth: this.headers.Authorization || ""});
            const r = routes[p];
            this.readyState = 4;
            if (!r) { this.status = 0; } else { this.status = r[0]; this.responseText = typeof r[1] === "string" ? r[1] : JSON.stringify(r[1]); }
            this.onreadystatechange();
        }
    });
}
function probe(routes, auth) {
    let result = null; const seen = [];
    Probe.probe({xhrFactory: fakeXhr(routes, seen), baseUrl: "http://h:1/", auth: auth || ""}, r => { result = plain(r); });
    return {result, seen};
}
const HTML = "<!doctype html><html></html>";

const tests = {
    auth_header_is_basic_with_user_opencode() {
        assert.strictEqual(Probe.authHeader(""), "");
        assert.strictEqual(Probe.authHeader("secret"), "Basic " + Buffer.from("opencode:secret").toString("base64"));
        assert.strictEqual(Probe.authHeader("pässword"), "Basic " + Buffer.from("opencode:pässword").toString("base64"));
    },

    probe_finds_v1() {
        const {result} = probe({"/global/health": [200, {healthy: true, version: "1.18.2"}]});
        assert.deepStrictEqual(result, {kind: "v1", version: "1.18.2", status: 200});
    },

    probe_finds_v2_behind_html_health() {
        const {result} = probe({"/global/health": [200, HTML], "/api/info": [200, {version: "2.0.1", pid: 1, urls: [], paths: {tmp: "/t"}}]});
        assert.deepStrictEqual(result, {kind: "v2", version: "2.0.1", status: 200});
    },

    html_health_alone_is_not_healthy() {
        const {result} = probe({"/global/health": [200, HTML], "/api/info": [200, HTML]});
        assert.strictEqual(result.kind, "not-api");
        // Plain text or an empty 200 is no OpenCode either.
        assert.strictEqual(probe({"/global/health": [200, "ok"]}).result.kind, "not-api");
    },

    probe_v2_with_password() {
        const routes = {"/global/health": [401, {error: "unauthorized"}], "/api/info": [401, {error: "unauthorized"}]};
        assert.strictEqual(probe(routes).result.kind, "v2-auth");
        const denied = probe(routes, Probe.authHeader("wrong"));
        assert.strictEqual(denied.result.kind, "v2-denied");
        assert.ok(denied.seen.every(s => s.auth === Probe.authHeader("wrong")));
    },

    probe_nothing_listening_or_other_status() {
        assert.strictEqual(probe({}).result.kind, "down");
        assert.deepStrictEqual(plain(probe({"/global/health": [500, {}], "/api/info": [500, {}]}).result), {kind: "http", version: "", status: 500});
    },

    v2_routes_directory_and_prompt_body() {
        const api = V2.api;
        assert.strictEqual(api.url("http://h:1/v1", "/session/x/prompt", "/w d"), "http://h:1/api/session/x/prompt?location[directory]=%2Fw%20d");
        const body = {parts: [{type: "text", text: "hi"}, {type: "file", mime: "image/png", url: "data:image/png;base64,AA"}],
                      agent: "build", model: {providerID: "anthropic", modelID: "sonnet"}, variant: "high", system: "Be brief."};
        const create = api.createSession({title: "T", directory: "/w", body});
        assert.deepStrictEqual(plain(create), {path: "/session", withDirectory: false, body: {title: "T", agent: "build",
            model: {id: "sonnet", providerID: "anthropic", variant: "high"}, location: {directory: "/w"}}});
        const prompt = api.prompt({sessionId: "ses_2", body});
        assert.strictEqual(prompt.path, "/session/ses_2/prompt");
        assert.strictEqual(prompt.body.resume, true);
        assert.ok(prompt.body.text.startsWith("[Instructions from KDE AI Chat]\nBe brief.\n[End of instructions]\n\nhi"), prompt.body.text);
        assert.ok(!("agent" in prompt.body) && !("model" in prompt.body) && !("system" in prompt.body));
        assert.deepStrictEqual(plain(prompt.body.files), [{uri: "data:image/png;base64,AA", name: "image"}]);
        assert.deepStrictEqual(plain(api.beforePrompt({sessionId: "ses_2", body})).map(c => c.path), ["/session/ses_2/agent", "/session/ses_2/model"]);
        assert.deepStrictEqual(plain(api.permissionReply("ses_2", "per_1", "once")), {path: "/session/ses_2/permission/per_1/reply", body: {decision: "once"}, withDirectory: false});
        assert.strictEqual(api.abort("ses_2").path, "/session/ses_2/interrupt");
        assert.strictEqual(api.busy({data: {ses_2: {type: "running"}}}, "ses_2"), true);
        assert.strictEqual(api.busy({data: {}}, "ses_2"), false);
    },

    v2_catalog_and_history_are_converted() {
        const catalog = V2.catalogAsV1({data: [
            // As OpenCode 2.4.3 sends them: `id` is the model's own name, `modelID` its base model (the same
            // for most, but "-fast" or "-priority" models share one): the id is what a session is created with.
            {id: "m1", modelID: "m1", providerID: "a", enabled: true, variants: [{id: "low", settings: {}}, {id: "high", settings: {}}]},
            {id: "m1-fast", modelID: "m1", providerID: "a", enabled: true},
            {id: "m2", modelID: "m2", providerID: "a", enabled: false},
            {id: "m3", modelID: "m3", providerID: "b", variants: {fast: {}}}]});
        assert.deepStrictEqual(plain(catalog.providers.map(p => [p.id, Object.keys(p.models)])), [["a", ["m1", "m1-fast"]], ["b", ["m3"]]]);
        assert.deepStrictEqual(Object.keys(catalog.providers[0].models.m1.variants), ["low", "high"]);
        const history = V2.toHistory([
            {id: "msg_u", type: "user", text: "Make a file", time: {created: 5}},
            {id: "msg_a", type: "assistant", time: {created: 6}, tokens: {input: 7, output: 2, reasoning: 1}, cost: 0.01,
             content: [{type: "reasoning", text: "think"}, {type: "text", text: "Done."},
                       {type: "tool", id: "c1", name: "write", state: {status: "completed", input: {filePath: "a"}, content: [{type: "text", text: "ok"}]}}]},
            {id: "msg_i", type: "idle", outcome: "succeeded"}]);
        assert.strictEqual(history.length, 2);
        assert.strictEqual(history[0].info.role, "user");
        assert.deepStrictEqual(plain(history[1].parts.map(p => p.type)), ["reasoning", "text", "tool", "step-finish"]);
        assert.strictEqual(history[1].parts[2].state.output, "ok");
    },

    v2_events_become_backend_events() {
        const out = [];
        const m = V2E.createEventMapper(SID, e => out.push(plain(e)), createInner);
        const ev = (type, data) => m.handle({id: "evt", created: 1, type, data: Object.assign({sessionID: SID}, data)});
        ev("session.execution.started", {});
        ev("session.reasoning.delta", {assistantMessageID: "msg_a", ordinal: 0, delta: "hmm "});
        ev("session.text.delta", {assistantMessageID: "msg_a", ordinal: 0, delta: "Created "});
        ev("session.text.delta", {assistantMessageID: "msg_a", ordinal: 0, delta: "it."});
        // As 2.4 sends it: the name comes only with input.started.
        ev("session.tool.input.started", {assistantMessageID: "msg_a", id: "call_1", name: "write"});
        ev("session.tool.called", {assistantMessageID: "msg_a", id: "call_1", input: {path: "hello.txt", content: "hi"}, executed: false});
        ev("permission.asked", {id: "per_1", action: "edit", resources: ["hello.txt"], metadata: {}});
        ev("permission.replied", {requestID: "per_1", reply: "once"});
        ev("session.tool.success", {assistantMessageID: "msg_a", id: "call_1", content: [{type: "text", text: "Wrote hello.txt"}]});
        ev("session.tool.called", {assistantMessageID: "msg_a", id: "call_2", name: "bash", input: {}, executed: true});
        ev("session.tool.failed", {assistantMessageID: "msg_a", id: "call_2", error: {type: "x", message: "exit 1"}});
        // Another session's text is not this reply's.
        m.handle({type: "session.text.delta", data: {sessionID: "ses_other", assistantMessageID: "m2", ordinal: 0, delta: "NO"}});
        ev("session.idle", {});
        const text = out.filter(e => e.type === "text_delta").map(e => e.delta).join("");
        assert.strictEqual(text, "Created it.");
        assert.strictEqual(out.filter(e => e.type === "reasoning_delta").map(e => e.delta).join(""), "hmm ");
        assert.deepStrictEqual(out.filter(e => e.type === "tool_start").map(e => [e.name, e.input.path]), [["write", "hello.txt"], ["bash", undefined]]);
        assert.deepStrictEqual(out.filter(e => e.type === "file_changed").map(e => e.path), ["hello.txt"], "only a write that worked");
        assert.deepStrictEqual(out.filter(e => e.type === "tool_end").map(e => [e.callId, e.isError, e.output]), [["call_1", false, "Wrote hello.txt"], ["call_2", true, "exit 1"]]);
        const asked = out.find(e => e.type === "permission_request");
        assert.deepStrictEqual([asked.id, asked.permission, asked.patterns], ["per_1", "edit", ["hello.txt"]]);
        assert.strictEqual(out.find(e => e.type === "permission_resolved").id, "per_1");
        assert.strictEqual(V2E.permissionSession("per_1"), SID);
        assert.deepStrictEqual(out[out.length - 1], {type: "done", reason: "complete"});
    },

    v2_waits_for_subagents_that_work_in_the_background() {
        const run = () => {
            const out = [];
            const m = V2E.createEventMapper("root", e => out.push(plain(e)), createInner);
            const ev = (sid, type, data) => m.handle({type, data: Object.assign({sessionID: sid}, data)});
            const say = (mid, text) => ev("root", "session.text.delta", {assistantMessageID: mid, ordinal: 0, delta: text});
            const done = () => out.filter(e => e.type === "done").length;
            ev("root", "session.execution.started", {});
            return {out, m, ev, say, done};
        };
        // The order OpenCode 2.4.3 sent it in.
        let t = run();
        t.ev("kid", "session.created", {parentID: "root"}); t.ev("kid", "session.execution.started", {});
        t.say("m1", "Waiting."); t.ev("root", "session.execution.succeeded", {});
        assert.strictEqual(t.done(), 0, "the subagent still works");
        t.ev("kid", "session.execution.succeeded", {});
        t.ev("root", "session.inbox.enqueued", {inboxID: "i1", item: {type: "synthetic"}});
        t.ev("root", "session.execution.started", {}); t.ev("root", "session.inbox.delivered", {inboxID: "i1"});
        t.say("m2", "turquoise"); t.ev("root", "session.execution.succeeded", {});
        assert.strictEqual(t.done(), 1);
        assert.deepStrictEqual(t.out.filter(e => e.type === "text_delta").map(e => e.delta), ["Waiting.", "\n\n", "turquoise"]);
        // A result that came just before the reply ended is still to be read.
        t = run();
        t.ev("kid", "session.created", {parentID: "root"}); t.ev("kid", "session.execution.failed", {error: {message: "x"}});
        t.ev("root", "session.inbox.enqueued", {inboxID: "i1", item: {type: "synthetic"}});
        t.ev("root", "session.execution.succeeded", {}); assert.strictEqual(t.done(), 0);
        t.ev("root", "session.inbox.delivered", {inboxID: "i1"}); t.ev("root", "session.execution.succeeded", {}); assert.strictEqual(t.done(), 1);
        assert.ok(!t.out.some(e => e.type === "error"), "a subagent's failure is the agent's business");
        // Stopped: at once. Another chat's subagent: not ours. A lost connection: the server's list counts.
        t = run(); t.ev("kid", "session.created", {parentID: "root"}); t.ev("root", "session.execution.interrupted", {}); assert.strictEqual(t.done(), 1);
        t = run(); t.ev("kid", "session.created", {parentID: "other"}); t.ev("root", "session.execution.succeeded", {}); assert.strictEqual(t.done(), 1);
        t = run(); t.ev("kid", "session.created", {parentID: "root"}); t.ev("grandkid", "session.created", {parentID: "kid"});
        assert.deepStrictEqual(plain(t.m.subagents.running()), ["kid", "grandkid"]);
        t.m.subagents.sync({grandkid: {}}); assert.ok(t.m.subagents.waiting()); t.m.subagents.sync({}); assert.ok(!t.m.subagents.waiting());
    },

    v2_forms_are_questions() {
        const out = [];
        const m = V2E.createEventMapper(SID, e => out.push(plain(e)), createInner);
        // As 2.4 sends its question tool; then the other field types.
        m.handle({type: "form.created", data: {form: {id: "frm_1", sessionID: SID, title: "Questions", fields: [
            {key: "q0", title: "Drink", description: "Tea or coffee?", type: "string", custom: true, options: [{value: "t", label: "Tea", description: "hot"}, {value: "c", label: "Coffee"}]},
            {key: "q1", type: "multiselect", title: "Extras", options: [{value: "m", label: "Milk"}, {value: "s", label: "Sugar"}]},
            {key: "secret", type: "string", hidden: true}, {key: "ok", type: "boolean", title: "Sure?"}, {key: "n", type: "integer", title: "Cups"}]}}});
        const q = out.find(e => e.type === "question_request");
        assert.strictEqual(q.id, "frm_1");
        assert.deepStrictEqual(q.questions[0], {header: "Drink", question: "Tea or coffee?", options: [{label: "Tea", description: "hot"}, {label: "Coffee", description: ""}], multiple: false});
        assert.deepStrictEqual(q.questions.map(x => [x.header, x.multiple, x.options.length]), [["Drink", false, 2], ["Extras", true, 2], ["Sure?", false, 2], ["Cups", false, 0]]);
        assert.deepStrictEqual(plain(V2E.formAnswer("frm_1", [["Tea"], ["Milk", "Sugar"], ["Yes"], ["2"]])), {q0: "t", q1: ["m", "s"], ok: true, n: 2});
        assert.deepStrictEqual(plain(V2E.formAnswer("frm_1", [["my own"], [], [], []])), {q0: "my own"});
        assert.strictEqual(V2E.formSession("frm_1"), SID);
        const opts = {sessionId: SID, formAnswer: {q0: "t"}};
        assert.deepStrictEqual(plain(V2.api.questionReply(opts, "frm_1", [["Tea"]])), {method: "POST", path: "/session/" + SID + "/form/frm_1/reply", body: {answer: {q0: "t"}}, withDirectory: false});
        assert.strictEqual(V2.api.questionReply(opts, "frm_1", null).method, "DELETE");
        m.handle({type: "form.replied", data: {id: "frm_1", sessionID: SID, answer: {q0: "t"}}});
        assert.deepStrictEqual(out[out.length - 1], {type: "question_resolved", id: "frm_1", status: "answered"});
        assert.deepStrictEqual(plain(V2.api.questionEvents({data: [{id: "frm_2"}]})), [{type: "form.created", data: {form: {id: "frm_2"}}}]);
        assert.deepStrictEqual(plain(V2.api.questionEvents(null)), []);
    },

    v2_failure_is_an_error() {
        const out = [];
        const m = V2E.createEventMapper(SID, e => out.push(plain(e)), createInner);
        m.handle({type: "session.execution.started", data: {sessionID: SID}});
        m.handle({type: "session.execution.failed", data: {sessionID: SID, error: {type: "api", message: "out of credits"}}});
        assert.ok(out.some(e => e.type === "error" && e.message.includes("out of credits")));
        assert.deepStrictEqual(out[out.length - 1], {type: "done", reason: "error"});
    },

    send_v2_creates_session_with_agent_model_then_prompts_with_auth() {
        const requests = [];
        let stream = null;
        const xhrFactory = () => ({readyState: 0, status: 0, responseText: "", headers: {},
            open(m, u) { this.method = m; this.url = u; }, setRequestHeader(k, v) { this.headers[k] = v; }, abort() { this.aborted = true; },
            send(body) {
                this.body = body ? JSON.parse(body) : null;
                if (this.method === "GET") { stream = this; return; }
                requests.push(this);
                this.readyState = 4;
                if (this.url.endsWith("/api/session")) { this.status = 200; this.responseText = '{"data":{"id":"ses_new"}}'; } else this.status = 200;
                this.onreadystatechange();
            }});
        const events = [];
        const auth = Probe.authHeader("pw");
        const handle = OC.send({baseUrl: "http://127.0.0.1:4096", directory: "/w", sessionId: "", title: "T", api: V2.api, auth,
            body: {parts: [{type: "text", text: "hi"}], agent: "build", model: {providerID: "p", modelID: "m"}},
            xhrFactory, parserFactory: DB.createSseParser,
            mapperFactory: (id, emit) => V2E.createEventMapper(id, emit, createInner), onEvent: e => events.push(plain(e))});
        assert.deepStrictEqual(events.slice(0, 2), [{type: "session", id: "ses_new"}, {type: "start"}]);
        assert.strictEqual(requests[0].url, "http://127.0.0.1:4096/api/session");
        assert.deepStrictEqual(requests[0].body, {title: "T", agent: "build", model: {id: "m", providerID: "p"}, location: {directory: "/w"}});
        assert.strictEqual(stream.url, "http://127.0.0.1:4096/api/event?location[directory]=%2Fw");
        assert.strictEqual(stream.headers.Authorization, auth);
        stream.readyState = 3; stream.status = 200;
        stream.responseText = 'event: server.connected\ndata: {"id":"e1","created":1,"type":"server.connected","data":{}}\n\n';
        stream.onreadystatechange();
        assert.strictEqual(requests.length, 2);
        assert.ok(requests[1].url.startsWith("http://127.0.0.1:4096/api/session/ses_new/prompt?"));
        assert.strictEqual(requests[1].headers.Authorization, auth);
        assert.strictEqual(requests[1].body.text, "hi");
        const text = 'event: session.text.delta\ndata: ' + JSON.stringify({id: "e2", created: 2, type: "session.text.delta",
            data: {sessionID: "ses_new", assistantMessageID: "msg_a", ordinal: 0, delta: "Hello"}}) + "\n\n"
            + 'event: session.idle\ndata: ' + JSON.stringify({id: "e3", created: 3, type: "session.idle", data: {sessionID: "ses_new"}}) + "\n\n";
        stream.responseText += text;
        stream.onreadystatechange();
        assert.deepStrictEqual(events.filter(e => e.type === "text_delta").map(e => e.delta), ["Hello"]);
        assert.deepStrictEqual(events[events.length - 1], {type: "done", reason: "complete"});
    },

    send_v2_existing_session_sets_agent_and_model_and_abort_interrupts() {
        const requests = [];
        let stream = null;
        const xhrFactory = () => ({readyState: 0, status: 0, responseText: "", headers: {},
            open(m, u) { this.method = m; this.url = u; }, setRequestHeader(k, v) { this.headers[k] = v; }, abort() {},
            send(body) {
                this.body = body ? JSON.parse(body) : null;
                if (this.method === "GET") { stream = this; return; }
                requests.push(this); this.readyState = 4; this.status = 204; this.onreadystatechange();
            }});
        const events = [];
        const handle = OC.send({baseUrl: "http://h:1", directory: "", sessionId: "ses_old", api: V2.api, auth: "", maxReconnects: 0,
            body: {parts: [{type: "text", text: "again"}], agent: "plan", model: {providerID: "p", modelID: "m"}},
            xhrFactory, parserFactory: DB.createSseParser, mapperFactory: (id, emit) => V2E.createEventMapper(id, emit, createInner), onEvent: e => events.push(e)});
        stream.readyState = 3; stream.status = 200;
        stream.responseText = 'data: {"type":"server.connected","data":{}}\n\n';
        stream.onreadystatechange();
        assert.deepStrictEqual(requests.map(r => r.url.replace("http://h:1", "")),
            ["/api/session/ses_old/agent", "/api/session/ses_old/model", "/api/session/ses_old/prompt"]);
        assert.deepStrictEqual(requests[0].body, {agent: "plan"});
        stream.responseText += 'data: {"type":"session.created","data":{"sessionID":"kid","parentID":"ses_old"}}\n\n';
        stream.onreadystatechange();
        handle.abort();
        assert.deepStrictEqual(requests.slice(3).map(r => r.url), ["ses_old", "kid", "ses_old"].map(id => "http://h:1/api/session/" + id + "/interrupt"));
    },

    a_catch_up_repeats_nothing_and_knows_when_the_reply_ended() {
        const out = [];
        const m = V2E.createEventMapper("ses_1", e => out.push(plain(e)), createInner);
        const ev = (type, data) => m.handle({type, data: Object.assign({sessionID: "ses_1", assistantMessageID: "msg_a"}, data)});
        ev("session.execution.started", {});
        ev("session.reasoning.delta", {ordinal: 0, delta: "hm"});
        ev("session.text.delta", {ordinal: 0, delta: "one two"});
        ev("session.step.ended", {tokens: {input: 5, output: 2, reasoning: 0}});
        const messages = [{id: "msg_a", type: "assistant", tokens: {input: 5, output: 2, reasoning: 0}, content: [{type: "reasoning", text: "hm yes"},
                              {type: "text", text: "one two three"}, {type: "text", text: "second"}]}, {id: "msg_u", type: "user", text: "q"}, {id: "old", type: "idle"}];
        m.replay(V2.api.history({data: messages}));
        ev("session.text.delta", {ordinal: 1, delta: " part"});
        const all = t => out.filter(e => e.type === t).map(e => e.delta).join("");
        assert.strictEqual(all("text_delta"), "one two three\n\nsecond part");
        assert.strictEqual(all("reasoning_delta"), "hm yes");
        assert.strictEqual(out.filter(e => e.type === "usage").length, 1);
        assert.strictEqual(V2.api.endEvent({data: messages}, "ses_1"), null, "the idle entry is an earlier turn's");
        m.handle(V2.api.endEvent({data: [{type: "idle", error: {message: "no credits"}}].concat(messages)}, "ses_1"));
        assert.ok(out.some(e => e.type === "error" && e.message.includes("no credits")));
        assert.strictEqual(out[out.length - 1].type, "done");
        assert.strictEqual(V2.api.endEvent({data: [{type: "idle"}].concat(messages)}, "ses_1").type, "session.execution.succeeded");
    },

    cached_tokens_count_live_and_in_history() {
        const out = [];
        const m = V2E.createEventMapper("ses_1", e => out.push(plain(e)), createInner);
        const tokens = {input: 88, output: 14, reasoning: 0, cache: {read: 5340, write: 3}};
        m.handle({type: "session.step.ended", data: {sessionID: "ses_1", assistantMessageID: "msg_a", tokens, cost: 0}});
        const usage = out.find(e => e.type === "usage");
        assert.strictEqual(usage.cacheRead, 5340);
        assert.strictEqual(usage.contextUsed, 88 + 14 + 5340 + 3);
        const parts = V2.toHistory([{id: "msg_a", type: "assistant", tokens, content: []}])[0].parts;
        assert.deepStrictEqual(plain(parts[0].tokens.cache), {read: 5340, write: 3});
    },

    a_rejected_tool_is_not_an_error() {
        const out = [];
        const m = V2E.createEventMapper("ses_1", e => out.push(plain(e)), createInner);
        const ev = (type, data) => m.handle({type, data: Object.assign({sessionID: "ses_1"}, data)});
        const error = {type: "aborted", message: "Step interrupted"};
        ev("session.execution.started", {});
        ev("session.step.failed", {assistantMessageID: "msg_a", error});
        ev("session.execution.interrupted", {});
        assert.ok(!out.some(e => e.type === "error"));
        assert.strictEqual(out[out.length - 1].type, "done");
        assert.strictEqual(V2.toHistory([{id: "msg_a", type: "assistant", error, content: []}])[0].info.error, undefined);
        assert.strictEqual(V2.toHistory([{id: "msg_a", type: "assistant", error: {type: "x", message: "no credits"}, content: []}])[0].info.error.message, "no credits");
    },

    history_asks_for_the_newest_messages_and_puts_them_in_order() {
        assert.ok(V2.api.historyPath("s").includes("order=desc"));
        const history = V2.api.history({data: [{id: "m2", type: "assistant", content: [{type: "text", text: "yes"}]}, {id: "m1", type: "user", text: "ok?"}]});
        assert.deepStrictEqual(plain(history).map(m => m.info.id), ["m1", "m2"]);
    },

    reply_permission_v2_uses_session_and_decision() {
        const sent = [];
        const xhrFactory = () => ({open(m, u) { this.m = m; this.u = u; }, setRequestHeader(k, v) { this.h = (this.h || "") + k + "=" + v + ";"; },
            send(body) { sent.push({m: this.m, u: this.u, h: this.h, body: JSON.parse(body)}); this.readyState = 4; this.status = 204; this.onreadystatechange(); }});
        let ok = null;
        OC.replyPermission({baseUrl: "http://h:1", directory: "/w", xhrFactory, api: V2.api, auth: "Basic x", sessionId: "ses_2"}, "per_1", "always", r => { ok = r; });
        assert.strictEqual(ok, true);
        assert.deepStrictEqual(plain(sent), [{m: "POST", u: "http://h:1/api/session/ses_2/permission/per_1/reply",
                                              h: "Content-Type=application/json;Authorization=Basic x;", body: {decision: "always"}}]);
    },
};

let failed = 0;
for (const [name, fn] of Object.entries(tests)) {
    try { fn(); console.log("PASS " + name); }
    catch (e) { failed++; console.log("FAIL " + name + "\n  " + String(e.stack || e).split("\n").slice(0, 5).join("\n  ")); }
}
process.exit(failed ? 1 : 0);
