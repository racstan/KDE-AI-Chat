// Stress test: Settings -> Storage (odd usage answers, odd sizes and folders, remove flow) and Settings -> Support (links).
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui/config/StorageFormat.js" as Fmt

Item {
    id: root
    width: 760
    height: 1400

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(one, many, n) { return (n === 1 ? one : many).replace("%1", n); }

    property string usageText: ""
    property string removeText: ""
    property var calls: []
    QtObject {
        id: helper
        function run(command, payload, onDone) {
            root.calls = root.calls.concat([{command: command, payload: payload}]);
            if (command === "storage_usage")
                Qt.callLater(function() { onDone(root.usageText, 0, ""); });
            else if (command === "storage_remove")
                Qt.callLater(function() { onDone(root.removeText, 0, ""); });
            else if (onDone)
                Qt.callLater(function() { onDone("{}", 0, ""); });
        }
    }
    function items(over) {
        var ids = ["chats", "pictures", "memories", "schedules", "backups", "caches", "voice_old", "other"];
        return ids.map(function(id) { return Object.assign({"id": id, "size": 1000, "folder": "/home/u/" + id, "removable": ["backups", "caches", "voice_old"].indexOf(id) >= 0, "exists": true}, over && over[id] || {}); });
    }
    function usage(over, extra) {
        return JSON.stringify(Object.assign({"type": "storage_usage", "root": "/home/u/.local/share/kdeaichat", "root_exists": true, "partial": false, "total": 8000,
                                             "speech_note": {"folder": "", "exists": false}, "items": items(over)}, extra || {}));
    }

    Rectangle { anchors.fill: parent; color: Kirigami.Theme.backgroundColor }

    HarnessTestCase {
        id: tc
        name: "StressStorage"
        readonly property url uiDir: Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/")
        property var page: null
        property var opened: []

        function open(width) {
            var component = Qt.createComponent(uiDir + "ConfigStorage.qml");
            verify(component.status === Component.Ready, component.errorString());
            page = component.createObject(root, {"width": width || root.width, "height": root.height, "helperRunner": helper,
                                                 "openUrl": function(url) { tc.opened = tc.opened.concat([url]); }});
            verify(page !== null);
            wait(150);
            return page;
        }
        function init() { root.usageText = root.usage(); root.removeText = ""; root.calls = []; opened = []; }
        function cleanup() { if (page) page.destroy(); page = null; wait(100); }
        function named(n) { var w = findChild(page, n); verify(w, n); return w; }

        function test_format_size_edge_cases() {
            var cases = [[0, "0 B"], [-5, "0 B"], [NaN, "0 B"], [Infinity, "0 B"], ["x", "0 B"], [null, "0 B"], [undefined, "0 B"], [999, "999 B"], [1000, "1 KB"], [999999, "1000 KB"],
                         [1e15, "1000 TB"], [1e18, "1000000 TB"], [1.5e3, "1.5 KB"], [[], "0 B"], [{}, "0 B"], ["1e3", "1 KB"], [true, "1 B"]];
            cases.forEach(function(c) { compare(Fmt.size(c[0]), c[1], JSON.stringify(c[0])); });
        }
        function test_format_size_rounds_up_to_the_next_unit() {
            compare(Fmt.size(999999), "1000 KB");
            expectFail("", "BUG (cosmetic): 999999 bytes shows as '1000 KB' and 999950 as '1000 KB' instead of '1 MB' (rounding happens after choosing the unit)", TestCase.Continue);
            compare(Fmt.size(999999), "1 MB");
        }
        function test_file_url_escapes_odd_paths() {
            compare(Fmt.fileUrl("/home/u/a b"), "file:///home/u/a%20b");
            compare(Fmt.fileUrl("/home/u/a#b?c%d"), "file:///home/u/a%23b%3Fc%25d");
            compare(Fmt.fileUrl("/home/u/日本語/😀"), "file:///home/u/%E6%97%A5%E6%9C%AC%E8%AA%9E/%F0%9F%98%80");
            compare(Fmt.fileUrl("/home/u/\"; rm -rf ~ $(x) `y`"), "file:///home/u/%22%3B%20rm%20-rf%20~%20%24(x)%20%60y%60");
        }
        function test_file_url_with_a_lone_surrogate_throws() {
            var threw = false;
            try { Fmt.fileUrl("/a/\ud800"); } catch (e) { threw = true; }
            expectFail("", "BUG (low): StorageFormat.fileUrl throws URIError for a folder path containing a lone surrogate (invalid UTF-16 in a file name), so Open folder does nothing and prints an error", TestCase.Continue);
            verify(!threw);
        }
        function test_odd_usage_answers_that_keep_the_page_alive() {
            ["{\"type\":\"storage_usage\",\"items\":[],\"root\":\"/x\",\"total\":0,\"speech_note\":{}}"].forEach(function(r) {
                root.usageText = r;
                open();
                verify(page !== null, r);
                page.destroy(); page = null; wait(20);
            });
        }
        function test_odd_usage_answers_print_type_errors() {
            skip("BUG (low): ConfigStorage.qml:234/241 throw TypeError (page.usage fields read on null/undefined) when storage_usage answers null, [], items missing/non-array, or speech_note null/number; page stays usable but logs errors and shows nothing");
            ["", "garbage", "null", "[]", "{\"type\":\"storage_usage\"}", "{\"type\":\"storage_usage\",\"items\":5}", "{\"type\":\"storage_usage\",\"items\":5}", "{\"type\":\"storage_usage\",\"items\":\"abc\"}", "{\"type\":\"storage_usage\",\"items\":{}}",
             "{\"type\":\"storage_usage\",\"items\":[{}],\"total\":\"x\"}", "{\"type\":\"storage_usage\",\"items\":[5, \"x\"]}",
             "{\"type\":\"storage_usage\",\"root\":5,\"items\":[{\"id\":\"chats\",\"size\":-5,\"folder\":5,\"removable\":\"yes\"}]}",
             "{\"type\":\"storage_usage\",\"root\":{},\"speech_note\":5,\"items\":[]}", "{\"type\":\"storage_usage\",\"speech_note\":null,\"items\":[]}",
             "noise\\n{\"type\":\"storage_usage\",\"items\":[]}"].forEach(function(r) {
                root.usageText = r;
                open();
                verify(page !== null, r);
                page.destroy(); page = null; wait(20);
            });
        }
        function test_null_item_in_usage_items_does_not_throw() {
            skip("BUG (low): StorageFormat.js:39 throws TypeError when an entry of items is null (storage_usage answer with a null item)");
            root.usageText = "{\"type\":\"storage_usage\",\"items\":[null],\"root\":\"/x\",\"total\":0,\"speech_note\":{}}";
            open();
            wait(100);
            compare(named("storageRow-chats").visible !== undefined, true);
        }
        function test_hostile_values_are_shown_as_plain_text_and_open_with_escaped_urls() {
            root.usageText = usage({"chats": {"folder": "/home/u/<b>x</b> \"q\" 日本", "size": 1e12}}, {"root": "/home/u/<i>root</i>", "total": 1e13});
            open();
            compare(named("storageRoot").textFormat !== Text.RichText && named("storageRoot").textFormat !== Text.StyledText, true, "root path is not rich text");
            named("storageOpenRoot").clicked();
            compare(opened.length, 1);
            verify(opened[0].indexOf("<") < 0 && opened[0].indexOf("file://") === 0, opened[0]);
        }
        function test_remove_flow_with_every_reply() {
            ["", "garbage", "null", "[]", "{}", "{\"type\":\"storage_removed\"}", "{\"type\":\"storage_removed\",\"freed\":\"x\"}", "{\"type\":\"storage_removed\",\"freed\":-5}", "{\"type\":\"storage_error\",\"error\":\"<b>no</b>\"}", "{\"type\":\"storage_error\",\"error\":5}"].forEach(function(r) {
                open();
                root.removeText = r;
                page.removeItem("backups");
                wait(80);
                compare(typeof page.doneText, "string", r);
                compare(typeof page.errorText, "string", r);
                page.destroy(); page = null; wait(20);
            });
        }
        function test_removal_only_asks_for_removable_items() {
            open();
            var unsafe = ["chats", "pictures", "memories", "schedules", "other"];
            unsafe.forEach(function(id) { compare(findChild(findChild(page, "storageRow-" + id), "storageRemove").visible, false, id); });
            ["backups", "caches", "voice_old"].forEach(function(id) { compare(findChild(findChild(page, "storageRow-" + id), "storageRemove").visible, true, id); });
        }
        function test_remove_item_payload_always_has_confirm_true_and_the_item() {
            open();
            page.removeItem("backups");
            wait(60);
            var c = root.calls.filter(function(x) { return x.command === "storage_remove"; })[0];
            compare(c.payload.confirm, true);
            compare(c.payload.item, "backups");
        }
        function test_rapid_refresh_100_times() {
            open();
            for (var i = 0; i < 100; i++) page.refresh();
            wait(300);
            verify(page.usage !== null);
            compare(page.loading, false);
        }
        function test_screens() {
            root.usageText = usage({"voice_old": {"size": 4.3e9}, "chats": {"folder": "/home/u/" + "very-long-folder-name/".repeat(20)}}, {"speech_note": {"folder": "/home/u/sn/" + "d/".repeat(60), "exists": true}, "partial": true});
            open();
            wait(300);
            screenshot(page, "stress-storage-wide");
            page.destroy(); page = null; wait(30);
            open(420);
            wait(300);
            screenshot(page, "stress-storage-narrow");
        }
    }
}
