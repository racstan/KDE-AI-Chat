// The frame around a chart or a diagram in a reply: a title, "Show code" (the source of the picture, as a normal
// code block) and "Open larger" (the same picture over the chat, as big as the popup allows). `visual` is the
// picture's component: an Item without a size of its own (it takes the size it is given) with `property bool large`
// and an implicitHeight for the inline size. When the picture can't be made (`codeOnly`), the code block shows
// instead, with the reason in `note`.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

Rectangle {
    id: frame
    objectName: "visualFrame"

    property var chat: null
    property string language: ""
    property string code: ""
    property string title: ""
    property Component visual: null
    // The picture is not available: only the code (and `note`) shows.
    property bool codeOnly: false
    property string note: ""
    // A picture file that can be opened in another program (empty: no such button).
    property url externalUrl: ""
    property bool showCode: false
    property alias viewer: largePopup

    signal selectionMade(string text)

    implicitHeight: column.implicitHeight
    radius: Kirigami.Units.cornerRadius
    color: frame.codeOnly ? "transparent" : Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.04)
    border.width: frame.codeOnly ? 0 : 1
    border.color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.12)

    ColumnLayout {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0

        PC3.Label {
            objectName: "visualNote"
            Layout.fillWidth: true
            Layout.bottomMargin: Kirigami.Units.smallSpacing
            visible: frame.note !== ""
            text: frame.note
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font: Kirigami.Theme.smallFont
            opacity: 0.7
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.smallSpacing
            visible: !frame.codeOnly

            PC3.Label {
                Layout.fillWidth: true
                text: frame.title
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font: Kirigami.Theme.smallFont
                opacity: 0.7
            }
            PC3.ToolButton {
                objectName: "visualShowCode"
                checkable: true
                checked: frame.showCode
                onToggled: frame.showCode = checked
                icon.name: "format-text-code"
                text: checked ? i18n("Hide code") : i18n("Show code")
                Accessible.name: text
            }
            PC3.ToolButton {
                objectName: "visualOpenLarger"
                visible: !frame.showCode
                icon.name: "view-fullscreen"
                text: i18n("Open larger")
                Accessible.name: text
                onClicked: largePopup.open()
            }
        }

        Loader {
            id: inline
            objectName: "visualInline"
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            Layout.bottomMargin: Kirigami.Units.smallSpacing
            active: !frame.codeOnly && !frame.showCode
            visible: active
            sourceComponent: frame.visual
        }

        CodeBlock {
            objectName: "visualCode"
            Layout.fillWidth: true
            visible: frame.codeOnly || frame.showCode
            chat: frame.chat
            language: frame.language
            code: frame.code
            onSelectionMade: (text) => frame.selectionMade(text)
        }
    }

    QQC2.Popup {
        id: largePopup
        objectName: "visualLarge"
        parent: QQC2.Overlay.overlay
        anchors.centerIn: parent
        width: parent ? Math.round(parent.width * 0.94) : 400
        height: parent ? Math.round(parent.height * 0.92) : 400
        modal: true
        focus: true
        dim: true
        padding: Kirigami.Units.smallSpacing
        closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutside

        contentItem: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing

            Loader {
                id: bigLoader
                Layout.fillWidth: true
                Layout.fillHeight: true
                active: largePopup.visible && !frame.codeOnly
                sourceComponent: frame.visual
                // The visual components all have `large` (ChartCanvas.qml, MermaidBlock.qml); Loader types its item as QObject.
                onLoaded: bigLoader.item["large"] = true // qmllint disable missing-property
            }
            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                PC3.Button {
                    objectName: "visualOpenOther"
                    visible: frame.externalUrl.toString() !== ""
                    icon.name: "document-open"
                    text: i18n("Open in another program")
                    onClicked: Qt.openUrlExternally(frame.externalUrl)
                }
                PC3.Button {
                    objectName: "visualClose"
                    icon.name: "dialog-close"
                    text: i18n("Close")
                    onClicked: largePopup.close()
                }
            }
        }
    }
}
