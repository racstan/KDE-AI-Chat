// Settings -> Spending: one bar per day that has replies this month. A bar is as long as the day's tokens
// compared with the busiest day (plain rectangles, no chart library); the day's cost is written beside it,
// or "cost not reported" when no reply that day has a cost or an estimate.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "../chat/ChatStats.js" as Stats
import "../chat/Spending.js" as Spending

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

ColumnLayout {
    id: bars

    // The helper's per-day totals: {"YYYY-MM-DD": {count, input, output, cacheRead, cost, costCount}}.
    property var days: ({})
    readonly property var rows: Spending.dayRows(bars.days)

    spacing: Kirigami.Units.smallSpacing

    Repeater {
        model: bars.rows

        delegate: RowLayout {
            id: line
            required property var modelData

            readonly property string summary: {
                const d = line.modelData;
                const known = d.costCount + d.estimatedCount > 0;
                let cost = known ? Stats.formatCost(Spending.spent(d)) : i18n("cost not reported");
                if (d.estimatedCount > 0)
                    cost = d.costCount > 0 ? i18n("%1 (partly estimated)", cost) : i18n("%1 (estimated)", cost);
                return i18n("%1 tokens · %2", Stats.formatCount(line.modelData.tokens), cost);
            }

            objectName: "spendingDay-" + line.modelData.key
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            QQC2.Label {
                Layout.preferredWidth: Kirigami.Units.gridUnit * 2
                horizontalAlignment: Text.AlignRight
                text: line.modelData.label
                textFormat: Text.PlainText
            }
            Rectangle {
                id: track
                Layout.fillWidth: true
                Layout.preferredHeight: Kirigami.Units.gridUnit * 0.8
                radius: height / 2
                color: Kirigami.Theme.alternateBackgroundColor

                Rectangle {
                    objectName: "spendingDayBar"
                    width: track.width * line.modelData.fraction
                    height: track.height
                    radius: track.radius
                    color: Kirigami.Theme.highlightColor
                }
            }
            QQC2.Label {
                objectName: "spendingDayText"
                Layout.preferredWidth: Kirigami.Units.gridUnit * 13
                text: line.summary
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font: Kirigami.Theme.smallFont
            }
        }
    }
}
