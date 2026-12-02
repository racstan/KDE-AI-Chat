.pragma library

// Settings › Tools, "Check servers": what the tool bridge answered, as one row per server.

// names: the servers on the page; tools: [{name, server}]; errors: [{server, message}];
// text: {webName, toolsName, notWorking(message), count(n)} (translated by the page).
// Returns [{name, text, ok}]: each server with its tool count or its error, then the web tools
// (tools of no listed server) and errors that belong to no server.
function rows(names, tools, errors, text) {
    var out = [];
    var counts = {};
    var failed = {};
    var general = [];
    var web = 0;
    var i;
    // Replies come from a program: keep only the entries that are objects.
    tools = (Array.isArray(tools) ? tools : []).filter(function(t) { return t && typeof t === "object"; });
    errors = (Array.isArray(errors) ? errors : []).filter(function(e) { return e && typeof e === "object"; });
    for (i = 0; i < tools.length; i++) {
        var server = String(tools[i].server || "");
        if (names.indexOf(server) >= 0)
            counts[server] = (counts[server] || 0) + 1;
        else
            web++;
    }
    for (i = 0; i < errors.length; i++) {
        if (names.indexOf(errors[i].server) >= 0)
            failed[errors[i].server] = errors[i].message;
        else
            general.push(errors[i]);
    }
    for (i = 0; i < names.length; i++)
        out.push(failed[names[i]] !== undefined ? {"name": names[i], "text": text.notWorking(failed[names[i]]), "ok": false}
                                                : {"name": names[i], "text": text.count(counts[names[i]] || 0), "ok": true});
    if (web > 0)
        out.push({"name": text.webName, "text": text.count(web), "ok": true});
    for (i = 0; i < general.length; i++)
        out.push({"name": general[i].server || text.toolsName, "text": general[i].message, "ok": false});
    return out;
}

// Where a JSON.parse error points, in everyday words: text({where(line, column), plain}), or the
// plain sentence when the engine's message has no position.
function jsonProblem(message, text) {
    var m = /line (\d+) column (\d+)/i.exec(String(message || ""));
    return m ? text.where(m[1], m[2]) : text.plain;
}

// "" when the SearXNG address is fine (or empty), "invalid" otherwise: it has to be a web address
// (http or https) as checked by Security.validateHttpUrl, which is passed in as `validate`.
function searxProblem(address, validate) {
    var a = String(address || "").trim();
    return a === "" || validate(a) !== "" ? "" : "invalid";
}

// The entries of a JSON list that are strings.
function strings(list) {
    return (Array.isArray(list) ? list : []).filter(function(x) { return typeof x === "string"; });
}

// The server names whose entry can't be used: not an object, or neither a "command" text nor an
// http(s) "url" (stress finding 10: the JSON check used to count them as servers).
function unusable(servers) {
    var out = [];
    Object.keys(servers || {}).forEach(function(name) {
        var entry = servers[name];
        var ok = !!entry && typeof entry === "object" && !Array.isArray(entry)
            && ((typeof entry.command === "string" && entry.command.trim() !== "")
                || (typeof entry.url === "string" && /^https?:\/\/\S+$/i.test(entry.url.trim())));
        if (!ok)
            out.push(name);
    });
    return out;
}
