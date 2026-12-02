// Tests for chat/Fallback.js (automatic fallback model), run by tests/test_fallback.py.
"use strict";
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");
const path = require("path");

const UI = path.join(__dirname, "../../org.kde.plasma.kdeaichat/contents/ui/");
const ctx = {};
vm.runInNewContext(fs.readFileSync(UI + "chat/Fallback.js", "utf8").replace(/^\s*\.pragma\s+library\s*$/m, "") +
                   "\nthis.F = {parseList, serialize, key, worth, next, MAX_ENTRIES};", ctx);
const F = ctx.F;
const plain = x => JSON.parse(JSON.stringify(x));

const tests = {
    parse_keeps_good_entries_in_order() {
        assert.deepStrictEqual(plain(F.parseList(JSON.stringify([{provider: "a", model: "m"}, {provider: "", model: "x"}, {provider: "b"},
            {provider: " a ", model: " m "}, null, 5, {provider: "c", model: "n"}]))), [{provider: "a", model: "m"}, {provider: "c", model: "n"}]);
        ["", "{bad", "null", "{}", "5"].forEach(t => assert.deepStrictEqual(plain(F.parseList(t)), [], t));
        const many = []; for (let i = 0; i < 9; i++) many.push({provider: "p", model: "m" + i});
        assert.strictEqual(F.parseList(JSON.stringify(many)).length, F.MAX_ENTRIES);
        assert.strictEqual(F.serialize([{provider: "a", model: ""}, {provider: "a", model: "m"}]), "[{\"provider\":\"a\",\"model\":\"m\"}]");
    },
    worth_only_for_what_another_model_may_not_have() {
        ["credit", "rate", "timeout", "network", "server", "model"].forEach(k => assert.ok(F.worth(k), k));
        ["auth", "missing-key", "setup", "empty", "image", "other", "", undefined].forEach(k => assert.ok(!F.worth(k), String(k)));
    },
    next_skips_tried_and_unusable() {
        const list = [{provider: "a", model: "1"}, {provider: "b", model: "2"}, {provider: "c", model: "3"}];
        assert.strictEqual(F.next(list, [F.key("a", "1")]).provider, "b");
        assert.strictEqual(F.next(list, [], e => e.provider === "c").provider, "c");
        assert.strictEqual(F.next(list, [F.key("a", "1"), F.key("b", "2"), F.key("c", "3")]), null);
        assert.strictEqual(F.next([], []), null);
    },
};
let failed = 0;
for (const [name, fn] of Object.entries(tests)) {
    try { fn(); console.log("ok   " + name); } catch (e) { failed++; console.log("FAIL " + name + "\n" + e.stack); }
}
process.exit(failed ? 1 : 0);
