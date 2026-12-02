// Tests for chat/Skills.js (which skills are on, the system prompt block, the load_skill result) and the
// load_skill tool definition in backends/DirectTools.js, run by tests/test_skills_js.py.
"use strict";
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");
const path = require("path");

const read = name => fs.readFileSync(path.join(__dirname, "../../org.kde.plasma.kdeaichat/contents/ui/" + name), "utf8")
    .replace(/^\s*\.pragma\s+library\s*$/m, "");
const ctx = {};
vm.runInNewContext(read("chat/Skills.js") + "\n" + read("backends/DirectTools.js")
    + "\nthis.exports = {parseOn, enabled, find, block, resultText, toolDefinitions, MAX_BLOCK, LOAD_SKILL};", ctx);
const T = ctx.exports;
const plain = x => JSON.parse(JSON.stringify(x));

const found = [
    {id: "user:pdf", source: "user", name: "pdf", description: "Work with PDF files"},
    {id: "claude:foo", source: "claude", name: "Foo Skill", description: "Does foo"},
    {id: "workspace:bar", source: "workspace", name: "bar", description: "Project rules"},
];

const tests = {
    parse_on_is_forgiving() {
        assert.deepStrictEqual(plain(T.parseOn('["user:pdf", 3, "claude:foo"]')), ["user:pdf", "claude:foo"]);
        assert.deepStrictEqual(plain(T.parseOn("not json")), []);
        assert.deepStrictEqual(plain(T.parseOn('{"a":1}')), []);
        assert.deepStrictEqual(plain(T.parseOn("")), []);
    },
    only_switched_on_skills_and_the_workspace_ones() {
        assert.deepStrictEqual(plain(T.enabled(found, [])).map(s => s.id), ["workspace:bar"]);
        assert.deepStrictEqual(plain(T.enabled(found, ["claude:foo"])).map(s => s.id), ["claude:foo", "workspace:bar"]);
        assert.deepStrictEqual(plain(T.enabled(null, ["x"])), []);
    },
    find_by_name_or_folder() {
        assert.strictEqual(T.find(found, "foo skill").id, "claude:foo");
        assert.strictEqual(T.find(found, "foo").id, "claude:foo");
        assert.strictEqual(T.find(found, "PDF").id, "user:pdf");
        assert.strictEqual(T.find(found, ""), null);
        assert.strictEqual(T.find(found, "nothing"), null);
    },
    block_lists_name_and_description_and_names_the_tool() {
        const text = T.block(found);
        assert.ok(text.includes("- pdf: Work with PDF files"));
        assert.ok(text.includes("load_skill"));
        assert.strictEqual(T.block([]), "");
    },
    block_stays_under_the_limit() {
        const many = [];
        for (let i = 0; i < 100; i++) many.push({id: "user:s" + i, name: "skill" + i, description: "d".repeat(500)});
        const text = T.block(many);
        assert.ok(text.length < 4000, String(text.length));
        assert.ok(/\(\d+ more skills are not listed\.\)$/.test(text));
        assert.ok(!text.includes("d".repeat(301)));
    },
    result_has_instructions_and_file_names_only() {
        const text = T.resultText({instructions: "Do it.", files: ["SKILL.md", "notes.md", "scripts/run.sh"]});
        assert.ok(text.startsWith("Do it."));
        assert.ok(text.includes("- notes.md") && text.includes("- scripts/run.sh"));
        assert.ok(!text.includes("- SKILL.md"));
        assert.strictEqual(T.resultText({instructions: "Hi", files: ["SKILL.md"]}), "Hi");
        assert.ok(T.resultText({instructions: "x".repeat(100000), files: []}).includes("(shortened)"));
    },
    tool_is_offered_only_with_skills_and_cannot_be_shadowed() {
        assert.deepStrictEqual(plain(T.toolDefinitions("openai", {askUser: true})).map(d => d.function.name), ["ask_user"]);
        const defs = plain(T.toolDefinitions("openai", {askUser: true, skills: true, tools: [{name: "load_skill", description: "x"}]}));
        assert.deepStrictEqual(defs.map(d => d.function.name), ["ask_user", "load_skill"]);
        assert.deepStrictEqual(defs[1].function.parameters.required, ["name"]);
        const anth = plain(T.toolDefinitions("anthropic", {skills: true}));
        assert.strictEqual(anth[0].name, "load_skill");
        assert.strictEqual(anth[0].input_schema.type, "object");
    },
};

let failed = 0;
for (const [name, fn] of Object.entries(tests)) {
    try { fn(); } catch (e) { failed++; console.log("FAIL " + name + ": " + e.message); }
}
if (failed) process.exit(1);
console.log(Object.keys(tests).length + " passed");
