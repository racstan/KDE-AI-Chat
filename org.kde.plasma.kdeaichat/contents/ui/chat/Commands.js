.pragma library

// Slash commands of the message box. Typing "/" lists the built-in commands
// first, then the prompt templates (PromptTemplates.js). Plain functions, so
// tests run them in node.
//
// In a Pi chat Pi's own commands (extensions, skills) follow (chat/PiExtensions.qml): those
// ARE sent, as typed, and Pi runs them.
//
// A built-in command is never sent to the model: Enter on a line that is a
// command runs it. Anything else that starts with "/" is ordinary text: a
// template ("/name rest" expands, see PromptTemplates.expand) or, when it
// matches no command or template, a normal message ("/etc/hosts?" is sent as
// typed). A command is a SINGLE line "/name" or "/name argument"; text that
// continues on another line is a message. A built-in wins over a template
// of the same name.
//
//   /model [name]               change this chat's model (no name: open the picker)
//   /variant [name]             change this chat's variant (only listed when
//                               the model has variants)
//   /new                        start a new chat
//   /mode <direct|opencode|pi|agui>  the mode of NEW chats only; the open chat keeps its mode
//   /image <prompt>             make a picture with the default image service (direct chats only)
//   /remember <text>            save a memory for every chat; "/remember chat: <text>" for this
//                               chat only, "/remember project: <text>" for its project
//   /memories [question]        send all memories with this question (or with the next message),
//                               not only the ones that match it
//   /task <what to do>          runs the job as a background task (Tasks list), only while the feature is on
//   /watch <url> [changed | below <price> [text before it] | appears <text>]
//                               fills the form for a web page watch (Settings › Schedules › Watches);
//                               never adds one by itself. Listed only while "Watch web pages" is on.

var MODES = ["direct", "opencode", "pi", "agui", "acp"];

// name, argument hint ("" = takes none) and the description shown in the
// list (plain English: the QML passes it through i18n() with the same text).
var COMMANDS = [
    {"name": "model", "args": "[name]", "description": "Change this chat's model"},
    {"name": "variant", "args": "[name]", "description": "Change this chat's variant (reasoning level)", "needsVariants": true},
    {"name": "new", "args": "", "description": "Start a new chat"},
    {"name": "mode", "args": "<direct|opencode|pi>", "description": "Mode for NEW chats only; this chat keeps its mode"},
    {"name": "image", "args": "<prompt>", "description": "Make a picture with the default image service"},
    {"name": "remember", "args": "<text>", "description": "Save a memory for every chat"},
    {"name": "memories", "args": "[question]", "description": "Send all your memories with this question"},
    {"name": "watch", "args": "<url> [changed|below <price>|appears <text>]", "description": "Watch a web page for a change, a price or a text", "needsWatches": true},
    {"name": "task", "args": "<what to do>", "description": "Run a job as a background task", "needsTasks": true}
];

// The argument of /watch: {ok: true, draft: {url, kind, threshold?, anchor?, needle?}} or {ok: false, problem}
// where problem is "url", "kind", "price" or "text". "/watch <url>" watches for a change.
function watchArg(arg) {
    var match = /^(\S+)(?:\s+(.*))?$/.exec(String(arg || "").trim());
    if (!match || !/^https?:\/\/[^\s\/]+/i.test(match[1]))
        return {"ok": false, "problem": "url"};
    var draft = {"url": match[1], "kind": "changed"};
    var rest = (match[2] || "").trim();
    var word = /^(\S+)\s*(.*)$/.exec(rest);
    if (!word)
        return {"ok": true, "draft": draft};
    var kind = word[1].toLowerCase();
    var tail = word[2].trim();
    if (kind === "changed" && tail === "")
        return {"ok": true, "draft": draft};
    if (kind === "below") {
        var price = /^(\d+(?:[.,]\d+)?)\s*(.*)$/.exec(tail);
        if (!price)
            return {"ok": false, "problem": "price"};
        draft.kind = "below";
        draft.threshold = price[1].replace(",", ".");
        draft.anchor = price[2].trim();
        return {"ok": true, "draft": draft};
    }
    if (kind === "appears") {
        if (tail === "")
            return {"ok": false, "problem": "text"};
        draft.kind = "appears";
        draft.needle = tail;
        return {"ok": true, "draft": draft};
    }
    return {"ok": false, "problem": "kind"};
}

// The argument of /remember: {scope: "all"|"chat"|"project", text}. A
// leading "chat:" or "project:" picks the scope.
function rememberArg(arg) {
    var match = /^(chat|project|all)\s*:\s*/i.exec(arg || "");
    return match ? {"scope": match[1].toLowerCase(), "text": arg.substring(match[0].length).trim()}
                 : {"scope": "all", "text": String(arg || "").trim()};
}

