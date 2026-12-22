// DirectChatFixture.qml plus a fake tool bridge and the permission card (tst_direct_tool_approval, tst_direct_agent_tools).
import QtQuick
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

DirectChatFixture {
    id: root

    property alias detail: detail
    property alias buttons: buttons
    readonly property var permissionMessage: newest("permission_request")

    Component.onCompleted: {
        direct.toolXhrFactory = root.makeBridgeXhr;
        direct.toolBridge.runHelper = root.fakeHelper;
    }

    // --- The tool bridge: a fake loopback server --------------------------------------------------
    property var bridgeCalls: []        // {path, body, auth}
    property var helperCalls: []        // helper commands asked for
    property var bridgeHandler: null    // function(path, body, n) -> {status, data}; n counts the requests so far
    property string bridgeStart: "ok"   // "ok" | "error"
    readonly property var defaultTools: [{"name": "files__read", "server": "files", "description": "Read a file",
                                           "inputSchema": {"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}}]

    property var agentTools: []

    function bridgeAnswer(path, body, n) {
        if (root.bridgeHandler) {
            var custom = root.bridgeHandler(path, body, n);
            if (custom) return custom;
        }
        if (path === "/tools")
            return {"status": 200, "data": {"tools": root.defaultTools, "errors": [], "agentTools": root.agentTools}};
        return {"status": 200, "data": {"output": "file contents", "isError": false}};
    }
    function makeBridgeXhr() {
        var x = {"readyState": 0, "status": 0, "responseText": "", "url": "", "auth": "", "timeout": 0,
            "open": function(method, url) { x.url = url; },
            "setRequestHeader": function(name, value) { if (name === "Authorization") x.auth = value; },
            "send": function(body) {
                var path = x.url.replace(/^http:\/\/127\.0\.0\.1:\d+/, "");
                var parsed = JSON.parse(body);
                root.bridgeCalls.push({"path": path, "body": parsed, "auth": x.auth, "timeout": x.timeout});
                var answer = root.bridgeAnswer(path, parsed, root.bridgeCalls.length);
                if (answer.timeout) {
                    x.ontimeout();
                    return;
                }
                x.status = answer.status;
                x.responseText = JSON.stringify(answer.data || {});
                x.readyState = 4;
                x.onreadystatechange();
            }};
        return x;
    }
    function fakeHelper(command, payload, onDone) {
        root.helperCalls.push(command);
        var port = 40000 + root.helperCalls.length;
        onDone(root.bridgeStart === "ok" ? JSON.stringify({"status": "started", "port": port, "token": "tok" + port})
                                          : JSON.stringify({"status": "error", "message": "No python for the bridge."}));
    }

    Column {
        x: 10
        y: 10
        width: 400
        Chat.PermissionDetail { id: detail; width: parent.width; message: root.permissionMessage }
        Chat.PermissionButtons {
            id: buttons
            width: parent.width
            message: root.permissionMessage
            onAnswered: (approved, always) => root.chat.respondToPermission(root.permissionMessage.permissionId, approved, always)
        }
    }
}
