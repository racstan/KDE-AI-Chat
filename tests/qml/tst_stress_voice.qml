// Stress test: Settings -> Voice (engines, URL / text / slider options, secret field, dictation options) and the URL check the page uses.
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/Security.js" as Sec

Item {
    id: root
    width: 820
    height: 1400

    property QtObject plasmoid: QtObject { property string id: ""; property QtObject configuration: QtObject {} }
    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    property var helperCalls: []
    property var walletWrites: []
    function fakeHelper(command, payload, onDone) {
        root.helperCalls.push(command);
        if (onDone)
            onDone(JSON.stringify({"ok": true}), 0, "");
    }

    Rectangle { anchors.fill: parent; color: "white" }

    HarnessTestCase {
        id: tc
        name: "StressVoice"
        readonly property url uiDir: Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/")
        property var page: null

        function open(cfg, width) {
            var component = Qt.createComponent(uiDir + "ConfigVoice.qml");
            verify(component.status === Component.Ready, component.errorString());
            page = component.createObject(root, Object.assign({"width": width || root.width, "height": root.height,
                "runHelper": root.fakeHelper, "walletCall": function(member, args, onReply, onError) { onError("no wallet in tests"); }, "pluginOverride": {"system": "mock"}}, cfg || {}));
            verify(page !== null);
            wait(80);
            return page;
        }
        function cleanup() { if (page) page.destroy(); page = null; root.helperCalls = []; wait(200); }
        function named(n) { return findChild(page, n); }
        function textFields(row) {
            var out = [];
            (function walk(i) { if (!i) return; if (i instanceof QQC2.TextField) out.push(i); for (var k = 0; k < (i.children || []).length; k++) walk(i.children[k]); })(row);
            return out;
        }
        function chooseEngine(id) {
            var combo = named("ttsEngineCombo");
            combo.currentIndex = combo.indexOfValue(id);
            combo.activated(combo.currentIndex);
            wait(60);
        }

        function test_url_check_matrix() {
            var ok = ["http://localhost:8880/v1", "https://api.openai.com/v1", "HTTP://EXAMPLE.COM", "http://127.0.0.1:1", "http://[::1]:8000/v1", "http://a.b/c?d=e#f"];
            var bad = ["", "   ", "localhost:8880", "ftp://x", "javascript:alert(1)", "file:///etc/passwd", "http://", "https://", "//host/x", "http:/x", "http://host with space/", "http://ho\u0000st/",
                       "data:text/plain,x", "ws://x", null, undefined, 5, {}];
            ok.forEach(function(u) { verify(Sec.validateHttpUrl(u) !== "", "should accept " + u); });
            bad.forEach(function(u) {
                var r = Sec.validateHttpUrl(u);
                if (r !== "")
                    fail("accepted " + JSON.stringify(u).substring(0, 60) + " -> " + String(r).substring(0, 60));
            });
        }
        function test_url_with_bidi_control_character_is_refused() {
            compare(Sec.validateHttpUrl("http://\u202eevil.example/"), "");
        }
        function test_speech_note_check_times_out_when_nothing_answers() {
            var c = Qt.createComponent(uiDir + "config/SpeechNoteStatus.qml");
            verify(c.status === Component.Ready, c.errorString());
            var st = c.createObject(root, {"timeoutMs": 50, "runHelper": function() { /* never answers */ }});
            st.refresh();
            compare(st.loading, true);
            tryCompare(st, "loading", false, 2000);
            compare(st.loaded, true);
            compare(st.timedOut, true);
            st.destroy();
        }
        function test_url_length_is_limited() {
            compare(Sec.validateHttpUrl("http://" + "a".repeat(10000)), "");
        }

        function test_engine_cycling_keeps_every_option_and_never_warns() {
            open({"voiceTtsOn": true});
            tryVerify(() => named("ttsEngineCombo").count === 3, 5000);
            var ids = ["remote", "system", "speechnote", "remote", "speechnote", "system"];
            for (var r = 0; r < 20; r++)
                ids.forEach(function(id) { chooseEngine(id); compare(page.cfg_voiceTtsEngine, id); });
            page.cfg_voiceTtsRemoteUrl = "http://x:1/v1";
            chooseEngine("system"); chooseEngine("remote");
            compare(page.cfg_voiceTtsRemoteUrl, "http://x:1/v1");
        }

        function test_remote_url_field_shows_problem_for_bad_addresses_and_keeps_text() {
            open({"voiceTtsOn": true, "cfg_voiceTtsEngine": "remote"});
            tryVerify(() => named("ttsOption-voiceTtsRemoteUrl") && named("ttsOption-voiceTtsRemoteUrl").visible, 5000);
            var row = named("ttsOption-voiceTtsRemoteUrl");
            tryVerify(() => textFields(row).length > 0);
            var f = textFields(row)[0];
            ["localhost:8880", "javascript:alert(1)", "http://", "\"; rm -rf ~ $(x) `y`", "x".repeat(10000), "http://ok:1/v1"].forEach(function(u) {
                f.text = u; f.textEdited();
                compare(page.cfg_voiceTtsRemoteUrl, u);
            });
            f.text = "javascript:1"; f.textEdited();
            var labels = [];
            (function walk(i) { if (!i) return; if (i instanceof QQC2.Label && i.text.indexOf("http://") >= 0 && i.visible) labels.push(i); for (var k = 0; k < i.children.length; k++) walk(i.children[k]); })(row);
            verify(labels.length > 0, "a message explains the address is wrong");
        }

        function test_remote_text_options_round_trip_hostile_strings() {
            open({"voiceTtsOn": true, "cfg_voiceTtsEngine": "remote"});
            tryVerify(() => named("ttsOption-voiceTtsRemoteModel") && named("ttsOption-voiceTtsRemoteModel").visible, 5000);
            ["voiceTtsRemoteModel", "voiceTtsRemoteVoice"].forEach(function(k) {
                tryVerify(() => textFields(named("ttsOption-" + k)).length > 0);
                var f = textFields(named("ttsOption-" + k))[0];
                ["", "  ", "😀 עברית", "a\"b'c`d$(e)", "x".repeat(5000), "../../etc"].forEach(function(t) {
                    f.text = t; f.textEdited();
                    compare(page["cfg_" + k], t, k);
                });
            });
        }

        function test_sliders_clamp_and_odd_saved_values() {
            open({"voiceTtsOn": true, "cfg_voiceTtsEngine": "remote", "cfg_voiceTtsRemoteSpeed": 99});
            tryVerify(() => named("ttsOption-voiceTtsRemoteSpeed") && named("ttsOption-voiceTtsRemoteSpeed").visible, 5000);
            var sl = named("ttsOption-voiceTtsRemoteSpeed").item;
            tryVerify(() => sl !== null);
            var slider = (function find(i) { if (i instanceof QQC2.Slider) return i; for (var k = 0; k < (i.children || []).length; k++) { var f = find(i.children[k]); if (f) return f; } return null; })(named("ttsOption-voiceTtsRemoteSpeed"));
            verify(slider);
            compare(slider.value, 2, "99x shows as the maximum");
            compare(page.cfg_voiceTtsRemoteSpeed, 99, "the saved value is not rewritten by showing it");
            page.cfg_voiceTtsRemoteSpeed = -3;
            compare(slider.value, 0.5);
            page.cfg_voiceTtsRemoteSpeed = NaN;
            page.cfg_voiceTtsRemoteSpeed = 1;
            slider.value = 1.7; slider.moved();
            compare(page.cfg_voiceTtsRemoteSpeed, 1.7);
            slider.value = 1.2345; slider.moved();
            compare(page.cfg_voiceTtsRemoteSpeed, 1.2);
        }

        function test_secret_key_never_becomes_a_setting() {
            open({"voiceTtsOn": true, "cfg_voiceTtsEngine": "remote"});
            tryVerify(() => named("ttsSecretField") !== null, 5000);
            var f = named("ttsSecretField");
            f.text = "sk-SUPERSECRET";
            for (var name in page) {
                var v = page[name];
                if (name.indexOf("cfg_") === 0 && typeof v === "string")
                    verify(v.indexOf("SUPERSECRET") < 0, name);
            }
            compare(f.echoMode, TextInput.Password);
        }

        function test_dictation_options_with_odd_saved_values() {
            var odd = [{"cfg_sttEngine": "bogus"}, {"cfg_sttEngine": ""}, {"cfg_sttLanguage": "zz-ZZ"}, {"cfg_sttLanguage": "x".repeat(10000)},
                       {"cfg_sttRemoteUrl": "javascript:alert(1)"}, {"cfg_sttRemoteUrl": "http://user:pw@h/v1"}, {"cfg_speechNoteKeepReadyMinutes": -5},
                       {"cfg_speechNoteKeepReadyMinutes": 99999999}, {"cfg_sttRemoteModel": "\"; x"}];
            odd.forEach(function(cfg) {
                open(Object.assign({"sttOn": true}, cfg));
                wait(60);
                for (var k in cfg)
                    compare(page[k], cfg[k], "kept as saved: " + k);
                page.destroy(); page = null; wait(30);
            });
        }
        function test_dictation_engine_combo_cycles() {
            open({"sttOn": true});
            var combo = named("sttEngineCombo");
            verify(combo, "engine combo");
            for (var r = 0; r < 10; r++)
                for (var i = 0; i < combo.count; i++) { combo.currentIndex = i; combo.activated(i); wait(10); compare(page.cfg_sttEngine, combo.currentValue); }
        }
        function test_both_switches_off_hide_everything_and_back() {
            open({});
            verify(!named("ttsEngineCombo").visible);
            page.voiceTtsOn = true; page.sttOn = true;
            wait(80);
            verify(named("ttsEngineCombo").visible);
            page.voiceTtsOn = false; page.sttOn = false;
            wait(80);
            verify(!named("ttsEngineCombo").visible);
            compare(named("readAloudOffNote").visible, true);
        }
        function test_screens() {
            open({"voiceTtsOn": true, "sttOn": true, "cfg_voiceTtsEngine": "remote", "cfg_voiceTtsRemoteUrl": "http://" + "h".repeat(200) + "/v1", "cfg_sttEngine": "remote"});
            wait(300);
            screenshot(page, "stress-voice-wide");
            page.destroy(); page = null; wait(30);
            open({"voiceTtsOn": true, "sttOn": true, "cfg_voiceTtsEngine": "remote", "cfg_voiceTtsRemoteUrl": "bad url"}, 420);
            wait(300);
            screenshot(page, "stress-voice-narrow");
            // Every visible text field stays inside a 420 px page.
            var fields = textFields(page);
            verify(fields.length > 0);
            for (var n = 0; n < fields.length; n++) {
                if (!fields[n].visible)
                    continue;
                var right = fields[n].mapToItem(page, fields[n].width, 0).x;
                verify(right <= page.width, "text field " + n + " ends at " + right + " of " + page.width);
            }
        }
    }
}
