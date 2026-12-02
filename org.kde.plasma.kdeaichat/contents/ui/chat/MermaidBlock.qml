// A `mermaid` code block in a reply, drawn as a picture. The helper (kdeaichat/visuals.py) draws it in a short-lived
// process of its own and answers with a cached PNG; nothing is drawn inside the widget and nothing is loaded from the
// web. While that runs the code shows with "Drawing the diagram…"; when it can't be done (no Qt WebEngine, a mistake
// in the diagram, too slow) the code stays, with the reason. Frame, Show code and Open larger: chat/VisualFrame.qml.
pragma ComponentBehavior: Bound

import QtQuick
import org.kde.kirigami as Kirigami
import "../store" as Store

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

VisualFrame {
    id: block
    objectName: "mermaidBlock"

    // "drawing", "ready" or "failed".
    property string status: "drawing"
    property string picture: ""
    property real pictureWidth: 1
    property real pictureHeight: 1
    // The picture was made at this many pixels per layout pixel (kdeaichat/visuals.py SCALE).
    readonly property real pixelRatio: 2
    // function(command, payload, onDone): runs a helper command. Tests replace it.
    property var runHelper: function(command, payload, onDone) {
        helperRunner.helperPath = block.chat && typeof block.chat.getHelperPath === "function" ? block.chat.getHelperPath() : "";
        helperRunner.run(command, payload, onDone);
    }
    property var runnerObject: Store.HelperRunner { id: helperRunner }
    readonly property bool dark: Kirigami.Theme.backgroundColor.hslLightness < 0.5

    language: "mermaid"
    title: i18n("Diagram")
    codeOnly: status !== "ready"
    externalUrl: picture
    note: status === "drawing" ? i18n("Drawing the diagram…") : (status === "failed" ? failure : "")
    property string failure: ""

    function draw() {
        block.status = "drawing";
        block.runHelper("visuals_render", {"kind": "mermaid", "text": block.code, "theme": block.dark ? "dark" : "light"}, function(stdout, exitCode) {
            var result = null;
            try {
                result = JSON.parse(String(stdout).trim().split("\n").pop());
            } catch (e) {
                result = null;
            }
            if (exitCode === 0 && result && result.ok && typeof result.path === "string" && result.path.charAt(0) === "/") {
                block.picture = "file://" + encodeURI(result.path).replace(/#/g, "%23");
                block.pictureWidth = Math.max(1, result.width);
                block.pictureHeight = Math.max(1, result.height);
                block.status = "ready";
            } else {
                block.failure = i18n("This diagram could not be drawn, so the code is shown. %1", result && result.error ? result.error : "");
                block.status = "failed";
            }
        });
    }

    Component.onCompleted: draw()

    visual: Component {
        Item {
            id: content
            property bool large: false
            readonly property real fitWidth: Math.min(width, block.pictureWidth / block.pixelRatio)
            implicitHeight: content.large ? 0 : Math.max(Kirigami.Units.gridUnit, Math.round(fitWidth * block.pictureHeight / block.pictureWidth))

            Image {
                objectName: "mermaidImage"
                width: content.large ? content.width : content.fitWidth
                height: content.large ? content.height : content.implicitHeight
                source: block.picture
                fillMode: Image.PreserveAspectFit
                horizontalAlignment: Image.AlignLeft
                verticalAlignment: Image.AlignTop
                asynchronous: true
                cache: false
                sourceSize.width: 4096
                sourceSize.height: 4096
            }
        }
    }
}
