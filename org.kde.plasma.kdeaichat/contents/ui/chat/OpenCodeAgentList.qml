// The OpenCode agents a chat can use: loads them from the server, keeps the one picked above the chat, and
// corrects agents saved by name (up to 1.5.3) to the id OpenCode 2.x wants. Used by chat/OpenCodeMode.qml.
// `chat` is the widget root (main.qml).
import QtQuick
import "../backends/HttpDeadline.js" as HttpDeadline
import "../backends/OpenCodeAgents.js" as OpenCodeAgents
import "../backends/OpenCodeBackend.js" as OpenCodeBackend
import "EffectiveConfig.js" as EffectiveConfig

QtObject {
    id: list

    property var chat: null
    property OpenCodeConnection connection: null
    property int _request: 0
    property var _waiters: []
    // Asks the server once: function(baseUrl, directory, done(list or null)). A property so a test can pass a stub.
    property var ask: list._fetchFrom
    property int retryMs: 400
    property Component _timer: Component { Timer {} }

    function _openSession() { return chat.sessions[chat.sessionIndexById(chat.currentSessionId)] || null; }

    // The agent to send for a chat's saved one.
    function resolved(agent) { return OpenCodeAgents.resolve(chat.openCodeAgentsList, agent); }

    // Writes the id over a saved name, in the main settings and in each chat's own.
    function _correctSaved() {
        var config = chat.plasmoid.configuration;
        var main = String(config.openCodeAgent || "");
        var changed = list.resolved(main) !== main;
        if (changed)
            config.openCodeAgent = list.resolved(main);
        var sessions = chat.sessions || [];
        for (var i = 0; i < sessions.length; i++) {
            var own = String((sessions[i] || {}).openCodeAgent || "");
            if (own === "" || list.resolved(own) === own)
                continue;
            changed = true;
            chat.setSessionProperty(sessions[i].value, "openCodeAgent", list.resolved(own));
            sessions = chat.sessions;
        }
        if (changed)
            chat.applySessionSource(list._openSession());
    }

    // Loads the agents that can run the open chat, for its workspace folder
    // (OpenCode also lists the folder's own agents). A failed load keeps the
    // list there was; a newer load replaces an older one still running.
    function fetch(callback) {
        if (callback)
            list._waiters = list._waiters.concat([callback]);
        var request = ++list._request;
        var directory = String(chat.openCodeWorkspaceCwd || "").trim();
        var baseUrl = chat.openCodeBaseUrl();
        function finish(found) {
            if (request !== list._request)
                return;
            if (found !== null) {
                chat.openCodeAgentsList = found;
                chat.openCodeAgentsDirectory = directory;
                list._correctSaved();
            }
            var waiters = list._waiters;
            list._waiters = [];
            for (var i = 0; i < waiters.length; i++)
                waiters[i]();
        }
        if (!baseUrl) {
            finish(null);
            return;
        }
        list.connection.known(baseUrl, function() { list._load(baseUrl, directory, 5, finish); });
    }

    // OpenCode 2.x lists no agents while it is still opening the folder (there are always some): ask again shortly.
    function _load(baseUrl, directory, tries, done) {
        list.ask(baseUrl, directory, function(found) {
            if (found === null || found.length > 0 || tries <= 1) {
                done(found);
                return;
            }
            var timer = list._timer.createObject(list, {"interval": list.retryMs, "running": true});
            timer.triggered.connect(function() { timer.destroy(); list._load(baseUrl, directory, tries - 1, done); });
        });
    }

    function _fetchFrom(baseUrl, directory, done) {
        var answered = false, finish = function(found) { if (!answered) { answered = true; done(found); } };
        var api = list.connection.api || OpenCodeBackend.V1;
        var xhr = HttpDeadline.create();
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            var found = null;
            if (xhr.status >= 200 && xhr.status < 300 && xhr.responseText.length < 2000000) {
                try { found = OpenCodeAgents.normalize(JSON.parse(xhr.responseText)); } catch (e) { found = null; }
            }
            finish(found);
        };
        xhr.ontimeout = function() { finish(null); };
        try {
            xhr.open("GET", api.url(baseUrl, api.agentsPath, directory), true);
            xhr.timeout = 5000;
            if (list.connection.auth()) xhr.setRequestHeader("Authorization", list.connection.auth());
            xhr.send();
        } catch (e) {
            finish(null);
        }
    }

    // The agent picked above the chat: stored where the open chat takes its
    // agent from (its own settings or the main ones), so it is the one used.
    function choose(value) {
        if (EffectiveConfig.agentOwner(chat.plasmoid.configuration, list._openSession()) === "chat")
            chat.setSessionProperty(chat.currentSessionId, "openCodeAgent", value);
        else
            chat.plasmoid.configuration.openCodeAgent = value;
        chat.applySessionSource(list._openSession());
    }
}
