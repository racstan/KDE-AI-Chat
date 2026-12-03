// Settings › Schedules › Watches (config/WatchesSection.qml and its form and rows), offscreen with a fake
// helper: the section is hidden while the switch is off, lists the watches, adds, edits, pauses, checks
// now and removes, and the values that /watch leaves for the form open it filled in without saving.
import QtQuick
import QtQuick.Controls as QQC2
import QtTest

Item {
    id: root
    width: 820
    height: 1300

    property QtObject plasmoid: QtObject {
        property string id: ""
        property QtObject configuration: QtObject {
            property bool watchesEnabled: true
            property string chatSessionsJson: JSON.stringify([
                {"value": "chat-news", "text": "News"}, {"value": "s-incognito-1", "text": "Secret"},
                {"value": "chat-old", "text": "Old", "archived": true}])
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
        return text.replace("%1", count);
    }

    HarnessTestCase {
        id: t
        name: "Watches"

        readonly property url uiDir: Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/")
        property var page: null
        property var calls: []
        property var draft: null
        property var addReply: null
        property var watches: []

        function fresh() {
            return [
                {"id": "w-price", "name": "Headphones", "url": "https://shop.example/p/1", "kind": "below", "anchor": "Price",
                 "threshold": 80, "intervalMinutes": 60, "enabled": true, "notify": true, "chatId": "chat-news",
                 "lastCheckAt": 1800000000, "nextCheckAt": 4000000000, "lastStatus": "ok", "lastText": "Price 89.99, not below 80"},
                {"id": "w-page", "name": "News page", "url": "https://news.example/", "kind": "changed", "intervalMinutes": 1440,
                 "enabled": false, "notify": true, "chatId": "", "lastCheckAt": 1800000000, "nextCheckAt": 4000000000,
                 "lastStatus": "error", "lastText": "The page answered with HTTP 503."}
            ];
        }

        function fakeRun(command, payload, onDone) {
            t.calls.push({"command": command, "payload": JSON.parse(JSON.stringify(payload))});
            var reply = {"ok": true};
            if (command === "schedules_list")
                reply = {"ok": true, "schedules": [], "settings": {}};
            else if (command === "watch_list")
                reply = {"ok": true, "enabled": true, "watches": t.watches};
            else if (command === "watch_draft_take")
                reply = {"ok": true, "draft": t.draft};
            else if (command === "watch_add")
                reply = t.addReply || {"ok": true, "watch": payload.watch};
            else if (command === "watch_validate") {   // Settings' Done: checked, not saved
                var old = t.watches.filter(function(w) { return w.id === payload.id; })[0] || {};
                reply = t.addReply || {"ok": true, "watch": Object.assign({}, old, payload.watch)};
            } else if (command === "watches_apply")
                reply = {"ok": true, "errors": [], "watches": t.watches};
            else if (command === "watch_check")
                reply = {"ok": true, "checked": 1, "alerts": 0, "watches": t.watches};
            Qt.callLater(function() { onDone(JSON.stringify(reply), 0, ""); });
        }

        function called(name) {
            return t.calls.filter(function(c) { return c.command === name; });
        }

        function open(enabled, leftByCommand) {
            calls = [];
            draft = leftByCommand || null;
            addReply = null;
            watches = fresh();
            root.plasmoid.configuration.watchesEnabled = enabled !== false;
            var component = Qt.createComponent(uiDir + "ConfigSchedules.qml");
            verify(component.status === Component.Ready, component.errorString());
            page = component.createObject(root, {"width": root.width, "height": root.height, "runHelper": fakeRun});
            verify(page !== null);
            return page;
        }

        function cleanup() {
            if (page)
                page.destroy();
            page = null;
            wait(100);
        }

        function rows() {
            return findChildren(page, "watchRow");
        }

        function field(name) {
            var item = findChild(page, name);
            verify(item !== null, name);
            return item;
        }

        function test_off_shows_a_note_and_nothing_else() {
            open(false);
            wait(300);
            verify(field("watchesOff").visible);
            verify(!field("newWatch").visible);
            compare(rows().length, 0);
            compare(called("watch_list").length, 0, "no helper call while off");
        }

        function test_lists_the_watches_with_last_result_and_next_check() {
            open();
            tryVerify(function() { return rows().length === 2; }, 3000);
            verify(!field("watchesOff").visible);
            var first = rows()[0];
            compare(first.item.name, "Headphones");
            compare(findChild(first, "watchWhat").text, "Price near “Price” below 80");
            verify(findChild(first, "watchLast").text.indexOf("Price 89.99, not below 80") >= 0);
            verify(findChild(first, "watchLast").text.indexOf("Next check:") >= 0);
            var second = rows()[1];
            verify(findChild(second, "watchLast").text.indexOf("Failed: The page answered with HTTP 503.") >= 0);
            verify(findChild(second, "watchLast").text.indexOf("Paused") >= 0);
            compare(findChild(second, "watchWhat").text, "The page changes");
        }

        function test_check_now_pause_and_remove() {
            open();
            tryVerify(function() { return rows().length === 2; }, 3000);
            mouseClick(findChild(rows()[0], "watchCheckNow"));
            tryVerify(function() { return called("watch_check").length === 1; }, 2000);
            compare(called("watch_check")[0].payload, {"id": "w-price"});
            var pause = findChild(rows()[0], "watchEnabled");
            mouseClick(pause);
            tryVerify(function() { return called("watch_validate").length === 1; }, 2000);
            compare(called("watch_validate")[0].payload, {"id": "w-price", "watch": {"enabled": false}});
            mouseClick(findChild(rows()[1], "watchRemove"));
            verify(findChild(rows()[1], "watchConfirm").visible);
            mouseClick(findChild(rows()[1], "watchConfirmRemove"));
            tryVerify(function() { return rows().length === 1; }, 2000);
            // Audit S3: saved on Apply, in one command.
            compare(called("watch_update").length + called("watch_remove").length + called("watches_apply").length, 0);
            verify(page.unsavedChanges);
            page.saveConfig();
            tryVerify(function() { return called("watches_apply").length === 1; }, 2000);
            compare(JSON.stringify(called("watches_apply")[0].payload), JSON.stringify({"add": [], "update": [{"id": "w-price", "enabled": false}], "remove": ["w-page"]}));
        }

        function test_add_a_text_watch() {
            open();
            tryVerify(function() { return rows().length === 2; }, 3000);
            mouseClick(field("newWatch"));
            verify(field("watchUrlField").visible);
            verify(!field("watchSave").enabled, "an address is needed");
            field("watchUrlField").forceActiveFocus();
            field("watchUrlField").text = "https://shop.example/chair";
            field("watchUrlField").textEdited();
            var kind = field("watchKindField");
            kind.currentIndex = 2;
            kind.activated(2);
            verify(field("watchNeedleField").visible);
            verify(!field("watchSave").enabled, "the text is needed");
            field("watchNeedleField").text = "in stock";
            field("watchNeedleField").textEdited();
            verify(field("watchSave").enabled);
            mouseClick(field("watchSave"));
            tryVerify(function() { return rows().length === 3; }, 2000);
            compare(called("watch_add").length, 0);
            page.saveConfig();
            tryVerify(function() { return called("watches_apply").length === 1; }, 2000);
            var watch = called("watches_apply")[0].payload.add[0];
            compare(watch.url, "https://shop.example/chair");
            compare(watch.kind, "appears");
            compare(watch.needle, "in stock");
            compare(watch.intervalMinutes, 60);
            compare(watch.chatId, "", "a new watch writes into no chat until one is picked");
        }

        function test_the_helper_error_is_shown_and_the_form_stays() {
            open();
            tryVerify(function() { return rows().length === 2; }, 3000);
            addReply = {"ok": false, "error": "Can't watch that link: addresses on this computer or your own network can't be watched."};
            mouseClick(field("newWatch"));
            field("watchUrlField").text = "http://192.168.0.2/";
            field("watchUrlField").textEdited();
            mouseClick(field("watchSave"));
            tryVerify(function() { return field("watchError").visible; }, 2000);
            verify(field("watchError").text.indexOf("own network") >= 0);
            verify(field("watchUrlField").visible);
        }

        function test_edit_updates_the_same_watch() {
            open();
            tryVerify(function() { return rows().length === 2; }, 3000);
            mouseClick(findChild(rows()[0], "watchEdit"));
            compare(field("watchNameField").text, "Headphones");
            compare(field("watchThresholdField").text, "80");
            field("watchThresholdField").text = "75";
            field("watchThresholdField").textEdited();
            mouseClick(field("watchSave"));
            tryVerify(function() { return called("watch_validate").length === 1; }, 2000, JSON.stringify(t.calls.map(function(c) { return c.command; })));
            page.saveConfig();
            tryVerify(function() { return called("watches_apply").length === 1; }, 2000);
            var change = called("watches_apply")[0].payload;
            compare(change.update[0].id, "w-price");
            compare(change.update[0].threshold, "75");
            compare(change.add.length, 0);
        }

        function test_a_draft_from_the_slash_command_fills_the_form_without_saving() {
            open(true, {"url": "https://shop.example/x", "kind": "below", "threshold": "80", "anchor": "Price", "chatId": "chat-news"});
            tryVerify(function() { return field("watchUrlField").visible; }, 3000);
            compare(field("watchUrlField").text, "https://shop.example/x");
            compare(field("watchThresholdField").text, "80");
            compare(field("watchAnchorField").text, "Price");
            compare(called("watch_add").length, 0, "never added by itself");
            compare(called("watch_update").length, 0);
        }
    }
}
