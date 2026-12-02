// Stress test: Settings -> Chat (limits, workspace field, prompt templates, per-chat switch, behaviour, reset).
import QtQuick
import QtQuick.Controls as QQC2
import QtTest

Item {
    id: root
    width: 760
    height: 1800

    property QtObject plasmoid: QtObject {
        property string id: ""
        property QtObject configuration: QtObject {
            property string chatShortcuts: ""
        }
    }
    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(singular, plural, count) { return count === 1 ? singular : plural; }

    HarnessTestCase {
        id: tc
        name: "StressChat"
        readonly property url uiDir: Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/")
        property var page: null

        function open(cfg, width) {
            var component = Qt.createComponent(uiDir + "ConfigChat.qml");
            verify(component.status === Component.Ready, component.errorString());
            page = component.createObject(root, Object.assign({"width": width || root.width, "height": root.height,
                "cfg_contextMessageLimit": -1, "cfg_autoNameChats": true, "cfg_promptTemplates": "[]",
                "cfg_openCodeWorkspaceCwd": "", "cfg_perChatModelSettings": false, "cfg_perChatPriority": "chat"}, cfg || {}));
            verify(page !== null);
            wait(50);
            return page;
        }
        function cleanup() {
            if (page)
                page.destroy();
            page = null;
            wait(100);
        }
        function flip(n) { var c = named(n); verify(c, n); c.toggle(); c.toggled(); }
        function named(n) { return findChild(page, n); }
        function typeIn(field, text) {
            field.text = text;
            field.textEdited();
        }
        function templates() { return JSON.parse(page.cfg_promptTemplates); }
        function editor() {
            var e = null;
            (function walk(i) { if (!i || e) return; if (i.hasOwnProperty("editingIndex") && i.hasOwnProperty("templates")) { e = i; return; } for (var k = 0; k < i.children.length; k++) walk(i.children[k]); })(page);
            verify(e, "template editor");
            return e;
        }

        // ---- context limit spin box ----
        function test_limit_spin_clamps_and_survives_junk() {
            open();
            var spin = page.contentItem ? null : null;
            var s = tc.findSpin();
            verify(s, "spin box");
            s.value = 500;
            compare(page.cfg_contextMessageLimit, 99, "above max clamps to 99");
            s.value = -50;
            compare(page.cfg_contextMessageLimit, -1, "below min clamps to -1");
            s.value = 0;
            compare(page.cfg_contextMessageLimit, 0);
            compare(s.textFromValue(0), "0");
            compare(s.valueFromText("abc"), -1, "junk means All");
            compare(s.valueFromText(""), -1);
            compare(s.valueFromText("7abc"), 7);
            compare(s.valueFromText("-9999"), -9999, "valueFromText is clamped by the SpinBox");
            s.contentItem.text = "12345678901234567890";
            s.contentItem.accepted();
            verify(page.cfg_contextMessageLimit >= -1 && page.cfg_contextMessageLimit <= 99, "huge typed value is clamped: " + page.cfg_contextMessageLimit);
        }
        function findSpin() {
            return find(page, function(i) { return i instanceof QQC2.SpinBox; });
        }
        function find(item, test) {
            if (!item) return null;
            if (test(item)) return item;
            for (var i = 0; i < (item.children || []).length; i++) { var f = find(item.children[i], test); if (f) return f; }
            return null;
        }
        function test_limit_spin_all_text() {
            open();
            compare(findSpin().textFromValue(-1), "All (up to 100)");
            open({"cfg_contextMessageLimit": 1234});
        }
        function test_limit_saved_out_of_range_is_not_silently_rewritten() {
            // Plasma could carry an out-of-range value from an older config; a page that clamps it changes the config on Apply.
            open({"cfg_contextMessageLimit": 1000});
            expectFail("", "BUG: a saved limit above 99 (e.g. 1000 from an old config) is clamped to 99 by the SpinBox alias and saved back on OK without the user touching it", TestCase.Continue);
            compare(page.cfg_contextMessageLimit, 1000);
        }

        // ---- workspace field ----
        function test_workspace_odd_values_round_trip_exactly() {
            open();
            var f = named("defaultWorkspaceField");
            var odd = ["/srv/work", "  leading and trailing  ", "relative/path", "../../etc", "file:///x y", "javascript:alert(1)",
                       "/tmp/\"; rm -rf ~ $(x) `id`", "/tmp/new\nline", "/tmp/日本語/😀/עברית", "~/a b", "~", "~/", "/"];
            for (var i = 0; i < odd.length; i++) {
                typeIn(f, odd[i]);
                var home = page.home.replace(/^file:\/\//, "");
                var expected = odd[i] === "~" ? home : (odd[i].indexOf("~/") === 0 ? home + odd[i].substring(1) : odd[i]);
                compare(page.cfg_openCodeWorkspaceCwd, expected, "saved value for " + JSON.stringify(odd[i]));
            }
        }
        function test_workspace_10k_chars_is_limited_to_4096_in_the_field_but_not_in_cfg() {
            open();
            var f = named("defaultWorkspaceField");
            var long = "/" + "a".repeat(10000);
            f.forceActiveFocus();
            f.text = "";
            keyClick(Qt.Key_A); // real typing path
            compare(f.maximumLength, 4096);
            page.cfg_openCodeWorkspaceCwd = long;   // e.g. from an old config
            wait(20);
            verify(f.text.length <= 4096, "field text length " + f.text.length);
            compare(page.cfg_openCodeWorkspaceCwd.length, 10001, "the saved value is not truncated just by showing it");
        }
        function test_workspace_shows_home_as_tilde_and_reopens_the_same() {
            open();
            var home = page.home.replace(/^file:\/\//, "");
            page.cfg_openCodeWorkspaceCwd = home + "/proj";
            compare(named("defaultWorkspaceField").text, "~/proj");
            var saved = page.cfg_openCodeWorkspaceCwd;
            page.destroy(); page = null; wait(30);
            open({"cfg_openCodeWorkspaceCwd": saved});
            compare(named("defaultWorkspaceField").text, "~/proj");
            // lookalike prefix is not shown as ~
            page.cfg_openCodeWorkspaceCwd = home + "2/proj";
            compare(named("defaultWorkspaceField").text, home + "2/proj");
        }

        // ---- templates ----
        function test_templates_add_normalises_name_and_keeps_prompt() {
            open();
            var e = editor();
            e.save(-2, "  //My Name  here ", "  text with \"quotes\" and $(x) `y` \\ \n second line  ");
            var t = templates();
            compare(t.length, 1);
            compare(t[0].name, "My-Name-here");
            compare(t[0].prompt, "text with \"quotes\" and $(x) `y` \\ \n second line");
        }
        function test_templates_rejects_empty_and_slash_only_names() {
            open();
            var e = editor();
            ["", "   ", "/", "////", "\n\t"].forEach(function(n) { e.save(-2, n, "x"); });
            compare(templates().length, 0);
        }
        function test_templates_duplicate_names_are_rejected_or_replace() {
            open();
            var e = editor();
            e.save(-2, "dup", "one");
            e.save(-2, "dup", "two");
            var n = templates().filter(function(t) { return t.name === "dup"; }).length;
            expectFail("", "BUG: two templates can have the same /name; only the first can ever be inserted, the second is dead and nothing tells the user", TestCase.Continue);
            compare(n, 1);
        }
        function test_templates_name_case_variants() {
            open();
            var e = editor();
            e.save(-2, "Review", "one");
            e.save(-2, "review", "two");
            // informational: both kept
            compare(templates().length, 2);
        }
        function test_templates_empty_prompt_is_saved() {
            open();
            editor().save(-2, "empty", "");
            var t = templates();
            compare(t.length, 1);
            expectFail("", "BUG: a template with an empty text can be saved (Save only checks the name); /empty then inserts nothing", TestCase.Continue);
            compare(t.length, 0);
        }
        function test_templates_huge_prompt_and_unicode() {
            open();
            var e = editor();
            var big = "é😀עברית ".repeat(2000);
            e.save(-2, "日本語😀", big);
            var t = templates();
            compare(t[0].prompt, big.trim());
            compare(t[0].name, "日本語😀");
            e.save(-2, "n".repeat(10000), "x");
            compare(templates().length, 2);
            wait(50);
            tc.screenshot(page, "stress-chat-huge-template");
        }
        function test_templates_name_length_has_no_limit() {
            open();
            editor().save(-2, "n".repeat(10000), "x");
            expectFail("", "BUG: a template name can be 10000 chars long (no maximum); it would make the / menu unusable", TestCase.Continue);
            verify(templates().length === 0 || templates()[0].name.length <= 64);
        }
        function test_templates_add_remove_60() {
            open();
            var e = editor();
            for (var i = 0; i < 60; i++)
                e.save(-2, "t" + i, "text " + i);
            compare(templates().length, 60);
            wait(100);
            tc.screenshot(page, "stress-chat-60-templates");
            for (var j = 0; j < 30; j++)
                e.remove(0);
            compare(templates().length, 30);
            compare(templates()[0].name, "t30");
            for (j = 0; j < 30; j++)
                e.remove(templates().length - 1);
            compare(templates().length, 0);
            e.remove(5);    // out of range: no crash, nothing removed
            e.remove(-1);
            compare(templates().length, 0);
        }
        function test_templates_remove_negative_index_removes_last_element() {
            open();
            var e = editor();
            e.save(-2, "a", "1"); e.save(-2, "b", "2");
            e.remove(-1);
            expectFail("", "BUG: TemplatesEditor.remove(-1) splices from the end and deletes the LAST template (no index range check; only reachable via a stale row index)", TestCase.Continue);
            compare(templates().length, 2, "remove(-1) must not delete anything");
        }
        function test_templates_edit_replaces_in_place() {
            open();
            var e = editor();
            e.save(-2, "a", "1"); e.save(-2, "b", "2");
            e.save(0, "a2", "11");
            compare(templates()[0].name, "a2");
            compare(templates().length, 2);
            e.save(7, "late", "x");   // index past the end appends
            compare(templates().length, 3);
        }
        function test_templates_corrupt_saved_json_does_not_warn_or_crash() {
            var bad = ["", "{bad", "null", "{}", "5", "\"str\"", "[{\"name\":null,\"prompt\":null}]", "[{}]"];
            for (var i = 0; i < bad.length; i++) {
                open({"cfg_promptTemplates": bad[i]});
                wait(30);
                verify(page !== null, "page for " + bad[i]);
                page.destroy(); page = null; wait(20);
            }
        }
        function test_templates_corrupt_entry_survives_a_later_add() {
            skip("BUG: a null entry in promptTemplates ([null]) gives 'TypeError: Value is null' x4 per row in TemplatesEditor.qml lines 69,74,88,95 (rows read modelData.name without a null check); also a non-string prompt warns Unable to assign QVariantMap to QString at line 74");
            open({"cfg_promptTemplates": "[{\"name\":\"ok\",\"prompt\":\"p\"}, null, 5]"});
            editor().save(-2, "new", "x");
            compare(templates().length, 4, "unusable entries are kept as they are");
        }
        function test_templates_rows_tolerate_null_entries() {
            skip("BUG: same as above: [null] / [1] entries print TypeErrors; the row should skip non-objects (see test_templates_corrupt_entry_survives_a_later_add)");
            open({"cfg_promptTemplates": "[null]"});
            wait(50);
        }
        function test_templates_editor_save_button_state() {
            open();
            var e = editor();
            var add = find(page, function(i) { return i instanceof QQC2.Button && i.text === "Add template"; });
            verify(add);
            add.clicked();
            compare(e.editingIndex, -2);
            var save = find(page, function(i) { return i instanceof QQC2.Button && i.text === "Save"; });
            compare(save.enabled, false, "empty name: save disabled");
            var nameField = find(page, function(i) { return i instanceof QQC2.TextField && i.placeholderText === "Name, e.g. review"; });
            nameField.text = "///";
            compare(save.enabled, false, "slashes only: save disabled");
            nameField.text = "x";
            compare(save.enabled, true);
            // Enter in the prompt field with an empty name does nothing
            nameField.text = "";
            var promptField = find(page, function(i) { return i instanceof QQC2.TextField && i.placeholderText === "Text that replaces /name"; });
            promptField.text = "hello";
            promptField.accepted();
            compare(templates().length, 0);
            tc.screenshot(page, "stress-chat-template-editor");
        }

        // ---- switches ----
        function test_per_chat_switch_rapid_toggling() {
            open();
            var sw = named("perChatSwitch");
            for (var i = 0; i < 101; i++)
                mouseClick(sw);
            compare(page.cfg_perChatModelSettings, true);
            compare(named("chatWinsRadio").visible, true);
            mouseClick(sw);
            compare(named("chatWinsRadio").visible, false);
            compare(page.cfg_perChatModelSettings, false);
        }
        function test_priority_value_survives_switch_off_and_on() {
            open({"cfg_perChatModelSettings": true});
            mouseClick(named("mainWinsRadio"));
            mouseClick(named("perChatSwitch"));
            mouseClick(named("perChatSwitch"));
            compare(page.cfg_perChatPriority, "main");
            compare(named("mainWinsRadio").checked, true);
        }
        function test_priority_unknown_saved_value_is_treated_as_chat_but_kept() {
            open({"cfg_perChatModelSettings": true, "cfg_perChatPriority": "garbage"});
            compare(named("chatWinsRadio").checked, true);
            compare(named("mainWinsRadio").checked, false);
            compare(page.cfg_perChatPriority, "garbage");
        }
        function test_checkboxes_round_trip() {
            var names = {"askUserCheck": "cfg_allowAskUser", "incognitoAskCheck": "cfg_incognitoAskBeforeLeaving", "warnModelSwitchCheck": "cfg_warnModelSwitchCache"};
            open();
            for (var n in names) {
                var cb = named(n), before = page[names[n]];
                for (var i = 0; i < 51; i++)
                    mouseClick(cb);
                compare(page[names[n]], !before, n);
                page[names[n]] = before;
                compare(cb.checked, before, n + " follows cfg");
            }
        }
        function test_behaviour_controls_round_trip() {
            open();
            flip("autoScrollCheck"); compare(page.cfg_autoScroll, false);
            flip("confirmDeleteCheck"); compare(page.cfg_confirmDeleteChat, true);
            flip("newChatOnOpenCheck"); compare(page.cfg_newChatOnOpen, true);
            var combo = named("timeFormatCombo");
            combo.currentIndex = 1; combo.activated(1);
            compare(page.cfg_timeFormat, "12h");
            var sk = named("sendKeyCombo");
            sk.currentIndex = 1; sk.activated(1);
            compare(page.cfg_sendKey, "ctrlEnter");
            page.destroy(); page = null; wait(30);
            open({"cfg_sendKey": "ctrlEnter", "cfg_timeFormat": "12h", "cfg_autoScroll": false, "cfg_confirmDeleteChat": true, "cfg_newChatOnOpen": true});
            compare(named("sendKeyCombo").currentValue, "ctrlEnter");
            compare(named("timeFormatCombo").currentValue, "12h");
            compare(named("autoScrollCheck").checked, false);
        }
        function test_behaviour_unknown_saved_choice_shown_as_first_but_kept() {
            open({"cfg_sendKey": "bogus", "cfg_timeFormat": "weird"});
            compare(page.cfg_sendKey, "bogus");
            compare(named("sendKeyCombo").currentValue, "enter", "the combo shows the first choice for an unknown value (display only)");
        }

        // ---- reset ----
        function test_reset_page_restores_every_setting_but_templates() {
            open({"cfg_contextMessageLimit": 5, "cfg_autoNameChats": false, "cfg_allowAskUser": false, "cfg_incognitoAskBeforeLeaving": false,
                  "cfg_openCodeWorkspaceCwd": "/x", "cfg_perChatModelSettings": true, "cfg_perChatPriority": "main",
                  "cfg_warnModelSwitchCache": false, "cfg_sendKey": "ctrlEnter", "cfg_timeFormat": "12h", "cfg_autoScroll": false,
                  "cfg_confirmDeleteChat": true, "cfg_newChatOnOpen": true, "cfg_promptTemplates": "[{\"name\":\"a\",\"prompt\":\"b\"}]"});
            page.resetPage();
            compare(page.cfg_contextMessageLimit, -1);
            compare(page.cfg_autoNameChats, true);
            compare(page.cfg_allowAskUser, true);
            compare(page.cfg_openCodeWorkspaceCwd, "");
            compare(page.cfg_perChatModelSettings, false);
            compare(page.cfg_perChatPriority, "chat");
            compare(page.cfg_warnModelSwitchCache, true);
            compare(page.cfg_sendKey, "enter");
            compare(page.cfg_timeFormat, "24h");
            compare(page.cfg_autoScroll, true);
            compare(page.cfg_confirmDeleteChat, false);
            compare(page.cfg_newChatOnOpen, false);
            compare(templates().length, 1);
            compare(named("defaultWorkspaceField").text, "");
            expectFail("", "BUG: 'Reset this page' does not reset 'Ask before leaving an incognito chat' (missing from Prefs.chatPageDefaults)", TestCase.Continue);
            compare(page.cfg_incognitoAskBeforeLeaving, true);
        }
        function test_reset_twice_and_reset_while_editing_a_template() {
            open();
            var e = editor();
            e.editingIndex = -2;
            page.resetPage();
            page.resetPage();
            compare(e.editingIndex, -2, "reset leaves the open editor (informational)");
        }

        // ---- layout ----
        function widest(item, limit) {
            var worst = 0;
            (function walk(i) {
                if (!i || !i.visible) return;
                if (i instanceof QQC2.Label || i instanceof QQC2.TextField) {
                    var right = i.mapToItem(page, i.width, 0).x;
                    if (right > worst) worst = right;
                }
                for (var k = 0; k < i.children.length; k++) walk(i.children[k]);
            })(item);
            return worst;
        }
        function test_narrow_page_with_ordinary_data_fits() {
            open({"cfg_promptTemplates": JSON.stringify([{"name": "summarize", "prompt": "Summarize this"}])}, 420);
            wait(200);
            var w = widest(page, 420);
            tc.screenshot(page, "stress-chat-narrow-ordinary");
            expectFail("", "BUG: at the narrow width (~420px) the Chat page content is wider than the page (help texts and the workspace field are cut off on the right)", TestCase.Continue);
            verify(w <= 421, "widest label/field right edge " + w);
        }
        function test_screens_wide_narrow() {
            open({"cfg_perChatModelSettings": true, "cfg_promptTemplates": JSON.stringify([{"name": "a".repeat(80), "prompt": "long ".repeat(300)}, {"name": "ok", "prompt": "short"}]),
                  "cfg_openCodeWorkspaceCwd": "/very/long/" + "dir/".repeat(80)});
            wait(300);
            tc.screenshot(page, "stress-chat-wide");
            page.destroy(); page = null; wait(30);
            open({"cfg_perChatModelSettings": true, "cfg_promptTemplates": JSON.stringify([{"name": "a".repeat(80), "prompt": "long ".repeat(300)}]),
                  "cfg_openCodeWorkspaceCwd": "/very/long/" + "dir/".repeat(80)}, 420);
            wait(300);
            tc.screenshot(page, "stress-chat-narrow");
        }
    }
}
