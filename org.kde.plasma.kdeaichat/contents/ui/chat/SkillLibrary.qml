// Direct mode: the skills a chat may use (Settings › Features › Skills, kdeaichat/skills.py). prepare() asks the
// helper which skills exist (also the chat's workspace folder ones) just before a request and keeps the ones
// switched on for that chat; enabledFor() and block() then answer at once. load() is the load_skill tool.
// `chat` is the widget root (main.qml).
import QtQuick
import "Skills.js" as Skills

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

QtObject {
    id: library

    property var chat: null
    // The chat's folder (its own, else its project's): {path}; tests replace it.
    property var workspaceFor: function(sessionId) {
        if (!sessionId || !chat)
            return null;
        var path = chat.projects ? chat.projects.workspaceFor(sessionId).path
                                 : String(chat.getSessionProperty(sessionId, "openCodeWorkspaceCwd", "") || "").trim();
        return path ? {"path": String(path)} : null;
    }
    // Runs a helper command: function(command, payload, onDone(stdout)). Tests replace it.
    property var runHelper: function(command, payload, onDone) { chat.store.runHelper(command, payload, onDone); }

    property var _enabled: ({})   // sessionId -> enabled skills as of the last prepare()

    function featureOn() { return !!chat && !!chat.plasmoid && chat.plasmoid.configuration.skillsEnabled === true; }

    function _workspacePath(sessionId) {
        var ws = library.workspaceFor(sessionId);
        return ws && ws.path ? String(ws.path) : "";
    }

    function _parse(stdout) {
        try { return JSON.parse(String(stdout).trim().split("\n").pop()); } catch (e) { return ({}); }
    }

    // done() when the chat's enabled skills are known. Nothing is asked of the helper while the feature is off.
    function prepare(sessionId, done) {
        if (!library.featureOn()) {
            library._enabled[sessionId] = [];
            done();
            return;
        }
        var on = Skills.parseOn(chat.plasmoid.configuration.skillsOnJson);
        library.runHelper("skills_list", {"workspace": library._workspacePath(sessionId)}, function(stdout) {
            var found = library._parse(stdout).skills;
            library._enabled[sessionId] = Skills.enabled(Array.isArray(found) ? found : [], on);
            done();
        });
    }

    function enabledFor(sessionId) {
        return library.featureOn() && library._enabled[sessionId] ? library._enabled[sessionId] : [];
    }

    // The block for the system prompt ("" when the chat has no skills on).
    function block(sessionId) {
        return Skills.block(library.enabledFor(sessionId));
    }

    // The load_skill tool: done(output, isError, title).
    function load(sessionId, args, done) {
        var skill = Skills.find(library.enabledFor(sessionId), (args || {}).name);
        if (!skill) {
            const names = library.enabledFor(sessionId).map(function(s) { return s.name; });
            done("No skill with that name is on. Available: " + names.join(", ") + ".", true, "");
            return;
        }
        library.runHelper("skills_read", {"id": skill.id, "workspace": library._workspacePath(sessionId)}, function(stdout) {
            var result = library._parse(stdout);
            if (result.error || result.instructions === undefined)
                done(String(result.error || "The skill could not be read."), true, "");
            else
                done(Skills.resultText(result), false, i18n("Loaded skill %1", skill.name));
        });
    }
}
