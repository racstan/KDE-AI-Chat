// Settings -> Spending: what this month's replies cost, from the usage log (kdeaichat/usage.py, only read here,
// through the helper's usage_months and usage_month), a monthly budget per provider and the share of a budget
// at which an alert shows. The budgets, the alert share and the user's own prices are settings (cfg_spendingBudgets,
// cfg_spendingAlertPercent, cfg_spendingPricesJson); the log never is. Replies that reported no cost get an estimate
// from the price list (config/SpendingPrices.qml, kdeaichat/prices.py), added up separately. `helperRunner` is a property so a test can pass a fake.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami
import "store" as Store
import "config" as Config
import "ProviderService.js" as ProviderService
import "chat/ChatStats.js" as Stats
import "chat/Spending.js" as Spending

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

KCM.SimpleKCM {
    id: page
    // "Reset this page to defaults…" at the foot of the page.
    footer: Config.ResetPage { settingsPage: page }

    property var helperRunner: defaultRunner
    // Saved by Plasma: the budgets as a JSON object (provider id -> dollars), and the alert share in percent.
    property string cfg_spendingBudgets: "{}"
    property int cfg_spendingAlertPercent: 80
    // The user's own prices per model (JSON), edited in config/SpendingPrices.qml.
    property string cfg_spendingPricesJson: "{}"

    // plasmoid is provided by Plasma at runtime (the provider list); absent in a page on its own.
    readonly property var configuration: typeof plasmoid !== "undefined" && plasmoid ? plasmoid.configuration : null
    readonly property var budgets: Spending.parseBudgets(page.cfg_spendingBudgets)
    // Settings › Features › Spending and budgets (read only here: the Features page owns the key).
    readonly property bool spendingOn: page.configuration ? page.configuration.spendingEnabled !== false : true

    // The month on screen ("YYYY-MM"), the helper's answer for it (null until it arrives) and the logged months.
    property string month: ""
    property var usage: null
    property var logMonths: []
    property bool loading: false
    property string errorText: ""

    readonly property var monthItems: Spending.monthList(page.logMonths, Spending.monthOf(new Date())).map(function(value) {
        return {"value": value, "text": page.monthLabel(value)};
    })
    // The providers listed: those used this month, then those with a budget when the page opened and those
    // picked under "Add a budget for". Budgets typed later are not part of this list, so a budget typed into a
    // row changes that row in place and the field keeps its focus.
    property var extraIds: []
    readonly property var providerIds: Spending.providerRows([], page.usage ? page.usage.providers : ({}),
                                                             page.idMap(page.extraIds)).map(function(line) { return line.id; })
    // The configured providers without a row yet, for "Add a budget for".
    readonly property var budgetCandidates: ProviderService.getSupportedProviders(page.configuration).filter(function(id) {
        return page.providerIds.indexOf(id) === -1;
    }).map(function(id) { return {"value": id, "text": page.providerName(id)}; })
    readonly property var rows: page.providerIds.map(function(providerId) { return page.rowFor(providerId); })

    // One provider's month: its totals and its budget.
    function rowFor(providerId) {
        return Spending.providerRows([providerId], page.usage ? page.usage.providers : ({}), page.budgets)[0];
    }

    function idMap(ids) {
        const map = {};
        ids.forEach(function(id) { map[id] = 1; });
        return map;
    }

    // Shows a row for a provider so its budget can be typed, and puts the cursor in its budget field.
    function addBudgetRow(providerId) {
        if (!providerId || page.extraIds.indexOf(providerId) !== -1)
            return;
        page.extraIds = page.extraIds.concat([providerId]);
        Qt.callLater(function() {
            for (let i = 0; i < rowRepeater.count; i++) {
                const line = rowRepeater.itemAt(i);
                if (line && line.providerId === providerId)
                    line.focusBudget();
            }
        });
    }

    function monthLabel(value) {
        const parts = String(value).split("-");
        return Qt.locale().monthName(parseInt(parts[1], 10) - 1) + " " + parts[0];
    }

    function monthIndex() {
        for (let i = 0; i < page.monthItems.length; i++) {
            if (page.monthItems[i].value === page.month)
                return i;
        }
        return -1;
    }

    function providerName(providerId) {
        return ProviderService.getProviderDisplayName(providerId, page.configuration);
    }

    // The month's totals over all providers, in one line.
    function summaryText() {
        if (page.usage === null)
            return "";
        let count = 0, tokens = 0, cost = 0, costCount = 0, estimated = 0;
        for (let i = 0; i < page.rows.length; i++) {
            count += page.rows[i].count;
            tokens += page.rows[i].input + page.rows[i].output;
            cost += Spending.spent(page.rows[i]);
            costCount += page.rows[i].costCount;
            estimated += page.rows[i].estimatedCount;
        }
        if (count === 0)
            return i18n("Nothing used this month.");
        let money = costCount + estimated > 0 ? Stats.formatCost(cost) : i18n("cost not reported");
        if (estimated > 0)
            money = costCount > 0 ? i18n("%1, partly estimated", money) : i18n("%1, estimated", money);
        return i18np("%1 reply: %2 tokens, %3.", "%1 replies: %2 tokens, %3.", count, Stats.formatCount(tokens), money);
    }

    function refreshMonths() {
        page.helperRunner.run("usage_months", {}, function(stdout, exitCode) {
            const reply = Spending.parseReply(stdout);
            page.logMonths = exitCode === 0 && reply && Array.isArray(reply.months) ? reply.months : [];
        });
    }

    function loadMonth(value) {
        page.month = value;
        page.loading = true;
        page.errorText = "";
        page.helperRunner.run("usage_month", {"month": value, "prices": Spending.parsePrices(page.cfg_spendingPricesJson)}, function(stdout, exitCode) {
            if (page.month !== value)
                return;  // another month was picked meanwhile
            page.loading = false;
            const reply = Spending.parseReply(stdout);
            if (exitCode === 0 && reply && reply.type === "usage_month") {
                page.usage = reply;
            } else {
                page.usage = null;
                page.errorText = i18n("Could not read the spending log.");
            }
        });
    }

    function refresh() {
        page.refreshMonths();
        page.loadMonth(page.month);
    }

    // Saves a provider's budget (0 removes it) in the budgets setting.
    function setBudget(providerId, dollars) {
        const map = Spending.parseBudgets(page.cfg_spendingBudgets);
        if (dollars > 0)
            map[providerId] = dollars;
        else
            delete map[providerId];
        page.cfg_spendingBudgets = Spending.serializeBudgets(map);
    }

    Store.HelperRunner {
        id: defaultRunner
        helperPath: {
            const path = decodeURIComponent(String(Qt.resolvedUrl("kde_ai_helper.py")).replace(/^file:\/\//, ""));
            return path.endsWith("/contents/ui/kde_ai_helper.py") ? path : "";
        }
    }

    Component.onCompleted: {
        // An alert share saved outside 1..100 is saved as the box shows it.
        page.cfg_spendingAlertPercent = Math.min(100, Math.max(1, page.cfg_spendingAlertPercent));
        page.extraIds = Object.keys(page.budgets);  // providers with a budget keep their row
        page.loadMonth(Spending.monthOf(new Date()));
        page.refreshMonths();
    }

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        Kirigami.InlineMessage {
            objectName: "spendingOffNote"
            Layout.fillWidth: true
            visible: !page.spendingOn
            text: i18n("Spending and budgets is off: new replies are not logged and no budget alerts are shown. Turn it on in Settings › Features. What is logged is kept.")
        }

        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            opacity: 0.75
            text: i18n("Tokens and cost of the replies. A cost the service reported is used as it is; for a reply without one, the cost is estimated from the price list when the model has a price, and marked as an estimate. Direct, OpenCode and Pi chats are counted. AG-UI chats are not.")
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            QQC2.Label {
                text: i18n("Month:")
                font.bold: true
            }
            QQC2.ComboBox {
                objectName: "spendingMonth"
                Accessible.name: i18n("Month to show")
                model: page.monthItems
                textRole: "text"
                valueRole: "value"
                currentIndex: page.monthIndex()
                onActivated: function(index) { page.loadMonth(page.monthItems[index].value); }
            }
            Item {
                Layout.fillWidth: true
            }
            QQC2.Button {
                objectName: "spendingRefresh"
                icon.name: "view-refresh"
                text: i18n("Refresh")
                enabled: !page.loading
                onClicked: page.refresh()
            }
        }

        Kirigami.InlineMessage {
            objectName: "spendingError"
            Layout.fillWidth: true
            visible: page.errorText !== ""
            type: Kirigami.MessageType.Error
            text: page.errorText
        }

        QQC2.Label {
            objectName: "spendingSummary"
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font.bold: true
            visible: page.usage !== null
            text: page.summaryText()
        }

        Repeater {
            id: rowRepeater
            model: page.providerIds

            delegate: Config.SpendingProviderRow {
                required property var modelData

                objectName: "spendingRow-" + modelData
                Layout.fillWidth: true
                providerId: modelData
                providerName: page.providerName(modelData)
                totals: page.rowFor(modelData)
                budget: page.budgets[modelData] || 0
                onBudgetChosen: function(chosenId, dollars) { page.setBudget(chosenId, dollars); }
            }
        }

        RowLayout {
            objectName: "spendingAddBudget"
            Layout.fillWidth: true
            visible: page.budgetCandidates.length > 0
            spacing: Kirigami.Units.smallSpacing

            QQC2.Label {
                text: i18n("Add a budget for:")
            }
            QQC2.ComboBox {
                id: candidatePicker
                objectName: "spendingBudgetCandidate"
                Accessible.name: i18n("Provider to add a budget for")
                model: page.budgetCandidates
                textRole: "text"
                valueRole: "value"
            }
            QQC2.Button {
                objectName: "spendingAddBudgetButton"
                icon.name: "list-add"
                text: i18n("Add")
                onClicked: page.addBudgetRow(candidatePicker.currentValue)
            }
        }

        Kirigami.Separator {
            Layout.fillWidth: true
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            QQC2.Label {
                text: i18n("Alert at this share of a budget:")
                font.bold: true
            }
            QQC2.SpinBox {
                wheelEnabled: false // the wheel scrolls the page, never changes the number (stress finding 6)
                objectName: "spendingAlertPercent"
                Accessible.name: i18n("Alert at this share of a budget, in percent")
                from: 1
                to: 100
                value: page.cfg_spendingAlertPercent
                onValueModified: page.cfg_spendingAlertPercent = value
            }
        }

        Config.SettingHelp {
            text: i18n("An alert shows when a provider's month reaches this share of its budget, and again when it reaches the full budget. Each alert shows once per provider, month and level, above the chat's message box and as a desktop notification if reply notifications are on. Sending is never stopped.")
        }

        Kirigami.Separator {
            Layout.fillWidth: true
        }

        Config.SpendingPrices {
            objectName: "spendingPrices"
            Layout.fillWidth: true
            helperRunner: page.helperRunner
            pricesJson: page.cfg_spendingPricesJson
            onPricesEdited: function(json) {
                page.cfg_spendingPricesJson = json;
                page.loadMonth(page.month);
            }
            onPricesUpdated: page.loadMonth(page.month)
        }

        Kirigami.Separator {
            Layout.fillWidth: true
        }

        Kirigami.Heading {
            level: 4
            text: i18n("Per day")
        }

        QQC2.Label {
            objectName: "spendingNoDays"
            Layout.fillWidth: true
            visible: page.usage !== null && Object.keys(page.usage.days || {}).length === 0
            opacity: 0.75
            text: i18n("No replies this month yet.")
        }

        Config.SpendingDayBars {
            objectName: "spendingDays"
            Layout.fillWidth: true
            days: page.usage ? page.usage.days : ({})
        }
    }
}
