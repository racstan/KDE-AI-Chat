// Stress test: Settings -> Appearance (name, spin boxes, combos, accent, header buttons, notifications, shortcuts, reset).
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat/ShortcutList.js" as ShortcutList
import "../../org.kde.plasma.kdeaichat/contents/ui/chat/Prefs.js" as Prefs

Item {
    id: root
    width: 760
    height: 3600

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(singular, plural, count) { return count === 1 ? singular : plural; }
    property QtObject plasmoid: QtObject { property string id: ""; property QtObject configuration: QtObject {} }

    HarnessTestCase {
        id: tc
        name: "StressAppearance"
        readonly property url uiDir: Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/")
        property var page: null
        readonly property var base: ({"cfg_customIcon": "dialog-messages", "cfg_appDisplayName": "", "cfg_playNotificationSound": false,
            "cfg_notifyOnReply": true, "cfg_notifyOnError": true, "cfg_notifyOnScheduled": true, "cfg_notifyOnInput": true,
            "cfg_panelIconMode": "icon", "cfg_panelIconFile": "", "cfg_panelIconHoverOnly": false})

        function open(cfg, width) {
            var component = Qt.createComponent(uiDir + "ConfigAppearance.qml");
            verify(component.status === Component.Ready, component.errorString());
            page = component.createObject(root, Object.assign({"width": width || root.width, "height": root.height,
                "runHelper": function(command, payload, onDone) { onDone(JSON.stringify({"ok": false, "error": "invalid path"}), 0, ""); }}, base, cfg || {}));
            verify(page !== null);
            wait(50);
            return page;
        }
        function cleanup() { if (page) page.destroy(); page = null; wait(100); }
        function named(n) { var w = findChild(page, n); verify(w, n); return w; }
        function flip(n) { var c = named(n); c.toggle(); c.toggled(); }
        function typeSpin(spin, text) { spin.contentItem.text = text; spin.contentItem.accepted(); spin.valueModified(); }

        // ---- name ----
        function test_name_field_hostile_strings_round_trip() {
            open();
            var odd = ["", "   ", "x".repeat(10000), "\"; rm -rf ~ $(x) `id`", "😀 עברית 日本語", "a\nb", "<b>x</b>", "%1 %s {0}"];
            for (var i = 0; i < odd.length; i++) {
                page.cfg_appDisplayName = odd[i];
                compare(page.cfg_appDisplayName, odd[i]);
            }
        }
        function test_name_with_10k_chars_does_not_break_layout() {
            open({"cfg_appDisplayName": "x".repeat(10000)});
            wait(100);
            screenshot(page, "stress-appearance-10k-name");
            verify(page.width === root.width);
        }

        // ---- font scale spin ----
        function test_font_scale_clamps_and_junk_text() {
            open();
            var s = named("fontScaleSpin");
            s.value = 9999; s.valueModified();
            compare(page.cfg_chatFontScale, 200);
            s.value = -5; s.valueModified();
            compare(page.cfg_chatFontScale, 50);
            compare(s.valueFromText("abc"), 100);
            compare(s.valueFromText(""), 100);
            compare(s.valueFromText("150 %"), 150);
            compare(s.valueFromText("-20"), -20, "clamped later by the SpinBox");
            typeSpin(s, "1e9"); verify(page.cfg_chatFontScale >= 50 && page.cfg_chatFontScale <= 200, "value " + page.cfg_chatFontScale);
            typeSpin(s, "999999999999999999999"); verify(page.cfg_chatFontScale >= 50 && page.cfg_chatFontScale <= 200, "value " + page.cfg_chatFontScale);
        }
        function test_font_scale_saved_out_of_range_is_not_rewritten() {
            open({"cfg_chatFontScale": 500});
            var spin = named("fontScaleSpin");
            compare(Prefs.fontScale ? Prefs.fontScale(500) : 2, 2, "the chat clamps on use");
            expectFail("", "BUG: a saved text size outside 50..200 is shown clamped (200) by the SpinBox but cfg_chatFontScale stays 500 (display and saved value differ)", TestCase.Continue);
            compare(spin.value, page.cfg_chatFontScale);
        }

        // ---- popup size ----
        function test_popup_size_spins() {
            open();
            var w = named("popupWidthSpin"), h = named("popupHeightSpin");
            compare(w.from, 500); compare(h.from, 620);
            w.value = 100000; w.valueModified();
            compare(page.cfg_customPopupWidth, 4000);
            h.value = 1; h.valueModified();
            compare(page.cfg_customPopupHeight, 620);
            typeSpin(w, "abc");
            verify(page.cfg_customPopupWidth >= 500, "junk text gives " + page.cfg_customPopupWidth);
        }
        function test_popup_size_default_is_inside_the_spin_range() {
            open();
            var w = named("popupWidthSpin");
            verify(Prefs.defaults.customPopupWidth >= w.from, "default popup width " + Prefs.defaults.customPopupWidth + " is below the spin minimum " + w.from);
            verify(Prefs.defaults.customPopupHeight >= named("popupHeightSpin").from, "default height below the minimum");
        }
        function test_popup_size_saved_zero_shows_but_keeps() {
            open({"cfg_customPopupWidth": 0, "cfg_customPopupHeight": 0});
            compare(page.cfg_customPopupWidth, 0, "an untouched saved value is not rewritten by showing it");
        }

        // ---- combos ----
        function test_combos_round_trip_all_choices() {
            open();
            var map = {"densityCombo": "cfg_chatDensity", "chatStyleCombo": "cfg_chatStyle", "codeThemeCombo": "cfg_codeTheme", "historySideCombo": "cfg_historySide"};
            for (var n in map) {
                var c = named(n);
                verify(c.count >= 2, n);
                for (var i = c.count - 1; i >= 0; i--) { c.currentIndex = i; c.activated(i); compare(page[map[n]], c.currentValue, n + " " + i); }
            }
            page.destroy(); page = null; wait(30);
            open({"cfg_chatDensity": "roomy", "cfg_chatStyle": "bubbles", "cfg_codeTheme": "dark", "cfg_historySide": "right"});
            compare(named("densityCombo").currentValue, "roomy");
            compare(named("chatStyleCombo").currentValue, "bubbles");
            compare(named("codeThemeCombo").currentValue, "dark");
        }
        function test_combo_unknown_value_is_kept() {
            open({"cfg_chatDensity": "weird", "cfg_codeTheme": "x\"y", "cfg_chatStyle": ""});
            compare(page.cfg_chatDensity, "weird");
            compare(page.cfg_codeTheme, "x\"y");
        }

        // ---- accent colour ----
        function test_accent_values() {
            open();
            var odd = {"#ABC": "#aabbcc", "#aabbcc": "#aabbcc", "  #AABBCC  ": "#aabbcc", "red": "", "#12": "", "#gggggg": "", "javascript:1": "", "": "", "#aabbccdd": "", "\"; x": ""};
            for (var v in odd) {
                page.cfg_accentColor = v;
                compare(Prefs.accent(v), odd[v], JSON.stringify(v));
                // the swatch must never be an invalid color (would warn)
            }
            wait(50);
            page.cfg_accentColor = "#abc";
            compare(named("accentButton").text, "#aabbcc");
            page.cfg_accentColor = "bogus";
            compare(named("accentButton").text, "Plasma accent", "an unusable value reads as the Plasma accent");
        }

        // ---- header and layout switches ----
        function test_layout_switches_rapid() {
            open();
            var map = {"workspaceBarCheck": "cfg_showWorkspaceBar", "showHistoryCheck": "cfg_headerShowHistory", "showPinCheck": "cfg_headerShowPin",
                       "showSettingsCheck": "cfg_headerShowSettings", "showNewChatCheck": "cfg_headerShowNewChat", "showInfoCheck": "cfg_headerShowInfo"};
            for (var n in map) {
                var before = page[map[n]];
                for (var i = 0; i < 101; i++) flip(n);
                compare(page[map[n]], !before, n);
                compare(named(n).checked, !before);
            }
        }
        function test_header_can_hide_the_settings_button() {
            // hiding every header button including Settings could lock the user out of settings from the widget header
            open();
            ["showHistoryCheck", "showPinCheck", "showSettingsCheck", "showNewChatCheck", "showInfoCheck"].forEach(function(n) { named(n).checked = false; named(n).toggled(); });
            compare(page.cfg_headerShowSettings, false);
            // informational: still reachable via the Plasma context menu ("Configure"), nothing to assert beyond no crash
        }
        function test_notification_checks_round_trip() {
            open();
            var map = {"notifyReplyCheck": "cfg_notifyOnReply", "notifyErrorCheck": "cfg_notifyOnError", "notifyInputCheck": "cfg_notifyOnInput",
                       "notifyScheduledCheck": "cfg_notifyOnScheduled", "soundCheck": "cfg_playNotificationSound"};
            for (var n in map) {
                var b = page[map[n]];
                for (var i = 0; i < 51; i++) flip(n);
                compare(page[map[n]], !b, n);
            }
        }

        // ---- shortcuts ----
        function test_shortcut_overrides_json_edge_cases() {
            ["", "{", "null", "[]", "5", "\"x\"", "{\"newChat\": 5}", "{\"newChat\": null}", "{\"nope\": \"Ctrl+Q\"}", "{\"newChat\": \"\"}", "__proto__", "{\"__proto__\": \"x\"}"].forEach(function(j) {
                var warnings = ShortcutList.clashes(j);
                verify(Array.isArray(warnings), j);
                compare(ShortcutList.keysFor("newChat", j) !== "", true, "a default is always there for " + j);
            });
        }
        function test_shortcut_clash_detection() {
            var dup = JSON.stringify({"history": "Ctrl+N"});
            var c = ShortcutList.clashes(dup);
            compare(c.length, 1);
            compare(c[0].kind, "duplicate");
            compare(ShortcutList.clashes(JSON.stringify({"history": "ctrl+n"})).length, 1, "case is ignored");
            compare(ShortcutList.clashes(JSON.stringify({"history": "Control+N"})).length, 1, "alias Control");
            compare(ShortcutList.clashes(JSON.stringify({"history": "Shift+Ctrl+Shift+N"})).length, 1, "same as the incognito default");
            compare(ShortcutList.clashes(JSON.stringify({"newChat": "Ctrl+V"}))[0].kind, "reserved");
            compare(ShortcutList.clashes(JSON.stringify({"newChat": "Ctrl+v"}))[0].kind, "reserved", "lower case reserved");
            compare(ShortcutList.clashes(JSON.stringify({"newChat": "Return"}))[0].kind, "reserved");
            compare(ShortcutList.clashes(JSON.stringify({"newChat": "Ctrl+Enter"}))[0].kind, "reserved");
        }
        function test_shortcut_keys_with_plus_and_weird_text() {
            compare(ShortcutList.normalize("Ctrl++"), "Ctrl++");
            compare(ShortcutList.normalize("+"), "");
            compare(ShortcutList.normalize("Ctrl+Shift+"), "Ctrl+Shift++");
            compare(ShortcutList.normalize(null), "");
            compare(ShortcutList.normalize("\"; rm -rf"), "\"; rm -rf".charAt(0).toUpperCase() + "\"; rm -rf".slice(1).toLowerCase());
            compare(ShortcutList.normalize("😀"), "😀");
            ShortcutList.withKeys("", "newChat", "x".repeat(10000));
        }
        function test_shortcut_set_and_reset_through_the_editor() {
            open();
            var ed = named("shortcutsEditor");
            ed.setKeys("history", "Ctrl+Alt+H");
            compare(page.cfg_chatShortcuts, JSON.stringify({"history": "Ctrl+Alt+H"}));
            ed.setKeys("history", "Ctrl+H");
            compare(page.cfg_chatShortcuts, "", "default key drops the override");
            ed.setKeys("history", "Ctrl+N");
            verify(named("shortcutWarning_history").visible, "clash shown");
            verify(named("shortcutWarning_newChat").visible, "clash shown on both sides");
            named("shortcutReset_history").clicked();
            compare(page.cfg_chatShortcuts, "");
            verify(!named("shortcutWarning_history").visible);
        }
        function test_shortcut_set_all_nineteen_to_the_same_key() {
            open();
            var ed = named("shortcutsEditor");
            ShortcutList.shortcuts.forEach(function(s) { ed.setKeys(s.id, "Ctrl+Alt+Z"); });
            var warn = ShortcutList.clashes(page.cfg_chatShortcuts);
            compare(warn.length, ShortcutList.shortcuts.length - 1);
            wait(100);
            screenshot(page, "stress-appearance-all-clashes");
        }
        function test_shortcut_row_for_every_entry() {
            open();
            ShortcutList.shortcuts.forEach(function(s) { verify(findChild(page, "shortcutKeys_" + s.id), s.id); });
        }
        function test_shortcut_global_page_text_mentions_existing_page() {
            open();
            verify(named("shortcutNote").text.indexOf("Keyboard Shortcuts") >= 0);
        }

        // ---- icon ----
        function test_icon_mode_odd_values() {
            ["icon", "image", "animated", "video", "", "bogus", "<b>"].forEach(function(m) {
                open({"cfg_panelIconMode": m});
                wait(20);
                compare(page.cfg_panelIconMode, m);
                page.destroy(); page = null; wait(20);
            });
        }

        // ---- reset ----
        function test_reset_restores_defaults() {
            open({"cfg_appDisplayName": "x", "cfg_customIcon": "face-smile", "cfg_playNotificationSound": false, "cfg_notifyOnReply": false,
                  "cfg_chatFontScale": 150, "cfg_chatDensity": "roomy", "cfg_chatStyle": "bubbles", "cfg_codeTheme": "dark", "cfg_accentColor": "#abcdef",
                  "cfg_customPopupWidth": 900, "cfg_customPopupHeight": 900, "cfg_historySide": "right", "cfg_showWorkspaceBar": false,
                  "cfg_headerShowHistory": false, "cfg_headerShowPin": false, "cfg_headerShowSettings": false, "cfg_headerShowNewChat": false,
                  "cfg_headerShowInfo": false, "cfg_chatShortcuts": "{\"history\":\"Ctrl+Alt+H\"}", "cfg_panelIconMode": "image"});
            page.resetPage();
            var d = Prefs.defaults;
            compare(page.cfg_appDisplayName, "KDE AI Chat");
            compare(page.cfg_chatFontScale, d.chatFontScale);
            compare(page.cfg_chatDensity, d.chatDensity);
            compare(page.cfg_chatStyle, d.chatStyle);
            compare(page.cfg_codeTheme, d.codeTheme);
            compare(page.cfg_accentColor, d.accentColor);
            compare(page.cfg_customPopupWidth, d.customPopupWidth);
            compare(page.cfg_historySide, d.historySide);
            compare(page.cfg_showWorkspaceBar, d.showWorkspaceBar);
            compare(page.cfg_headerShowSettings, d.headerShowSettings);
            compare(page.cfg_chatShortcuts, "");
            compare(page.cfg_notifyOnReply, true);
            compare(page.cfg_panelIconMode, "icon");
            compare(page.cfg_playNotificationSound, true);
        }
        function test_reset_leaves_name_placeholder() {
            // after reset the name equals the default text instead of being empty, so a later rename of the product default is never picked up
            open({"cfg_appDisplayName": "x"});
            page.resetPage();
            compare(page.cfg_appDisplayName, "KDE AI Chat");
        }

        // ---- layout ----
        function test_screens() {
            open({"cfg_appDisplayName": "N".repeat(200), "cfg_accentColor": "#ff00ff", "cfg_chatShortcuts": "{\"history\":\"Ctrl+N\"}"});
            wait(300);
            screenshot(page, "stress-appearance-wide");
            page.destroy(); page = null; wait(30);
            open({"cfg_appDisplayName": "N".repeat(200), "cfg_chatShortcuts": "{\"history\":\"Ctrl+N\"}"}, 420);
            wait(300);
            screenshot(page, "stress-appearance-narrow");
            var key = named("shortcutKeys_newChat");
            var right = key.mapToItem(page, key.width, 0).x;
            expectFail("", "BUG: at the narrow width (~420px) the Appearance page is wider than the window: shortcut key buttons and help texts are cut off on the right", TestCase.Continue);
            verify(right <= 421, "shortcut key button right edge " + right);
        }
    }
}
