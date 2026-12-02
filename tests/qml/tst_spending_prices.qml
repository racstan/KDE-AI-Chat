// Settings -> Spending, the price list part (config/SpendingPrices.qml, estimates in config/SpendingProviderRow.qml):
// estimated costs are marked, "Update prices" asks the helper once per press and reads the month again, and the
// user's own prices can be added, changed and removed. The helper is a stand-in.
import QtQuick
import QtTest
import org.kde.kirigami as Kirigami

Item {
    id: root
    width: 760
    height: 1300

    property QtObject plasmoid: QtObject {
        property QtObject configuration: QtObject {
            property string providersJson: '[{"id":"openrouter","name":"OpenRouter","type":"openai-compat","baseUrl":"https://openrouter.ai/api/v1","model":"openai/gpt-4o"},{"id":"ollama","name":"Ollama","type":"openai-compat","baseUrl":"http://localhost:11434/v1","model":"llama3"}]'
        }
    }

    function i18np(one, many, n) {
        return i18n.apply(null, [n === 1 ? one : many].concat(Array.prototype.slice.call(arguments, 2)));
    }

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }

    QtObject {
        id: helper
        property var calls: []
        property bool updateFails: false

        function totals(extra) {
            return Object.assign({"count": 4, "input": 12000, "output": 3400, "cacheRead": 0, "cost": 1.2, "costCount": 2,
                                  "estimatedCost": 0.8, "estimatedCount": 2}, extra || {});
        }
        function run(command, payload, onDone) {
            helper.calls = helper.calls.concat([{command: command, payload: payload}]);
            let reply = {};
            if (command === "usage_months") {
                reply = {"type": "usage_months", "months": ["2026-10"]};
            } else if (command === "usage_month") {
                reply = {"type": "usage_month", "month": payload.month, "skipped": 0, "models": [],
                         "providers": {"openrouter": helper.totals(),
                                       "ollama": helper.totals({"count": 3, "cost": 0, "costCount": 0, "estimatedCost": 0.5, "estimatedCount": 3})},
                         "days": {"2026-10-01": helper.totals({"cost": 0, "costCount": 0})}};
            } else if (command === "prices_status") {
                reply = {"type": "prices_status", "updatedAt": 1790000000000, "fileCount": 300, "opencodeCount": 0};
            } else if (command === "prices_update") {
                if (helper.updateFails) {
                    Qt.callLater(function() { onDone(JSON.stringify({"type": "prices_error", "error": "Could not update the prices: no network"}), 0, ""); });
                    return;
                }
                reply = {"type": "prices_updated", "count": 321, "updatedAt": 1790000500000};
            }
            Qt.callLater(function() { onDone(JSON.stringify(reply), 0, ""); });
        }
        function count(command) {
            return helper.calls.filter(function(c) { return c.command === command; }).length;
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Kirigami.Theme.backgroundColor
    }

    HarnessTestCase {
        id: tc
        name: "SpendingPrices"

        readonly property url uiDir: Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/")
        property var page: null

        function openPage(extra) {
            const component = Qt.createComponent(uiDir + "ConfigSpending.qml");
            verify(component.status === Component.Ready, component.errorString());
            page = component.createObject(root, Object.assign({"width": root.width, "height": root.height, "helperRunner": helper,
                                                               "cfg_spendingBudgets": '{"openrouter": 10}'}, extra || {}));
            verify(page !== null);
            tryVerify(() => page.usage !== null, 3000, "the month's totals arrive");
            wait(80);
            return page;
        }
        function child(name) {
            const item = findChild(page, name);
            verify(item, name);
            return item;
        }
        function init() {
            helper.calls = [];
            helper.updateFails = false;
        }
        function cleanup() {
            if (page)
                page.destroy();
            page = null;
            wait(100);
        }

        function test_1_estimates_are_marked_apart_from_reported_costs() {
            openPage();
            const mixed = findChild(findChild(page, "spendingRow-openrouter"), "spendingCost");
            compare(mixed.text, "Cost: $2.00 (about $0.800 of it estimated from the price list)");
            const guessed = findChild(findChild(page, "spendingRow-ollama"), "spendingCost");
            compare(guessed.text, "Cost: about $0.500, estimated from the price list");
            // 2.00 of a 10 dollar budget: the estimate counts towards it.
            compare(findChild(findChild(page, "spendingRow-openrouter"), "spendingUsed").text, "20% of the budget used");
            verify(page.summaryText().indexOf("partly estimated") >= 0, page.summaryText());
            verify(child("spendingPriceSource").text.indexOf("not updated") < 0, "the date of the last update is said");
            wait(200);
            screenshot(page, "config-spending-prices");
        }

        function test_2_update_prices_asks_the_helper_and_reads_the_month_again() {
            openPage();
            compare(helper.count("prices_update"), 0, "nothing is fetched by itself");
            const months = helper.count("usage_month");
            mouseClick(child("spendingUpdatePrices"));
            tryVerify(() => child("spendingPriceMessage").text === "Prices updated for 321 models.", 2000);
            compare(helper.count("prices_update"), 1);
            tryVerify(() => helper.count("usage_month") === months + 1, 2000, "the month is read again with the new prices");
            verify(child("spendingUpdatePrices").enabled);
        }

        function test_3_a_failed_update_says_why() {
            helper.updateFails = true;
            openPage();
            mouseClick(child("spendingUpdatePrices"));
            tryVerify(() => child("spendingPriceMessage").text.indexOf("no network") >= 0, 2000);
        }

        function test_4_an_own_price_can_be_added_changed_and_removed() {
            openPage();
            child("spendingPriceModel").text = "gpt-5";
            child("spendingPriceInput").text = "1,25";
            child("spendingPriceOutput").text = "10";
            child("spendingPriceCacheRead").text = "0.125";
            const months = helper.count("usage_month");
            mouseClick(child("spendingPriceSave"));
            compare(JSON.parse(page.cfg_spendingPricesJson)["gpt-5"], {"input": 1.25, "output": 10, "cacheRead": 0.125});
            compare(child("spendingPriceModel").text, "", "the fields are cleared");
            tryVerify(() => helper.count("usage_month") === months + 1, 2000);
            const sent = helper.calls.filter(function(c) { return c.command === "usage_month"; }).pop();
            compare(sent.payload.prices["gpt-5"].input, 1.25, "the page sends its own prices with the month");
            verify(findChild(page, "spendingPrice-gpt-5") !== null);

            // Change: the fields are filled from the saved price; saving replaces it.
            mouseClick(findChild(findChild(page, "spendingPrice-gpt-5"), "spendingPriceEdit"));
            compare(child("spendingPriceModel").text, "gpt-5");
            compare(child("spendingPriceInput").text, "1.25");
            child("spendingPriceInput").text = "2";
            child("spendingPriceCacheRead").text = "";
            mouseClick(child("spendingPriceSave"));
            compare(JSON.parse(page.cfg_spendingPricesJson), {"gpt-5": {"input": 2, "output": 10}});
            wait(150);
            screenshot(page, "config-spending-own-price");

            mouseClick(findChild(findChild(page, "spendingPrice-gpt-5"), "spendingPriceRemove"));
            compare(page.cfg_spendingPricesJson, "{}");
            tryVerify(() => findChild(page, "spendingPrice-gpt-5") === null, 1000);
        }

        function test_5_a_price_that_cannot_be_read_is_refused_and_said() {
            openPage();
            mouseClick(child("spendingPriceSave"));
            verify(child("spendingPriceError").visible, "no model name");
            child("spendingPriceModel").text = "gpt-5";
            child("spendingPriceInput").text = "abc";
            child("spendingPriceOutput").text = "10";
            mouseClick(child("spendingPriceSave"));
            verify(child("spendingPriceError").text.indexOf("\"abc\"") >= 0, child("spendingPriceError").text);
            compare(page.cfg_spendingPricesJson, "{}");
            child("spendingPriceInput").text = "";
            mouseClick(child("spendingPriceSave"));
            verify(child("spendingPriceError").visible, "input and output are both needed");
            compare(page.cfg_spendingPricesJson, "{}");
            child("spendingPriceInput").text = "-1";
            mouseClick(child("spendingPriceSave"));
            compare(page.cfg_spendingPricesJson, "{}");
        }

        function test_6_saved_prices_are_listed_when_the_page_opens() {
            openPage({"cfg_spendingPricesJson": '{"mymodel": {"input": 0.5, "output": 1.5}, "junk": 3}'});
            verify(findChild(page, "spendingPrice-mymodel") !== null);
            verify(findChild(page, "spendingPrice-junk") === null);
        }
    }
}
