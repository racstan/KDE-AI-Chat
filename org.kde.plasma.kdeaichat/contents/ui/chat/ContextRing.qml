// How much of the model's context the open chat fills (Settings › Features › Context use): a small ring by
// the message box, from the numbers the last reply stored (chat/ContextUse.js; nothing is estimated).
// Hidden until a reply in the chat reported its tokens. `chat` is the widget root (main.qml).
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Shapes
import org.kde.kirigami as Kirigami
import "ContextUse.js" as ContextUse

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

Item {
    id: ring

    property var chat: null

    readonly property bool featureOn: !!ring.chat && !!ring.chat.plasmoid && ring.chat.plasmoid.configuration.contextRingEnabled !== false
    readonly property var context: ring.featureOn ? ContextUse.latest(ring.chat.messages) : null
    readonly property real share: ContextUse.fraction(ring.context)
    // Without the model's size an empty ring would read as "0% used": the count shows instead.
    readonly property bool sizeKnown: !!ring.context && ring.context.limit > 0
    readonly property string level: ContextUse.level(ring.context)
    readonly property color arcColor: ring.level === "full" ? Kirigami.Theme.negativeTextColor
                                    : ring.level === "high" ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.highlightColor
    readonly property string summary: {
        if (!ring.context)
            return "";
        var c = ring.context;
        var lines = [c.limit > 0 ? i18n("Context: %1 of %2 tokens used (%3%).", ContextUse.short(c.used), ContextUse.short(c.limit), ContextUse.percent(c))
                                 : i18n("Context: %1 tokens used. The model's context size isn't known.", ContextUse.short(c.used))];
        lines.push(c.model ? i18n("As the service counted it for the last reply, from %1.", c.model) : i18n("As the service counted it for the last reply."));
        if (ring.level === "full")
            lines.push(i18n("Nearly full: the service may drop older messages or refuse the next one. A new chat starts empty."));
        return lines.join("\n");
    }

    objectName: "contextRing"
    visible: ring.context !== null
    implicitWidth: ring.sizeKnown ? Kirigami.Units.gridUnit * 1.5 : Math.max(Kirigami.Units.gridUnit * 1.5, countLabel.implicitWidth + Kirigami.Units.smallSpacing)
    implicitHeight: Kirigami.Units.gridUnit * 1.5
    activeFocusOnTab: true
    Accessible.role: Accessible.StaticText
    Accessible.name: ring.summary

    HoverHandler {
        id: hover
    }

    QQC2.ToolTip.visible: hover.hovered || ring.activeFocus
    QQC2.ToolTip.text: ring.summary
    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay

    QQC2.Label {
        id: countLabel
        objectName: "contextCount"
        anchors.centerIn: parent
        visible: !ring.sizeKnown
        // With its unit: a bare "227" next to the buttons said nothing (hands-on audit H5).
        text: ring.context ? i18nc("tokens of the model's context used so far, short", "%1 tok", ContextUse.short(ring.context.used)) : ""
        font: Kirigami.Theme.smallFont
        opacity: 0.7
    }

    Shape {
        id: shape
        visible: ring.sizeKnown

        readonly property real size: Kirigami.Units.iconSizes.smallMedium
        readonly property real stroke: Math.max(2, Math.round(size / 7))

        anchors.centerIn: parent
        width: size
        height: size
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeColor: Qt.alpha(Kirigami.Theme.textColor, 0.2)
            strokeWidth: shape.stroke
            fillColor: "transparent"
            PathAngleArc {
                centerX: shape.size / 2
                centerY: shape.size / 2
                radiusX: (shape.size - shape.stroke) / 2
                radiusY: (shape.size - shape.stroke) / 2
                startAngle: 0
                sweepAngle: 360
            }
        }
        ShapePath {
            strokeColor: ring.arcColor
            strokeWidth: shape.stroke
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: shape.size / 2
                centerY: shape.size / 2
                radiusX: (shape.size - shape.stroke) / 2
                radiusY: (shape.size - shape.stroke) / 2
                startAngle: -90
                sweepAngle: 360 * ring.share
            }
        }
    }

    // The focus frame for keyboard users (the tooltip tells the numbers).
    Rectangle {
        anchors.fill: parent
        visible: ring.activeFocus
        color: "transparent"
        radius: Kirigami.Units.cornerRadius
        border.color: Kirigami.Theme.focusColor
        border.width: 1
    }
}
