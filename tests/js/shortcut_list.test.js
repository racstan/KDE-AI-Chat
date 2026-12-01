// Tests for chat/ShortcutList.js (the chat shortcuts and their overrides), run by tests/test_shortcut_list_js.py.
"use strict";
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");
const path = require("path");

const src = fs.readFileSync(path.join(__dirname, "../../org.kde.plasma.kdeaichat/contents/ui/chat/ShortcutList.js"), "utf8")
    .replace(/^\s*\.pragma\s+library\s*$/m, "");
const ctx = {};
vm.runInNewContext(src + "\nthis.exports = {shortcuts, keysFor, withKeys, normalize, eventKeys, matches, clashes, parseOverrides};", ctx);
const S = ctx.exports;
const plain = x => JSON.parse(JSON.stringify(x));
const CTRL = 0x04000000, SHIFT = 0x02000000, ALT = 0x08000000;

// keysFor: default, override (JSON text or object), blank or broken overrides
assert.strictEqual(S.keysFor("newChat"), "Ctrl+N");
assert.strictEqual(S.keysFor("newChat", ""), "Ctrl+N");
assert.strictEqual(S.keysFor("newChat", "{not json"), "Ctrl+N");
assert.strictEqual(S.keysFor("newChat", "[1]"), "Ctrl+N");
assert.strictEqual(S.keysFor("newChat", '{"newChat":"Ctrl+Alt+N"}'), "Ctrl+Alt+N");
assert.strictEqual(S.keysFor("newChat", {newChat: "Ctrl+Alt+N"}), "Ctrl+Alt+N");
assert.strictEqual(S.keysFor("newChat", {newChat: ""}), "Ctrl+N");
assert.strictEqual(S.keysFor("history", '{"newChat":"Ctrl+Alt+N"}'), "Ctrl+H");
assert.strictEqual(S.keysFor("nope"), "");

// withKeys: set, back to default drops the entry, empty result is ""
assert.strictEqual(S.withKeys("", "newChat", "Ctrl+Alt+N"), '{"newChat":"Ctrl+Alt+N"}');
assert.strictEqual(S.withKeys('{"newChat":"Ctrl+Alt+N"}', "newChat", "ctrl+n"), "");
assert.strictEqual(S.withKeys('{"newChat":"Ctrl+Alt+N"}', "newChat", ""), "");
assert.deepStrictEqual(plain(JSON.parse(S.withKeys('{"newChat":"Ctrl+Alt+N"}', "history", "Ctrl+K"))), {newChat: "Ctrl+Alt+N", history: "Ctrl+K"});

// normalize
assert.strictEqual(S.normalize("shift+ctrl+n"), "Ctrl+Shift+N");
assert.strictEqual(S.normalize("PageUp"), "PgUp");
assert.strictEqual(S.normalize("Ctrl+PageDown"), "Ctrl+PgDown");
assert.strictEqual(S.normalize("Escape"), "Esc");
assert.strictEqual(S.normalize("Ctrl+,"), "Ctrl+,");
assert.strictEqual(S.normalize("Ctrl++"), "Ctrl++");
assert.strictEqual(S.normalize(""), "");

// eventKeys / matches (Qt key numbers)
assert.strictEqual(S.eventKeys(0x01000013, 0), "Up");
assert.strictEqual(S.eventKeys(0x51, CTRL), "Ctrl+Q");
assert.strictEqual(S.eventKeys(0x4e, CTRL | SHIFT), "Ctrl+Shift+N");
assert.strictEqual(S.eventKeys(0x2c, CTRL), "Ctrl+,");
assert.strictEqual(S.eventKeys(0x01000030, 0), "F1");
assert.strictEqual(S.eventKeys(0x01000021, CTRL), "");
assert.ok(S.matches(0x01000013, 0, "Up"));
assert.ok(!S.matches(0x01000013, SHIFT, "Up"));
assert.ok(S.matches(0x01000013, 0x20000000, "Up"), "the keypad flag is ignored");
assert.ok(S.matches(0x51, CTRL, "Ctrl+Q"));
assert.ok(!S.matches(0x51, CTRL | ALT, "Ctrl+Q"));
assert.ok(S.matches(0x01000016, 0, "PageUp"));
assert.ok(S.matches(0x4b, CTRL, "ctrl+k"));

// clashes
assert.deepStrictEqual(plain(S.clashes("")), []);
assert.deepStrictEqual(plain(S.clashes({history: "Ctrl+N"})), [{id: "history", kind: "duplicate", other: "newChat", key: "Ctrl+N"}]);
assert.deepStrictEqual(plain(S.clashes({newChat: "Enter"})), [{id: "newChat", kind: "reserved", other: "", key: "Enter"}]);
assert.deepStrictEqual(plain(S.clashes({newChat: "ctrl+return"})), [{id: "newChat", kind: "reserved", other: "", key: "Ctrl+Enter"}]);
assert.deepStrictEqual(plain(S.clashes({newChat: "/"})), [{id: "newChat", kind: "reserved", other: "", key: "/"}]);
// the browsing keys keep their own defaults; moving one onto another's key is a duplicate
assert.deepStrictEqual(plain(S.clashes({browseUp: "PgDown"})).map(c => c.kind + ":" + c.id + ":" + c.other), ["reserved:browseUp:", "duplicate:latestMessage:browseUp"]);
// a default key taken by another shortcut is a reserved clash and a duplicate
assert.deepStrictEqual(plain(S.clashes({newChat: "Up"})).map(c => c.kind + ":" + c.id), ["reserved:newChat", "duplicate:browseUp"]);
// the input's text-editing keys are reserved
assert.deepStrictEqual(plain(S.clashes({newChat: "ctrl+c"})), [{id: "newChat", kind: "reserved", other: "", key: "Ctrl+C"}]);
assert.deepStrictEqual(plain(S.clashes({history: "Ctrl+Shift+Z"})), [{id: "history", kind: "reserved", other: "", key: "Ctrl+Shift+Z"}]);
console.log("ok");
