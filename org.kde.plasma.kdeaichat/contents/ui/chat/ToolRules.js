.pragma library
// The tool-approval centre (Settings › Tools › Tool permissions): what a direct chat's tools may do without
// asking, for all chats or for the chats of one project. kdeaichat/tool_rules.py mirrors decide() for
// background tasks (tests keep them in step).
//
// Saved in two settings:
//   toolsAlwaysAllowed  JSON list of tool names allowed in all chats (the "Always allow" of earlier versions);
//   toolRulesJson       {"deny": [names], "projects": {projectId: {"allow": [names], "deny": [names]}}}.
// Order: the chat's project's rule, then "never" for all chats, then "always" for all chats, else ask.
// Agent tools that change files or run commands (kdeaichat/workspace_tools.py) are never allowed without
// asking; "never" still applies to them.
//
// Plain JavaScript (no QML imports) so tests run it under node.

var MAX_NAMES = 500;

function _names(list) {
    var out = [];
    if (!Array.isArray(list))
        return out;
    for (var i = 0; i < list.length && out.length < MAX_NAMES; i++) {
        var name = typeof list[i] === "string" ? list[i].trim() : "";
        if (name !== "" && out.indexOf(name) < 0)
            out.push(name);
    }
    return out;
}

function _json(text, fallback) {
    try {
        var value = JSON.parse(text || "");
        return value === null || value === undefined ? fallback : value;
    } catch (e) {
        return fallback;
    }
}

// The rules from the two settings: {allow: [], deny: [], projects: {id: {allow: [], deny: []}}}.
function parse(allowedJson, rulesJson) {
    var raw = _json(rulesJson, {});
    raw = raw && typeof raw === "object" && !Array.isArray(raw) ? raw : {};
    var projects = {};
    var rawProjects = raw.projects && typeof raw.projects === "object" ? raw.projects : {};
    Object.keys(rawProjects).forEach(function(id) {
        var p = rawProjects[id] && typeof rawProjects[id] === "object" ? rawProjects[id] : {};
        var allow = _names(p.allow), deny = _names(p.deny).filter(function(n) { return allow.indexOf(n) < 0; });
        if (id !== "" && (allow.length > 0 || deny.length > 0))
            projects[id] = {"allow": allow, "deny": deny};
    });
    var allowAll = _names(_json(allowedJson, []));
    var denyAll = _names(raw.deny).filter(function(n) { return allowAll.indexOf(n) < 0; });
    return {"allow": allowAll, "deny": denyAll, "projects": projects};
}

// The two settings' values for rules: {allowedJson, rulesJson}.
function serialize(rules) {
    var r = parse(JSON.stringify((rules && rules.allow) || []), JSON.stringify({"deny": (rules && rules.deny) || [], "projects": (rules && rules.projects) || {}}));
    return {"allowedJson": JSON.stringify(r.allow), "rulesJson": JSON.stringify({"deny": r.deny, "projects": r.projects})};
}

// "allow", "deny" or "ask" for a tool in a chat of project projectId ("" = none). askEveryTime: the tool
// changes files or runs commands, so it is never allowed without asking.
function decide(rules, projectId, name, askEveryTime) {
    var verdict = "ask";
    var p = projectId && rules.projects[projectId];
    if (p && p.deny.indexOf(name) >= 0)
        verdict = "deny";
    else if (p && p.allow.indexOf(name) >= 0)
        verdict = "allow";
    else if (rules.deny.indexOf(name) >= 0)
        verdict = "deny";
    else if (rules.allow.indexOf(name) >= 0)
        verdict = "allow";
    return verdict === "allow" && askEveryTime ? "ask" : verdict;
}

function _copy(rules) {
    return parse(JSON.stringify(rules.allow), JSON.stringify({"deny": rules.deny, "projects": rules.projects}));
}

// New rules with one tool set to verdict ("allow", "deny" or "ask" = remove the rule) for a project
// (projectId) or all chats ("").
function set(rules, projectId, name, verdict) {
    var next = _copy(rules);
    name = String(name || "").trim();
    if (name === "")
        return next;
    var target = projectId ? (next.projects[projectId] = next.projects[projectId] || {"allow": [], "deny": []}) : next;
    target.allow = target.allow.filter(function(n) { return n !== name; });
    target.deny = target.deny.filter(function(n) { return n !== name; });
    if (verdict === "allow" || verdict === "deny")
        target[verdict].push(name);
    return _copy(next);
}

// Every rule as a row for the settings list, all chats first, then by project and name:
// [{projectId, tool, verdict}].
function rows(rules) {
    var out = [];
    function add(projectId, r) {
        r.allow.forEach(function(n) { out.push({"projectId": projectId, "tool": n, "verdict": "allow"}); });
        r.deny.forEach(function(n) { out.push({"projectId": projectId, "tool": n, "verdict": "deny"}); });
    }
    add("", rules);
    Object.keys(rules.projects).sort().forEach(function(id) { add(id, rules.projects[id]); });
    return out.sort(function(a, b) {
        if ((a.projectId === "") !== (b.projectId === ""))
            return a.projectId === "" ? -1 : 1;
        return a.projectId < b.projectId ? -1 : a.projectId > b.projectId ? 1 : (a.tool < b.tool ? -1 : a.tool > b.tool ? 1 : 0);
    });
}

function count(rules) {
    return rows(rules).length;
}
