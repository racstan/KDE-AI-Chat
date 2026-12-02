// Stress test: Settings -> Features. Rapid toggling, every switch, odd saved values, odd helper replies.
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui/config/Features.js" as Features
import "../../org.kde.plasma.kdeaichat/contents/ui/config/FeatureDraft.js" as Draft

Item {
    id: root
    width: 760
    height: 3000

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }

    QtObject {
        id: helper
        property var calls: []
        property string reply: ""
        function run(command, payload, onDone) {
            if (command === "desktop_shortcuts" || command === "open_shortcut_settings") {
                if (onDone)
                    Qt.callLater(function() { onDone("{}", 0, ""); });
                return;
            }
            calls = calls.concat([{command: command, payload: payload}]);
            if (onDone)
                Qt.callLater(function() { onDone(helper.reply, 0, ""); });
        }
    }

    HarnessTestCase {
        id: tc
        name: "StressFeatures"
        readonly property url uiDir: Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/")
        property var page: null

        function open(saved, extra) {
            var component = Qt.createComponent(uiDir + "ConfigFeatures.qml");
            verify(component.status === Component.Ready, component.errorString());
            var props = {"width": root.width, "height": root.height, "helperRunner": helper, "configuration": saved === undefined ? {} : saved};
            for (var key in (saved || {}))
                if (typeof saved[key] === "boolean")
                    props["cfg_" + key] = saved[key];
            page = component.createObject(root, Object.assign(props, extra || {}));
            verify(page !== null);
            wait(50);
            return page;
        }
        function init() { helper.calls = []; helper.reply = ""; Draft.reset(); }
        function cleanup() {
            if (page)
                page.destroy();
            page = null;
            wait(100);
        }
        function sw(id) { return findChild(page, "featureSwitch-" + id); }

        function test_every_switch_toggles_off_and_on() {
            open();
            var all = Features.features;
            for (var i = 0; i < all.length; i++) {
                var f = all[i];
                var before = page["cfg_" + f.key];
                compare(typeof before, "boolean", f.key + " is a declared cfg_ bool");
                mouseClick(sw(f.id));
                compare(page["cfg_" + f.key], !f.default, f.id + " flipped");
                compare(sw(f.id).checked, !f.default);
                mouseClick(sw(f.id));
                compare(page["cfg_" + f.key], f.default, f.id + " back to default");
            }
        }

        function test_rapid_toggle_100_times_each_stays_consistent() {
            open();
            var all = Features.features;
            for (var i = 0; i < all.length; i++) {
                var f = all[i];
                for (var n = 0; n < 101; n++)
                    mouseClick(sw(f.id));
                // 101 clicks: flipped once
                compare(page["cfg_" + f.key], !f.default, f.id + " after 101 clicks");
                compare(sw(f.id).checked, page["cfg_" + f.key], f.id + " switch matches cfg after rapid clicks");
            }
        }

        function test_switch_binding_survives_a_toggle() {
            // after the user flips, "checked" must still follow the cfg value if Plasma resets it
            open();
            mouseClick(sw("webFetch"));
            page.cfg_webFetchEnabled = false;
            compare(sw("webFetch").checked, false, "a reset of cfg_ is shown (binding not broken by the click)");
        }

        function test_one_switch_does_not_move_another() {
            open();
            var snapshot = {};
            Features.features.forEach(function(f) { snapshot[f.key] = page["cfg_" + f.key]; });
            mouseClick(sw("krunner"));
            Features.features.forEach(function(f) {
                if (f.key !== "krunnerEnabled")
                    compare(page["cfg_" + f.key], snapshot[f.key], f.key + " untouched");
            });
        }

        function test_recreated_page_shows_saved_values() {
            var saved = {};
            Features.features.forEach(function(f) { saved[f.key] = !f.default; });
            open(saved);
            Features.features.forEach(function(f) { compare(sw(f.id).checked, !f.default, f.id); });
            page.destroy(); page = null; wait(50);
            saved = {};
            Features.features.forEach(function(f) { saved[f.key] = f.default; });
            open(saved);
            Features.features.forEach(function(f) { compare(sw(f.id).checked, f.default, f.id); });
        }

        function test_odd_saved_values_do_not_throw() {
            // Plasma could hand strings, null or numbers for a bool entry
            open({"krunnerEnabled": "true", "dolphinMenuEnabled": null, "memoryEnabled": 0, "webFetchEnabled": undefined});
            compare(page.saved("krunnerEnabled"), false, "a string is not true");
            compare(page.saved("memoryEnabled"), false);
            compare(page.saved("webFetchEnabled"), false);
            compare(page.saved("noSuchKey"), false);
        }

        function test_no_configuration_at_all() {
            open(null);
            compare(page.saved("memoryEnabled"), true, "default used when configuration is missing");
            page.saveConfig();
            wait(50);
        }

        function test_every_feature_has_nonempty_explanation_and_single_sentence_page_line() {
            open();
            Features.features.forEach(function(f) {
                var help = findChild(page, "featureHelp-" + f.id);
                verify(help, f.id);
                verify(help.text.length > 20, f.id + " explanation");
                verify(help.text.indexOf("%1") < 0 && help.text.indexOf("%2") < 0, f.id + " leaves a %1 in the text: " + help.text);
                verify(findChild(page, "featurePage-" + f.id).text.length > 10);
            });
        }

        function test_heavy_features_default_off_and_ids_unique() {
            var ids = {}, keys = {};
            Features.features.forEach(function(f) {
                verify(!ids[f.id], "duplicate id " + f.id);
                verify(!keys[f.key], "duplicate key " + f.key);
                ids[f.id] = keys[f.key] = true;
                if (f.heavy)
                    compare(f.default, false, f.id + " is heavy so must default off");
                verify(Features.usedGroups().some(function(g) { return g.id === f.group; }), f.id + " group exists");
            });
        }

        function test_keys_fill_helper_edge_cases() {
            compare(Features.fill("a %1 b %2", ["x"]), "a x b %2");
            compare(Features.fill("a %1", null), "a %1");
            compare(Features.fill(undefined, []), "undefined");
            compare(Features.keyLabel([]), "");
            compare(Features.keyLabel(["A"]), "A");
            compare(Features.keyLabel(["A", "B", "C"]), "A … C");
            compare(Features.fill("100% %1 %%", ["$&"]), "100% $& %%", "a $& in the key is not a regexp replacement");
        }

        function test_save_with_watches_and_tasks_changed_runs_sync_commands() {
            open();
            mouseClick(sw("watches"));
            mouseClick(sw("backgroundTasks"));
            page.saveConfig();
            wait(50);
            var cmds = helper.calls.map(function(c) { return c.command; });
            verify(cmds.indexOf("watch_sync") >= 0);
            verify(cmds.indexOf("task_sync") >= 0);
            compare(helper.calls.filter(function(c) { return c.command === "watch_sync"; })[0].payload.enabled, true);
        }

        function test_kdeconnect_off_removes_phone_command_only_when_turned_off() {
            open({"kdeConnectEnabled": true});
            page.saveConfig();
            wait(50);
            compare(helper.calls.length, 0);
            mouseClick(sw("kdeConnect"));
            page.saveConfig();
            wait(50);
            compare(helper.calls.length, 1);
            compare(helper.calls[0].command, "kdeconnect_commands");
            compare(helper.calls[0].payload.action, "remove");
        }

        function test_kdeconnect_on_does_not_call_helper() {
            open();
            mouseClick(sw("kdeConnect"));
            page.saveConfig();
            wait(50);
            compare(helper.calls.length, 0);
        }

        function test_krunner_prefix_odd_values_are_cleaned() {
            var odd = ["", "   ", "two words", "x".repeat(10000), "\"; rm -rf ~ $(x) `", "a\nb", "ai\t", null, 5, "ÄÖ😀"];
            for (var i = 0; i < odd.length; i++) {
                helper.calls = [];
                open({"krunnerPrefix": odd[i]});
                mouseClick(sw("krunner"));
                page.saveConfig();
                wait(30);
                compare(helper.calls.length, 1);
                var p = helper.calls[0].payload.prefix;
                verify(typeof p === "string" && p.length > 0 && p.length <= 24 && !/\s/.test(p), "prefix " + JSON.stringify(odd[i]) + " -> " + JSON.stringify(p));
                page.destroy(); page = null; Draft.reset(); wait(30);
            }
        }

        function test_krunner_prefix_shell_metacharacters_pass_through_unquoted() {
            // desktop_sync gets the prefix in a JSON payload, but a word with quotes/$ is accepted as the KRunner word.
            // It is written into a plugin file; check the cleaned value is one that the helper must still validate.
            compare(Draft.cleanPrefix("$(x)"), "$(x)");
            compare(Draft.cleanPrefix("a;b"), "a;b");
        }

        function test_helper_error_reply_shows_and_clears() {
            open();
            helper.reply = JSON.stringify({"type": "desktop_status", "errors": ["No write access", "second"]});
            mouseClick(sw("dolphinMenu"));
            page.saveConfig();
            tryVerify(function() { return findChild(page, "featuresError").visible; }, 2000);
            compare(findChild(page, "featuresError").text, "No write access second");
            // next apply with success clears it
            helper.reply = JSON.stringify({"type": "desktop_status", "errors": []});
            mouseClick(sw("dolphinMenu"));
            page.saveConfig();
            tryVerify(function() { return !findChild(page, "featuresError").visible; }, 2000);
        }

        function test_helper_garbage_replies_show_generic_error() {
            var garbage = ["", "not json", "null", "[]", "{\"errors\": \"str\"}", "{\"errors\": [1,2]}", "\u0000", "x".repeat(100000)];
            for (var i = 0; i < garbage.length; i++) {
                open();
                helper.reply = garbage[i];
                mouseClick(sw("krunner"));
                page.saveConfig();
                wait(60);
                // must not throw; errorText is a string
                compare(typeof page.errorText, "string", "garbage " + i);
                page.destroy(); page = null; Draft.reset(); wait(30);
            }
        }

        function test_null_json_reply_is_reported_as_error() {
            open();
            helper.reply = "null";
            mouseClick(sw("krunner"));
            page.saveConfig();
            wait(80);
            // "null" parses; data.errors throws TypeError -> caught -> generic message. Expect an error shown.
            compare(findChild(page, "featuresError").visible, true);
        }

        function test_empty_reply_is_reported_as_error() {
            open();
            helper.reply = "";
            mouseClick(sw("krunner"));
            page.saveConfig();
            wait(80);
            compare(findChild(page, "featuresError").visible, true, "an empty helper reply means the install failed");
        }

        function test_screens_wide_and_narrow() {
            open(); wait(200);
            screenshot(page, "stress-features-wide");
            page.width = 420;
            wait(200);
            screenshot(page, "stress-features-narrow");
            // no label may be wider than the page
            Features.features.forEach(function(f) {
                var h = findChild(page, "featureHelp-" + f.id);
                verify(h.width <= 420 + 1, f.id + " help is " + h.width + " wide");
            });
        }

        function test_dependent_pages_receive_draft() {
            open();
            mouseClick(sw("screenshot"));
            compare(Draft.get("screenshotEnabled", "x"), true);
            mouseClick(sw("screenshot"));
            compare(Draft.get("screenshotEnabled", "x"), false);
            // non-desktop keys are also written to the draft on click
            mouseClick(sw("memory"));
            compare(Draft.get("memoryEnabled", "x"), false);
            page.destroy(); page = null; wait(50);
            expectFail("", "BUG: Draft keeps non-desktop keys (memoryEnabled...) after the page is destroyed; forget() only clears desktopKeys", TestCase.Continue);
            compare(Draft.get("memoryEnabled", "x"), "x", "a closed dialog leaves no draft behind");
        }
    }
}
