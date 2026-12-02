// Tests for chat/ToolRules.js (Settings › Tools › Tool permissions), run by tests/test_tool_rules.py.
// With an argument (a JSON list of cases) it prints decide() for each instead, for the Python parity check.
"use strict";
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");
const path = require("path");

const UI = path.join(__dirname, "../../org.kde.plasma.kdeaichat/contents/ui/");
const ctx = {};
vm.runInNewContext(fs.readFileSync(UI + "chat/ToolRules.js", "utf8").replace(/^\s*\.pragma\s+library\s*$/m, "") +
                   "\nthis.R = {parse, serialize, decide, set, rows, count};", ctx);
const R = ctx.R;
const plain = x => JSON.parse(JSON.stringify(x));

if (process.argv[2]) {
    const cases = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
    console.log(JSON.stringify(cases.map(c => R.decide(R.parse(c.allowed, c.rules), c.project, c.tool, false))));
    process.exit(0);
}

const tests = {
    parse_reads_both_settings_and_drops_junk() {
        const r = R.parse('["a", "a", 3, " b "]', '{"deny": ["c", "a"], "projects": {"p": {"allow": ["c"], "deny": ["c", "d"]}, "q": {}, "": {"allow": ["x"]}}}');
        assert.deepStrictEqual(plain(r), {allow: ["a", "b"], deny: ["c"], projects: {p: {allow: ["c"], deny: ["d"]}}});
        ["", "{bad", "null", "[]", "5"].forEach(t => assert.deepStrictEqual(plain(R.parse(t, t)), {allow: [], deny: [], projects: {}}, t));
    },
    project_rule_then_never_then_always() {
        const r = R.parse('["a", "b"]', '{"deny": ["c"], "projects": {"p": {"allow": ["c"], "deny": ["a"]}}}');
        assert.strictEqual(R.decide(r, "", "a", false), "allow");
        assert.strictEqual(R.decide(r, "", "c", false), "deny");
        assert.strictEqual(R.decide(r, "", "z", false), "ask");
        assert.strictEqual(R.decide(r, "p", "a", false), "deny");
        assert.strictEqual(R.decide(r, "p", "c", false), "allow");
        assert.strictEqual(R.decide(r, "p", "b", false), "allow");
        assert.strictEqual(R.decide(r, "other", "c", false), "deny");
    },
    changing_tools_always_ask_but_never_still_counts() {
        const r = R.parse('["write_file"]', '{"deny": ["run_command"]}');
        assert.strictEqual(R.decide(r, "", "write_file", true), "ask");
        assert.strictEqual(R.decide(r, "", "run_command", true), "deny");
    },
    set_and_serialize_round_trip() {
        let r = R.parse("[]", "{}");
        r = R.set(r, "", "a", "allow");
        r = R.set(r, "p", "a", "deny");
        r = R.set(r, "", "b", "deny");
        r = R.set(r, "", "b", "allow");   // a tool has one rule per place
        const s = R.serialize(r);
        assert.deepStrictEqual(JSON.parse(s.allowedJson), ["a", "b"]);
        assert.deepStrictEqual(JSON.parse(s.rulesJson), {deny: [], projects: {p: {allow: [], deny: ["a"]}}});
        assert.deepStrictEqual(plain(R.rows(R.parse(s.allowedJson, s.rulesJson))), [
            {projectId: "", tool: "a", verdict: "allow"}, {projectId: "", tool: "b", verdict: "allow"}, {projectId: "p", tool: "a", verdict: "deny"}]);
        r = R.set(R.parse(s.allowedJson, s.rulesJson), "p", "a", "ask");
        assert.deepStrictEqual(JSON.parse(R.serialize(r).rulesJson).projects, {});
        assert.strictEqual(R.count(r), 2);
        assert.strictEqual(R.count(R.set(r, "", "  ", "allow")), 2);
    },
};

let failed = 0;
for (const [name, fn] of Object.entries(tests)) {
    try { fn(); console.log("ok", name); } catch (e) { failed++; console.log("FAIL", name, e.message); }
}
process.exit(failed ? 1 : 0);
