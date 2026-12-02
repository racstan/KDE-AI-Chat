// Draws one Mermaid diagram into a PNG, offscreen, in its own short-lived process (never in plasmashell):
//   qml6 -platform offscreen render.qml -- <page.html> <out.png> <scale>
// kdeaichat/visuals.py starts it, with a time limit, and fills in the page. The page shows the diagram and
// publishes its size in window.__result; this waits for that, sizes the window to it, saves a picture of the
// page and quits (exit 0), or quits with exit 3 and a line "visuals: <why>" on the log.
// Only file: addresses may load (the page's own policy blocks the rest; navigation to anything else is refused).
// A separate program, only started where QtWebEngine is installed (CI has none to check against).
// qmllint disable
import QtQuick
import QtQuick.Window
import QtWebEngine

Window {
    id: win

    readonly property var args: Qt.application.arguments.slice(Qt.application.arguments.indexOf("--") + 1)
    property real pixelScale: Number(args[2]) || 2
    property int polls: 0

    visible: true
    width: 800
    height: 600
    color: "transparent"

    function finish(code, why) {
        if (why)
            console.warn("visuals: " + why);
        Qt.exit(code);
    }

    WebEngineView {
        id: view
        anchors.fill: parent
        backgroundColor: "transparent"
        settings.javascriptCanOpenWindows: false
        settings.localContentCanAccessRemoteUrls: false
        settings.localContentCanAccessFileUrls: true
        settings.errorPageEnabled: false
        settings.autoLoadImages: true
        settings.pluginsEnabled: false
        url: win.args.length >= 2 ? "file://" + win.args[0] : ""

        onNavigationRequested: function(request) {
            if (String(request.url).indexOf("file:") !== 0)
                request.action = WebEngineNavigationRequest.IgnoreRequest;
        }
        onNewWindowRequested: function(request) {}
        onLoadingChanged: function(info) {
            if (info.status === WebEngineView.LoadFailedStatus)
                win.finish(3, "the page did not load");
            else if (info.status === WebEngineView.LoadSucceededStatus)
                poll.start();
        }
    }

    // The page renders asynchronously: ask every 100 ms until it has a result (the process is killed when it takes too long).
    Timer {
        id: poll
        interval: 100
        repeat: true
        onTriggered: view.runJavaScript("JSON.stringify(window.__result)", function(json) {
            var result = json ? JSON.parse(json) : null;
            if (!result)
                return;
            poll.stop();
            if (!result.ok)
                win.finish(3, result.error || "the diagram could not be drawn");
            else
                win.show(result.width, result.height);
        })
    }

    function show(w, h) {
        // Largest picture: 4096 px on a side at the chosen scale.
        var factor = Math.min(win.pixelScale, 4096 / Math.max(w, h, 1));
        win.width = Math.max(1, Math.min(w, 4096));
        win.height = Math.max(1, Math.min(h, 4096));
        view.zoomFactor = 1;
        settle.targetSize = Qt.size(Math.round(w * factor), Math.round(h * factor));
        settle.start();
    }

    // The new size needs a moment to be laid out and painted before the picture is taken.
    Timer {
        id: settle
        property size targetSize: Qt.size(1, 1)
        interval: 400
        onTriggered: view.grabToImage(function(result) {
            if (!result || !result.saveToFile(win.args[1]))
                win.finish(3, "the picture could not be saved");
            else
                win.finish(0, "");
        }, settle.targetSize)
    }
}
