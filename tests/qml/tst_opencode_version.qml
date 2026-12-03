// The OpenCode version picker (config/OpenCodeSettings.qml) and what a chosen
// version does to the connection (chat/OpenCodeConnection.qml). The probe is
// a stub: no server is contacted.
import QtQuick
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat
import "../../org.kde.plasma.kdeaichat/contents/ui/config" as Config

Item {
    id: root
    width: 700
    height: 700

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(one, many, n) { return (n === 1 ? one : many).replace("%1", n); }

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
            verify(settings.status.indexOf("OpenCode 1") >= 0, settings.status);
            compare(findChild(settings, "openCodeVersion").currentText, "OpenCode 2", "a saved version shows when the page opens");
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
        }

        function test_password_row_hidden_for_opencode_1() {
            var settings = createTemporaryObject(settingsComponent, root);
            var row = findChild(settings, "openCodePasswordRow");
            var help = findChild(settings, "openCodePasswordHelp");
            verify(row.visible && help.visible);
            settings.version = "1";
            verify(!row.visible && !help.visible);
            compare(findChild(settings, "openCodeVersion").currentText, "OpenCode 1");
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
            compare(settings.status, "This server runs OpenCode 2, but OpenCode 1 is chosen above.");
            settings.version = "auto";
            root.answer = {"kind": "v2-auth"};
            settings.refresh();
            verify(settings.status.indexOf("Found OpenCode 2.") === 0, settings.status);
            compare(settings.foundText({"actual": "2", "version": "2.3.4"}), "Found OpenCode 2 (version 2.3.4).");
            compare(settings.foundText({"actual": "1", "version": ""}), "Found OpenCode 1.");
            root.answer = {"kind": "v2", "version": "2.3.4"};
        }
    }
}
