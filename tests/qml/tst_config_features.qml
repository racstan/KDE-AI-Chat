// Settings › Features (ConfigFeatures.qml): built from config/Features.js, one switch and one explanation
// per feature; the switches write the page's cfg_ values; OK/Apply asks the helper to install or remove the
// desktop files only when a desktop switch changed. The helper is a stand-in.
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui/config/Features.js" as Features
import "../../org.kde.plasma.kdeaichat/contents/ui/config/FeatureDraft.js" as Draft

Item {
    id: root
    width: 760
    height: 2600

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }

    QtObject {
        id: helper
        property var calls: []
        // The live keys of the desktop shortcuts (config/DesktopKeys.qml); kept apart from `calls`.
        property var keyCalls: []
        property var liveKeys: ({"selection": {"keys": "Ctrl+Alt+K", "default": "Meta+Alt+A", "changed": true}})
        function runKeys(command, onDone) {
            keyCalls = keyCalls.concat([command]);
            Qt.callLater(function() { onDone(JSON.stringify({"type": "desktop_shortcuts", "shortcuts": helper.liveKeys}), 0, ""); });
        }
        function run(command, payload, onDone) {
            if (command === "desktop_shortcuts" || command === "open_shortcut_settings") {
                runKeys(command, onDone);
                return;
            }
            calls = calls.concat([{command: command, payload: payload}]);
            Qt.callLater(function() { onDone(JSON.stringify({"type": "desktop_status", "errors": []}), 0, ""); });
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Kirigami.Theme.backgroundColor
    }

    HarnessTestCase {
        id: tc
        name: "ConfigFeatures"

        readonly property url uiDir: Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/")
        property var page: null

        function open(saved) {
            var component = Qt.createComponent(uiDir + "ConfigFeatures.qml");
            verify(component.status === Component.Ready, component.errorString());
            // Plasma starts the cfg_ values at the saved settings.
            var props = {"width": root.width, "height": root.height, "helperRunner": helper, "configuration": saved || {}};
            for (var key in (saved || {}))
                if (typeof saved[key] === "boolean")
                    props["cfg_" + key] = saved[key];
            page = component.createObject(root, props);
            verify(page !== null);
            wait(50);
            return page;
        }
        readonly property var desktopDefaults: ({"selection": "Meta+Alt+A", "screenshot": "Meta+Alt+S", "krunner": "Alt+Space or Alt+F2",
                                                 "action1": "Meta+Alt+1", "action5": "Meta+Alt+5"})
        // The explanation as shown: the first sentence, then what is folded behind "More…".
        function fullHelp(id) {
            var h = findChild(page, "featureHelp-" + id);
            return h.details === "" ? h.text : h.text + " " + h.details;
        }
        function init() { helper.calls = []; helper.keyCalls = []; Draft.reset(); }
        function cleanup() {
            if (page)
                page.destroy();
            page = null;
            wait(100);
        }

        function test_1_every_registry_entry_has_a_switch_and_its_explanation() {
            open();
            var all = Features.features;
            verify(all.length > 0);
            for (var i = 0; i < all.length; i++) {
                var f = all[i];
                var sw = findChild(page, "featureSwitch-" + f.id);
                verify(sw, f.id + " has no switch");
                compare(sw.text, f.beta ? f.title + " (beta)" : f.title);
                compare(fullHelp(f.id), Features.fill(f.explanation, Features.keyIds(f).map(function(id) { return helper.liveKeys[id] ? helper.liveKeys[id].keys : desktopDefaults[id]; })));
                compare(findChild(page, "featurePage-" + f.id).text, "More options: Settings › " + f.page);
                compare(sw.checked, f.default, f.id + " starts at its default");
            }
            wait(200);
            screenshot(page, "config-features");
        }

        function test_a_rows_details_are_folded_until_more_is_clicked() {
            open();
            var more = findChild(page, "featureMore-webFetch");
            var link = findChild(page, "featurePage-webFetch");
            verify(findChild(page, "featureHelp-webFetch").text.length > 0);
            verify(findChild(page, "featureHelp-webFetch").text.indexOf("Each page asks") < 0, "only the first sentence shows");
            compare(more.visible, false);
            compare(link.visible, false);
            var toggle = findChild(page, "featureToggle-webFetch");
            compare(toggle.text, "More…");
            mouseClick(toggle);
            compare(more.visible, true);
            compare(link.visible, true);
            compare(toggle.text, "Less");
            mouseClick(toggle);
            compare(more.visible, false);
        }

        function test_b_the_direct_only_tag_is_calm_not_a_warning_colour() {
            open();
            var tag = findChild(page, "featureDirectOnly-webFetch");
            compare(tag.visible, true);
            verify(tag.color !== Kirigami.Theme.neutralTextColor);
            verify(tag.opacity < 1);
            compare(findChild(page, "featureDirectOnly-memory").visible, false);
        }

        function test_c_search_filters_rows_and_hides_empty_groups() {
            open();
            var field = findChild(page, "featuresSearch");
            verify(field);
            var group = Features.byKey("webFetchEnabled").group;
            var other = Features.features.filter(function(f) { return f.group !== group; })[0];
            field.forceActiveFocus();
            field.text = "EACH PAGE ASKS";   // matches the explanation, not the title; case-insensitive
            compare(findChild(page, "feature-webFetch").visible, true);
            compare(findChild(page, "feature-" + other.id).visible, false);
            compare(findChild(page, "featureGroup-" + group).parent.visible, true);
            compare(findChild(page, "featureGroup-" + other.group).parent.visible, false, "a group without a match is hidden");
            compare(findChild(page, "featuresNoMatch").visible, false);
            field.text = "";
            compare(findChild(page, "feature-" + other.id).visible, true);
        }

        function test_d_no_match_label_and_escape_clears() {
            open();
            var field = findChild(page, "featuresSearch");
            field.forceActiveFocus();
            field.text = "zzzqqq";
            var label = findChild(page, "featuresNoMatch");
            compare(label.visible, true);
            compare(label.text, "No feature matches “zzzqqq”.");
            keyClick(Qt.Key_Escape);
            compare(field.text, "");
            compare(label.visible, false);
        }

        function test_2_a_switch_writes_the_cfg_value() {
            open();
            var sw = findChild(page, "featureSwitch-webFetch");
            compare(page.cfg_webFetchEnabled, false);
            mouseClick(sw);
            compare(page.cfg_webFetchEnabled, true);
            mouseClick(findChild(page, "featureSwitch-memory"));
            compare(page.cfg_memoryEnabled, false);
        }

        function test_3_apply_without_a_desktop_change_does_not_touch_the_desktop_files() {
            open();
            mouseClick(findChild(page, "featureSwitch-dictation"));
            page.saveConfig();
            wait(100);
            compare(helper.calls.length, 0);
        }

        function test_5_cancel_takes_the_draft_back() {
            open();
            mouseClick(findChild(page, "featureSwitch-krunner"));
            compare(Draft.get("krunnerEnabled", "saved"), true);
            page.destroy();
            page = null;
            wait(100);
            compare(Draft.get("krunnerEnabled", "saved"), "saved", "a closed dialog leaves no draft behind");
        }

        function test_4_apply_installs_and_removes_the_desktop_files() {
            open({"dolphinMenuEnabled": true, "krunnerPrefix": "hey"});
            mouseClick(findChild(page, "featureSwitch-krunner"));
            mouseClick(findChild(page, "featureSwitch-dolphinMenu"));
            page.saveConfig();
            tryVerify(() => helper.calls.length === 1, 3000);
            compare(helper.calls[0].command, "desktop_sync");
            compare(helper.calls[0].payload.krunner, true);
            compare(helper.calls[0].payload.dolphin, false, "turned off here: the entry is removed");
            compare(helper.calls[0].payload.selection, false);
            compare(helper.calls[0].payload.prefix, "hey");
            compare(helper.calls[0].payload.restart_krunner, true);
            // A second Apply with nothing new changes nothing.
            page.saveConfig();
            wait(100);
            compare(helper.calls.length, 1);
        }

        function test_9_explanations_show_the_keys_in_use_and_change_opens_the_shortcut_settings() {
            open();
            var help = fullHelp("selectionShortcut");
            verify(help.indexOf("Ctrl+Alt+K") >= 0, help);
            verify(help.indexOf("Meta+Alt+A") < 0, "the default is not typed in");
            compare(findChild(page, "featureKeysText-selectionShortcut").text, "Key in use: Ctrl+Alt+K");
            // No reply for the others: their installed keys are shown.
            compare(findChild(page, "featureKeysText-screenshot").text, "Key in use: Meta+Alt+S");
            compare(findChild(page, "featureKeysText-quickActions").text, "Key in use: Meta+Alt+1 … Meta+Alt+5");
            verify(fullHelp("quickActions").indexOf("Meta+Alt+1 to Meta+Alt+5") >= 0);
            compare(findChild(page, "featureKeys-memory").visible, false, "a feature without a shortcut shows no key row");
            findChild(page, "featureKeysChange-selectionShortcut").clicked();
            tryVerify(() => helper.keyCalls.indexOf("open_shortcut_settings") >= 0, 2000);
        }
    

        // Features that work in direct chats only say so; OpenCode and Pi get these from their own extensions.
        function test_10_direct_only_features_are_marked() {
            open();
            var direct = ["clickableAnswers", "sideChats", "webFetch", "agentTools", "skills", "fallbackModels", "subAgents"];
            ["memory", "backgroundTasks", "readAloud", "contextRing", "visuals"].concat(direct).forEach(function(id) {
                compare(findChild(page, "featureDirectOnly-" + id).visible, direct.indexOf(id) >= 0, id);
            });
            compare(findChild(page, "featureDirectOnly-skills").text, "Direct chats only");
            var note = findChild(page, "featuresModesNote").text;
            verify(note.indexOf("OpenCode or Pi") >= 0 && note.indexOf("extensions") >= 0, note);
            verify(note.indexOf("without asking") >= 0, "says OpenCode and Pi decide what asks first");
            // New features not yet tried enough with real services say "(beta)".
            ["agUi", "acp", "backgroundTasks", "watches", "kdeConnect", "sideChats", "clickableAnswers", "notificationReply", "subAgents"].forEach(function(id) {
                verify(findChild(page, "featureSwitch-" + id).text.indexOf(" (beta)") > 0, id);
            });
            ["memory", "skills", "agentTools", "fallbackModels", "webFetch"].forEach(function(id) {
                verify(findChild(page, "featureSwitch-" + id).text.indexOf("(beta)") < 0, id);
            });
            screenshot(page, "config-features-direct-only");
        }
    }
}
