// Tests for backends/ClickableAnswers.js (what the model sends is made safe) and the two tool
// definitions and history in backends/DirectTools.js, run by tests/test_clickable_answers.py.
"use strict";
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");
const path = require("path");

const read = name => fs.readFileSync(path.join(__dirname, "../../org.kde.plasma.kdeaichat/contents/ui/backends/" + name), "utf8")
    .replace(/^\s*\.pragma\s+library\s*$/m, "");
const ctx = {};
vm.runInNewContext(read("ClickableAnswers.js") + "\n" + read("DirectTools.js")
    + "\nthis.exports = {cleanText, cleanChoices, cleanCards, safeUrl, hostOf, resultFor, openable, isClickableTool,"
    + " toolDefinitions, historyMessages, MAX_CARDS, MAX_CHOICES};", ctx);
const T = ctx.exports;
const plain = x => JSON.parse(JSON.stringify(x));

const tests = {
    definitions_only_when_the_switch_is_on_and_after_ask_user() {
        assert.deepStrictEqual(plain(T.toolDefinitions("openai", {askUser: false, clickable: false})), []);
        const openai = plain(T.toolDefinitions("openai", {askUser: true, clickable: true}));
        assert.deepStrictEqual(openai.map(d => d.function.name), ["ask_user", "suggest_replies", "show_cards"]);
        assert.deepStrictEqual(openai[1].function.parameters.required, ["options"]);
        assert.deepStrictEqual(openai[2].function.parameters.required, ["cards"]);
        const anth = plain(T.toolDefinitions("anthropic", {clickable: true}));
        assert.deepStrictEqual(anth.map(d => d.name), ["suggest_replies", "show_cards"]);
        assert.strictEqual(anth[1].input_schema.type, "object");
    },

    a_bridge_tool_cannot_take_the_names() {
        const tools = [{name: "show_cards", description: "x", inputSchema: {type: "object"}}, {name: "other", description: "y"}];
        const names = plain(T.toolDefinitions("openai", {clickable: true, tools})).map(d => d.function.name);
        assert.deepStrictEqual(names, ["suggest_replies", "show_cards", "other"]);
    },

    choices_are_cleaned_capped_and_deduplicated() {
        const out = T.cleanChoices({options: ["  Yes\u0000 ", "Yes", "", 7, null, {label: "Maybe"}, "x".repeat(300), "a", "b", "c"]});
        assert.deepStrictEqual(plain(out).slice(0, 4), ["Yes", "7", "Maybe", "x".repeat(79) + "…"]);
        assert.strictEqual(out.length, T.MAX_CHOICES);
        assert.deepStrictEqual(plain(T.cleanChoices({options: "nope"})), []);
        assert.deepStrictEqual(plain(T.cleanChoices(null)), []);
    },

    text_loses_control_characters_and_line_breaks() {
        assert.strictEqual(T.cleanText("a\nb\tc\u001b[31m\u202ed", 50), "a b c [31m d");
        assert.strictEqual(T.cleanText({x: 1}, 10), "");
    },

    only_http_and_https_urls_survive() {
        assert.strictEqual(T.safeUrl("https://example.com/a?b=1"), "https://example.com/a?b=1");
        assert.strictEqual(T.safeUrl("HTTP://example.com"), "HTTP://example.com");
        for (const bad of ["javascript:alert(1)", "file:///etc/passwd", "ftp://x.org", "//x.org", "example.com", "https://", "https:// x.org", "data:text/html,hi", "", null, 5])
            assert.strictEqual(T.safeUrl(bad), "", String(bad));
        assert.strictEqual(T.openable("https://example.com"), true);
        assert.strictEqual(T.openable("javascript:alert(1)"), false);
        assert.strictEqual(T.hostOf("https://user:pw@Docs.Example.com:8080/x"), "docs.example.com");
    },

    cards_are_cleaned_and_capped() {
        const given = [];
        for (let i = 0; i < 12; i++)
            given.push({title: "T" + i, url: "https://e" + i + ".org/p", snippet: "s"});
        const out = plain(T.cleanCards({cards: given}));
        assert.strictEqual(out.length, T.MAX_CARDS);
        assert.deepStrictEqual(out[0], {title: "T0", url: "https://e0.org/p", host: "e0.org", snippet: "s"});
        const mixed = plain(T.cleanCards({cards: [{title: "<b>Hi</b>\n", url: "javascript:x", snippet: "y".repeat(500)}, {url: "https://only.org/x"}, {}, "str", null]}));
        assert.strictEqual(mixed.length, 2);
        assert.strictEqual(mixed[0].title, "<b>Hi</b>");     // kept as text: it is shown as plain text
        assert.strictEqual(mixed[0].url, "");
        assert.strictEqual(mixed[0].snippet.length, 300);
        assert.strictEqual(mixed[1].title, "only.org");      // no title: the host stands in
    },

    results_go_back_to_the_model_at_once() {
        const r = T.resultFor("suggest_replies", {options: ["A", "B"]});
        assert.deepStrictEqual(plain(r.choices), ["A", "B"]);
        assert.strictEqual(r.isError, false);
        assert.ok(r.output.indexOf("End your reply now") >= 0);
        assert.strictEqual(T.resultFor("show_cards", {cards: [{title: "x"}]}).output, "Shown to the user as cards.");
        assert.strictEqual(T.resultFor("suggest_replies", {options: []}).isError, true);
        assert.strictEqual(T.resultFor("show_cards", {cards: []}).isError, true);
        assert.ok(T.isClickableTool("show_cards") && T.isClickableTool("suggest_replies") && !T.isClickableTool("ask_user"));
    },

    a_saved_reply_with_these_calls_keeps_a_valid_history() {
        const msg = {role: "assistant", content: "Pick one.", choices: ["A", "B"], toolRounds: [
            {text: "Pick one.", calls: [{id: "c1", name: "suggest_replies", args: {options: ["A", "B"]}}]}],
            tools: {c1: {name: "suggest_replies", status: "done", output: "Shown to the user as buttons. End your reply now."}}};
        const h = plain(T.historyMessages("openai", msg, true));
        assert.deepStrictEqual(h.map(m => m.role), ["assistant", "tool"]);
        assert.strictEqual(h[0].tool_calls[0].function.name, "suggest_replies");
        assert.strictEqual(h[1].tool_call_id, "c1");
        assert.ok(h[1].content.indexOf("buttons") >= 0);
        // A call that never got its result still gets one.
        const open = plain(T.historyMessages("openai", Object.assign({}, msg, {tools: {}}), true));
        assert.deepStrictEqual(open.map(m => m.role), ["assistant", "tool"]);
    },
};

let failed = 0;
for (const [name, fn] of Object.entries(tests)) {
    try { fn(); console.log("PASS " + name); }
    catch (e) { failed++; console.log("FAIL " + name + "\n  " + (e.stack || e).toString().split("\n").slice(0, 4).join("\n  ")); }
}
process.exit(failed ? 1 : 0);
