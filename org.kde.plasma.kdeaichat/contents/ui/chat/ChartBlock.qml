// A `chart` code block in a reply, drawn natively (no web view): the title, the chart and a legend, in a frame with
// Show code and Open larger (chat/VisualFrame.qml). `spec` is a checked spec (ChartSpec.parse().spec); a reply
// whose spec is not valid never gets here, it stays a normal code block (chat/MessageBody.qml).
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "ChartSpec.js" as ChartSpec

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

VisualFrame {
    id: block
    objectName: "chartBlock"

    property var spec: null
    readonly property var legend: spec ? legendItems() : []

    language: "chart"
    title: spec && spec.title ? spec.title : i18n("Chart")

    function legendItems() {
        var items = [];
        if (spec.type === "pie") {
            for (var i = 0; i < spec.labels.length; i++)
                items.push({"text": spec.labels[i] + " (" + Math.round(ChartSpec.slices(spec)[i].fraction * 100) + "%)", "color": ChartSpec.color(i)});
        } else if (spec.series.length > 1 || spec.series[0].name) {
            for (var j = 0; j < spec.series.length; j++)
                items.push({"text": spec.series[j].name || i18n("Series %1", j + 1), "color": ChartSpec.color(j)});
        }
        return items;
    }

    visual: Component {
        ColumnLayout {
            id: content
            property bool large: false
            spacing: Kirigami.Units.smallSpacing

            ChartCanvas {
                objectName: "chartDraw"
                Layout.fillWidth: true
                Layout.fillHeight: content.large
                Layout.preferredHeight: content.large ? -1 : Math.min(Math.round(width * 0.55), Kirigami.Units.gridUnit * 16)
                Layout.minimumHeight: Kirigami.Units.gridUnit * 8
                spec: block.spec
            }

            Flow {
                objectName: "chartLegend"
                Layout.fillWidth: true
                visible: block.legend.length > 0
                spacing: Kirigami.Units.largeSpacing

                Repeater {
                    model: block.legend

                    delegate: Row {
                        required property var modelData
                        spacing: Kirigami.Units.smallSpacing

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Kirigami.Units.gridUnit * 0.7
                            height: width
                            radius: 2
                            color: parent.modelData.color
                        }
                        PC3.Label {
                            text: parent.modelData.text
                            textFormat: Text.PlainText
                            font: Kirigami.Theme.smallFont
                        }
                    }
                }
            }
        }
    }
}
