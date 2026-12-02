// ACP agent sessions (chat/AcpSessionList.qml over a fake chat/AcpMode.qml, and AcpMode.openSession): the list
// shows the agent's sessions, pages with "Show more", says when the agent can't list them, shows errors, opens a
// session (the overlay closes), deletes after a second click, and hides Delete when the agent can't delete.
// openSession makes an ACP chat that continues the session, or switches to the chat that already does.
// Nothing is started: the fake answers at once.
import QtQuick
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 520
    height: 480

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }

    // The agent's answers: path -> result (or {"fail": "text"}).
    property var answers: ({})
    property var calls: []
    property var opened: []

    QtObject {
        id: fakeAcp
        property string agentName: "Goose"
        function sessionsCall(path, body, done) {
            root.calls.push({"path": path, "body": body});
            var a = root.answers[path] || {};
            if (a.fail) done(false, a.fail); else done(true, a);
        }
        function openSession(row, canReplay, done) {
            root.opened.push({"row": row, "canReplay": canReplay});
            done(true, "");
        }
    }

    Chat.AcpSessionList {
        id: list
        anchors.fill: parent
        acp: fakeAcp
    }

    // A stand-in widget root for the real AcpMode.openSession.
    QtObject {
        id: fakeRoot
        property var sessions: []
        property string switched: ""
        property int persisted: 0
        property var plasmoid: QtObject { property var configuration: ({"acpEnabled": true, "acpCommand": "goose acp", "acpName": "Goose"}) }
        function switchSession(id) { switched = id; }
        function persistSessions() { persisted++; }
    }
    Chat.AcpMode { id: acpMode; chat: fakeRoot }

    HarnessTestCase {
        name: "AcpSessions"
        when: windowShown

        function init() {
            root.calls = [];
            root.opened = [];
            root.answers = {"/sessions": {"supported": true, "canDelete": true, "canOpen": true, "nextCursor": "",
                                          "sessions": [{"sessionId": "a1", "title": "Fix the build", "cwd": "/home/u/p", "updatedAt": "2026-12-01T10:00:00Z"},
                                                       {"sessionId": "b2", "title": "", "cwd": "", "updatedAt": ""}]}};
            list.visible = false;
        }

        function rows() { return findChildren(list, "acpSessionRow").filter(function(r) { return r.visible; }); }

        function test_lists_sessions() {
            list.openList();
            verify(list.visible);
            compare(root.calls[0].path, "/sessions");
            compare(root.calls[0].body.cursor, "");
            tryCompare(list, "busy", false);
            compare(list.rows.length, 2);
            tryVerify(function() { return rows().length === 2; });
            verify(!findChild(list, "acpSessionsEmpty").visible);
            verify(!findChild(list, "acpSessionsMore").visible);
            screenshot(list, "acp-sessions");
        }

        function test_more_pages() {
            root.answers["/sessions"].nextCursor = "c2";
            list.openList();
            var more = findChild(list, "acpSessionsMore");
            verify(more.visible);
            root.answers["/sessions"] = {"supported": true, "nextCursor": "", "sessions": [{"sessionId": "c3", "title": "Third"}]};
            more.clicked();
            compare(root.calls[1].body.cursor, "c2");
            compare(list.rows.length, 3);
            verify(!more.visible);
        }

        function test_not_supported_and_error() {
            root.answers["/sessions"] = {"supported": false, "sessions": []};
            list.openList();
            var empty = findChild(list, "acpSessionsEmpty");
            verify(empty.visible);
            compare(empty.text, "This agent can't list its sessions.");
            root.answers["/sessions"] = {"fail": "The program “goose” isn't installed"};
            list.openList();
            var error = findChild(list, "acpSessionsError");
            verify(error.visible);
            verify(error.text.indexOf("goose") >= 0);
            verify(!empty.visible);
        }

        function test_open_closes() {
            list.openList();
            tryVerify(function() { return rows().length === 2; });
            findChildren(list, "acpSessionOpen")[0].clicked();
            compare(root.opened.length, 1);
            compare(root.opened[0].row.sessionId, "a1");
            compare(root.opened[0].canReplay, true);
            verify(!list.visible);
        }

        function test_delete_asks_first() {
            list.openList();
            tryVerify(function() { return rows().length === 2; });
            findChildren(list, "acpSessionDelete")[1].clicked();
            compare(list.deleteAsked, "b2");
            compare(root.calls.length, 1, "nothing is deleted on the first click");
            root.answers["/sessions/delete"] = {"ok": true};
            var confirm = findChildren(list, "acpSessionDeleteConfirm").filter(function(b) { return b.visible; });
            compare(confirm.length, 1);
            confirm[0].clicked();
            compare(root.calls[1].path, "/sessions/delete");
            compare(root.calls[1].body.sessionId, "b2");
            compare(list.rows.length, 1);
            compare(list.rows[0].sessionId, "a1");
        }

        function test_no_delete_when_agent_cant() {
            root.answers["/sessions"].canDelete = false;
            list.openList();
            tryVerify(function() { return rows().length === 2; });
            verify(findChildren(list, "acpSessionDelete").every(function(b) { return !b.visible; }));
        }

        function test_open_session_makes_acp_chat() {
            fakeRoot.sessions = [];
            var result = null;
            acpMode.openSession({"sessionId": "a1", "cwd": "/home/u/p", "title": "Fix the build"}, false, function(ok, msg) { result = ok; });
            verify(result);
            compare(fakeRoot.sessions.length, 1);
            var s = fakeRoot.sessions[0];
            compare(s.source, "acp");
            compare(s.acpSessionId, "a1");
            compare(s.openCodeWorkspaceCwd, "/home/u/p");
            compare(s.text, "Fix the build");
            compare(s.messages.length, 0);
            compare(fakeRoot.switched, s.value);
            compare(fakeRoot.persisted, 1);
            // Opening it again switches to that chat instead of making another.
            fakeRoot.switched = "";
            acpMode.openSession({"sessionId": "a1", "title": "Fix the build"}, false, function() {});
            compare(fakeRoot.sessions.length, 1);
            compare(fakeRoot.switched, s.value);
        }
    }
}
