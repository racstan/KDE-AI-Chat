// Tests for chat/SideChats.js (the pure side chat logic), run by tests/test_side_chats.py.
"use strict";
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");
const path = require("path");

const src = fs.readFileSync(path.join(__dirname, "../../org.kde.plasma.kdeaichat/contents/ui/chat/SideChats.js"), "utf8")
    .replace(/^\s*\.pragma\s+library\s*$/m, "");
const ctx = {};
vm.runInNewContext(src + "\nthis.exports = {newId, indexOfMessage, contextUpTo, requestMessages, forAnchor, find, upsert, remove, pruneAnchors, anchorLabel, offered};", ctx);
const S = ctx.exports;
const plain = x => JSON.parse(JSON.stringify(x));

const chat = [
    {id: "m1", role: "user", content: "one"},
    {id: "m2", role: "assistant", content: "two"},
    {id: "m3", role: "error", content: "boom"},
    {id: "m4", role: "user", content: "three"},
    {id: "m5", role: "assistant", content: "four"},
];

const tests = {
    context_stops_at_the_anchor_and_keeps_only_talk() {
        assert.deepStrictEqual(plain(S.contextUpTo(chat, "m2")).map(m => m.id), ["m1", "m2"]);
        assert.deepStrictEqual(plain(S.contextUpTo(chat, "m4")).map(m => m.id), ["m1", "m2", "m4"]);
        assert.deepStrictEqual(plain(S.contextUpTo(chat, "m5")).length, 4);
    },
    context_is_empty_without_the_anchor() {
        assert.deepStrictEqual(plain(S.contextUpTo(chat, "gone")), []);
        assert.deepStrictEqual(plain(S.contextUpTo(chat, "")), []);
        assert.deepStrictEqual(plain(S.contextUpTo(null, "m1")), []);
    },
    request_is_context_then_side_messages() {
        const side = [{role: "user", content: "why?"}, {role: "assistant", content: ""}, {role: "assistant", content: "because"}];
        const out = plain(S.requestMessages(chat, "m2", side));
        assert.deepStrictEqual(out.map(m => m.content), ["one", "two", "why?", "because"]);
        // The parent's list is not touched.
        assert.strictEqual(chat.length, 5);
    },
    for_anchor_find_upsert_remove() {
        const a = {id: "a", anchorId: "m1", messages: []}, b = {id: "b", anchorId: "m2", messages: []};
        let list = S.upsert(S.upsert([], a), b);
        assert.deepStrictEqual(S.forAnchor(list, "m1").map(s => s.id), ["a"]);
        list = S.upsert(list, {id: "a", anchorId: "m1", messages: [{role: "user", content: "x"}]});
        assert.strictEqual(list.length, 2);
        assert.strictEqual(S.find(list, "a").messages.length, 1);
        assert.deepStrictEqual(S.remove(list, "a").map(s => s.id), ["b"]);
        assert.strictEqual(S.find(list, "zzz"), null);
    },
    pruning_drops_side_chats_whose_message_is_gone() {
        const list = [{id: "a", anchorId: "m1"}, {id: "b", anchorId: "m5"}, {id: "c", anchorId: "m9"}];
        assert.deepStrictEqual(S.pruneAnchors(list, chat).map(s => s.id), ["a", "b"]);
        assert.deepStrictEqual(S.pruneAnchors(list, chat.slice(0, 2)).map(s => s.id), ["a"]);
        assert.deepStrictEqual(S.pruneAnchors(list, []), []);
    },
    offered_only_in_a_plain_direct_chat_with_the_switch_on() {
        assert.strictEqual(S.offered({}, {}), true);
        assert.strictEqual(S.offered({sideChatsEnabled: true}, {}), true);
        assert.strictEqual(S.offered({sideChatsEnabled: false}, {}), false);
        for (const k of ["openCode", "pi", "agUi", "incognito"])
            assert.strictEqual(S.offered({}, {[k]: true}), false, k);
    },
    label_is_one_short_line() {
        assert.strictEqual(S.anchorLabel({content: "a\n\n  b"}), "a b");
        assert.strictEqual(S.anchorLabel({content: "x".repeat(100)}, 10), "xxxxxxxxx…");
        assert.strictEqual(S.anchorLabel({content: "For food:\n\n- **Mercado** (`lunch`)\n## Next\n1. *Sintra*"}), "For food: Mercado (lunch) Next Sintra");
    },
    ids_differ() {
        assert.notStrictEqual(S.newId(1, 0.1), S.newId(1, 0.2));
    },
};

let failed = 0;
for (const [name, fn] of Object.entries(tests)) {
    try { fn(); console.log("PASS " + name); }
    catch (e) { failed++; console.log("FAIL " + name + "\n  " + (e.stack || e).toString().split("\n").slice(0, 4).join("\n  ")); }
}
process.exit(failed ? 1 : 0);
