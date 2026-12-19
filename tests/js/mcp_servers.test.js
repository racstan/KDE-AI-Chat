// Tests for config/McpServers.js (t6), run by tests/test_mcp_servers_js.py.
"use strict";
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");
const path = require("path");

const src = fs.readFileSync(path.join(__dirname, "../../org.kde.plasma.kdeaichat/contents/ui/config/McpServers.js"), "utf8")
    .replace(/^\s*\.pragma\s+library\s*$/m, "");
const ctx = {};
vm.runInNewContext(src + "\nthis.exports = {toRows, toJson, newRow, splitArgs, joinArgs, parsePairs, summary};", ctx);
const M = ctx.exports;
const plain = x => JSON.parse(JSON.stringify(x));

// Empty and broken text.
assert.deepStrictEqual(plain(M.toRows("")), {ok: true, rows: [], message: ""});
assert.strictEqual(M.toRows("{ nope").ok, false);
assert.strictEqual(M.toRows("[1]").ok, false);
assert.strictEqual(M.toJson([]), "");

// A program and a web server, with the keys the list does not show kept.
const json = {
    files: {command: "npx", args: ["-y", "@modelcontextprotocol/server-filesystem", "/home/me/my docs"], env: {TOKEN: "a=b"}, timeout: 30},
    web: {url: "https://mcp.example.com/sse", headers: {Authorization: "Bearer x"}}
};
const parsed = M.toRows(JSON.stringify(json));
assert.ok(parsed.ok);
assert.strictEqual(parsed.rows.length, 2);
assert.strictEqual(parsed.rows[0].kind, "program");
assert.strictEqual(parsed.rows[0].args, "-y @modelcontextprotocol/server-filesystem '/home/me/my docs'");
assert.strictEqual(parsed.rows[0].env, "TOKEN=a=b");
assert.strictEqual(parsed.rows[1].kind, "web");
assert.strictEqual(parsed.rows[1].headers, "Authorization: Bearer x");
assert.strictEqual(M.summary(parsed.rows[1]), "https://mcp.example.com/sse");
assert.deepStrictEqual(JSON.parse(M.toJson(parsed.rows)), json, "the round trip keeps everything");

// The Claude Desktop shape {"mcpServers": {...}} is read too.
assert.strictEqual(M.toRows(JSON.stringify({mcpServers: json})).rows.length, 2);

// Arguments like a shell line.
assert.deepStrictEqual(plain(M.splitArgs(`-y  "a b" 'c "d"' e\\f "g\\"h"`)), ["-y", "a b", "c \"d\"", "e\\f", "g\"h"]);
assert.deepStrictEqual(plain(M.splitArgs("'' x")), ["", "x"]);
for (const list of [["a b", "it's", "q\"x", "back\\slash", ""], ["plain"]])
    assert.deepStrictEqual(plain(M.splitArgs(M.joinArgs(list))), list, JSON.stringify(list));

// Pairs: lines without the separator are left out.
assert.deepStrictEqual(plain(M.parsePairs("A=1\nnot a pair\n B = 2 \n=x", "=")), {A: "1", B: "2"});

// New rows get a free name; rows without a name are not saved.
const rows = [M.newRow([])];
assert.strictEqual(rows[0].name, "server");
assert.strictEqual(M.newRow(rows).name, "server-2");
rows.push(Object.assign(M.newRow(rows), {name: "  "}));
rows[0].command = "my-server";
assert.deepStrictEqual(JSON.parse(M.toJson(rows)), {server: {command: "my-server"}});

console.log("mcp servers ok");
