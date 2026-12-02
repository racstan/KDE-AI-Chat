// Tests for chat/ChartSpec.js, run by tests/test_chart_spec.py.
"use strict";
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");
const path = require("path");

const file = path.join(__dirname, "../../org.kde.plasma.kdeaichat/contents/ui/chat/ChartSpec.js");
const ctx = {};
vm.runInNewContext(fs.readFileSync(file, "utf8").replace(/^\s*\.pragma\s+library\s*$/m, "") + "\nthis.exports = {parse, axis, short, slices, color};", ctx);
const C = ctx.exports;
const plain = x => JSON.parse(JSON.stringify(x));
const spec = o => JSON.stringify(o);
const bar = {"type": "bar", "title": "Sales", "labels": ["Q1", "Q2"], "series": [{"name": "2025", "values": [3, 5]}]};

const tests = {
    valid_bar_is_kept() {
        const r = C.parse(spec(bar));
        assert.strictEqual(r.ok, true);
        assert.deepStrictEqual(plain(r.spec), bar);
    },
    labels_default_to_numbers() {
        const r = C.parse(spec({"type": "line", "series": [{"values": [1, 2, 3]}]}));
        assert.deepStrictEqual(plain(r.spec.labels), ["1", "2", "3"]);
        assert.strictEqual(r.spec.title, "");
    },
    invalid_specs() {
        for (const text of ["", "nope", "[]", "null", "{}", spec({"type": "radar", "series": [{"values": [1]}]}),
                            spec({"type": "bar"}), spec({"type": "bar", "series": []}),
                            spec({"type": "bar", "series": [{"values": []}]}),
                            spec({"type": "bar", "series": [{"values": ["a"]}]}),
                            '{"type":"bar","series":[{"values":[1e999]}]}',
                            spec({"type": "bar", "series": [{"values": [null]}]}),
                            spec({"type": "bar", "labels": ["a"], "series": [{"values": [1, 2]}]}),
                            spec({"type": "bar", "series": [{"values": [1, 2]}, {"values": [1]}]}),
                            spec({"type": "bar", "title": {"x": 1}, "series": [{"values": [1]}]}),
                            spec({"type": "pie", "series": [{"values": [0, 0]}]}),
                            spec({"type": "pie", "series": [{"values": [-1, 2]}]})])
            assert.strictEqual(C.parse(text).ok, false, text);
        assert.strictEqual(C.parse(5).ok, false);
        assert.strictEqual(C.parse(undefined).ok, false);
    },
    caps() {
        const many = n => Array.from({length: n}, (_, i) => i);
        assert.strictEqual(C.parse(spec({"type": "line", "series": [{"values": many(200)}]})).ok, true);
        assert.strictEqual(C.parse(spec({"type": "line", "series": [{"values": many(201)}]})).ok, false);
        const series = n => Array.from({length: n}, () => ({"values": [1, 2]}));
        assert.strictEqual(C.parse(spec({"type": "bar", "series": series(12)})).ok, true);
        assert.strictEqual(C.parse(spec({"type": "bar", "series": series(13)})).ok, false);
        assert.strictEqual(C.parse("{" + " ".repeat(30000) + "}").ok, false);
        const long = C.parse(spec({"type": "bar", "title": "x".repeat(500), "series": [{"values": [1]}]}));
        assert.strictEqual(long.spec.title.length, 120);
    },
    pie_uses_first_series() {
        const r = C.parse(spec({"type": "pie", "labels": ["a", "b"], "series": [{"values": [1, 3]}, {"values": [9, 9]}]}));
        assert.strictEqual(r.spec.series.length, 1);
        assert.deepStrictEqual(plain(C.slices(r.spec).map(s => s.fraction)), [0.25, 0.75]);
    },
    axis_is_round() {
        assert.deepStrictEqual(plain(C.axis(C.parse(spec(bar)).spec, true)), {"min": 0, "max": 5, "step": 1, "ticks": [0, 1, 2, 3, 4, 5]});
        const a = C.axis({"series": [{"values": [12, 87]}]}, false);
        assert.strictEqual(a.min, 0);
        assert.strictEqual(a.max, 100);
        const flat = C.axis({"series": [{"values": [5, 5]}]}, false);
        assert.ok(flat.max > flat.min);
        const neg = C.axis({"series": [{"values": [-4, 3]}]}, true);
        assert.ok(neg.min <= -4 && neg.max >= 3 && neg.ticks.indexOf(0) >= 0);
    },
    short_numbers() {
        assert.strictEqual(C.short(12), "12");
        assert.strictEqual(C.short(0.25), "0.25");
        assert.strictEqual(C.short(12000), "12k");
        assert.strictEqual(C.short(2500000), "2.5M");
        assert.strictEqual(C.short(0.333333), "0.33");
    },
};

let failed = 0;
for (const [name, fn] of Object.entries(tests)) {
    try { fn(); console.log("ok", name); } catch (e) { failed++; console.log("FAIL", name, e.message); }
}
process.exit(failed ? 1 : 0);
