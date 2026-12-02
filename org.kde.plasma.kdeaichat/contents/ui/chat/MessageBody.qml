// A message's text. While the reply streams it's plain text that grows
// (StreamingText.qml); once done it's split into Markdown text and code blocks, built
// once per change of the message (not per streamed token).
pragma ComponentBehavior: Bound

import QtQuick
import org.kde.kirigami as Kirigami
import "MessageBlocks.js" as MessageBlocks
import "ImageExtract.js" as ImageExtract
import "ChartSpec.js" as ChartSpec

Column {
    id: body

    property var chat: null
    property int messageIndex: -1
    property string text: ""
    property bool streaming: false
    property bool isError: false
    // The width the text wraps at, set before the layout gives this its
    // width, so the height is right as soon as it's created.
    property real textWidth: width
    // For code blocks' copy buttons (see MessageActions.qml).
    property var builder: null
    property real buttonHeight: 0
    property bool alignRight: false

    signal selectionMade(string text)

    spacing: Kirigami.Units.smallSpacing

    // Settings › Features › Charts and diagrams: off means chart and mermaid blocks stay normal code blocks.
    readonly property bool visualsOn: !!body.chat && !!body.chat.plasmoid && body.chat.plasmoid.configuration.visualsEnabled !== false

    // The blocks of a finished reply. A `chart` block with a valid spec gets {visual: "chart", spec}, a `mermaid`
    // block {visual: "mermaid"} (drawn by MermaidBlock.qml); an invalid chart stays code.
    function annotate(list) {
        if (!body.visualsOn)
            return list;
        return list.map(function(block) {
            if (block.type !== "code")
                return block;
            if (block.language === "mermaid")
                return Object.assign({"visual": "mermaid"}, block);
            if (block.language === "chart") {
                const parsed = ChartSpec.parse(block.text);
                if (parsed.ok)
                    return Object.assign({"visual": "chart", "spec": parsed.spec}, block);
            }
            return block;
        });
    }

    readonly property var blocks: streaming ? [] : (isError ? [{"type": "text", "text": body.text}] : annotate(MessageBlocks.split(body.text)))

    StreamingText {
        visible: body.streaming
        width: body.textWidth
        chat: body.chat
        messageIndex: body.messageIndex
        text: body.streaming ? body.text : ""
    }

    Repeater {
        model: body.blocks

        delegate: Loader {
            id: blockLoader
            required property var modelData
            width: body.textWidth
            sourceComponent: blockLoader.modelData.visual === "chart" ? chartComponent : (blockLoader.modelData.visual === "mermaid" ? mermaidComponent : (blockLoader.modelData.type === "code" ? codeComponent : textComponent))

            Component {
                id: textComponent
                MessageText {
                    chat: body.chat
                    messageIndex: body.messageIndex
                    alignRight: body.alignRight
                    // Markdown images and HTML are never rendered (Qt would fetch them by itself):
                    // a placeholder shows, and MessageImages.qml offers to load the picture.
                    text: ImageExtract.safeMarkdown(blockLoader.modelData.text)
                    onSelectionMade: (text) => body.selectionMade(text)
                }
            }

            Component {
                id: chartComponent
                ChartBlock {
                    chat: body.chat
                    spec: blockLoader.modelData.spec
                    code: blockLoader.modelData.text
                    onSelectionMade: (text) => body.selectionMade(text)
                }
            }

            Component {
                id: mermaidComponent
                MermaidBlock {
                    chat: body.chat
                    code: blockLoader.modelData.text
                    onSelectionMade: (text) => body.selectionMade(text)
                }
            }

            Component {
                id: codeComponent
                CodeBlock {
                    chat: body.chat
                    buttonHeight: body.buttonHeight
                    builder: body.builder
                    language: blockLoader.modelData.language
                    code: blockLoader.modelData.text
                    onSelectionMade: (text) => body.selectionMade(text)
                }
            }
        }
    }
}
