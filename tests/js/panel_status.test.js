// Tests for chat/PanelStatus.js (priority and clearing rules), run by tests/test_panel_status.py.
"use strict";
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");
const path = require("path");

const src = fs.readFileSync(path.join(__dirname, "../../org.kde.plasma.kdeaichat/contents/ui/chat/PanelStatus.js"), "utf8")
    .replace(/^\s*\.pragma\s+library\s*$/m, "");
const ctx = {};
vm.runInNewContext(src + "\nthis.P = {create, requestOpened, requestResolved, runStarted, runEnded, replyFinished, failed, opened, forget, current, subject, isIncognito};", ctx);
const P = ctx.P;
const kind = s => JSON.parse(JSON.stringify(P.current(s))).kind;

let s = P.create();
assert.strictEqual(kind(s), "idle");

// Priority: needs > error > working > reply.
s = P.replyFinished(s, "a", false);
assert.strictEqual(kind(s), "reply");
s = P.runStarted(s, "b");
assert.strictEqual(kind(s), "working", "working beats a new reply");
s = P.failed(s, "c", false);
assert.strictEqual(kind(s), "error", "error beats working");
s = P.requestOpened(s, "b", "perm1");
assert.strictEqual(kind(s), "needs", "needs beats error");
assert.strictEqual(P.current(s).chatId, "b");

// Resolving drops back one level at a time.
s = P.requestResolved(s, "perm1");
assert.strictEqual(kind(s), "error");
s = P.opened(s, "c");
assert.strictEqual(kind(s), "working", "opening the chat clears its error");
s = P.runEnded(s, "b");
assert.strictEqual(kind(s), "reply");
s = P.opened(s, "a");
assert.strictEqual(kind(s), "idle", "opening the chat clears its new reply");

// Opening another chat does not clear this one.
s = P.replyFinished(P.create(), "a", false);
assert.strictEqual(kind(P.opened(s, "b")), "reply");

// Seen at once: nothing to come back for.
assert.strictEqual(kind(P.replyFinished(P.create(), "a", true)), "idle");
assert.strictEqual(kind(P.failed(P.create(), "a", true)), "idle");

// A new run in a chat ends its unseen error; an ended run drops its open cards.
s = P.runStarted(P.failed(P.create(), "a", false), "a");
assert.strictEqual(kind(s), "working");
s = P.runEnded(P.requestOpened(P.create(), "a", "q1"), "a");
assert.strictEqual(kind(s), "idle");
s = P.runEnded(P.requestOpened(P.create(), "a", "q1"), "b");
assert.strictEqual(kind(s), "needs", "another chat's run ending keeps the card");

// A deleted chat leaves nothing behind.
s = P.forget(P.requestOpened(P.failed(P.create(), "a", false), "a", "p"), "a");
assert.strictEqual(kind(s), "idle");

// States are not changed in place.
const base = P.create();
P.replyFinished(base, "a", false);
assert.strictEqual(kind(base), "idle");

// Incognito chats count, but their name never shows.
s = P.replyFinished(P.create(), "s-incognito-1", false);
assert.strictEqual(kind(s), "reply");
assert.strictEqual(P.subject("s-incognito-1", "Secret plans"), "");
assert.strictEqual(P.subject("s-1", " Plans "), "Plans");
console.log("panel_status: ok");
