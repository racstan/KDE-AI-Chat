// Settings → Desktop integration (ConfigDesktop.qml): the switches are on the Features page (a note says so
// while one is off); OK/Apply asks the helper to install or remove (desktop_sync) with the switches as the
// Features page has them (config/FeatureDraft.js); a bad prefix is replaced by "ai"; an error from the helper is shown. The helper is a stand-in.
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui/config/FeatureDraft.js" as Draft

Item {
    id: root
    width: 760
    height: 620

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }

    QtObject {
        id: helper
        property var calls: []
        property var errors: []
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
            var on = command === "desktop_sync" ? payload : {krunner: false, dolphin: false, selection: false};
            Qt.callLater(function() {
                onDone(JSON.stringify({"type": "desktop_status", "krunner": on.krunner, "dolphin": on.dolphin, "selection": on.selection, "prefix": "ai",
                                       "errors": helper.errors}), 0, "");
            });
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Kirigami.Theme.backgroundColor
    }

    HarnessTestCase {
        id: tc
        name: "ConfigDesktop"

        readonly property url uiDir: Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/")
        property var page: null

        function open(extra) {
            var component = Qt.createComponent(uiDir + "ConfigDesktop.qml");
            verify(component.status === Component.Ready, component.errorString());
            page = component.createObject(root, Object.assign({"width": root.width, "height": root.height, "helperRunner": helper}, extra || {}));
            verify(page !== null);
            tryVerify(() => page.status !== null, 3000);
            return page;
        }
        function init() { helper.calls = []; helper.keyCalls = []; helper.errors = []; Draft.reset(); }
        function cleanup() {
            if (page)
                page.destroy();
            page = null;
            wait(100);
        }

        function test_1_all_off_by_default_with_a_note_each_and_nothing_installed_by_opening() {
            open();
            compare(findChild(page, "krunnerSwitch"), null, "the switches are on the Features page");
            compare(findChild(page, "krunnerOffNote").text, "Asking from KRunner is off. Turn it on in Settings → Features.");
            compare(findChild(page, "dolphinOffNote").visible, true);
            compare(findChild(page, "selectionOffNote").visible, true);
            compare(findChild(page, "krunnerPrefix").enabled, false, "no prefix to set while KRunner is off");
            compare(helper.calls.map(c => c.command), ["desktop_status"]);
            compare(findChild(page, "shortcutKey-selection"), null, "no rows while every shortcut is off");
            wait(200);
            screenshot(page, "config-desktop-off");
        }

        function test_2_apply_installs_what_the_features_page_switched_on() {
            open();
            Draft.set("krunnerEnabled", true);
            Draft.set("dolphinMenuEnabled", true);
            Draft.set("selectionShortcutEnabled", true);
            findChild(page, "krunnerPrefix").text = "ask";
            page.saveConfig();
            tryVerify(() => helper.calls.length === 2, 3000);
            compare(helper.calls[1].command, "desktop_sync");
            compare(helper.calls[1].payload.krunner, true);
            compare(helper.calls[1].payload.dolphin, true);
            compare(helper.calls[1].payload.selection, true);
            compare(helper.calls[1].payload.prefix, "ask");
            compare(helper.calls[1].payload.restart_krunner, true, "KRunner changed: it is told to look again");
            tryVerify(() => findChild(page, "desktopStatus").text.indexOf("KRunner yes, Dolphin yes, shortcut yes") >= 0, 3000);
            wait(200);
            screenshot(page, "config-desktop-on");
        }

        function test_3_a_prefix_with_spaces_falls_back_to_ai() {
            open();
            Draft.set("krunnerEnabled", true);
            findChild(page, "krunnerPrefix").text = "two words";
            compare(page.cleanPrefix, "ai");
            page.saveConfig();
            tryVerify(() => helper.calls.length === 2, 3000);
            compare(helper.calls[1].payload.prefix, "ai");
        }

        function test_4_a_failure_is_shown_in_plain_words() {
            open();
            helper.errors = ["Dolphin: already exists and is not from KDE AI Chat"];
            Draft.set("dolphinMenuEnabled", true);
            page.saveConfig();
            tryVerify(() => findChild(page, "desktopError").visible, 3000);
            verify(findChild(page, "desktopError").text.indexOf("Dolphin") >= 0);
        }

        function test_5_saved_switches_hide_the_notes_and_enable_the_prefix() {
            open({"krunnerOn": true, "dolphinOn": false, "selectionOn": true});
            compare(findChild(page, "krunnerOffNote").visible, false);
            compare(findChild(page, "dolphinOffNote").visible, true);
            compare(findChild(page, "selectionOffNote").visible, false);
            compare(findChild(page, "krunnerPrefix").enabled, true);
        }

        function test_9_the_shortcut_rows_show_the_live_keys_and_change_opens_the_shortcut_settings() {
            open({"selectionOn": true, "actionsOn": true, "screenshotOn": false});
            tryCompare(findChild(page, "shortcutKey-selection"), "text", "Ctrl+Alt+K");
            compare(findChild(page, "shortcutKey-action1").text, "Meta+Alt+1", "not changed: the installed key");
            compare(findChild(page, "shortcutKey-action5").text, "Meta+Alt+5");
            compare(findChild(page, "shortcutKey-screenshot"), null, "an off feature has no row");
            verify(page.shortcutRows.length === 6);
            findChild(page, "shortcutChange-selection").clicked();
            tryVerify(() => helper.keyCalls.indexOf("open_shortcut_settings") >= 0, 2000);
            screenshot(page, "config-desktop-shortcuts");
        }
    }
}
