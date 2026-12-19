// Tests for chat/ContextUse.js and the context sizes in ProviderVariants.js, run by tests/test_context_use.py,
// on the recorded /models samples in tests/fixtures.
"use strict";
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");
const path = require("path");

const UI = path.join(__dirname, "../../org.kde.plasma.kdeaichat/contents/ui/");
const load = (file, names) => {
    const ctx = {Date};
    vm.runInNewContext(fs.readFileSync(UI + file, "utf8").replace(/^\s*\.pragma\s+library\s*$/m, "") + "\nthis.exports = {" + names + "};", ctx);
    return ctx.exports;
};
const CU = load("chat/ContextUse.js", "fromUsage, latest, fraction, level, short, percent, addUsage, startRound");
const PV = load("ProviderVariants.js", "remember, clear, contextSize, contextSizeOf");
const PC = load("ProviderCheck.js", "parseModelItems");
const OC = load("backends/OpenCodeCatalog.js", "parse");
const fixture = name => JSON.parse(fs.readFileSync(path.join(__dirname, "../fixtures", name), "utf8"));
const plain = x => JSON.parse(JSON.stringify(x));

const tests = {
    used_is_prompt_plus_reply_unless_the_service_says() {
        assert.deepStrictEqual(plain(CU.fromUsage({"input": 1000, "output": 200, "limit": 128000})), {"used": 1200, "limit": 128000});
        assert.deepStrictEqual(plain(CU.fromUsage({"input": 10, "output": 2, "contextUsed": 5000, "limit": 0})), {"used": 5000, "limit": 0});
        assert.strictEqual(CU.fromUsage({"provider": "x", "model": "m"}), null, "no tokens reported: nothing stored");
        assert.strictEqual(CU.fromUsage(null), null);
        assert.deepStrictEqual(plain(CU.fromUsage({"input": "7", "output": null, "limit": "bad"})), {"used": 7, "limit": 0});
    },

    latest_takes_the_last_reply_with_numbers() {
        const messages = [{"role": "assistant", "model": "a", "context": {"used": 10, "limit": 100}},
                          {"role": "user", "content": "x"},
                          {"role": "assistant", "model": "b", "context": {"used": 50, "limit": 200}},
                          {"role": "assistant", "model": "c"}, {"role": "error"}];
        assert.deepStrictEqual(plain(CU.latest(messages)), {"used": 50, "limit": 200, "model": "b"});
        assert.strictEqual(CU.latest([]), null);
        assert.strictEqual(CU.latest(undefined), null);
        assert.strictEqual(CU.latest([{"role": "assistant", "context": {"used": 0}}]), null);
    },

    share_level_and_labels() {
        assert.strictEqual(CU.fraction({"used": 50, "limit": 200}), 0.25);
        assert.strictEqual(CU.fraction({"used": 500, "limit": 200}), 1, "never over full");
        assert.strictEqual(CU.fraction({"used": 50, "limit": 0}), 0);
        assert.strictEqual(CU.level({"used": 74, "limit": 100}), "normal");
        assert.strictEqual(CU.level({"used": 75, "limit": 100}), "high");
        assert.strictEqual(CU.level({"used": 90, "limit": 100}), "full");
        assert.strictEqual(CU.percent({"used": 1, "limit": 1000000}), 1, "anything used shows at least 1%");
        assert.strictEqual(CU.percent({"used": 0, "limit": 100}), 0);
        assert.deepStrictEqual([950, 12345, 128000, 1048576, 20000000].map(CU.short), ["950", "12.3k", "128k", "1.05M", "20M"]);
    },

    context_sizes_from_the_providers_lists() {
        PV.clear();
        const cfg = {"baseUrl": "https://openrouter.ai/api/v1"};
        assert.strictEqual(PV.contextSize(cfg, "x"), -1, "not listed yet");
        const items = PC.parseModelItems(fixture("openrouter-models-sample.json"));
        PV.remember(cfg, {"ok": true, "items": items, "variants": {}});
        const withSize = items.filter(i => i.raw.context_length > 0)[0];
        assert.ok(withSize, "the sample has context_length");
        assert.strictEqual(PV.contextSize(cfg, withSize.id), withSize.raw.context_length);
        assert.strictEqual(PV.contextSize(cfg, "not/listed"), 0);
        const anthropic = PC.parseModelItems(fixture("anthropic-models-sample.json")).filter(i => i.raw.max_input_tokens > 0);
        assert.ok(anthropic.length > 0);
        assert.strictEqual(PV.contextSizeOf(anthropic[0].raw), anthropic[0].raw.max_input_tokens);
    },

    opencode_catalog_gives_each_model_its_context() {
        const parsed = plain(OC.parse({"providers": [{"id": "openrouter", "models": {
            "a/b": {"id": "a/b", "limit": {"context": 256000, "output": 8000}}, "c": {"id": "c"}, "d": {"id": "d", "limit": {"context": "x"}}}}]}));
        assert.deepStrictEqual(parsed.contexts, {"openrouter/a/b": 256000});
        assert.deepStrictEqual(plain(OC.parse(null)).contexts, {});
    },

    context_size_field_names() {
        const cases = [[{"context_window": 131072}, 131072], [{"max_model_len": 32768}, 32768], [{"inputTokenLimit": 1048576}, 1048576],
                       [{"max_context_length": 8192}, 8192], [{"top_provider": {"context_length": 64000}}, 64000],
                       [{"limit": {"context": 200000, "output": 8000}}, 200000], [{"context_length": "4096"}, 4096],
                       [{"context_length": 0}, 0], [{"context_length": -5}, 0], [{"context_length": 1e12}, 0], [{"context_length": "x"}, 0],
                       [{}, 0], [null, 0], ["id", 0]];
        cases.forEach(([raw, want]) => assert.strictEqual(PV.contextSizeOf(raw), want, JSON.stringify(raw)));
    },
    "tool rounds: tokens are added up, the context is the last round": () => {
        let u = {};
        [[1000, 50], [1100, 200], [1300, 100]].forEach(([i, o]) => {
            u = CU.startRound(u);
            u = CU.addUsage(u, {type: "usage", input: i, output: o, cost: 0.01});
        });
        assert.strictEqual(u.input, 3400);
        assert.strictEqual(u.output, 350);
        assert.ok(Math.abs(u.cost - 0.03) < 1e-9);
        assert.deepStrictEqual(plain(CU.fromUsage(u)), {used: 1400, limit: 0});
    },
    "usage events of one request overwrite each other (Anthropic)": () => {
        let u = CU.startRound({});
        u = CU.addUsage(u, {type: "usage", input: 900, output: 1, cacheRead: 800});
        u = CU.addUsage(u, {type: "usage", output: 120});
        u = CU.startRound(u);
        u = CU.addUsage(u, {type: "usage", input: 1000, output: 1, cacheRead: 900});
        u = CU.addUsage(u, {type: "usage", output: 40});
        assert.deepStrictEqual([u.input, u.output, u.cacheRead], [1900, 160, 1700]);
    },
    "services that report whole steps add one event per step": () => {
        let u = CU.startRound({});
        u = CU.addUsage(u, {type: "usage", input: 10, output: 5, contextUsed: 15});
        u = CU.addUsage(u, {type: "usage", input: 20, output: 6, contextUsed: 40});
        assert.deepStrictEqual([u.input, u.output, u.contextUsed], [30, 11, 40]);
    },
};

let failed = 0;
for (const [name, fn] of Object.entries(tests)) {
    try {
        fn();
        console.log("ok   " + name);
    } catch (e) {
        failed++;
        console.log("FAIL " + name + "\n" + e.stack);
    }
}
process.exit(failed ? 1 : 0);
