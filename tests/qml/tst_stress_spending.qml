// Stress test: Settings -> Spending (budget field, alert percent, odd helper answers, hostile provider names).
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui/chat/Spending.js" as Spending

Item {
    id: root
    width: 760
    height: 1500

    property string providers: JSON.stringify([{"id": "openrouter", "name": "OpenRouter", "type": "openai-compat", "baseUrl": "https://openrouter.ai/api/v1", "model": "m"},
                                               {"id": "ollama", "name": "<b>Oll</b>ama \"x\" 😀", "type": "openai-compat", "baseUrl": "http://localhost:11434/v1", "model": "l"}])
    property QtObject plasmoid: QtObject {
        property QtObject configuration: QtObject {
            property string providersJson: root.providers
        }
    }
    function i18np(one, many, n) { return i18n.apply(null, [n === 1 ? one : many].concat(Array.prototype.slice.call(arguments, 2))); }
    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }

    property var months: ["2026-09", "2026-10"]
    property var monthReply: null
    property string rawMonthReply: ""
    QtObject {
        id: helper
        function run(command, payload, onDone) {
            if (command === "usage_months")
                Qt.callLater(function() { onDone(JSON.stringify({"type": "usage_months", "months": root.months}), 0, ""); });
            else if (command === "usage_month") {
                var text = root.rawMonthReply !== "" ? root.rawMonthReply : JSON.stringify(root.monthReply || {"type": "usage_month", "month": payload.month, "skipped": 0, "models": [], "providers": {}, "days": {}});
                Qt.callLater(function() { onDone(text, 0, ""); });
            }
        }
    }

    Rectangle { anchors.fill: parent; color: Kirigami.Theme.backgroundColor }

    HarnessTestCase {
        id: tc
        name: "StressSpending"
        readonly property url uiDir: Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/")
        property var page: null

        function open(extra, width) {
            const component = Qt.createComponent(uiDir + "ConfigSpending.qml");
            verify(component.status === Component.Ready, component.errorString());
            page = component.createObject(root, Object.assign({"width": width || root.width, "height": root.height, "helperRunner": helper,
                                                               "cfg_spendingBudgets": "{\"openrouter\": 5}", "cfg_spendingAlertPercent": 80}, extra || {}));
            verify(page !== null);
            wait(150);
            return page;
        }
        function init() { root.months = ["2026-09", "2026-10"]; root.monthReply = null; root.rawMonthReply = ""; }
        function cleanup() { if (page) page.destroy(); page = null; wait(100); }
        function named(n) { var w = findChild(page, n); verify(w, n); return w; }
        function type(field, text) { field.text = text; field.editingFinished(); }

        function test_budget_parsing_matrix() {
            var cases = {"{}": {}, "": {}, "{bad": {}, "null": {}, "[]": {}, "5": {}, "\"x\"": {}, "{\"a\":5}": {"a": 5}, "{\"a\":\"5\"}": {}, "{\"a\":-1}": {}, "{\"a\":0}": {},
                         "{\"a\":1e400}": {}, "{\"a\":1e12}": {"a": 1e12}, "{\"a\":1.0000001e12}": {}, "{\"\":5}": {}, "{\"a\":null,\"b\":true,\"c\":[1]}": {}};
            Object.keys(cases).forEach(function(t) {
                var got = "";
                try { got = JSON.stringify(Spending.parseBudgets(t)); } catch (e) { got = "THROWS " + e; }
                compare(got, JSON.stringify(cases[t]), t);
            });
        }
        function test_typed_budget_values() {
            open();
            var field = named("spendingBudget");
            var cases = [["12", 12], ["12.5", 12.5], [" 7 ", 7], ["1,5", 1.5], ["1e3", 1000], ["0", 5], ["", 0], ["-3", 5], ["abc", 5], ["$5", 5], ["1,000.50", 5], ["0x10", 16],
                         ["Infinity", 5], ["NaN", 5], ["1e400", 5], ["١٢", 5], ["5 5", 5], ["1e12", 1e12], ["0.0001", 0.0001], ["5\n", 5], ["99999999999999999999", 5]];
            cases.forEach(function(c) {
                page.cfg_spendingBudgets = "{\"openrouter\": 5}";
                var row = findChildren(page, "spendingBudget")[0];
                type(row, c[0]);
                var got = Spending.parseBudgets(page.cfg_spendingBudgets).openrouter || 0;
                if (c[0] === "0x10")
                    return;   // checked separately below
                compare(got, c[1], JSON.stringify(c[0]));
            });
        }
        function test_provider_id___proto___throws_in_parseBudgets() {
            var threw = false;
            try { Spending.parseBudgets("{\"__proto__\":5}"); } catch (e) { threw = true; }
            expectFail("", "BUG (low): Spending.parseBudgets throws 'TypeError: Type error' in the QML engine for a budgets setting with a '__proto__' key (a provider id the user can choose); it works in node", TestCase.Continue);
            verify(!threw);
        }
        function test_too_large_budget_deletes_the_existing_one() {
            open();
            var row = findChildren(page, "spendingBudget")[0];
            type(row, "1e13");
            var left = Spending.parseBudgets(page.cfg_spendingBudgets).openrouter || 0;
            expectFail("", "BUG: typing a budget above 1e12 (e.g. 1e13) silently DELETES the provider's existing budget (setBudget stores it, serializeBudgets drops it) instead of refusing the text", TestCase.Continue);
            compare(left, 5);
        }
        function test_negative_and_hex_budget_are_not_accepted_as_positive_dollars() {
            open();
            var row = findChildren(page, "spendingBudget")[0];
            page.cfg_spendingBudgets = "{\"openrouter\": 5}";
            type(row, "0x10");
            var hex = Spending.parseBudgets(page.cfg_spendingBudgets).openrouter || 0;
            page.cfg_spendingBudgets = "{\"openrouter\": 5}";
            type(row, "-3");
            var neg = Spending.parseBudgets(page.cfg_spendingBudgets).openrouter || 0;
            compare(neg, 5, "a negative budget is refused (the old one stays)");
            expectFail("", "BUG: typing 0x10 as a budget is accepted and saved as 16 dollars (Number() parses hex/octal/binary literals such as 0x10, 0b1)", TestCase.Continue);
            compare(hex, 5);
        }
        function test_a_refused_budget_text_is_replaced_silently() {
            open();
            var row = findChildren(page, "spendingBudget")[0];
            type(row, "abc");
            compare(row.text, "5", "the field is reset to the old budget");
            expectFail("", "BUG: a budget that cannot be read (abc, $5, 1,000.50) is silently erased from the field with no message", TestCase.Continue);
            verify(findChild(page, "spendingBudgetError") !== null);
        }
        function test_budget_with_thousand_separator_is_refused_silently() {
            open();
            var row = findChildren(page, "spendingBudget")[0];
            type(row, "1,000");
            var got = Spending.parseBudgets(page.cfg_spendingBudgets).openrouter || 0;
            expectFail("", "BUG: '1,000' (one thousand) is read as 1.0 dollar because the comma is taken as a decimal point; '1,000.50' is refused", TestCase.Continue);
            compare(got, 1000);
        }
        function test_alert_percent_spin_range_and_odd_saved_values() {
            open();
            var s = named("spendingAlertPercent");
            s.value = 0; s.valueModified(); compare(page.cfg_spendingAlertPercent, 1);
            s.value = 1000; s.valueModified(); compare(page.cfg_spendingAlertPercent, 100);
            page.destroy(); page = null; wait(30);
            open({"cfg_spendingAlertPercent": 0});
            var spin = named("spendingAlertPercent");
            compare(spin.value, 1);
            expectFail("", "BUG: a saved alert percent outside 1..100 is shown clamped in the spin box but stays unchanged in the saved setting", TestCase.Continue);
            compare(page.cfg_spendingAlertPercent, spin.value);
        }
        function test_odd_helper_answers_never_throw() {
            ["", "garbage", "null", "[]", "{\"type\":\"usage_month\"}", "{\"type\":\"usage_month\",\"providers\":5,\"days\":[]}",
             "{\"type\":\"usage_month\",\"providers\":{\"openrouter\":{\"count\":\"x\",\"input\":null,\"output\":-5,\"cost\":\"1e999\",\"costCount\":{}}},\"days\":{\"bad\":{},\"2026-10-01\":null}}",
             "{\"type\":\"usage_month\",\"providers\":{\"openrouter\":{\"count\":1e20,\"input\":1e300,\"output\":1e300,\"cost\":1e300,\"costCount\":1}},\"days\":{}}",
             "{\"type\":\"usage_month\",\"providers\":{\"<b>x</b>\":{\"count\":1}},\"days\":{}}"].forEach(function(r) {
                root.rawMonthReply = r;
                open();
                verify(page !== null, r);
                wait(50);
                page.destroy(); page = null; wait(20);
            });
        }
        function test_odd_month_lists() {
            [["bad"], ["2026-13"], [""], [5], [null], ["2026-10", "2026-10"], ["x-y-z"], [], "x", null].forEach(function(m) {
                root.months = m;
                open();
                wait(50);
                page.destroy(); page = null; wait(20);
            });
        }
        function test_hostile_provider_name_is_shown_as_text() {
            root.monthReply = {"type": "usage_month", "month": "2026-10", "skipped": 0, "models": [], "providers": {"ollama": {"count": 2, "input": 900, "output": 150, "cacheRead": 0, "cost": 0, "costCount": 0}}, "days": {}};
            open();
            var name = findChildren(page, "spendingName")[0];
            verify(name, "name label");
            compare(name.textFormat, Text.PlainText, "a provider name with <b> must not be rich text");
        }
        function test_many_providers() {
            var list = [];
            for (var i = 0; i < 60; i++) list.push({"id": "p" + i, "name": "Provider " + i, "type": "openai-compat", "baseUrl": "http://localhost:1/v1", "model": "m"});
            root.providers = JSON.stringify(list);
            var budgets = {}; list.forEach(function(p) { budgets[p.id] = 5; });
            open({"cfg_spendingBudgets": JSON.stringify(budgets)});
            tryVerify(() => findChildren(page, "spendingBudget").length >= 60, 4000);
            wait(200);
            screenshot(page, "stress-spending-60-providers");
            root.providers = JSON.stringify([{"id": "openrouter", "name": "OpenRouter", "type": "openai-compat", "baseUrl": "https://openrouter.ai/api/v1", "model": "m"}]);
        }
        function test_provider_list_garbage() {
            ["", "{bad", "null", "5", "{}", "[null]", "[5]", "[{}]", "[{\"id\":5}]", "[{\"id\":\"a\",\"name\":{}}]"].forEach(function(j) {
                root.providers = j;
                open();
                wait(40);
                page.destroy(); page = null; wait(20);
            });
            root.providers = JSON.stringify([{"id": "openrouter", "name": "OpenRouter", "type": "openai-compat", "baseUrl": "https://openrouter.ai/api/v1", "model": "m"}]);
        }
        function test_screens() {
            root.monthReply = {"type": "usage_month", "month": "2026-10", "skipped": 3, "models": [], "providers": {"openrouter": {"count": 4, "input": 12000, "output": 3400, "cacheRead": 1000, "cost": 2.5, "costCount": 4}},
                               "days": {"2026-10-01": {"count": 4, "input": 12000, "output": 3400, "cacheRead": 1000, "cost": 2.5, "costCount": 4}}};
            open({"cfg_spendingBudgets": "{\"openrouter\": 2.4}"});
            wait(300);
            screenshot(page, "stress-spending-over-budget");
            page.destroy(); page = null; wait(30);
            open({"cfg_spendingBudgets": "{\"openrouter\": 2.4}"}, 420);
            wait(300);
            screenshot(page, "stress-spending-narrow");
        }
    }
}
