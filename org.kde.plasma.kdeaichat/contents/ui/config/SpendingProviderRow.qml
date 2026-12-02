// One provider on Settings -> Spending: this month's tokens and cost, and its monthly budget in dollars.
// An empty budget field means no budget. Typing a budget emits budgetChosen with the value (0 = none); a value
// that is not a positive number is refused and the field goes back to the saved budget.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "../chat/ChatStats.js" as Stats
import "../chat/Spending.js" as Spending

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

RowLayout {
    id: line

    property string providerId: ""
    property string providerName: ""
    // This month's totals for the provider: {count, input, output, cacheRead, cost, costCount, estimatedCost, estimatedCount}.
    property var totals: ({})
    // The monthly budget in dollars; 0 = none.
    property real budget: 0

    // The last text that couldn't be read as a budget, said under the row instead of dropping it silently.
    property string refused: ""

    signal budgetChosen(string chosenId, real dollars)

    function budgetText(value) {
        return value > 0 ? String(Math.round(value * 100) / 100) : "";
    }

    function focusBudget() {
        field.forceActiveFocus();
    }

    // "15,400 tokens (12,000 sent, 3,400 received)": sent = the prompt with the chat so far, received = the reply.
    readonly property string tokensText: {
        if ((totals.count || 0) === 0)
            return i18n("Not used this month");
        const input = totals.input || 0, output = totals.output || 0;
        return i18n("%1 tokens (%2 sent, %3 received)", Stats.formatCount(input + output), Stats.formatCount(input), Stats.formatCount(output));
    }
    // The cost line: what the service reported, and what was estimated from the price list, kept apart.
    readonly property string costText: {
        const count = totals.count || 0, reported = totals.costCount || 0, estimated = totals.estimatedCount || 0;
        if (count === 0)
            return "";
        const unknown = count - reported - estimated;
        if (estimated > 0) {
            const guess = Stats.formatCost(totals.estimatedCost);
            let text = reported > 0 ? i18n("Cost: %1 (about %2 of it estimated from the price list)", Stats.formatCost(Spending.spent(totals)), guess)
                                    : i18n("Cost: about %1, estimated from the price list", guess);
            if (unknown > 0)
                text += " " + i18n("Some replies have no price, so they are not counted.");
            return text;
        }
        if (reported > 0) {
            const money = Stats.formatCost(totals.cost);
            return unknown > 0 ? i18n("Cost: %1 (some replies did not report one)", money) : i18n("Cost: %1", money);
        }
        return i18n("Cost: not reported by this service, and no price is known for the model. Add a price below.");
    }

    spacing: Kirigami.Units.largeSpacing
    onBudgetChanged: field.text = budgetText(budget)

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 0

        QQC2.Label {
            objectName: "spendingName"
            Layout.fillWidth: true
            text: line.providerName
            textFormat: Text.PlainText
            font.bold: true
            elide: Text.ElideRight
        }
        QQC2.Label {
            objectName: "spendingTokens"
            Layout.fillWidth: true
            text: line.tokensText
            textFormat: Text.PlainText
            font: Kirigami.Theme.smallFont
            elide: Text.ElideRight
        }
        QQC2.Label {
            objectName: "spendingCost"
            Layout.fillWidth: true
            visible: text !== ""
            text: line.costText
            textFormat: Text.PlainText
            font: Kirigami.Theme.smallFont
            wrapMode: Text.Wrap
        }
        QQC2.Label {
            objectName: "spendingUsed"
            Layout.fillWidth: true
            visible: line.budget > 0
            text: i18n("%1% of the budget used", Spending.percentUsed(Spending.spent(line.totals), line.budget))
            textFormat: Text.PlainText
            font: Kirigami.Theme.smallFont
            opacity: 0.8
        }
        QQC2.Label {
            objectName: "spendingBudgetError"
            visible: line.refused !== ""
            Layout.fillWidth: true
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: Kirigami.Theme.negativeTextColor
            text: i18n("\"%1\" isn't a budget. Type an amount in dollars, such as 25 or 1,000.50.", line.refused)
        }
    }

    QQC2.TextField {
        id: field
        objectName: "spendingBudget"
        Layout.preferredWidth: Kirigami.Units.gridUnit * 7
        placeholderText: i18n("No limit")
        text: line.budgetText(line.budget)
        Accessible.name: i18n("Monthly budget for %1, in dollars", line.providerName)

        onEditingFinished: {
            const dollars = Spending.parseDollars(text);
            line.refused = isNaN(dollars) ? text.trim() : "";
            if (!isNaN(dollars))
                line.budgetChosen(line.providerId, dollars);
            field.text = line.budgetText(line.budget);
        }
        onTextEdited: line.refused = ""
    }
}
