// What Pi's extensions add to a chat: their "/" commands (listed by the message box, from the
// helper's pi_commands) and the status lines and panels they show (chat/AgentPanel.qml).
// PiMode.qml owns one; the panels are kept while the widget runs and never stored.
import QtQuick

QtObject {
    id: extensions

    property var chat: null
    // folder -> {at, commands: [{name, description, source}]}; asked again after a minute.
    property var _byFolder: ({})
    property var _asking: ({})
    readonly property int freshMs: 60000
    // chat id -> {status: {key: text}, panels: {key: [line]}}
    property var _shown: ({})

    // The folder whose commands a chat has: its own or its project's ("" = none chosen).
    function folderOf(sessionId) {
        return chat.projects ? String(chat.projects.workspaceFor(sessionId).path || "")
            : String(chat.getSessionProperty(sessionId, "openCodeWorkspaceCwd", chat.openCodeWorkspaceCwd) || "").trim();
    }

    function commandsFor(sessionId) {
        var known = extensions._byFolder[folderOf(sessionId)];
        return known ? known.commands : [];
    }

    // Loads the open chat's commands unless they were just loaded. No model is asked.
    function load(sessionId) {
        var folder = folderOf(sessionId);
        var known = extensions._byFolder[folder];
        if (extensions._asking[folder] || (known && Date.now() - known.at < extensions.freshMs))
            return;
        extensions._asking[folder] = true;
        chat.store.runHelper("pi_commands", {"directory": folder}, function(stdout) {
            delete extensions._asking[folder];
            var reply = {};
            try { reply = JSON.parse(stdout); } catch (e) { reply = {}; }
            if (reply.error && known)
                return;   // keep the ones it had
            var next = Object.assign({}, extensions._byFolder);
            next[folder] = {"at": Date.now(), "commands": Array.isArray(reply.commands) ? reply.commands : []};
            extensions._byFolder = next;
        });
    }

    // Whether a message is one of Pi's commands: it goes to Pi exactly as typed (no memories in front).
    // Skills count too: Pi only expands a message that starts with the command.
    function isCommand(sessionId, text) {
        var match = /^\/([^\s\/]+)(?:\s|$)/.exec(String(text || ""));
        // The list isn't loaded yet (a pasted line): Pi knows better than a guess here.
        if (match && !extensions._byFolder[folderOf(sessionId)])
            return true;
        return !!match && commandsFor(sessionId).some(function(c) { return c.name === match[1]; });
    }

    // Takes an event of PiEvents.js that is about the extensions' own display; false: not one of them.
    function take(event, sessionId) {
        if (event.type === "agent_input") {
            // Never over something you are writing.
            if (sessionId === chat.currentSessionId && String(chat.chatInputText || "") === "")
                chat.chatInputText = event.text;
            return true;
        }
        if (event.type !== "agent_status" && event.type !== "agent_panel")
            return false;
        var next = Object.assign({}, extensions._shown);
        var mine = Object.assign({"status": {}, "panels": {}}, next[sessionId] || {});
        var part = event.type === "agent_status" ? "status" : "panels";
        var value = event.type === "agent_status" ? event.text : event.lines;
        mine[part] = Object.assign({}, mine[part]);
        if (value.length > 0)
            mine[part][event.key] = value;
        else
            delete mine[part][event.key];
        next[sessionId] = mine;
        extensions._shown = next;
        return true;
    }

    // One line with every status text of the chat, and its panels' lines as one text.
    function statusFor(sessionId) {
        var status = (extensions._shown[sessionId] || {}).status || {};
        return Object.keys(status).map(function(key) { return status[key]; }).join(" · ");
    }
    function panelFor(sessionId) {
        var panels = (extensions._shown[sessionId] || {}).panels || {};
        return Object.keys(panels).map(function(key) { return panels[key].join("\n"); }).join("\n\n");
    }
}
