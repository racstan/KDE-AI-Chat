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
                compare(findChild(page, "featureHelp-" + f.id).text, Features.fill(f.explanation, Features.keyIds(f).map(function(id) { return helper.liveKeys[id] ? helper.liveKeys[id].keys : desktopDefaults[id]; })));
                compare(findChild(page, "featurePage-" + f.id).text, "More options: Settings › " + f.page);
                compare(sw.checked, f.default, f.id + " starts at its default");
            }
            wait(200);
            screenshot(page, "config-features");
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
            var help = findChild(page, "featureHelp-selectionShortcut").text;
            verify(help.indexOf("Ctrl+Alt+K") >= 0, help);
            verify(help.indexOf("Meta+Alt+A") < 0, "the default is not typed in");
            compare(findChild(page, "featureKeysText-selectionShortcut").text, "Key in use: Ctrl+Alt+K");
            // No reply for the others: their installed keys are shown.
            compare(findChild(page, "featureKeysText-screenshot").text, "Key in use: Meta+Alt+S");
            compare(findChild(page, "featureKeysText-quickActions").text, "Key in use: Meta+Alt+1 … Meta+Alt+5");
            verify(findChild(page, "featureHelp-quickActions").text.indexOf("Meta+Alt+1 to Meta+Alt+5") >= 0);
            compare(findChild(page, "featureKeys-memory").visible, false, "a feature without a shortcut shows no key row");
            findChild(page, "featureKeysChange-selectionShortcut").clicked();
            tryVerify(() => helper.keyCalls.indexOf("open_shortcut_settings") >= 0, 2000);
        }
    

        // Features that work in direct chats only say so; OpenCode and Pi get these from their own extensions.
        function test_10_direct_only_features_are_marked() {
            open();
            var direct = ["clickableAnswers", "sideChats", "webFetch", "agentTools", "skills", "fallbackModels"];
            ["memory", "backgroundTasks", "readAloud", "contextRing", "visuals"].concat(direct).forEach(function(id) {
                compare(findChild(page, "featureDirectOnly-" + id).visible, direct.indexOf(id) >= 0, id);
            });
            compare(findChild(page, "featureDirectOnly-skills").text, "Direct chats only");
            var note = findChild(page, "featuresModesNote").text;
            verify(note.indexOf("OpenCode or Pi") >= 0 && note.indexOf("extensions") >= 0, note);
            verify(note.indexOf("without asking") >= 0, "says OpenCode and Pi decide what asks first");
            // New features not yet tried enough with real services say "(beta)".
            ["agUi", "acp", "backgroundTasks", "watches", "kdeConnect", "sideChats", "clickableAnswers", "notificationReply"].forEach(function(id) {
                verify(findChild(page, "featureSwitch-" + id).text.indexOf(" (beta)") > 0, id);
            });
            ["memory", "skills", "agentTools", "fallbackModels", "webFetch"].forEach(function(id) {
                verify(findChild(page, "featureSwitch-" + id).text.indexOf("(beta)") < 0, id);
            });
            screenshot(page, "config-features-direct-only");
        }
    }
}
