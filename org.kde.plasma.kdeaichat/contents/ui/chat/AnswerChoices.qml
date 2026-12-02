// "Clickable answers" under an assistant reply: the replies the model suggested as a row of buttons
// (message.choices) and the cards it showed (message.cards: {title, url, host, snippet}); see
// backends/ClickableAnswers.js. Everything is plain text. A button sends its text as your next message, but
// only while no request runs and this is still the last message; a card opens its address in the browser
// on a click, for http and https addresses only (nothing is loaded from the web by itself).
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "../backends/ClickableAnswers.js" as ClickableAnswers
// i18n() comes from Plasma (KLocalizedContext), which qmllint cannot see.
// qmllint disable unqualified

ColumnLayout {
    id: answers

    property var chat: null
    property var message: ({})
    property int messageIndex: -1

    readonly property bool canSend: !!chat && !chat.loading && messageIndex === chat.messages.length - 1
    // How an address is opened (a test replaces it).
    property var openUrl: function(url) { Qt.openUrlExternally(url); }

    spacing: Kirigami.Units.smallSpacing

    Flow {
        objectName: "choiceButtons"
        visible: (answers.message.choices || []).length > 0
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing

        Repeater {
            model: answers.message.choices || []

            delegate: PC3.Button {
                required property string modelData

                objectName: "choiceButton"
                text: modelData
                enabled: answers.canSend
                onClicked: answers.chat.sendQuickReply(modelData)
            }
        }
    }

    Repeater {
        model: answers.message.cards || []

        delegate: Rectangle {
            id: card

            required property var modelData
            readonly property bool linked: ClickableAnswers.openable(modelData.url)

            objectName: "answerCard"
            Layout.fillWidth: true
            implicitHeight: cardColumn.implicitHeight + Kirigami.Units.smallSpacing * 2
            radius: Kirigami.Units.cornerRadius
            color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, cardArea.containsMouse && linked ? 0.1 : 0.05)
            border.width: 1
            border.color: Qt.alpha(Kirigami.Theme.textColor, 0.15)
            activeFocusOnTab: linked
            Accessible.role: linked ? Accessible.Link : Accessible.StaticText
            Accessible.name: modelData.title + (modelData.host ? ", " + modelData.host : "")
            Accessible.onPressAction: card.open()
            Keys.onReturnPressed: card.open()
            Keys.onSpacePressed: card.open()

            function open() {
                if (linked)
                    answers.openUrl(modelData.url);
            }

            ColumnLayout {
                id: cardColumn
                anchors.fill: parent
                anchors.margins: Kirigami.Units.smallSpacing
                spacing: 0

                PC3.Label {
                    objectName: "cardTitle"
                    textFormat: Text.PlainText
                    text: card.modelData.title
                    font.bold: true
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                    color: card.linked ? Kirigami.Theme.linkColor : Kirigami.Theme.textColor
                }

                PC3.Label {
                    objectName: "cardHost"
                    visible: text !== ""
                    textFormat: Text.PlainText
                    text: card.modelData.host || ""
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                PC3.Label {
                    objectName: "cardSnippet"
                    visible: text !== ""
                    textFormat: Text.PlainText
                    text: card.modelData.snippet || ""
                    wrapMode: Text.Wrap
                    maximumLineCount: 4
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            MouseArea {
                id: cardArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: card.linked ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: card.open()
            }

            QQC2.ToolTip.visible: cardArea.containsMouse && linked
            QQC2.ToolTip.text: modelData.url
            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
        }
    }
}
