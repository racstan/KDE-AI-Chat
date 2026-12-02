// Tests for chat/SettingsOpen.js, run by tests/test_settings_open_js.py.
const fs = require("fs");
const path = require("path");
const assert = require("assert");
const src = fs.readFileSync(path.join(__dirname, "../../org.kde.plasma.kdeaichat/contents/ui/chat/SettingsOpen.js"), "utf8")
    .replace(".pragma library", "");
const M = new Function(src + "; return {open: open, allow: allow, GAP_MS: GAP_MS};")();

let triggered = 0;
const action = {trigger: function() { triggered++; }};

// The first request opens; a burst right after is ignored (stress findings 14-15).
assert.strictEqual(M.open(action, "7", 1000), true);
for (let t = 1001; t < 1000 + M.GAP_MS; t += 50)
    assert.strictEqual(M.open(action, "7", t), false);
assert.strictEqual(triggered, 1);
// After the gap it opens again.
assert.strictEqual(M.open(action, "7", 1000 + M.GAP_MS), true);
assert.strictEqual(triggered, 2);
// Another widget (another id) is not held back.
assert.strictEqual(M.open(action, "8", 1000 + M.GAP_MS + 1), true);
assert.strictEqual(triggered, 3);
// A clock that went back never locks Settings out.
assert.strictEqual(M.open(action, "7", 10), true);
// No action: nothing happens, and it doesn't count as an open.
assert.strictEqual(M.open(null, "9", 5000), false);
assert.strictEqual(M.open(action, "9", 5001), true);
console.log("settings_open ok");
