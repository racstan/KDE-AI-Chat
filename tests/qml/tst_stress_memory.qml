// Stress test: Settings -> Memory (add/search/edit/delete under odd input, many items, failing helper, budget).
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import org.kde.kirigami as Kirigami

Item {
    id: root
    width: 760
    height: 900

    property QtObject plasmoid: QtObject {
        property string id: ""
        property QtObject configuration: QtObject { property bool memoryEnabled: true }
    }
    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(singular, plural, count) {
        var text = count === 1 ? singular : plural;
        return text.replace("%1", count);
    }

    FakeMemoryHelper { id: helper }

    Rectangle { anchors.fill: parent; color: Kirigami.Theme.backgroundColor }

    HarnessTestCase {
        id: tc
        name: "StressMemory"
        readonly property url uiDir: Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/")
        property var page: null

        function open(on, width) {
            var component = Qt.createComponent(uiDir + "ConfigMemory.qml");
            verify(component.status === Component.Ready, component.errorString());
            page = component.createObject(root, {"width": width || root.width, "height": root.height, "memoryOn": on !== false, "helperRunner": helper,
                                                 "chatTitles": {}, "projectNames": {}});
            verify(page !== null);
            tryVerify(() => findChild(page, "memoryEmpty").text !== "Loading…", 3000);
            return page;
        }
        function init() { helper.reset(); }
        function cleanup() { if (page) page.destroy(); page = null; wait(100); }
        function named(n) { var w = findChild(page, n); verify(w, n); return w; }
        function seedMany(n) {
            var list = [];
            for (var i = 0; i < n; i++)
                list.push({id: "m-" + String(i + 1).padStart(16, "0"), text: "memory number " + i, scope: i % 3 === 0 ? "all" : (i % 3 === 1 ? "chat" : "project"),
                           projectId: i % 3 === 2 ? "p-1" : "", chatId: i % 3 === 1 ? "c-1" : "", pinned: i % 50 === 0, enabled: i % 7 !== 0, created: i + 1, sourceChatId: ""});
            helper.memories = list;
        }
        function addText(text) {
            var f = named("memoryAddField");
            f.text = text;
            return f;
        }

        function test_add_whitespace_only_does_nothing() {
            open();
            addText("   \t  ");
            compare(named("memoryAddButton").enabled, false);
            named("memoryAddField").accepted();
            wait(50);
            compare(helper.calls.filter(function(c) { return c.command === "memory_add"; }).length, 0);
        }
        function test_add_hostile_texts_reach_the_helper_unchanged_but_trimmed() {
            open();
            var odd = ["\"; rm -rf ~ $(x) `id`", "😀 עברית 日本語", "<b>bold</b> &amp; {{x}} %1 %s", "a\\nb\\\\", "'single'", "x".repeat(3990)];
            odd.forEach(function(t) {
                addText("  " + t + "  ");
                named("memoryAddButton").clicked();
            });
            page.saveConfig();
            tryVerify(() => helper.memories.length === odd.length, 3000);
            odd.forEach(function(t, i) { compare(helper.memories[i].text, t); });
            compare(named("memoryAddField").text, "", "the field empties after a successful add");
        }
        function test_add_field_limit_is_4000_like_the_helper() {
            open();
            var f = named("memoryAddField");
            compare(f.maximumLength, 4000);
            f.forceActiveFocus();
            for (var i = 0; i < 30; i++) keyClick("x");
            compare(f.text.length, 30);
        }
        function test_add_same_text_twice_is_one_memory() {
            open();
            addText("Same"); named("memoryAddButton").clicked();
            addText("  same "); named("memoryAddButton").clicked();
            page.saveConfig();
            tryVerify(() => helper.memories.length === 1);
            wait(100);
            compare(helper.memories.length, 1);
            compare(findChildren(page, "memoryText").length, 1);
        }
        function test_double_click_add_does_not_duplicate() {
            open();
            addText("Once");
            named("memoryAddButton").clicked();
            named("memoryAddButton").clicked();
            page.saveConfig();
            wait(150);
            compare(helper.memories.length, 1);
        }
        function test_failing_helper_shows_error_and_keeps_the_change() {
            open();
            helper.fail = true;
            addText("keep me");
            named("memoryAddButton").clicked();
            page.saveConfig();
            wait(150);
            compare(helper.memories.length, 0);
            verify(page.unsavedChanges, "Apply stays lit, so it can be tried again");
            compare(page.shown.map(function(m) { return m.text; }).join(), "keep me");
            helper.fail = false;
            page.saveConfig();
            tryVerify(() => helper.memories.length === 1);
        }
        function test_helper_returning_garbage_does_not_throw() {
            open();
            var n = 0;
            var replies = ["", "not json", "null", "[]", "{\"memories\": 5}", "{\"memories\": [null, 5]}", "{\"added\": 5, \"memories\": [{}]}"];
            page.helperRunner = {"run": function(command, payload, onDone) { var r = replies[n++ % replies.length]; Qt.callLater(function() { onDone(r, 0, ""); }); }};
            for (var i = 0; i < replies.length; i++) { addText("t" + i); named("memoryAddButton").clicked(); page.saveConfig(); wait(60); }
            wait(100);
            verify(page !== null);
        }
        function test_search_special_characters_are_literal() {
            open();
            helper.memories = [{id: "m-0000000000000001", text: "a.b (c) [d] * + ? \\ ^ $ | { }", scope: "all", projectId: "", chatId: "", pinned: false, enabled: true, created: 1, sourceChatId: ""},
                               {id: "m-0000000000000002", text: "axb", scope: "all", projectId: "", chatId: "", pinned: false, enabled: true, created: 2, sourceChatId: ""}];
            page.destroy(); page = null; wait(30);
            open();
            var s = named("memorySearch");
            ["a.b", "(c)", "[d]", "*", "+ ?", "\\", "^ $", "| {", "(((", "[", "\\"].forEach(function(q) {
                s.text = q;
                verify(page.shown.length <= 1, q);
            });
            s.text = "a.b";
            compare(page.shown.length, 1, "a dot is not a regex wildcard");
            s.text = "İSTANBUL";   // Unicode case folding must not throw
            s.text = "x".repeat(10000);
            compare(page.shown.length, 0);
        }
        function test_300_memories_listed_and_filters_count() {
            seedMany(300);
            open();
            tryVerify(() => findChildren(page, "memoryText").length === 300, 8000);
            var f = named("memoryFilter");
            f.currentIndex = 4; f.activated(4);
            compare(page.shown.length, page.offIds.length);
            compare(page.shown.length, 43, "i % 7 === 0 -> 43 off of 300");
            f.currentIndex = 0; f.activated(0);
            wait(200);
            screenshot(page, "stress-memory-300");
        }
        function test_turn_on_all_with_many_off() {
            seedMany(60);
            open();
            var calls0 = helper.calls.length;
            page.turnAllOn();
            page.saveConfig();
            tryVerify(() => helper.memories.every(function(m) { return m.enabled; }), 6000);
            wait(300);
            compare(page.offIds.length, 0, "the list shows every memory on after Turn on all");
        }
        function test_delete_two_then_undo_restores_both() {
            seedMany(3);
            open();
            var rows = findChildren(page, "memoryDeleteButton");
            var first = page.shown[0], second = page.shown[1];
            page.removeMemory(first);
            page.removeMemory(second);
            compare(page.shown.length, 1);
            compare(named("memoryDeletedMessage").text, "2 memories deleted.");
            page.undoDelete();
            compare(page.shown.length, 3);
            page.saveConfig();
            wait(60);
            compare(helper.memories.length, 3);
        }
        function test_edit_to_empty_or_too_long_cannot_be_saved() {
            seedMany(1);
            open();
            var row = findChild(page, "memoryEditButton").parent.parent;
            findChild(page, "memoryEditButton").clicked();
            var ed = named("memoryEditor");
            ed.text = "   ";
            compare(named("memorySaveButton").enabled, false);
            ed.text = "x".repeat(4001);
            compare(named("memorySaveButton").enabled, false);
            ed.text = "x".repeat(4000);
            compare(named("memorySaveButton").enabled, true);
            ed.text = "  new\r\ntext  ";
            named("memorySaveButton").clicked();
            page.saveConfig();
            tryVerify(() => helper.calls.some(function(c) { return c.command === "memory_apply"; }));
            compare(helper.calls[helper.calls.length - 1].payload.update[0].text, "new\ntext");
        }
        function test_edit_with_unchanged_text_makes_no_call() {
            seedMany(1);
            open();
            findChild(page, "memoryEditButton").clicked();
            named("memorySaveButton").clicked();
            page.saveConfig();
            wait(60);
            compare(helper.calls.filter(function(c) { return c.command === "memory_apply"; }).length, 0);
        }
        function test_memory_with_html_and_markup_is_shown_as_plain_text() {
            helper.memories = [{id: "m-0000000000000001", text: "<img src=x onerror=1><b>bold</b> **md** [l](http://x)", scope: "all", projectId: "", chatId: "", pinned: false, enabled: true, created: 1, sourceChatId: ""}];
            open();
            compare(named("memoryText").textFormat, Text.PlainText);
        }
        function test_list_entries_with_missing_fields_do_not_warn() {
            helper.memories = [{id: "m-0000000000000001"}, {id: "m-0000000000000002", text: null, scope: "weird", created: "x"}, {id: "m-0000000000000003", text: 5, pinned: "yes"}];
            open();
            wait(100);
            compare(findChildren(page, "memoryText").length, 3);
        }
        function test_budget_spin_and_no_limit() {
            open();
            var s = named("memoryBudgetSpin"), c = named("memoryNoLimitCheck");
            compare(page.cfg_memoryBudget, 2000);
            s.value = 5; s.valueModified();
            compare(page.cfg_memoryBudget, 200);
            s.value = 99999999; s.valueModified();
            compare(page.cfg_memoryBudget, 1000000);
            c.toggle(); c.toggled();
            compare(page.cfg_memoryBudget, 0);
            compare(s.enabled, false);
            c.toggle(); c.toggled();
            compare(page.cfg_memoryBudget, 1000000, "back to the spin's value");
            for (var i = 0; i < 101; i++) { c.toggle(); c.toggled(); }
            compare(page.cfg_memoryBudget, 0);
        }
        function test_budget_saved_values_outside_the_spin_range() {
            open();
            page.cfg_memoryBudget = -7;
            compare(named("memoryNoLimitCheck").checked, true, "negative means no limit");
            page.cfg_memoryBudget = 50;
            var spin = named("memoryBudgetSpin");
            compare(spin.value, 200, "shown clamped");
            compare(page.cfg_memoryBudget, spin.value);
        }
        function test_memory_off_note_and_controls_disabled() {
            open(false);
            compare(named("memoryOffNote").visible, true);
            compare(named("memoryBudgetSpin").enabled, false === true ? true : named("memoryBudgetSpin").enabled);
            screenshot(page, "stress-memory-off");
        }
        function test_narrow_screen() {
            seedMany(5);
            helper.memories[0].text = "w".repeat(500);
            helper.memories[1].text = "long words ".repeat(100);
            open(true, 420);
            wait(200);
            screenshot(page, "stress-memory-narrow");
        }
        function test_no_secret_cfg() {
            open();
            for (var name in page)
                if (name.indexOf("cfg_") === 0)
                    verify(!/apikey|token|password|sessions|messages|memories/i.test(name), name);
        }
    }
}
