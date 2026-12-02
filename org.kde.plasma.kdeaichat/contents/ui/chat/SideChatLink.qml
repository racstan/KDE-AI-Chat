// "N side chats" under a message that has side chats (chat/SideChats.qml): opens them.
import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
// i18n() comes from Plasma (KLocalizedContext), which qmllint cannot see.
// qmllint disable unqualified

PC3.ToolButton {
    objectName: "sideChatLink"
    property var chat: null
    property var message: ({})
    readonly property int count: chat && chat.sideChats ? chat.sideChats.countFor(message.id) : 0

    flat: true
    icon.name: "dialog-messages"
    icon.width: Kirigami.Units.iconSizes.small
    icon.height: Kirigami.Units.iconSizes.small
    font: Kirigami.Theme.smallFont
    text: i18np("%1 side chat", "%1 side chats", count)
    onClicked: chat.sideChats.openFor(message, true)
}
