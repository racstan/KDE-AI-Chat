// The OpenCode version picker (config/OpenCodeSettings.qml) and what a chosen
// version does to the connection (chat/OpenCodeConnection.qml). The probe is
// a stub: no server is contacted.
import QtQuick
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat
import "../../org.kde.plasma.kdeaichat/contents/ui/config" as Config
import "../../org.kde.plasma.kdeaichat/contents/ui/backends/OpenCodeProbe.js" as Probe

Item {
    id: root
    width: 700
    height: 700

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.split("%" + i).join(arguments[i]);   // every %1, as KI18n does
        return text;
    }
    function i18np(one, many, n) { return (n === 1 ? one : many).replace("%1", n); }
    function i18nc(context, text) { return i18n.apply(null, Array.prototype.slice.call(arguments, 1)); }

    // What the stub probe answers, and what it was asked with.
    property var answer: ({"kind": "v2", "version": "2.3.4"})
    property var lastOptions: null
    function stubProbe(options, callback) {
        root.lastOptions = options;
        callback(Object.assign({}, root.answer));
    }

    Component { id: connectionComponent; Chat.OpenCodeConnection { probe: root.stubProbe; walletKeys: ({"opencode-server": "pw"}) } }
    Component { id: settingsComponent; Config.OpenCodeSettings { width: root.width; url: "http://127.0.0.1:1/v1"; openCodeConnection.probe: root.stubProbe } }

    HarnessTestCase {
        name: "OpenCodeVersion"
        when: windowShown

        function detect(connection) {
            var result = null;
            connection.detect("http://127.0.0.1:1", function(r) { result = r; });
            return result;
        }

        // The user's report: OpenCode 2 chosen, but the server is OpenCode 1 (or nothing answers):
        // the saved provider, model and variant must not look like real, checked choices.
        function test_saved_choice_is_not_shown_as_real_without_the_server_list() {
            root.answer = {"kind": "v1", "version": "1.18.31"};
            var settings = createTemporaryObject(settingsComponent, root, {"version": "2", "provider": "opencode", "model": "beam-free", "variant": "high"});
            settings.refresh();
            verify(settings.status.indexOf("OpenCode v1 runs at this address") === 0, settings.status);
            compare(findChild(settings, "openCodeVersion").currentText, "v2", "a saved version shows when the page opens");
            compare(findChild(settings, "openCodeProvider").visible, false);
            compare(findChild(settings, "openCodeModel").visible, false);
            compare(findChild(settings, "variantPicker").visible, false);
            var saved = findChild(settings, "openCodeSavedChoice");
            verify(saved.visible);
            compare(saved.text, "Saved: opencode › beam-free › high. To change them, start OpenCode (Start above): the lists come from OpenCode.");
            compare(settings.model, "beam-free", "the saved choice is kept, not wiped");
            screenshot(settings, "opencode-v2-chosen-v1-answers");
            root.answer = {"kind": "down"};
            settings.version = "auto";
            settings.refresh();
            compare(findChild(settings, "openCodeProvider").visible, false);
            verify(findChild(settings, "openCodeSavedChoice").visible);
            root.answer = {"kind": "v2", "version": "2.3.4"};
        }

        // The owner's report: with OpenCode not running, provider and model could not be changed at all.
        // A local address that nothing answers at: the page starts OpenCode itself, once per address.
        function test_a_local_server_that_is_not_running_is_started_once() {
            var calls = [];
            var helper = {"run": function(command, payload, done) { calls.push([command, payload.port]); done(JSON.stringify({"status": "error", "message": "OpenCode isn't installed (no `opencode` command found)."}), 0, ""); }};
            root.answer = {"kind": "down"};
            var settings = createTemporaryObject(settingsComponent, root, {"provider": "opencode", "model": "beam-free", "helper": helper});
            verify(settings.local);
            settings.refresh();
            compare(calls.length, 1, "started once");
            compare(calls[0][0], "opencode_server_start");
            compare(calls[0][1], 1, "on the address's port");
            verify(settings.status.indexOf("isn't installed") >= 0, settings.status);
            settings.refresh();
            compare(calls.length, 1, "not again for the same address");
            verify(findChild(settings, "openCodeSavedChoice").visible, "the saved choice and how to change it stay");
            settings.url = "http://192.168.1.5:4096";
            verify(!settings.local);
            settings.refresh();
            compare(calls.length, 1, "a server on another computer is never started");
            root.answer = {"kind": "v2", "version": "2.3.4"};
        }

        // The owner's report: v2 chosen, Start, then "needs its password". Start made a password and saved it in
        // KWallet, but the page looked again without reading KWallet. Now it reads it first; Start gets the version.
        function test_start_reads_the_new_password_and_passes_the_version() {
            var payloads = [];
            var helper = {"run": function(command, payload, done) { payloads.push(payload); done(JSON.stringify({"status": "started", "api": "v2", "password": true}), 0, ""); }};
            var loads = 0;
            var wallet = {"keys": ({}), "load": function(done) { loads++; done(); }};
            root.answer = {"kind": "v2", "version": "2.4.3"};
            var settings = createTemporaryObject(settingsComponent, root, {"helper": helper, "wallet": wallet, "version": "2"});
            settings.runServer("opencode_server_start");
            compare(payloads[0].version, "2", "Start starts the chosen version");
            compare(loads, 1, "KWallet is read again before the next look");
            settings.version = "auto";
            root.answer = {"kind": "v2", "version": "2.3.4"};
        }

        // The owner's report: a long warning pushed the settings window past the screen edge.
        function test_a_long_status_wraps_instead_of_widening_the_page() {
            var settings = createTemporaryObject(settingsComponent, root);
            var before = settings.implicitWidth;
            settings.status = "OpenCode v2 runs at this address, but v1 is chosen above. Choose Automatic or v2; to use v1 as well, give it its own address (another port, such as http://127.0.0.1:4097) and press Start. ".repeat(3);
            var label = findChild(settings, "openCodeStatus");
            verify(label.visible);
            tryVerify(function() { return label.lineCount > 1; }, 2000, "it wraps");
            // The overflow itself (every field running past the right edge) only showed in a real settings window
            // (checked there with before/after screenshots); offscreen, Kirigami's form already limits the width.
            verify(settings.implicitWidth <= Math.max(before, 900), "the page asks for no more width: " + settings.implicitWidth);
        }

        // A server the helper started while KWallet was off: it alone knows the password.
        function ownServerProbe(options, callback) {
            root.lastOptions = options;
            callback(options.auth === "" ? {"kind": "v2-auth"} : options.auth === Probe.authHeader("own") ? {"kind": "v2", "version": "2.6.7"} : {"kind": "v2-denied"});
        }
        function test_without_kwallet_the_helper_gives_the_password() {
            var calls = 0;
            var helper = function(command, payload, done) { calls++; done(JSON.stringify({"status": "already-running", "serverPassword": "own"})); };
            var noWallet = {"probe": ownServerProbe, "walletKeys": ({}), "runHelper": helper, "reloadKeys": function(done) { done(); }};
            var connection = createTemporaryObject(connectionComponent, root, noWallet);
            var answers = [];
            connection.ensure("http://127.0.0.1:1", "/w", function(ok, message) { answers.push(ok); });
            compare(answers, [true]);
            compare(calls, 1);
            compare(connection.auth(), Probe.authHeader("own"));
            connection.ensure("http://127.0.0.1:1", "/w", function(ok, message) { answers.push(ok); });
            compare(calls, 1, "known from now on");
            // The agent and model lists load before the first message, right after Plasma started.
            var early = createTemporaryObject(connectionComponent, root, noWallet);
            var listed = false;
            early.known("http://127.0.0.1:1", function() { listed = early.auth() === Probe.authHeader("own"); });
            verify(listed);
            // Only for that server: another address gets nothing of it, and one on another computer never asks the helper.
            calls = 0;
            connection.ensure("http://192.168.1.5:4096", "/w", function(ok, message) { answers.push(ok); });
            compare(root.lastOptions.auth, "");
            compare(calls, 0);
            compare(answers, [true, true, false]);
        }

        // Someone's own server with a password the widget doesn't know: asked for once, then the plain message.
        function test_an_unknown_password_is_still_asked_for() {
            var calls = 0, text = "";
            var helper = function(command, payload, done) { calls++; done(JSON.stringify({"status": "already-running"})); };
            var connection = createTemporaryObject(connectionComponent, root, {"probe": ownServerProbe, "walletKeys": ({}), "runHelper": helper});
            connection.ensure("http://127.0.0.1:1", "/w", function(ok, message) { text = ok ? "ok" : message; });
            compare(calls, 1);
            verify(text.indexOf("needs its password") > 0, text);
        }

        function test_the_settings_page_connects_without_kwallet() {
            var calls = 0;
            var helper = {"run": function(command, payload, done) { calls++; done(JSON.stringify({"status": "already-running", "serverPassword": "own"}), 0, ""); }};
            var settings = createTemporaryObject(settingsComponent, root, {"helper": helper, "wallet": {"keys": ({}), "load": function(done) { done(); }}});
            settings.openCodeConnection.probe = ownServerProbe;
            settings.refresh();
            compare(calls, 1);
            compare(settings.openCodeConnection.kind, "v2");
            verify(settings.status.indexOf("needs its password") < 0, settings.status);
        }

        function test_a_look_that_never_answers_times_out() {
            var connection = createTemporaryObject(connectionComponent, root, {"lookTimeoutMs": 300, "probe": function(options, callback) {}});
            var result = null;
            connection.detect("http://127.0.0.1:1", function(r) { result = r; });
            tryVerify(function() { return result !== null; }, 2000, "the look ends by itself");
            compare(result.kind, "timeout");
            compare(connection.kind, "");
            // Two looks at once each get their own answer.
            var answers = [];
            connection.detect("http://127.0.0.1:1", function(r) { answers.push(r.kind); });
            connection.detect("http://127.0.0.1:1", function(r) { answers.push(r.kind); });
            tryVerify(function() { return answers.length === 2; }, 2000);
        }

        function test_picker_defaults_to_automatic() {
            var settings = createTemporaryObject(settingsComponent, root);
            compare(settings.version, "auto");
            var box = findChild(settings, "openCodeVersion");
            verify(box !== null);
            compare(box.currentText, "Automatic");
            compare(box.count, 3);
            // A check fills in what it found; choosing a version by hand overrides it.
            root.answer = {"kind": "v1", "version": "1.19.6"};
            settings.refresh();
            compare(box.displayText, "Automatic (v1 found)");
            verify(!findChild(settings, "openCodePasswordRow").visible, "no password for a v1 server");
            settings.version = "2";
            compare(box.displayText, "v2");
            root.answer = {"kind": "v2", "version": "2.3.4"};
        }

        // Version comes first in the OpenCode section, before the address.
        function test_version_is_above_the_address() {
            var settings = createTemporaryObject(settingsComponent, root);
            var box = findChild(settings, "openCodeVersion");
            var address = findChild(settings, "openCodeAddress");
            verify(address !== null);
            verify(box.mapToItem(settings, 0, 0).y < address.mapToItem(settings, 0, 0).y);
        }

        function test_password_row_hidden_for_opencode_1() {
            var settings = createTemporaryObject(settingsComponent, root);
            var row = findChild(settings, "openCodePasswordRow");
            var help = findChild(settings, "openCodePasswordHelp");
            verify(row.visible && help.visible);
            settings.version = "1";
            verify(!row.visible && !help.visible);
            compare(findChild(settings, "openCodeVersion").currentText, "v1");
            settings.version = "2";
            verify(row.visible && help.visible);
        }

        function test_automatic_keeps_detection() {
            var connection = createTemporaryObject(connectionComponent, root);
            var result = detect(connection);
            compare(connection.kind, "v2");
            compare(connection.version, "2.3.4");
            verify(connection.v2);
            verify(!connection.mismatch(result));
            verify(root.lastOptions.auth !== "");
        }

        function test_forced_1_on_a_2_server_acts_as_1_and_sends_no_password() {
            var connection = createTemporaryObject(connectionComponent, root, {"forcedVersion": "1"});
            var result = detect(connection);
            compare(root.lastOptions.auth, "");
            compare(connection.kind, "v1");
            verify(!connection.v2);
            compare(connection.auth(), "");
            compare(connection.api, null);
            compare(result.actual, "2");
            verify(connection.mismatch(result));
            root.answer = {"kind": "v2-auth"};
            result = detect(connection);
            compare(connection.kind, "v1");
            verify(connection.mismatch(result));
            root.answer = {"kind": "v2", "version": "2.3.4"};
        }

        function test_forced_2_on_a_1_server_uses_the_2_paths() {
            root.answer = {"kind": "v1", "version": ""};
            var connection = createTemporaryObject(connectionComponent, root, {"forcedVersion": "2"});
            var result = detect(connection);
            compare(connection.kind, "v2");
            verify(connection.v2 && connection.api !== null);
            verify(connection.auth() !== "");
            verify(connection.mismatch(result));
            root.answer = {"kind": "v2", "version": "2.3.4"};
        }

        function test_forced_version_that_matches_is_no_warning() {
            var connection = createTemporaryObject(connectionComponent, root, {"forcedVersion": "2"});
            verify(!connection.mismatch(detect(connection)));
            compare(connection.version, "2.3.4");
        }

        function test_check_names_the_version_and_warns_on_a_mismatch() {
            var settings = createTemporaryObject(settingsComponent, root, {"version": "1", "active": false});
            settings.refresh();
            verify(settings.status.indexOf("OpenCode v2 runs at this address, but v1 is chosen above.") === 0, settings.status);
            compare(settings.detected, "2");
            settings.version = "auto";
            root.answer = {"kind": "v2-auth"};
            settings.refresh();
            verify(settings.status.indexOf("Found OpenCode v2.") === 0, settings.status);
            compare(settings.foundText({"actual": "2", "version": "2.3.4"}), "Found OpenCode v2 (version 2.3.4).");
            compare(settings.foundText({"actual": "1", "version": ""}), "Found OpenCode v1.");
            root.answer = {"kind": "v2", "version": "2.3.4"};
        }
    }
}
