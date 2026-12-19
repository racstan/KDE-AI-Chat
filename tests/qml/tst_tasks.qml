// Background tasks (chat/Tasks.qml, TaskList.qml, TaskRow.qml, TaskDetail.qml), offscreen with a fake helper:
// the list is read and sorted, the panel icon is told about tasks that need the user and ones that ended, a task
// starts from the chat's mode (never from an incognito chat), and the list stops, retries and removes tasks.
// The detail view answers an approval card and saves the notes.
import QtQuick
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 560
    height: 700

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(one, many, n) { return (n === 1 ? one : many).replace("%1", n); }

    property var taskData: []
    property var calls: []
    property var pending: null
    property var switched: ""
    property var statusCalls: []

    QtObject {
        id: fakeStatus
        function track(change, chatId, requestId) { root.statusCalls.push([change, chatId, requestId]); }
    }

    QtObject {
        id: fakeChat
        property QtObject plasmoid: QtObject {
            property QtObject configuration: QtObject { property bool backgroundTasksEnabled: true }
        }
        property var incognito: ({"active": false})
        property string mode: "provider"
        function effectiveConfig(id) { return {"mode": mode, "provider": "prov", "model": "mod"}; }
        function switchSession(id) { root.switched = id; }
    }

    function fakeRun(command, payload, onDone) {
        root.calls.push({"command": command, "payload": JSON.parse(JSON.stringify(payload))});
        var reply = {"ok": true};
        if (command === "task_list")
            reply = {"ok": true, "enabled": true, "tasks": root.taskData};
        else if (command === "task_add")
            reply = {"ok": true, "task": {"id": "t-new"}, "folder": payload.mode === "direct" ? "" : "/home/me/proj"};
        else if (command === "task_get")
            reply = {"ok": true, "task": root.taskData[0], "notes": "my notes", "pending": root.pending, "log": [{"t": 1700000000, "kind": "started"}]};
        Qt.callLater(function() { onDone(JSON.stringify(reply), 0, ""); });
    }

    Chat.Tasks { id: tasks; chat: fakeChat; statusRef: fakeStatus; runHelper: root.fakeRun; pollMs: 50 }
    Chat.TaskList { id: list; width: root.width; height: root.height; chat: fakeChat; tasks: tasks }

    HarnessTestCase {
        id: tc
        name: "Tasks"

        function task(id, state, extra) {
            return Object.assign({"id": id, "title": "Task " + id, "request": "do " + id, "chatId": "chat-1", "mode": "direct",
                                  "model": "mod", "state": state, "createdAt": 1, "startedAt": 100, "endedAt": 0, "result": "", "error": ""}, extra || {});
        }
        function commands() { return root.calls.map(function(c) { return c.command; }); }
        function init() {
            root.calls = [];
            root.statusCalls = [];
            root.taskData = [];
            root.pending = null;
            root.switched = "";
            fakeChat.incognito = {"active": false};
            fakeChat.plasmoid.configuration.backgroundTasksEnabled = true;
            tasks.list = [];
            tasks._needs = ({});
            list.visible = false;
            list.openTaskId = "";
        }
        // The first visible control with this objectName (every row has its own).
        function shown(name) {
            var all = findChildren(list, name);
            for (var i = 0; i < all.length; i++) {
                if (all[i].visible)
                    return all[i];
            }
            return null;
        }
        function readTasks() {
            var done = false;
            tasks.refresh(function() { done = true; });
            tryVerify(() => done);
        }

        function test_1_list_is_sorted_and_counted() {
            root.taskData = [task("a", "done"), task("b", "running"), task("c", "needs_you")];
            readTasks();
            compare(tasks.list.map(function(t) { return t.id; }).join(""), "cba");
            compare(tasks.counts.active, 2);
            compare(tasks.counts.needs, 1);
        }

        function test_2_panel_icon_hears_about_needs_you_and_ended_tasks() {
            root.taskData = [task("a", "running"), task("b", "running")];
            readTasks();
            root.taskData = [task("a", "needs_you"), task("b", "done")];
            var endedIds = [];
            tasks.ended.connect(function(t) { endedIds.push(t.id); });
            readTasks();
            compare(JSON.stringify(root.statusCalls.filter(function(c) { return c[0] === "request"; })), '[["request","chat-1","task-a"]]');
            compare(endedIds.join(), "b");
            verify(root.statusCalls.some(function(c) { return c[0] === "reply" && c[1] === "chat-1"; }));
            root.statusCalls = [];
            root.taskData = [task("a", "running"), task("b", "done")];
            readTasks();
            compare(JSON.stringify(root.statusCalls), '[["resolved","chat-1","task-a"]]');
        }

        function test_3_nothing_runs_while_off_or_idle() {
            fakeChat.plasmoid.configuration.backgroundTasksEnabled = false;
            var result = null;
            tasks.refresh(function(ok) { result = ok; });
            compare(result, false);
            compare(root.calls.length, 0, "the helper is not called while the feature is off");
            compare(tasks.list.length, 0);
            fakeChat.plasmoid.configuration.backgroundTasksEnabled = true;
            root.calls = [];
            wait(200);
            verify(commands().indexOf("task_list") < 0 || root.calls.length < 2, "no polling without an active task");
        }

        function test_4_create_uses_the_chats_mode_and_starts_the_task() {
            var out = null;
            tasks.create("research fonts", "chat-1", function(r) { out = r; });
            tryVerify(() => out !== null);
            verify(out.ok);
            compare(commands().slice(0, 2).join(), "task_add,task_start");
            var add = root.calls[0].payload;
            compare(add.mode, "direct", "the direct mode is called provider in the chat settings");
            compare(add.provider, "prov");
            compare(add.chatId, "chat-1");
            compare(root.calls[1].payload.id, "t-new");
            compare(out.folder, "");
            fakeChat.mode = "opencode";
            out = null;
            tasks.create("fix the test", "chat-1", function(r) { out = r; });
            tryVerify(() => out !== null);
            compare(root.calls.filter(function(c) { return c.command === "task_add"; })[1].payload.mode, "opencode");
            compare(out.folder, "/home/me/proj");
            fakeChat.mode = "provider";
        }

        function test_5_incognito_and_off_refuse_without_calling_the_helper() {
            fakeChat.incognito = {"active": true};
            var out = null;
            tasks.create("secret", "chat-1", function(r) { out = r; });
            verify(out && !out.ok && out.error.indexOf("Incognito") >= 0);
            fakeChat.incognito = {"active": false};
            out = null;
            tasks.create("secret", "s-incognito-9", function(r) { out = r; });
            verify(out && !out.ok);
            fakeChat.plasmoid.configuration.backgroundTasksEnabled = false;
            out = null;
            tasks.create("x", "chat-1", function(r) { out = r; });
            verify(out && !out.ok && out.error.indexOf("turned off") >= 0);
            compare(root.calls.length, 0);
        }

        function test_6_list_rows_stop_retry_and_remove() {
            root.taskData = [task("run", "running"), task("fin", "done", {"result": "All good"})];
            list.openList();
            tryVerify(() => tasks.list.length === 2);
            verify(list.visible);
            tryVerify(() => shown("taskStop") !== null);
            shown("taskStop").clicked();
            tryVerify(() => commands().indexOf("task_stop") >= 0);
            compare(root.calls.filter(function(c) { return c.command === "task_stop"; })[0].payload.id, "run");
            shown("taskRetry").clicked();
            tryVerify(() => commands().indexOf("task_retry") >= 0);
            compare(root.calls.filter(function(c) { return c.command === "task_retry"; })[0].payload.id, "fin");
            // Remove asks first.
            shown("taskRemove").clicked();
            compare(commands().indexOf("task_remove"), -1);
            tryVerify(() => shown("taskRemoveConfirm") !== null);
            shown("taskRemoveConfirm").clicked();
            tryVerify(() => commands().indexOf("task_remove") >= 0);
        }

        function test_7_empty_list_says_so() {
            list.openList();
            tryVerify(() => findChild(list, "tasksEmpty").visible);
        }

        function test_8_detail_shows_the_approval_card_and_answers_it() {
            root.taskData = [task("w", "needs_you", {"statusText": "Waiting for your OK: write_file"})];
            root.pending = {"id": "r-1", "tool": "write_file", "summary": "{\"path\":\"a\"}", "kind": "tool"};
            list.openList();
            tryVerify(() => tasks.list.length === 1);
            findChild(list, "taskOpen").clicked();
            tryVerify(() => findChild(list, "taskApproval") !== null && findChild(list, "taskApproval").visible);
            findChild(list, "taskAllow").clicked();
            tryVerify(() => commands().indexOf("task_answer") >= 0);
            var answer = root.calls.filter(function(c) { return c.command === "task_answer"; })[0].payload;
            compare(answer.requestId, "r-1");
            compare(answer.allow, true);
            findChild(list, "taskDeny").clicked();
            tryVerify(() => root.calls.filter(function(c) { return c.command === "task_answer"; }).length === 2);
            compare(root.calls.filter(function(c) { return c.command === "task_answer"; })[1].payload.allow, false);
        }

        function test_9_detail_without_a_request_hides_the_card_and_saves_notes() {
            root.taskData = [task("d", "done", {"result": "Finished"})];
            list.openList();
            tryVerify(() => tasks.list.length === 1);
            findChild(list, "taskOpen").clicked();
            tryVerify(() => findChild(list, "taskNotes").text === "my notes");
            verify(!findChild(list, "taskApproval").visible);
            findChild(list, "taskNotes").text = "new notes";
            // Tab leaves the notes (it types no tab character).
            findChild(list, "taskNotes").forceActiveFocus();
            keyClick(Qt.Key_Tab);
            verify(!findChild(list, "taskNotes").activeFocus, "Tab moves on");
            compare(findChild(list, "taskNotes").text, "new notes");
            findChild(list, "taskSaveNotes").clicked();
            tryVerify(() => commands().indexOf("task_notes_set") >= 0);
            var saved = root.calls.filter(function(c) { return c.command === "task_notes_set"; })[0].payload;
            compare(saved.id, "d");
            compare(saved.notes, "new notes");
            findChild(list, "taskGoToChat").clicked();
            compare(root.switched, "chat-1");
            verify(!list.visible);
        }
    }
}
