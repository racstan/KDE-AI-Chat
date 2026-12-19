// One icon-only tool button for the whole chat (audit U4, U5, U58, U66): its `text` is
// both the screen-reader name and the tooltip, the tooltip waits the usual Kirigami
// delay, and `shortcut` (as shown to people, such as "Ctrl+N") is added to the tooltip.
// A toggle keeps one fixed name and reports its state with `checked`.
import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// i18n() comes from Plasma (KLocalizedContext), which qmllint cannot see.
// qmllint disable unqualified

PC3.ToolButton {
    // Shown in the tooltip after the text: "New chat (Ctrl+N)".
    property string shortcut: ""
    // A longer tooltip than the name, when the name alone says too little.
    property string toolTip: ""

    readonly property string toolTipText: {
        var tip = toolTip !== "" ? toolTip : text;
        return shortcut !== "" && tip !== "" ? i18n("%1 (%2)", tip, shortcut) : tip;
    }

    display: QQC2.AbstractButton.IconOnly
    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.description: toolTip !== "" && toolTip !== text ? toolTip : ""
    QQC2.ToolTip.visible: hovered && toolTipText !== ""
    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
    QQC2.ToolTip.text: toolTipText
}
