// The price list on Settings -> Spending: where estimated costs come from, the "Update prices" button (the only thing
// that ever fetches a price list, and only when pressed) and the user's own prices per model, in dollars per million
// tokens. The own prices are the setting spendingPricesJson, owned by the page (it passes `pricesJson` in and saves
// what pricesEdited says). The price file and the helper commands are kdeaichat/prices.py.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "../chat/Spending.js" as Spending

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

ColumnLayout {
    id: box

    // Runs helper commands: run(command, payload, onDone). Set by the page.
    property var helperRunner: null
    // The user's own prices as saved (JSON text).
    property string pricesJson: "{}"
    // The price file's last update in milliseconds (0 = never) and how many models OpenCode's list has.
    property double updatedAt: 0
    property int opencodeCount: 0
    property bool updating: false
    property string message: ""
    property bool messageIsError: false
    // The text that couldn't be read as a price, said under the fields.
    property string refused: ""

    // The own prices changed: the new setting text.
    signal pricesEdited(string json)
    // The price file was just rewritten, so the month should be read again.
    signal pricesUpdated()

    readonly property var rows: Spending.priceRows(Spending.parsePrices(box.pricesJson))
    readonly property string sourceText: {
        const when = box.updatedAt > 0 ? Qt.locale().toString(new Date(box.updatedAt), Locale.ShortFormat) : "";
        const list = when !== "" ? i18n("the price list from OpenRouter (updated %1)", when) : i18n("the price list from OpenRouter (not updated yet)");
        return box.opencodeCount > 0 ? i18n("Prices for estimates come from your own prices below, then %1, then OpenCode's model list.", list)
                                      : i18n("Prices for estimates come from your own prices below, then %1.", list);
    }

    function refreshStatus() {
        if (!box.helperRunner)
            return;
        box.helperRunner.run("prices_status", {}, function(stdout, exitCode) {
            const reply = Spending.parseReply(stdout);
            if (exitCode === 0 && reply && reply.type === "prices_status") {
                box.updatedAt = Number(reply.updatedAt) || 0;
                box.opencodeCount = Number(reply.opencodeCount) || 0;
            }
        });
    }

    function updatePrices() {
        if (!box.helperRunner || box.updating)
            return;
        box.updating = true;
        box.message = "";
        box.helperRunner.run("prices_update", {}, function(stdout, exitCode) {
            box.updating = false;
            const reply = Spending.parseReply(stdout);
            if (exitCode === 0 && reply && reply.type === "prices_updated") {
                box.updatedAt = Number(reply.updatedAt) || 0;
                box.messageIsError = false;
                box.message = i18n("Prices updated for %1 models.", reply.count);
                box.pricesUpdated();
            } else {
                box.messageIsError = true;
                box.message = reply && reply.error ? String(reply.error) : i18n("Could not update the prices.");
            }
        });
    }

    // Puts a saved price into the fields so it can be changed.
    function edit(id) {
        const price = Spending.parsePrices(box.pricesJson)[id];
        if (!price)
            return;
        modelField.text = id;
        inputField.text = String(price.input);
        outputField.text = String(price.output);
        cacheReadField.text = price.cacheRead === undefined ? "" : String(price.cacheRead);
        cacheWriteField.text = price.cacheWrite === undefined ? "" : String(price.cacheWrite);
        box.refused = "";
    }

    function remove(id) {
        const map = Spending.parsePrices(box.pricesJson);
        delete map[id];
        box.pricesEdited(Spending.serializePrices(map));
    }

    // Saves the typed price; an empty or unreadable field is said, not guessed.
    function savePrice() {
        const id = modelField.text.trim();
        const typed = [inputField.text, outputField.text, cacheReadField.text, cacheWriteField.text].map(Spending.parsePrice);
        const bad = [inputField.text, outputField.text, cacheReadField.text, cacheWriteField.text].filter(function(text, i) {
            return typeof typed[i] === "number" && isNaN(typed[i]);
        });
        if (id === "") {
            box.refused = i18n("Type the model's name first.");
            return;
        }
        if (bad.length > 0) {
            box.refused = i18n("\"%1\" isn't a price. Type an amount in dollars per million tokens, such as 3 or 0.25.", bad[0].trim());
            return;
        }
        if (typed[0] === null || typed[1] === null) {
            box.refused = i18n("Type both the price for text you send and the price for text you get back.");
            return;
        }
        const map = Spending.parsePrices(box.pricesJson);
        const price = {"input": typed[0], "output": typed[1]};
        if (typed[2] !== null)
            price.cacheRead = typed[2];
        if (typed[3] !== null)
            price.cacheWrite = typed[3];
        map[id] = price;
        box.refused = "";
        box.pricesEdited(Spending.serializePrices(map));
        modelField.text = inputField.text = outputField.text = cacheReadField.text = cacheWriteField.text = "";
    }

    spacing: Kirigami.Units.smallSpacing
    Component.onCompleted: box.refreshStatus()

    Kirigami.Heading {
        level: 4
        text: i18n("Prices")
    }

    QQC2.Label {
        objectName: "spendingPriceSource"
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        opacity: 0.75
        textFormat: Text.PlainText
        text: i18n("Some services don't say what a reply cost. For those, the cost is estimated from the price of the model. An estimate is marked as one and counts towards your budgets.") + " " + box.sourceText
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing

        QQC2.Button {
            objectName: "spendingUpdatePrices"
            icon.name: "view-refresh"
            text: i18n("Update prices")
            enabled: !box.updating
            onClicked: box.updatePrices()
        }
        QQC2.Label {
            objectName: "spendingPriceMessage"
            Layout.fillWidth: true
            visible: text !== ""
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            color: box.messageIsError ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
            text: box.updating ? i18n("Updating…") : box.message
        }
    }

    QQC2.Label {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        font: Kirigami.Theme.smallFont
        opacity: 0.75
        text: i18n("Update prices reads openrouter.ai's public model list once, when you press it. Nothing is sent and nothing is fetched by itself.")
    }

    QQC2.Label {
        Layout.fillWidth: true
        Layout.topMargin: Kirigami.Units.smallSpacing
        font.bold: true
        text: i18n("Your own prices, in dollars per million tokens")
    }

    Repeater {
        model: box.rows

        delegate: RowLayout {
            id: priceLine

            required property var modelData

            objectName: "spendingPrice-" + modelData.id
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            QQC2.Label {
                Layout.fillWidth: true
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: {
                    const p = priceLine.modelData;
                    let line = i18n("%1: %2 in, %3 out", p.id, p.input, p.output);
                    if (p.cacheRead !== undefined)
                        line += i18n(", %1 cached", p.cacheRead);
                    return line;
                }
            }
            QQC2.Button {
                objectName: "spendingPriceEdit"
                text: i18n("Change")
                Accessible.name: i18n("Change the price of %1", priceLine.modelData.id)
                onClicked: box.edit(priceLine.modelData.id)
            }
            QQC2.Button {
                objectName: "spendingPriceRemove"
                text: i18n("Remove")
                Accessible.name: i18n("Remove the price of %1", priceLine.modelData.id)
                onClicked: box.remove(priceLine.modelData.id)
            }
        }
    }

    QQC2.Label {
        Layout.fillWidth: true
        visible: box.rows.length === 0
        opacity: 0.75
        text: i18n("None yet. Add one for a model that has no price in the list.")
    }

    QQC2.TextField {
        id: modelField
        objectName: "spendingPriceModel"
        Layout.fillWidth: true
        placeholderText: i18n("Model name, as shown in the chat (for example gpt-5)")
        Accessible.name: i18n("Model name")
        onTextEdited: box.refused = ""
    }

    GridLayout {
        Layout.fillWidth: true
        columns: 2
        columnSpacing: Kirigami.Units.smallSpacing
        rowSpacing: Kirigami.Units.smallSpacing

        QQC2.TextField {
            id: inputField
            objectName: "spendingPriceInput"
            Layout.fillWidth: true
            placeholderText: i18n("Sent to the model")
            Accessible.name: i18n("Price of text you send, in dollars per million tokens")
            onTextEdited: box.refused = ""
        }
        QQC2.TextField {
            id: outputField
            objectName: "spendingPriceOutput"
            Layout.fillWidth: true
            placeholderText: i18n("Written by the model")
            Accessible.name: i18n("Price of text the model writes, in dollars per million tokens")
            onTextEdited: box.refused = ""
        }
        QQC2.TextField {
            id: cacheReadField
            objectName: "spendingPriceCacheRead"
            Layout.fillWidth: true
            placeholderText: i18n("Cached text (optional)")
            Accessible.name: i18n("Price of cached text, in dollars per million tokens, optional")
            onTextEdited: box.refused = ""
        }
        QQC2.TextField {
            id: cacheWriteField
            objectName: "spendingPriceCacheWrite"
            Layout.fillWidth: true
            placeholderText: i18n("Saving to cache (optional)")
            Accessible.name: i18n("Price of saving text to the cache, in dollars per million tokens, optional")
            onTextEdited: box.refused = ""
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing

        QQC2.Button {
            objectName: "spendingPriceSave"
            icon.name: "list-add"
            text: i18n("Save price")
            onClicked: box.savePrice()
        }
        QQC2.Label {
            objectName: "spendingPriceError"
            Layout.fillWidth: true
            visible: box.refused !== ""
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            color: Kirigami.Theme.negativeTextColor
            text: box.refused
        }
    }
}