function find(name) {
    for (var i = 0; i < COMMANDS.length; i++) {
        if (COMMANDS[i].name === name)
            return COMMANDS[i];
    }
    return null;
}

// "/name arg" (one line) -> {name, arg, spaced}; null for any other text.
function parse(text) {
    if (!text || text.charAt(0) !== "/" || /\n/.test(text))
        return null;
    var space = text.indexOf(" ");
    var name = text.substring(1, space > -1 ? space : text.length);
    if (name === "" || /\s/.test(name))
        return null;
    return {"name": name, "arg": space > -1 ? text.substring(space + 1).trim() : "", "spaced": space > -1};
}

// The built-in command a line is: {command, arg}; null when it is not one
// (so it is a message to send).
function resolve(text) {
    var parsed = parse((text || "").trim());
    var command = parsed ? find(parsed.name) : null;
    return command ? {"command": command, "arg": parsed.arg} : null;
}

// Items whose name equals, starts with, then contains `query` (case-insensitive).
function rank(items, query, nameOf) {
    var q = query.toLowerCase();
    var exact = [];
    var starts = [];
    var contains = [];
    for (var i = 0; i < items.length; i++) {
        var n = nameOf(items[i]).toLowerCase();
        if (n === q && q !== "")
            exact.push(items[i]);
        else if (n.indexOf(q) === 0)
            starts.push(items[i]);
        else if (n.indexOf(q) > 0)
            contains.push(items[i]);
    }
    return exact.concat(starts, contains);
}

// What the list under the input shows for `text`. Entries:
// {kind: "command"|"template"|"agent"|"option"|"notice", name, usage, description, insert},
// where `insert` is what Tab puts in the box. ctx: {hasVariants, models: [id],
// variants: [id], agentCommands: [{name, description}], perChat}: the options of /model, /variant and /mode follow the
// command. With perChat false a chat can't have its own model or variant, so
// /model and /variant list nothing but one "perChatOff" notice saying so.
function suggest(text, templates, ctx) {
    ctx = ctx || {};
    if (!text || text.charAt(0) !== "/")
        return [];
    var parsed = parse(text);
    if (parsed && parsed.spaced) {
        var command = find(parsed.name);
        var pool = !command ? null : command.name === "model" ? ctx.models
            : command.name === "variant" ? ctx.variants : command.name === "mode" ? MODES.filter(function(m) { return (m !== "agui" || ctx.agUi === true) && (m !== "acp" || ctx.acp === true); }) : null;
        if (!pool)
            return [];
        if (ctx.perChat === false && (command.name === "model" || command.name === "variant"))
            return [{"kind": "notice", "name": "perChatOff", "usage": "", "description": "", "insert": "/" + command.name + " "}];
        return rank(pool, parsed.arg, function(id) { return String(id); }).map(function(id) {
            return {"kind": "option", "name": String(id), "usage": "", "description": "", "insert": "/" + command.name + " " + id};
        });
    }
    if (/[ \n]/.test(text))
        return [];
    var query = text.substring(1);
    var commands = COMMANDS.filter(function(c) {
        return (!c.needsVariants || ctx.hasVariants === true) && (!c.needsWatches || ctx.watches === true) && (!c.needsTasks || ctx.tasks === true);
    });
    var result = rank(commands, query, function(c) { return c.name; }).map(function(c) {
        return {"kind": "command", "name": c.name, "usage": c.args, "description": c.description, "insert": "/" + c.name + (c.args !== "" ? " " : "")};
    });
    // A built-in or a template of the same name wins, so Pi's command would never run: not listed.
    var own = (ctx.agentCommands || []).filter(function(c) {
        return !find(c.name) && !(templates || []).some(function(t) { return t.name === c.name; });
    });
    return result.concat(rank(templates || [], query, function(t) { return t.name; }).map(function(t) {
        return {"kind": "template", "name": t.name, "usage": "", "description": t.prompt.replace(/\s+/g, " "), "insert": "/" + t.name + " "};
    })).concat(rank(own, query, function(c) { return c.name; }).map(function(c) {
        return {"kind": "agent", "name": c.name, "usage": "", "description": c.description || "", "insert": "/" + c.name + " "};
    }));
}

function modeName(mode) {
    return mode === "opencode" ? "OpenCode" : mode === "pi" ? "Pi" : mode === "agui" ? "AG-UI" : mode === "acp" ? "ACP" : "Direct";
}
