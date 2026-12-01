// Settings → Features (ConfigFeatures.qml): built from config/Features.js, one switch and one explanation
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
    height: 1200

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }

    QtObject {
        id: helper
        property var calls: []
        function run(command, payload, onDone) {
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
        function init() { helper.calls = []; Draft.reset(); }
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
                compare(sw.text, f.title);
                compare(findChild(page, "featureHelp-" + f.id).text, f.explanation);
                compare(findChild(page, "featurePage-" + f.id).text, "More options: Settings → " + f.page);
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
    }
}
