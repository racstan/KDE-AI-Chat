.pragma library

// Skills in direct chats (Settings › Tools › Skills, kdeaichat/skills.py): which found skills are on for a
// chat, the short block in the system prompt that names them, and the text the load_skill tool returns.
// Plain JavaScript on plain objects, so tests run it in node.
//
// A skill is {id: "<source>:<folder>", source: "user" | "claude" | "opencode" | "workspace", name, description}.

var LOAD_SKILL = "load_skill";
var MAX_BLOCK = 4000;
var MAX_LINE = 300;
var MAX_RESULT = 60000;
var HEADING = "## Skills";

// The ids saved in the skillsOnJson setting (a JSON list of strings); anything else gives [].
function parseOn(json) {
    try {
        var list = JSON.parse(String(json || "[]"));
        return Array.isArray(list) ? list.filter(function(id) { return typeof id === "string"; }) : [];
    } catch (e) {
        return [];
    }
}

// The skills a chat may use: the ones switched on in Settings, and the chat's own workspace folder skills
// (the user gave that chat the folder).
function enabled(found, onIds) {
    var on = Array.isArray(onIds) ? onIds : [];
    return (Array.isArray(found) ? found : []).filter(function(s) {
        return !!s && (s.source === "workspace" || on.indexOf(s.id) >= 0);
    });
}

// The skill the model asked for by name (its name, case does not matter, or its folder name); null if none.
function find(skills, name) {
    var wanted = String(name || "").trim().toLowerCase();
    if (wanted === "")
        return null;
    for (var i = 0; i < skills.length; i++)
        if (String(skills[i].name).toLowerCase() === wanted)
            return skills[i];
    for (var j = 0; j < skills.length; j++)
        if (String(skills[j].id).split(":").slice(1).join(":").toLowerCase() === wanted)
            return skills[j];
    return null;
}

// The system prompt block: one "name: description" line per skill, under MAX_BLOCK characters in all.
function block(skills) {
    if (!skills || skills.length === 0)
        return "";
    var text = HEADING + "\nYou have these skills: instructions the user keeps for particular jobs. "
        + "Before you follow one, call the " + LOAD_SKILL + " tool with its name to read it.\n";
    var left = skills.length;
    for (var i = 0; i < skills.length; i++) {
        var description = String(skills[i].description || "").replace(/\s+/g, " ").trim();
        var line = "- " + skills[i].name + (description ? ": " + description : "");
        if (line.length > MAX_LINE)
            line = line.substring(0, MAX_LINE - 1) + "…";
        if (text.length + line.length + 1 > MAX_BLOCK - 60)
            break;
        text += line + "\n";
        left--;
    }
    if (left > 0)
        text += "(" + left + " more skills are not listed.)\n";
    return text.replace(/\n+$/, "");
}

// What load_skill returns for the helper's skills_read answer {name, instructions, files}: the instructions,
// and the names of the other files in the skill's folder (not their contents).
function resultText(read) {
    var text = String(read.instructions || "");
    if (text.length > MAX_RESULT)
        text = text.substring(0, MAX_RESULT) + "\n… (shortened)";
    var files = (read.files || []).filter(function(f) { return f !== "SKILL.md"; });
    if (files.length > 0)
        text += "\n\nOther files in this skill's folder (only their names; you can't open them with this tool):\n" + files.map(function(f) { return "- " + f; }).join("\n");
    return text;
}
