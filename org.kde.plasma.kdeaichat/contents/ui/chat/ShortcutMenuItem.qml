// A menu item that shows its keyboard shortcut at the right, as KDE menus do
// (t11). `shortcut` is the key text as people read it ("Ctrl+N", "PgUp"); the
// item does not listen for the key itself (chat/ChatShortcuts.qml does).
import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

PC3.MenuItem {
    id: item

    property string shortcut: ""

    rightPadding: (shortcut !== "" ? keyLabel.implicitWidth + Kirigami.Units.largeSpacing * 2 : 0) + Kirigami.Units.smallSpacing

    PC3.Label {
        id: keyLabel
        objectName: "menuShortcut"
        visible: item.shortcut !== ""
        anchors.right: parent.right
        anchors.rightMargin: Kirigami.Units.largeSpacing
        anchors.verticalCenter: parent.verticalCenter
        text: item.shortcut
        opacity: 0.6
        Accessible.ignored: true
    }
    Accessible.name: text
    Accessible.description: shortcut
}
