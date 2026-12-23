// Run by tests/test_stream_leak.py: many replies in a row with the real backends and Qt's XMLHttpRequest.
// Qt allows six connections per server, so a stream left open by each reply blocks the seventh.
import QtQuick
import "../../org.kde.plasma.kdeaichat/contents/ui/backends/BridgeBackend.js" as BridgeBackend
import "../../org.kde.plasma.kdeaichat/contents/ui/backends/DirectBackend.js" as DirectBackend
import "../../org.kde.plasma.kdeaichat/contents/ui/backends/HttpDeadline.js" as HttpDeadline
import "../../org.kde.plasma.kdeaichat/contents/ui/backends/OpenCodeBackend.js" as OpenCodeBackend
import "../../org.kde.plasma.kdeaichat/contents/ui/backends/OpenCodeEvents.js" as OpenCodeEvents
import "../../org.kde.plasma.kdeaichat/contents/ui/backends/PiEvents.js" as PiEvents

Item {
    id: root
    readonly property var args: Qt.application.arguments.slice(-5)   // kind, bridge address, token, OpenCode address, rounds
    property int round: 0
    Component.onCompleted: next()
    Timer { id: guard; interval: 8000; onTriggered: { console.log("STUCK in round " + root.round); Qt.quit(); } }

    function next() {
        if (++round > Number(args[4])) { console.log("ALL ROUNDS ANSWERED"); Qt.quit(); return; }
        guard.restart();
        var bridge = {"baseUrl": args[1], "token": args[2]};
        var common = {"xhrFactory": HttpDeadline.create, "parserFactory": DirectBackend.createSseParser, "onEvent": function(event) {
            if (event.type === "error") console.log("ERROR " + event.message);
            if (event.type === "done") Qt.callLater(root.next);
        }};
        if (args[0] === "pi")
            BridgeBackend.send(Object.assign(common, bridge, {"chatId": "c1", "body": {"message": "hi"}, "agentName": "Pi",
                "createMapper": PiEvents.createEventMapper}));
        else
            OpenCodeBackend.send(Object.assign(common, {"baseUrl": args[3], "directory": "", "sessionId": "", "body": {"parts": [{"type": "text", "text": "hi"}]},
                "mapperFactory": OpenCodeEvents.createEventMapper, "relay": args[0] === "direct" ? null : function(done) { done(bridge); }}));
    }
}
