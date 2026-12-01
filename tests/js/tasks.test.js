// Tests for chat/Tasks.js (list order, counts, what changed, elapsed time, /task argument), run by tests/test_tasks_js.py.
"use strict";
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");
const path = require("path");

const src = fs.readFileSync(path.join(__dirname, "../../org.kde.plasma.kdeaichat/contents/ui/chat/Tasks.js"), "utf8")
    .replace(/^\s*\.pragma\s+library\s*$/m, "");
const ctx = {};
vm.runInNewContext(src + "\nthis.T = {isActive, canStop, canRetry, canRemove, sorted, counts, elapsed, detailLine, changes, commandArg, STATE_LABELS};", ctx);
const T = ctx.T;
const json = v => JSON.parse(JSON.stringify(v));

const t = (id, state, extra) => Object.assign({id, state, title: id, createdAt: 1}, extra || {});

// Active tasks first, needs you before running before waiting; then failed, done, stopped; newest first within a group.
const order = T.sorted([t("a", "done", {createdAt: 5}), t("b", "queued"), t("c", "needs_you"), t("d", "running"),
                        t("e", "failed"), t("f", "stopped"), t("g", "done", {createdAt: 9})]);
assert.deepStrictEqual(json(order.map(x => x.id)), ["c", "d", "b", "e", "g", "a", "f"]);

// What can be done with a task.
assert.ok(T.canStop(t("a", "running")) && T.canStop(t("a", "needs_you")) && T.canStop(t("a", "queued")));
assert.ok(!T.canStop(t("a", "done")) && !T.canRetry(t("a", "running")) && T.canRetry(t("a", "failed")));
assert.ok(T.canRemove(t("a", "stopped")) && !T.canRemove(t("a", "queued")) && !T.canRemove(null));

// Counts for the badge.
assert.deepStrictEqual(json(T.counts([t("a", "running"), t("b", "needs_you"), t("c", "done")])), {active: 2, needs: 1, total: 3});
assert.deepStrictEqual(json(T.counts([])), {active: 0, needs: 0, total: 0});

// Elapsed time: running tasks count to `now`, ended ones to their end.
assert.strictEqual(T.elapsed(t("a", "running", {startedAt: 100}), 130), "30 s");
assert.strictEqual(T.elapsed(t("a", "running", {startedAt: 100}), 100 + 5 * 60), "5 min");
assert.strictEqual(T.elapsed(t("a", "done", {startedAt: 100, endedAt: 100 + 3905}), 99999), "1 h 05 min");
assert.strictEqual(T.elapsed(t("a", "queued", {startedAt: 0}), 500), "");

// The line under the title.
assert.strictEqual(T.detailLine(t("a", "failed", {error: "no key"})), "no key");
assert.strictEqual(T.detailLine(t("a", "stopped", {statusText: "Stopped by you."})), "Stopped by you.");
assert.strictEqual(T.detailLine(t("a", "done", {result: "Use\n  Iosevka."})), "Use Iosevka.");
assert.strictEqual(T.detailLine(t("a", "running", {lastActivity: "Using fetch_url"})), "Using fetch_url");

// Changes between two reads: who needs the user, who ended.
const before = [t("a", "running"), t("b", "running"), t("c", "done")];
const after = [t("a", "needs_you"), t("b", "done"), t("c", "done"), t("n", "failed")];
const c = json(T.changes(before, after));
assert.deepStrictEqual(c.needs.map(x => x.id), ["a"]);
assert.deepStrictEqual(c.ended.map(x => x.id), ["b"], "a task that was already done, or is new, is not 'ended'");

// /task argument.
assert.deepStrictEqual(json(T.commandArg("  research fonts  ")), {ok: true, request: "research fonts"});
assert.deepStrictEqual(json(T.commandArg("   ")), {ok: false});
assert.deepStrictEqual(json(T.commandArg(undefined)), {ok: false});

// Every state has a label to translate.
["queued", "running", "needs_you", "done", "failed", "stopped"].forEach(s => assert.ok(T.STATE_LABELS[s], s));
console.log("ok");
