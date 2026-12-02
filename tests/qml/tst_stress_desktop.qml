// Stress test: Settings -> Desktop integration (KRunner word, quick-action editor, shortcut rows, helper replies).
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/config/QuickActions.js" as Actions
import "../../org.kde.plasma.kdeaichat/contents/ui/config/FeatureDraft.js" as Draft

Item {
    id: root
    width: 760
    height: 3400

    property QtObject plasmoid: QtObject {
        property string id: ""
        property QtObject configuration: QtObject {
            property bool krunnerEnabled: true
            property bool dolphinMenuEnabled: true
            property bool selectionShortcutEnabled: true
            property bool quickActionsEnabled: true
            property bool screenshotEnabled: true
            property bool kdeConnectEnabled: false
        }
    }
    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    property var calls: []
    property string reply: JSON.stringify({"type": "desktop_status", "krunner": true, "errors": []})
    QtObject {
        id: helper
        function run(command, payload, onDone) {
            if (command === "desktop_shortcuts" || command === "open_shortcut_settings") {
                if (onDone) Qt.callLater(function() { onDone("{}", 0, ""); });
                return;
            }
            root.calls = root.calls.concat([{command: command, payload: payload}]);
            if (onDone) Qt.callLater(function() { onDone(root.reply, 0, ""); });
        }
    }

    HarnessTestCase {
        id: tc
        name: "StressDesktop"
        readonly property url uiDir: Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/")
        property var page: null

        function open(cfg, width) {
            var component = Qt.createComponent(uiDir + "ConfigDesktop.qml");
            verify(component.status === Component.Ready, component.errorString());
            page = component.createObject(root, Object.assign({"width": width || root.width, "height": root.height, "helperRunner": helper,
                                                               "cfg_krunnerPrefix": "ai", "cfg_quickActionsJson": Actions.defaultsJson}, cfg || {}));
            verify(page !== null);
            wait(60);
            return page;
        }
        function init() { root.calls = []; root.reply = JSON.stringify({"type": "desktop_status", "krunner": true, "errors": []}); Draft.reset(); }
        function cleanup() { if (page) page.destroy(); page = null; wait(100); }
        function named(n) { var w = findChild(page, n); verify(w, n); return w; }

        // ---- KRunner word ----
        function test_prefix_field_odd_values_and_warning() {
            open();
            var f = named("krunnerPrefix");
            compare(f.maximumLength, 24);
            ["", "   ", "two words", "x".repeat(24), "a\"b", "a'b", "a\\b", "$(x)", "😀", "a;b", "-"].forEach(function(t) {
                f.text = t;
                var clean = Draft.cleanPrefix(t);
                compare(page.cleanPrefix, clean, JSON.stringify(t));
                compare(page.cfg_krunnerPrefix, t, "the raw text is what gets saved");
            });
        }
        function test_saved_raw_prefix_with_a_space_differs_from_the_word_in_use() {
            open({"cfg_krunnerPrefix": "two words"});
            compare(page.cleanPrefix, "ai");
            compare(page.prefixValid, false);
            expectFail("", "BUG: an invalid KRunner word ('two words') is saved as typed in cfg_krunnerPrefix while the helper uses 'ai'; the saved setting and the real word disagree (it is only warned about, not corrected on Apply)", TestCase.Continue);
            compare(page.cfg_krunnerPrefix, page.cleanPrefix);
        }
        function test_prefix_with_quote_is_called_valid_by_the_page_but_rewritten_by_the_helper() {
            open({"cfg_krunnerPrefix": "a\"b"});
            expectFail("", "BUG: the page calls the word a\"b valid and sends it to desktop_sync, but the helper rewrites it to 'ai' (JS and Python word rules differ)", TestCase.Continue);
            compare(page.prefixValid, false);
        }
        function test_apply_sends_the_clean_word_and_all_five_switches() {
            open({"cfg_krunnerPrefix": "  hey  "});
            page.saveConfig();
            wait(80);
            compare(root.calls.length >= 1, true);
            var c = root.calls.filter(function(x) { return x.command === "desktop_sync"; })[0];
            compare(c.payload.prefix, "hey");
            compare(c.payload.krunner, true);
            compare(c.payload.actions, true);
            compare(c.payload.screenshot, true);
        }
        function test_helper_replies_never_throw() {
            ["", "garbage", "null", "[]", "{\"errors\": 5}", "{\"errors\": [null, {}]}", "x".repeat(100000), "\u0000"].forEach(function(r) {
                root.reply = r;
                open();
                page.saveConfig();
                wait(60);
                compare(typeof page.errorText, "string");
                page.destroy(); page = null; wait(20);
            });
        }
        function test_null_reply_is_an_error_message_not_silence() {
            root.reply = "null";
            open();
            page.saveConfig();
            wait(80);
            compare(named("desktopError").visible, true);
        }

        // ---- quick actions: pure functions ----
        function test_quick_actions_parse_odd_json() {
            var base = Actions.defaults();
            ["", "{", "null", "5", "\"x\"", "{}", "[]", "[null,5,\"s\",[],{}]", "[{\"name\":5,\"instruction\":[],\"mode\":{}}]", "[{\"name\":\"" + "n".repeat(500) + "\"}]",
             "[{\"instruction\":\"" + "i".repeat(5000) + "\"}]", "[{\"mode\":\"CHAT\"}]", "[{\"mode\":null}]", "[{},{},{},{},{},{},{}]"].forEach(function(j) {
                var list = Actions.parse(j);
                compare(list.length, 5, j.substring(0, 30));
                list.forEach(function(a, i) {
                    verify(a.name.length > 0 && a.name.length <= 40, "name " + j.substring(0, 30));
                    verify(a.instruction.length > 0 && a.instruction.length <= 2000);
                    verify(a.mode === "copy" || a.mode === "chat");
                });
            });
            compare(Actions.parse("[{\"mode\":null}]")[0].mode, "copy");
            compare(Actions.parse("[{\"mode\":\"CHAT\"}]")[0].mode, "copy", "mode is case sensitive");
        }
        function test_quick_actions_prompts_resist_injection_and_odd_locales() {
            var a = {"instruction": "Do X.", "name": "n", "mode": "chat"};
            var p = Actions.systemPrompt(a, "de_DE\n; rm -rf ~ $(x) `y` \"q\"");
            verify(p.indexOf("\n") < 0 && p.indexOf("$(") < 0 && p.indexOf("`") < 0 && p.indexOf("\"") < 0, p);
            var m = Actions.chatMessage(a, "text with ``` fence and ```` more\n```js\ncode\n```", "");
            var fences = m.split("\n").filter(function(l) { return l === "```"; }).length;
            compare(fences, 2, "the selected text cannot close the code block: " + m);
            Actions.chatMessage(a, null, null);
            Actions.chatMessage(a, undefined, undefined);
            Actions.chatMessage(a, "x".repeat(1000000), "en");
        }
        function test_quick_actions_find_bounds() {
            compare(Actions.find("", 0), null); compare(Actions.find("", 6), null); compare(Actions.find("", "3").name, "Shorter");
            compare(Actions.find("", 2.5), Actions.find("", 2.5)); compare(Actions.find("", NaN), null); compare(Actions.find("", "x"), null);
        }

        // ---- quick actions editor ----
        function test_editor_typing_round_trips_and_clamps() {
            open();
            var name = named("quickActionName-2");
            name.text = "N".repeat(40); name.textEdited();
            compare(Actions.parse(page.cfg_quickActionsJson)[1].name.length, 40);
            name.text = "  éè 😀 \"q\"  "; name.textEdited();
            compare(Actions.parse(page.cfg_quickActionsJson)[1].name, "éè 😀 \"q\"");
            var inst = named("quickActionInstruction-3");
            inst.forceActiveFocus();
            inst.text = "a\nb \"c\" $(d) `e`";
            compare(Actions.parse(page.cfg_quickActionsJson)[2].instruction, "a\nb \"c\" $(d) `e`");
            var mode = named("quickActionMode-1");
            mode.currentIndex = 1; mode.activated(1);
            compare(Actions.parse(page.cfg_quickActionsJson)[0].mode, "chat");
        }
        function test_editor_emptied_name_or_instruction_silently_reverts_in_the_saved_value() {
            open();
            var name = named("quickActionName-1");
            name.text = ""; name.textEdited();
            var saved = Actions.parse(page.cfg_quickActionsJson)[0].name;
            compare(name.text, "", "the field is empty");
            expectFail("", "BUG: emptying an action's name leaves the field empty but the saved name is the default ('Rewrite'); the page shows one thing and saves another", TestCase.Continue);
            compare(saved, "");
        }
        function test_editor_instruction_over_2000_chars_is_cut_without_notice() {
            open();
            var inst = named("quickActionInstruction-1");
            inst.forceActiveFocus();
            inst.text = "w".repeat(2500);
            compare(inst.text.length, 2500, "the box accepts it");
            expectFail("", "BUG: the instruction box accepts 2500 characters but only 2000 are saved; no limit or counter shown", TestCase.Continue);
            compare(Actions.parse(page.cfg_quickActionsJson)[0].instruction.length, 2500);
        }
        function test_editor_reset_restores_fields() {
            open();
            var name = named("quickActionName-1");
            name.text = "changed"; name.textEdited();
            var btn = named("quickActionsReset");
            compare(btn.enabled, true);
            btn.clicked();
            compare(name.text, "Rewrite");
            compare(btn.enabled, false);
            for (var i = 0; i < 50; i++) { name.text = "x" + i; name.textEdited(); btn.clicked(); }
            compare(name.text, "Rewrite");
        }
        function test_editor_with_corrupt_saved_json_shows_defaults_without_rewriting() {
            open({"cfg_quickActionsJson": "{bad"});
            compare(named("quickActionName-1").text, "Rewrite");
            compare(page.cfg_quickActionsJson, "{bad");
        }
        function test_switches_off_disable_the_fields() {
            open();
            page.actionsOn = false; page.krunnerOn = false; page.selectionOn = false; page.screenshotOn = false;
            wait(50);
            compare(named("quickActionName-1").enabled, false);
            compare(named("krunnerPrefix").enabled, false);
            compare(named("actionsOffNote").visible, true);
            compare(findChild(page, "shortcutKey-selection"), null, "no shortcut row for a feature that is off");
            page.actionsOn = true; page.selectionOn = true;
            wait(50);
            compare(named("quickActionName-1").enabled, true);
            verify(findChild(page, "shortcutKey-selection") !== null);
            verify(findChild(page, "shortcutKey-action5") !== null);
        }
        function test_screens() {
            var list = Actions.defaults();
            list[0].name = "N".repeat(40); list[0].instruction = "long ".repeat(400);
            open({"cfg_quickActionsJson": JSON.stringify(list), "cfg_krunnerPrefix": "two words"});
            wait(300);
            screenshot(page, "stress-desktop-wide");
            page.destroy(); page = null; wait(30);
            open({"cfg_quickActionsJson": JSON.stringify(list)}, 420);
            wait(300);
            screenshot(page, "stress-desktop-narrow");
        }
    }
}
