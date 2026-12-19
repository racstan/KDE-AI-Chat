.pragma library

// Settings › Tools (t6, audit T1): the MCP servers as a list of rows instead of raw JSON.
// The setting stays the usual "mcpServers" JSON (toolServers); these turn it into rows and
// back. A row: {name, kind: "program"|"web", command, args (text), env (text), url,
// headers (text), extra (the entry's other keys, kept as they were)}.
// Arguments are written like a shell line ("-y server '/my docs'"); env is KEY=value and
// headers are Name: value, one per line.

// The JSON text as rows; {ok, rows, message}. Empty text is no servers.
function toRows(text) {
    var source = String(text || "").trim();
    if (source === "")
        return {"ok": true, "rows": [], "message": ""};
    var data;
    try {
        data = JSON.parse(source);
    } catch (e) {
        return {"ok": false, "rows": [], "message": String(e.message || e)};
    }
    if (data && typeof data === "object" && data.mcpServers && typeof data.mcpServers === "object")
        data = data.mcpServers;
    if (!data || typeof data !== "object" || Array.isArray(data))
        return {"ok": false, "rows": [], "message": "not an object of servers"};
    var rows = [];
    for (var name in data) {
        var entry = data[name] && typeof data[name] === "object" && !Array.isArray(data[name]) ? data[name] : {};
        var kind = entry.url !== undefined && entry.command === undefined ? "web" : "program";
        // The keys the form shows for this kind; everything else (also a program's url) is kept.
        var owned = kind === "web" ? ["url", "headers"] : ["command", "args", "env"];
        var extra = {};
        for (var key in entry) {
            if (owned.indexOf(key) < 0)
                extra[key] = entry[key];
        }
        rows.push({
            "name": name,
            "kind": kind,
            "command": String(entry.command || ""),
            "args": joinArgs(Array.isArray(entry.args) ? entry.args : []),
            "env": pairsText(entry.env, "="),
            "url": String(entry.url || ""),
            "headers": pairsText(entry.headers, ": "),
            "extra": extra
        });
    }
    return {"ok": true, "rows": rows, "message": ""};
}

// The name each row is saved under: its own, or for an empty or repeated name one made
// unique ("server", "name-2"), so no server is ever dropped or overwritten.
function savedNames(rows) {
    var taken = {};
    var names = [];
    for (var i = 0; i < (rows || []).length; i++) {
        var base = String(rows[i].name || "").trim() || "server";
        var name = base;
        for (var n = 2; taken[name]; n++)
            name = base + "-" + n;
        taken[name] = true;
        names.push(name);
    }
    return names;
}

// The rows as the setting's JSON text ("" for none).
function toJson(rows) {
    var out = {};
    var names = savedNames(rows);
    var count = 0;
    for (var i = 0; i < (rows || []).length; i++) {
        var row = rows[i];
        var name = names[i];
        var entry = {};
        // The kept keys first, so the form's own fields win. A "type" that says the other
        // kind (after "Runs as" was switched) would make the server fail, so it goes.
        var extra = row.extra || {};
        for (var key in extra) {
            if (key === "type" && (row.kind === "web") === (String(extra.type) === "stdio"))
                continue;
            if (row.kind === "web" && ["command", "args", "env"].indexOf(key) >= 0)
                continue;
            entry[key] = extra[key];
        }
        if (row.kind === "web") {
            entry.url = String(row.url || "").trim();
            var headers = parsePairs(row.headers, ":");
            if (Object.keys(headers).length > 0)
                entry.headers = headers;
        } else {
            entry.command = String(row.command || "").trim();
            var args = splitArgs(row.args);
            if (args.length > 0)
                entry.args = args;
            var env = parsePairs(row.env, "=");
            if (Object.keys(env).length > 0)
                entry.env = env;
        }
        out[name] = entry;
        count++;
    }
    return count === 0 ? "" : JSON.stringify(out, null, 2);
}

// A new row with a name not used yet.
function newRow(rows) {
    var taken = {};
    for (var i = 0; i < (rows || []).length; i++)
        taken[rows[i].name] = true;
    var name = "server";
    for (var n = 2; taken[name]; n++)
        name = "server-" + n;
    return {"name": name, "kind": "program", "command": "", "args": "", "env": "", "url": "", "headers": "", "extra": {}};
}

// A line of arguments as a list: spaces split, '...' and "..." keep spaces, \ escapes in "...".
function splitArgs(text) {
    var s = String(text || "");
    var args = [];
    var current = "";
    var inWord = false;
    var quote = "";
    for (var i = 0; i < s.length; i++) {
        var c = s[i];
        if (quote === "'") {
            if (c === "'") quote = ""; else current += c;
        } else if (quote === "\"") {
            if (c === "\\" && i + 1 < s.length && (s[i + 1] === "\"" || s[i + 1] === "\\")) { current += s[++i]; }
            else if (c === "\"") quote = "";
            else current += c;
        } else if (c === "'" || c === "\"") {
            quote = c;
            inWord = true;
        } else if (/\s/.test(c)) {
            if (inWord) { args.push(current); current = ""; inWord = false; }
        } else {
            current += c;
            inWord = true;
        }
    }
    if (inWord)
        args.push(current);
    return args;
}

// The list back as one line; an argument with spaces or quotes is quoted.
function joinArgs(args) {
    return args.map(function(a) {
        a = String(a);
        if (a !== "" && !/[\s'"\\]/.test(a))
            return a;
        return a.indexOf("'") < 0 ? "'" + a + "'" : "\"" + a.replace(/(["\\])/g, "\\$1") + "\"";
    }).join(" ");
}

// {KEY: value} as lines "KEY<sep>value".
function pairsText(object, separator) {
    if (!object || typeof object !== "object")
        return "";
    return Object.keys(object).map(function(k) { return k + separator + String(object[k]); }).join("\n");
}

// Lines "KEY<sep>value" as an object; lines without the separator are left out.
function parsePairs(text, separator) {
    var out = {};
    String(text || "").split("\n").forEach(function(line) {
        var at = line.indexOf(separator);
        if (at <= 0)
            return;
        var key = line.substring(0, at).trim();
        if (key !== "")
            out[key] = line.substring(at + separator.length).trim();
    });
    return out;
}

// One line about a row for its summary: the program and arguments, or the address.
function summary(row) {
    if (row.kind === "web")
        return String(row.url || "");
    return (String(row.command || "") + " " + String(row.args || "")).trim();
}
