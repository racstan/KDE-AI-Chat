// The small status dot in the corner of the panel icon (chat/PanelIcon.qml). `kind` is a state of
// chat/PanelStatus.js; "idle" shows nothing. Colours come from the Plasma theme. "working" breathes
// gently; the pulse is off when Plasma's animations are off (Kirigami.Units.longDuration is 0).
import QtQuick
import org.kde.kirigami as Kirigami
import "Motion.js" as Motion

Rectangle {
    id: badge

    property string kind: "idle"
    // The icon's size, so the dot stays readable on a small panel.
    property real iconSize: 22

    readonly property color tint: kind === "needs" ? Kirigami.Theme.neutralTextColor
                                  : kind === "error" ? Kirigami.Theme.negativeTextColor
                                  : kind === "working" ? Kirigami.Theme.highlightColor
                                  : Kirigami.Theme.positiveTextColor
    readonly property bool animated: !Motion.reduced(Kirigami.Units)

    visible: kind !== "idle"
    width: Math.max(Kirigami.Units.smallSpacing * 2 + 2, Math.round(iconSize * 0.34))
    height: width
    radius: width / 2
    color: tint
    border.width: 1
    border.color: Kirigami.Theme.backgroundColor

    SequentialAnimation on opacity {
        running: badge.visible && badge.kind === "working" && badge.animated
        loops: Animation.Infinite
        onRunningChanged: if (!running) badge.opacity = 1
        NumberAnimation { to: 0.45; duration: Kirigami.Units.veryLongDuration * 2; easing.type: Easing.InOutSine }
        NumberAnimation { to: 1; duration: Kirigami.Units.veryLongDuration * 2; easing.type: Easing.InOutSine }
    }
}
