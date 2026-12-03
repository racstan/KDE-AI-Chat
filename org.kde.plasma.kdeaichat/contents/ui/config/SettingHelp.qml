// The short, everyday-words explanation under a setting: what it does and
// when to change it, for someone with no technical background. `details`
// is a longer explanation shown when the pointer rests on the line.
//
// Every setting on a settings page has one (tests/test_setting_help.py
// checks this): put it right after the control, inside the same FormLayout.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

QQC2.Label {
    id: help

    // A longer explanation, shown on hover ("" = none).
    property string details: ""
    // false: the details are shown some other way (a "More…" fold), not as a tooltip as well.
    property bool detailsTooltip: true
    // For tests and tools that look for the explanations on a page.
    readonly property bool isSettingHelp: true

    Layout.fillWidth: true
    // Never wider than the form it is in: Kirigami's FormLayout takes a linked (twin) form's
    // widest text as a minimum width even in narrow mode, which cut pages off at ~420 px
    // (stress findings 23/38).
    property Item _form: null
    Layout.maximumWidth: Math.min(Kirigami.Units.gridUnit * 28, _form && _form.width > 0 ? _form.width : Kirigami.Units.gridUnit * 28)
    Component.onCompleted: {
        for (var p = parent; p; p = p.parent) {
            if ("wideMode" in p && "twinFormLayouts" in p) {
                _form = p;
                break;
            }
        }
    }
    wrapMode: Text.Wrap
    textFormat: Text.PlainText
    font: Kirigami.Theme.smallFont
    color: Kirigami.Theme.textColor
    Accessible.role: Accessible.StaticText
    Accessible.description: details

    HoverHandler {
        id: hover
        enabled: help.details !== "" && help.detailsTooltip
    }

    QQC2.ToolTip.visible: hover.hovered && help.details !== "" && help.detailsTooltip
    QQC2.ToolTip.text: help.details
    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
}
