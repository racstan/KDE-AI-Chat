// How the widget reaches the OpenCode server: which one it is (1.x or 2.x, from
// backends/OpenCodeProbe.js), the 2.x password (KWallet entry "opencode-server",
// sent only as an Authorization header), and starting a local server when none
// answers. Used by chat/OpenCodeMode.qml (chats) and config/OpenCodeSettings.qml.
// A health reply that is a web page or not JSON never counts as a server.
import QtQuick
import "../backends/OpenCodeProbe.js" as OpenCodeProbe
import "../backends/OpenCodeV2.js" as OpenCodeV2
import "../backends/HttpDeadline.js" as HttpDeadline

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

QtObject {
    id: connection

    // KWallet keys by entry id (store/Wallet.qml `keys`).
    property var walletKeys: ({})
    // function(command, payload, callback(stdout)): runs a helper command.
    property var runHelper: null
    // function(callback): reads KWallet again (the helper may have stored a password).
    property var reloadKeys: null

    // Settings -> Connection -> Version: "auto" looks at the server; "1" or "2" is
    // what the user says it is, and wins over what the look finds.
    property string forcedVersion: "auto"
    // function(options, callback): looks at the server; a property so a test can pass a stub.
    property var probe: OpenCodeProbe.probe

    property string kind: ""         // "v1" or "v2" once a server was found
    property string version: ""
    property string checkedUrl: ""
    readonly property bool v2: kind === "v2"
    // What OpenCodeBackend.send takes as `api`: the 2.x routes, or nothing for 1.x.
    readonly property var api: v2 ? OpenCodeV2.api : null

    // The password of a server the helper started while KWallet couldn't keep it: {url, password}, for that address only.
    property var ownServer: ({})

    function password(url) {
        var own = connection.ownServer;
        return own.password && own.url === (url || connection.checkedUrl) ? own.password : String((walletKeys || {})["opencode-server"] || "");
    }

    // Takes the answer of the helper's opencode_server_start for the server at baseUrl.
    function takeAnswer(baseUrl, answer) {
        connection.ownServer = answer.serverPassword ? {"url": baseUrl, "password": String(answer.serverPassword)} : {};
    }

    function _isLocal(baseUrl) { return /^https?:\/\/(127\.0\.0\.1|localhost|\[::1\]):(\d+)/i.exec(baseUrl); }
    function _refused(result) { return result.kind === "v2-auth" || result.kind === "v2-denied"; }
    function _askHelper(baseUrl, directory, done) {
        connection.runHelper("opencode_server_start", {"port": Number(connection._isLocal(baseUrl)[2]), "directory": directory, "version": connection.forcedVersion}, function(stdout) {
            var answer = {};
            try { answer = JSON.parse(stdout) || {}; } catch (e) { answer = {}; }
            connection.takeAnswer(baseUrl, answer);
            done(answer);
        });
    }

    // The Authorization header value for the server ("" when there is no password).
    function auth() {
        return v2 ? OpenCodeProbe.authHeader(password()) : "";
    }

    // The version the server really runs ("1", "2" or "") from a look's result.kind.
    function actualVersion(kind) {
        if (kind === "v1")
            return "1";
        return kind === "v2" || kind === "v2-auth" || kind === "v2-denied" ? "2" : "";
    }

    // True when a version was chosen and the server runs the other one.
    function mismatch(result) {
        var actual = result.actual !== undefined ? result.actual : connection.actualVersion(result.kind);
        return connection.forcedVersion !== "auto" && actual !== "" && actual !== connection.forcedVersion;
    }

    // Looks at the server (starts nothing). done(result): see OpenCodeProbe.probe.
    // With a chosen version, result.kind says what the server found there is
    // taken to be ("v1" or "v2" when one answers); result.actual is what it really is.
    // The password is not sent to a server chosen to be OpenCode 1.
    // Qt's XMLHttpRequest ignores `timeout`: a server that takes the connection but never answers
    // would keep a look waiting forever. Each look gets a deadline; `_guard` ends the ones past it
    // as "timeout", and a late answer is then dropped.
    property int lookTimeoutMs: 6000
    property var _pending: []   // [{deadline, finish}]
    readonly property Timer _guard: Timer {
        interval: 250
        repeat: true
        running: connection._pending.length > 0
        onTriggered: {
            var now = Date.now();
            connection._pending.filter(function(p) { return p.deadline <= now; })
                .forEach(function(p) { p.finish({"kind": "timeout"}); });
        }
    }

    function detect(baseUrl, done) {
        var forced = connection.forcedVersion;
        var auth = forced === "1" ? "" : OpenCodeProbe.authHeader(connection.password(baseUrl));
        var entry = {"deadline": Date.now() + connection.lookTimeoutMs, "finished": false, "finish": null};
        entry.finish = function(result) {
            if (entry.finished)
                return;   // already answered, or timed out
            entry.finished = true;
            connection._pending = connection._pending.filter(function(p) { return p !== entry; });
            handle(result);
        };
        connection._pending = connection._pending.concat([entry]);
        connection.probe({"xhrFactory": HttpDeadline.create, "baseUrl": baseUrl,
                             "auth": auth, "timeout": 2000}, function(result) { entry.finish(result); });
        function handle(result) {
            connection.checkedUrl = baseUrl;
            var actual = connection.actualVersion(result.kind);
            result.actual = actual;
            if (actual !== "" && (forced === "1" || (forced === "2" && actual === "1")))
                result.kind = "v" + forced;   // the choice wins over what the look found
            if (result.kind === "v1" || result.kind === "v2") {
                connection.kind = result.kind;
                connection.version = actual === forced || forced === "auto" ? result.version : "";
            } else if (result.kind === "v2-auth" || result.kind === "v2-denied") {
                connection.kind = "v2";   // it is a 2.x server, only the password is missing or wrong
                connection.version = "";
            } else {
                connection.kind = "";
                connection.version = "";
            }
            done(result);
        }
    }

    // The version of the server at baseUrl, from the last look if it was this address.
    function known(baseUrl, done) {
        if (connection.kind !== "" && connection.checkedUrl === baseUrl)
            done();
        else
            connection.detect(baseUrl, function(result) {
                // A server that wants a password: it may be one the helper started before Plasma was restarted.
                if (!connection._refused(result) || !connection._isLocal(baseUrl) || !connection.runHelper || connection.ownServer.url === baseUrl)
                    done();
                else
                    connection._askHelper(baseUrl, "", function(answer) {
                        if (answer.serverPassword) connection.detect(baseUrl, function() { done(); });
                        else done();
                    });
            });
    }

    // Plain words for a look that did not find a usable server.
    function describe(result, baseUrl) {
        var kind = result.kind;
        if (kind === "v2-auth")
            return i18n("OpenCode v2 at %1 needs its password. Enter it in Settings › Connection › OpenCode (Server password); it is the OPENCODE_PASSWORD the server was started with.", baseUrl);
        if (kind === "v2-denied")
            return i18n("OpenCode v2 at %1 refused the saved password. Check Server password in Settings › Connection › OpenCode.", baseUrl);
        if (kind === "not-api")
            return i18n("Something answers at %1 with a web page, not OpenCode's API. If this is OpenCode v2, its API could not be read there: check the address, and that the widget is up to date.", baseUrl);
        if (kind === "http")
            return i18n("%1 answered HTTP %2, which is not an OpenCode server.", baseUrl, result.status);
        if (kind === "timeout")
            return i18n("OpenCode at %1 didn't answer in time.", baseUrl);
        return i18n("OpenCode isn't reachable at %1.", baseUrl);
    }

    // Makes sure a usable OpenCode server answers at baseUrl; starts one (through
    // the helper) when the address is local and nothing is there. done(ok, message).
    function ensure(baseUrl, directory, done) {
        var finished = false;
        function finish(ok, message) { if (!finished) { finished = true; done(ok, message); } }
        function fail(result) { connection.kind = ""; finish(false, connection.describe(result, baseUrl)); }
        function afterStart(result) {
            // The helper may have made a password and put it in KWallet: read it, then look again.
            var reload = result.password === true && connection.reloadKeys;
            var look = function() {
                connection.detect(baseUrl, function(found) {
                    if (found.kind === "v1" || found.kind === "v2") finish(true, "");
                    else fail(found);
                });
            };
            if (reload) connection.reloadKeys(look); else look();
        }
        function notRunning(result) {
            if (!connection._isLocal(baseUrl) || !connection.runHelper) {
                fail(result);
                return;
            }
            connection._askHelper(baseUrl, directory, function(started) {
                if (started.status === "started" || started.status === "already-running")
                    afterStart(started);
                else
                    finish(false, i18n("OpenCode isn't running at %1 and couldn't be started: %2.", baseUrl, started.message || i18n("unknown error")));
            });
        }
        function look(retried) {
            connection.detect(baseUrl, function(result) {
                if (result.kind === "v1" || result.kind === "v2")
                    finish(true, "");
                else if (connection._refused(result) && !retried && connection.reloadKeys)
                    connection.reloadKeys(function() { look(true); });   // the wallet may not have been read yet
                else if (result.kind === "down" || result.kind === "timeout" || result.kind === "unreachable" || connection._refused(result))
                    notRunning(result);
                else
                    fail(result);
            });
        }
        look(false);
    }
}
