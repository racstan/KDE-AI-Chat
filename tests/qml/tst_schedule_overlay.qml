// "Schedule a message…" in the chat's ⋮ menu opens the schedule editor over
// the chat with that chat chosen; saving goes through the (fake) helper.
import QtQuick
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 460
    height: 900

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(one, many, n) { return (n === 1 ? one : many).replace("%1", n); }

    FakeChat {
        id: chat
        sessions: [{"value": "a", "text": "Morning briefing"}, {"value": "b", "text": "Recipes"}]
        currentSessionId: "b"
        plasmoid: ({"configuration": {"provider": ""}})
        property var wallet: ({"keys": {}, "status": "ready"})
    }

    Rectangle {
        anchors.fill: parent
        color: Kirigami.Theme.backgroundColor
    }

    Chat.ChatHeader {
        id: header
        chat: chat
        width: parent.width
        onScheduleRequested: overlay.openForChat(chat.currentSessionId)
    }

    Chat.ScheduleOverlay {
        id: overlay
        anchors.fill: parent
        chat: chat
        runHelper: function(command, payload, onDone) {
            calls.push({"command": command, "payload": payload});
            var reply = command === "schedule_preview"
                ? {"ok": true, "summary": "Mon–Fri 09:00", "rules": ["Mon–Fri 09:00"], "nextRuns": ["2099-10-27T09:00:00"], "warnings": []}
                : {"ok": true, "schedule": payload.schedule, "schedules": []};
            Qt.callLater(function() { onDone(JSON.stringify(reply), 0, ""); });
        }
        property var calls: []
    }

    Chat.SenderName {
        id: scheduledSender
        chat: chat
        role: "user"
        scheduleName: "Daily news"
    }

    HarnessTestCase {
        name: "ScheduleOverlay"

        function test_a_scheduled_message_says_so() {
            compare(findChild(scheduledSender, "senderScheduled").text, "Scheduled: Daily news");
            verify(findChild(scheduledSender, "senderScheduled").visible);
            scheduledSender.scheduleName = "";
            verify(!findChild(scheduledSender, "senderScheduled").visible);
        }

        // Nothing in the editor reaches past the chat's right edge (a narrow popup cut off Save and Sun).
        function test_the_editor_fits_a_narrow_chat() {
            // 260 px at the test font is like a ~460 px popup with a large text size (a user's popup cut off Save).
            overlay.anchors.fill = undefined;
            overlay.width = 260;
            overlay.height = root.height;
            overlay.openForChat("b");
            waitForRendering(overlay);
            wait(300);
            var right = overlay.width - Kirigami.Units.largeSpacing + 1;
            var out = [];
            function walk(item) {
                for (var i = 0; i < item.children.length; i++) {
                    var c = item.children[i];
                    if (!c.visible || c.width <= 0 || c.height <= 0)
                        continue;
                    var p = c.mapToItem(overlay, 0, 0);
                    if (p.x + c.width > right && c.objectName !== "scrollBar")
                        out.push((c.objectName || String(c).split("(")[0]) + " to " + Math.round(p.x + c.width) + (c.text !== undefined ? " '" + String(c.text).substring(0, 30) + "'" : ""));
                    walk(c);
                }
            }
            walk(overlay.dialog);
            screenshot(overlay, "schedule-overlay-narrow");
            overlay.dialog.cancel();
            overlay.anchors.fill = root;
            compare(out, [], "past the right edge (" + Math.round(right) + "): " + out.join(", "));
        }

        function test_menu_opens_the_editor_for_this_chat() {
            var menu = findChild(header, "moreButton").menu;
            var item = null;
            for (var i = 0; i < menu.count; i++)
                if (menu.itemAt(i) && menu.itemAt(i).objectName === "scheduleMessageItem")
                    item = menu.itemAt(i);
            verify(item !== null, "the ⋮ menu has Schedule a message…");
            compare(item.text, "Schedule a message…");
            item.triggered();
            verify(overlay.visible);
            var editor = overlay.dialog.editor;
            compare(editor.draft.chatId, "b");
            compare(findChild(editor, "scheduleChat").displayText, "Recipes");
            verify(findChild(editor, "describeHint").visible, "no direct provider: the describe box explains why");
            findChild(editor, "scheduleMessage").text = "Suggest a dinner recipe";
            tryCompare(findChild(editor, "previewSummary"), "text", "Mon–Fri 09:00");
            screenshot(root, "schedule-overlay");
            mouseClick(findChild(overlay, "saveSchedule"));
            tryVerify(function() { return !overlay.visible; });
            var saved = overlay.calls.filter(function(c) { return c.command === "schedule_save"; })[0].payload.schedule;
            compare(saved.chatId, "b");
            compare(saved.message, "Suggest a dinner recipe");
        }
    }
}
