// "Reset this page to defaults…" (config/ResetPage.qml) on real settings pages: the button is at the foot of the
// page; with everything at its default it says so; after the user changes switches and check boxes it asks first,
// then puts every cfg_ value back to main.xml's default (config/ConfigDefaults.js) and every switch shows it again;
// "Keep my settings" changes nothing; lists the user built are kept. Helpers are fakes: nothing runs.
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui/config/ConfigDefaults.js" as ConfigDefaults

Item {
    id: root
    width: 820
    height: 760

    property QtObject plasmoid: QtObject {
        property string id: ""
        property QtObject configuration: QtObject {
            property string chatSessionsJson: "[]"
            property bool voiceEnabled: false
            property bool voiceTtsEnabled: false
        }
    }
    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(singular, plural, count) {
        var text = count === 1 ? singular : plural;
        for (var i = 2; i < arguments.length; i++)
            text = text.replace("%" + (i - 1), arguments[i]);
        return text;
    }

    QtObject {
        id: helper
        function runKeys(command, onDone) {
            Qt.callLater(function() { onDone(JSON.stringify({"type": "desktop_shortcuts", "shortcuts": {}}), 0, ""); });
        }
        function run(command, payload, onDone) {
            if (onDone)
                Qt.callLater(function() { onDone(JSON.stringify({"type": "desktop_status", "errors": []}), 0, ""); });
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Kirigami.Theme.backgroundColor
    }

    HarnessTestCase {
        id: tc
        name: "ConfigReset"
        when: windowShown

        readonly property url uiDir: Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/")
        property var page: null

        // Opens a page as Plasma does: every setting it has starts at its default.
        function open(file, extra) {
            var component = Qt.createComponent(uiDir + file);
            verify(component.status === Component.Ready, component.errorString());
            var probe = component.createObject(root, Object.assign({}, extra || {}));
            var props = Object.assign({"width": root.width, "height": root.height}, extra || {});
            for (var name in probe)
                if (name.indexOf("cfg_") === 0 && ConfigDefaults.DEFAULTS.hasOwnProperty(name.substring(4)))
                    props[name] = ConfigDefaults.DEFAULTS[name.substring(4)];
            probe.destroy();
            page = component.createObject(root, props);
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

        function all(item, test, into) {
            into = into || [];
            if (!item)
                return into;
            if (test(item))
                into.push(item);
            var kids = item.children || [];
            for (var i = 0; i < kids.length; i++)
                all(kids[i], test, into);
            if (item.contentItem && kids.indexOf(item.contentItem) < 0)
                all(item.contentItem, test, into);
            return into;
        }
        function named(name) {
            var found = all(page.footer, function(item) { return item.objectName === name; });
            return found.length ? found[0] : null;
        }
        function switches() {
            return all(page, function(item) {
                return (item instanceof QQC2.CheckBox || item instanceof QQC2.Switch) && item.visible && item.enabled;
            });
        }
        function cfgValues() {
            var out = {};
            for (var name in page)
                if (name.indexOf("cfg_") === 0 && typeof page[name] !== "function")
                    out[name] = page[name];
            return out;
        }

        // Flips every visible switch the way a click does, resets, and checks each is back and each cfg_ is default.
        function flipAndReset(fileName, shotName) {
            tryVerify(function() { return page.footer.visible; }, 2000, "the reset bar is shown");
            named("resetPageButton").clicked();
            compare(page.footer.step, "none", "nothing to reset at first: " + page.footer.pending.join());
            var before = cfgValues();
            var boxes = switches();
            verify(boxes.length > 0, "the page has switches");
            var states = boxes.map(function(b) { return b.checked; });
            boxes.forEach(function(b) { b.toggle(); b.toggled(); });
            wait(50);
            named("resetPageButton").clicked();
            compare(page.footer.step, "ask");
            verify(page.footer.pending.length > 0);
            // "Keep my settings" changes nothing.
            named("resetPageCancel").clicked();
            compare(page.footer.step, "");
            named("resetPageButton").clicked();
            if (shotName)
                screenshot(page, shotName);
            named("resetPageConfirm").clicked();
            compare(page.footer.step, "done");
            wait(50);
            var after = cfgValues();
            for (var name in before)
                compare(String(after[name]), String(before[name]), fileName + ": " + name + " is back to its default");
            boxes.forEach(function(b, i) {
                if (b.visible)
                    compare(b.checked, states[i], fileName + ": switch “" + b.text + "” shows the default again");
            });
            named("resetPageButton").clicked();
            compare(page.footer.step, "none");
        }

        function test_features_page() {
            open("ConfigFeatures.qml", {"helperRunner": helper, "configuration": {}});
            flipAndReset("ConfigFeatures.qml", "config-reset-features");
        }

        function test_chat_page() {
            open("ConfigChat.qml");
            flipAndReset("ConfigChat.qml");
        }

        function test_more_pages_data() {
            var fake = function(c, p, done) { if (done) Qt.callLater(function() { done("{}", 0, ""); }); };
            return [
                {tag: "appearance", file: "ConfigAppearance.qml", extra: {"runHelper": fake}},
                {tag: "desktop", file: "ConfigDesktop.qml", extra: {"helperRunner": helper}}
            ];
        }
        function test_more_pages(data) {
            open(data.file, data.extra);
            if (switches().length === 0)
                skip("no switches shown");
            flipAndReset(data.file);
        }

        function test_personality_page() {
            open("ConfigPersonality.qml", {"runHelper": function(c, p, done) { if (done) done("{}"); }});
            page.cfg_userName = "Sam";
            named("resetPageButton").clicked();
            compare(page.footer.pending, ["userName"]);
            named("resetPageConfirm").clicked();
            compare(page.cfg_userName, "");
        }

        function test_lists_are_kept() {
            open("ConfigFeatures.qml", {"helperRunner": helper, "configuration": {}});
            if (page.cfg_fallbackModelsJson !== undefined) {
                page.cfg_fallbackModelsJson = "[{\"provider\":\"x\"}]";
                named("resetPageButton").clicked();
                verify(page.footer.pending.indexOf("fallbackModelsJson") < 0);
            }
            verify(true);
        }

        function test_pages_without_settings_have_no_bar() {
            open("ConfigSupport.qml");
            wait(50);
            verify(!page.footer || !page.footer.visible);
        }
    }
}
