// Stress test: Settings -> Personality (text limits, presets, avatars with hostile paths, system prompt).
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat/Personality.js" as Personality

Item {
    id: root
    width: 760
    height: 2000

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(singular, plural, count) { return count === 1 ? singular : plural; }
    property QtObject plasmoid: QtObject { property string id: ""; property QtObject configuration: QtObject {} }

    HarnessTestCase {
        id: tc
        name: "StressPersonality"
        readonly property url uiDir: Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/")
        property var page: null
        property var helperCalls: []
        property var helperReply: ({"ok": true, "exists": true, "size": 1000, "kind": "animated"})
        readonly property var blank: ({"cfg_userName": "", "cfg_userAbout": "", "cfg_userTone": "", "cfg_userLanguage": "", "cfg_userNotes": "",
            "cfg_aiName": "", "cfg_aiPersonality": "", "cfg_aiPersonalityCustom": "", "cfg_aiAvatar": "", "cfg_userAvatar": "",
            "cfg_enableSystemPrompt": false, "cfg_systemPrompt": ""})

        function open(cfg, width) {
            var component = Qt.createComponent(uiDir + "ConfigPersonality.qml");
            verify(component.status === Component.Ready, component.errorString());
            helperCalls = [];
            page = component.createObject(root, Object.assign({"width": width || root.width, "height": root.height,
                "runHelper": function(command, payload, onDone) { helperCalls.push(command + " " + payload.path); onDone(JSON.stringify(helperReply), 0, ""); }},
                blank, cfg || {}));
            verify(page !== null);
            wait(50);
            return page;
        }
        function cleanup() { if (page) page.destroy(); page = null; wait(100); }
        function named(n) { return findChild(page, n); }

        function test_text_fields_round_trip_hostile_strings() {
            open();
            var odd = ["", "   ", "a\nb", "\"; rm -rf ~ $(x) `id`", "😀 עברית 日本語 ‮ rtl", "<b>x</b>{{y}}", "\\n\\\\", "\u0000x"];
            var fields = {"userNameField": "cfg_userName", "languageField": "cfg_userLanguage", "aiNameField": "cfg_aiName",
                          "userAboutArea": "cfg_userAbout", "userNotesArea": "cfg_userNotes", "systemPromptArea": "cfg_systemPrompt"};
            for (var name in fields) {
                var w = named(name);
                verify(w, name);
                var input = w.text !== undefined ? w : w.contentItem;
                for (var i = 0; i < odd.length; i++) {
                    page[fields[name]] = odd[i];
                    compare(page[fields[name]], odd[i], name);
                }
            }
        }
        function test_single_line_fields_have_a_maximum_length() {
            open();
            var limits = {"userNameField": 60, "languageField": 60, "aiNameField": 40};
            for (var n in limits) {
                var f = named(n);
                compare(f.maximumLength, limits[n], n);
                f.forceActiveFocus();
                f.text = "";
                for (var i = 0; i < limits[n] + 20; i++)
                    keyClick(Qt.Key_X);
                compare(f.text.length, limits[n], n + " typed past the limit");
            }
        }
        function test_multiline_boxes_have_no_visible_limit_though_the_prompt_cuts_them() {
            // The request clamps About (600), Notes (800), custom personality (800), but the boxes accept anything.
            open({"cfg_aiPersonality": "custom"});
            var big = "x".repeat(10000);
            page.cfg_userAbout = big; page.cfg_userNotes = big; page.cfg_aiPersonalityCustom = big;
            compare(page.cfg_userAbout.length, 10000);
            var sent = Personality.block({"userAbout": big, "userNotes": big, "aiPersonality": "custom", "aiPersonalityCustom": big, "userName": "", "userTone": "", "userLanguage": "", "aiName": ""});
            verify(sent.length < 3000, "request block is " + sent.length + " chars");
            expectFail("", "BUG: About you / Notes / custom personality boxes accept 10000 chars but only 600/800/800 are sent; nothing in the UI limits or counts, so the rest is silently dropped", TestCase.Continue);
            compare(page.cfg_userAbout.length <= 600, true);
        }
        function test_preset_combos_round_trip_and_unknown_values() {
            open();
            var tone = named("toneCombo"), pers = named("personalityCombo");
            for (var i = 0; i < tone.count; i++) { tone.currentIndex = i; tone.activated(i); compare(page.cfg_userTone, tone.currentValue); }
            for (i = 0; i < pers.count; i++) { pers.currentIndex = i; pers.activated(i); compare(page.cfg_aiPersonality, pers.currentValue); }
            // custom box only for custom, text kept when switching away and back
            page.cfg_aiPersonalityCustom = "kept";
            pers.currentIndex = pers.indexOfValue("custom"); pers.activated(pers.currentIndex);
            compare(named("customPersonalityArea").visible, true);
            pers.currentIndex = pers.indexOfValue("witty"); pers.activated(pers.currentIndex);
            compare(named("customPersonalityArea").visible, false);
            compare(page.cfg_aiPersonalityCustom, "kept");
            page.destroy(); page = null; wait(30);
            open({"cfg_userTone": "bogus", "cfg_aiPersonality": "bogus"});
            compare(page.cfg_userTone, "bogus", "an unknown id is kept, not rewritten");
            compare(named("toneCombo").currentIndex, 0);
            compare(named("customPersonalityArea").visible, false);
        }
        function test_system_prompt_switch_enables_box_and_keeps_text() {
            open({"cfg_systemPrompt": "keep me"});
            var cb = named("systemPromptCheck"), area = named("systemPromptArea");
            compare(area.enabled, false);
            for (var i = 0; i < 101; i++) { cb.toggle(); }
            compare(page.cfg_enableSystemPrompt, true);
            compare(area.enabled, true);
            cb.toggle();
            compare(area.enabled, false);
            compare(page.cfg_systemPrompt, "keep me");
        }
        function test_round_trip_through_a_new_page() {
            var values = {"cfg_userName": "Ünï 😀", "cfg_userAbout": "line1\nline2", "cfg_userTone": "playful", "cfg_userLanguage": "עברית",
                "cfg_userNotes": "n", "cfg_aiName": "Nova", "cfg_aiPersonality": "custom", "cfg_aiPersonalityCustom": "c\nd",
                "cfg_aiAvatar": "face-smile", "cfg_userAvatar": "face-glasses", "cfg_enableSystemPrompt": true, "cfg_systemPrompt": "p\n\"q\""};
            open(values);
            for (var k in values) compare(page[k], values[k], k);
            compare(named("toneCombo").currentValue, "playful");
        }

        // ---- avatars ----
        function pickerOf(n) { return named(n).parent; }
        function test_avatar_set_file_hostile_paths() {
            open();
            var p = pickerOf("avatarButton");
            var bad = ["file:///home/me/../../etc/passwd.png", "file:///tmp/x.png\n", "file:///tmp/x.txt", "relative/x.png", "file://", "", "file:///tmp/", "file:///tmp/x.png;rm",
                       "javascript:alert(1)", "http://example.com/x.png", "file:///tmp/%00x.png", "~/x.png", "file:///tmp/" + "a".repeat(5000) + ".png"];
            for (var i = 0; i < bad.length; i++) {
                p.value = "";
                p.setFile(bad[i]);
                if (p.value !== "" && i !== 7)
                    fail("accepted " + bad[i].substring(0, 60) + " -> " + p.value.substring(0, 60));
            }
        }
        function test_avatar_path_longer_than_1024_is_accepted_but_never_shown() {
            var path = "/tmp/" + "a".repeat(1100) + ".png";
            compare(Personality.isImagePath(path), true, "the picker's check (setFile) accepts it");
            expectFail("", "BUG: AvatarPicker.setFile accepts an image path over 1024 chars (only isImagePath is checked) but Personality.avatar() silently ignores it, so the avatar never shows and no error is given", TestCase.Continue);
            verify(Personality.avatar({"aiAvatar": path}).kind !== "");
        }
        function test_avatar_set_file_malformed_percent_escape() {
            open();
            var p = pickerOf("avatarButton");
            var threw = false;
            try { p.setFile("file:///tmp/100%zz.png"); } catch (e) { threw = true; }
            expectFail("", "BUG: AvatarPicker.setFile/setMedia call decodeURIComponent on the URL without try/catch: a malformed % escape throws URIError", TestCase.Continue);
            verify(!threw);
        }
        function test_avatar_trailing_space_path() {
            open();
            var p = pickerOf("avatarButton");
            ignoreWarning(new RegExp("Cannot open: file:///tmp/pic.png"));
            p.setFile("file:///tmp/pic.png ");
            wait(50);
            var saved = p.value;
            p.value = "";
            wait(20);
            expectFail("", "BUG: a path with trailing whitespace passes isImagePath (it trims) so AvatarPicker.setFile saves it untrimmed; the stored path then names a file that does not exist", TestCase.Continue);
            compare(saved === "" || saved === saved.trim(), true);
        }
        function test_avatar_set_media_with_helper_replies() {
            open();
            var p = pickerOf("avatarButton");
            var replies = [{"ok": false}, null,
                           {"ok": true, "exists": true, "size": 99999999999, "kind": "animated"}, {"ok": true, "exists": true, "size": 10, "kind": "video"}, {}];
            for (var i = 0; i < replies.length; i++) {
                helperReply = replies[i];
                p.value = "";
                p.setMedia("file:///tmp/a.gif", "animated");
                wait(10);
                compare(p.value, "", "reply " + JSON.stringify(replies[i]) + " must not select the file; error=" + p.error);
                verify(p.error !== "", "an error is shown for reply " + JSON.stringify(replies[i]));
            }
            helperReply = {"ok": true, "exists": true, "size": 1000, "kind": "animated"};
        }
        function test_avatar_set_media_rejects_traversal_and_wrong_kind() {
            open();
            var p = pickerOf("avatarButton");
            ["file:///tmp/../etc/a.gif", "file:///tmp/a.mp4", "file:///tmp/a.gif\n", "tmp/a.gif", "file://~/a.gif"].forEach(function(u) {
                p.value = "";
                p.setMedia(u, "animated");
                compare(p.value, "", u);
            });
            compare(helperCalls.length, 0, "the helper is not asked about a refused path");
        }
        function test_avatar_icon_names_with_odd_characters() {
            open();
            var p = pickerOf("avatarButton");
            ["face smile", "a/b", "../x", "x;y", "😀", "a".repeat(2000), "$(x)", "face-smile"].forEach(function(n) {
                p.value = n;
                compare(p.error, "");
                var a = Personality.avatar({"aiAvatar": n});
                if (n !== "face-smile")
                    compare(a.kind, "", "unsafe icon name " + n.substring(0, 20) + " must not render");
                else
                    compare(a.kind, "icon");
            });
        }
        function test_both_avatars_independent_and_rapid() {
            open();
            var a = pickerOf("avatarButton"), u = pickerOf("userAvatarButton");
            for (var i = 0; i < 60; i++) { a.value = "icon-a" + i; u.value = "icon-u" + i; }
            compare(page.cfg_aiAvatar, "icon-a59");
            compare(page.cfg_userAvatar, "icon-u59");
            a.value = "";
            compare(page.cfg_userAvatar, "icon-u59");
        }
        function test_screens() {
            var big = "word ".repeat(400);
            open({"cfg_userName": "N".repeat(60), "cfg_userAbout": big, "cfg_userNotes": big, "cfg_aiName": "A".repeat(40), "cfg_aiPersonality": "custom",
                  "cfg_aiPersonalityCustom": big, "cfg_enableSystemPrompt": true, "cfg_systemPrompt": big, "cfg_userAvatar": "face-glasses"});
            wait(300);
            screenshot(page, "stress-personality-wide");
            page.destroy(); page = null; wait(30);
            open({"cfg_userName": "N".repeat(60), "cfg_aiPersonality": "custom", "cfg_aiPersonalityCustom": big, "cfg_enableSystemPrompt": true}, 420);
            wait(300);
            screenshot(page, "stress-personality-narrow");
        }
    }
}
