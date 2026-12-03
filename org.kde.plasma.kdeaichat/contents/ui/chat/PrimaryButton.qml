// The main choice in a card: a button filled with the theme's accent colour.
// Plasma's own button has no "highlighted" look, so the card's other buttons
// (plain PC3.Button) stay quiet beside it.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

QQC2.Button {
    id: control

    // false: drawn as a plain button (same size), for a card whose main choice depends on the case.
    property bool primary: true
    readonly property color accent: primary ? Kirigami.Theme.highlightColor : Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.08)
    // Disabled: a quiet neutral fill with the theme's disabled text, readable in light and dark themes.
    readonly property color fill: enabled ? accent : Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.12)
    readonly property color offText: Kirigami.Theme.disabledTextColor
    // The text colour in use (set in the content below, where the selection colours apply).
    readonly property alias foreground: label.color

    leftPadding: Kirigami.Units.largeSpacing
    rightPadding: Kirigami.Units.largeSpacing
    topPadding: Kirigami.Units.smallSpacing + 1
    bottomPadding: Kirigami.Units.smallSpacing + 1
    hoverEnabled: true
    highlighted: primary
    Accessible.name: text

    background: Rectangle {
        radius: Kirigami.Units.cornerRadius
        color: !control.enabled ? control.fill : control.down ? Qt.darker(control.accent, 1.2) : control.hovered ? Qt.lighter(control.accent, 1.12) : control.accent
        border.width: control.visualFocus ? 2 : (control.primary ? 0 : 1)
        border.color: control.visualFocus || control.primary ? Kirigami.Theme.textColor
            : Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.25)
    }

    contentItem: RowLayout {
        id: row
        spacing: Kirigami.Units.smallSpacing
        // Text on the accent: a button's own colours give dark text there, so it uses the selection colours.
        Kirigami.Theme.colorSet: control.primary ? Kirigami.Theme.Selection : Kirigami.Theme.Button
        Kirigami.Theme.inherit: false

        Kirigami.Icon {
            visible: control.icon.name !== ""
            source: control.icon.name
            color: label.color
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: Kirigami.Units.iconSizes.small
        }

        Text {
            id: label
            text: control.text
            color: control.enabled ? Kirigami.Theme.textColor : control.offText
            font: control.font
            elide: Text.ElideRight
        }
    }
}
