// chat/PanelStatus.qml and the badge on chat/PanelIcon.qml: the dot shows for each state, follows the
// priority and the clearing rules, keeps an incognito chat's name out of the tooltip line, and is gone
// when the switch (panelStatusEnabled) is off.
import QtQuick
import QtTest
import org.kde.plasma.core as PlasmaCore
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 200
    height: 120

    // Plasma provides i18n() at runtime.
    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }

    // Stands in for main.qml's root.
    QtObject {
        id: fakeChat
        property bool expanded: false
        property bool loading: false
        property string currentSessionId: "s-1"
        property string activeRequestSessionId: ""
        property string toolTipSubText: "original"
        property var sessions: [{"id": "s-1", "title": "Plans"}, {"id": "s-incognito-9", "title": "Secret"}]
        signal sessionDeleted(var session, int index)
        function sessionIndexById(id) {
            for (var i = 0; i < sessions.length; i++)
                if (sessions[i].id === id)
                    return i;
            return -1;
        }
        property QtObject plasmoid: QtObject {
            property int status: 2   // PlasmaCore.Types.ActiveStatus
            property QtObject configuration: QtObject {
                property bool panelStatusEnabled: true
                property string customIcon: "dialog-messages"
                property string panelIconMode: "icon"
                property string panelIconFile: ""
                property bool panelIconHoverOnly: false
            }
        }
    }
    readonly property var config: fakeChat.plasmoid.configuration

    Chat.PanelStatus {
        id: tracker
        chat: fakeChat
    }

    Chat.PanelIcon {
        id: icon
        width: 48
        height: 48
        chat: fakeChat
        status: tracker
    }

    Chat.PanelBadge {
        id: spare
        width: 10
        height: 10
    }

    HarnessTestCase {
        name: "PanelStatus"

        function init() {
            config.panelStatusEnabled = true;
            fakeChat.expanded = false;
            fakeChat.loading = false;
            fakeChat.currentSessionId = "s-1";
            fakeChat.activeRequestSessionId = "";
            fakeChat.toolTipSubText = "original";
            tracker.tracked = {"requests": {}, "replies": {}, "errors": {}, "working": ""};
        }

        function badge() { return findChild(icon, "panelStatusBadge"); }

        function test_idle_shows_nothing() {
            compare(tracker.kind, "idle");
            verify(!badge().visible);
            compare(tracker.line, "");
        }

        function test_working_while_a_run_is_going() {
            fakeChat.activeRequestSessionId = "s-1";
            fakeChat.loading = true;
            compare(tracker.kind, "working");
            verify(badge().visible);
            compare(tracker.line, "Writing a reply…");
            compare(fakeChat.toolTipSubText, "Writing a reply…");
            fakeChat.loading = false;
            compare(tracker.kind, "idle");
            verify(!badge().visible);
            compare(fakeChat.toolTipSubText, "original", "the tooltip is back to what it was");
        }

        function test_needs_you_names_the_chat() {
            tracker.track("request", "s-1", "p1");
            compare(tracker.kind, "needs");
            verify(badge().visible);
            compare(tracker.line, "Waiting for your approval in Plans");
            tracker.track("resolved", "", "p1");
            compare(tracker.kind, "idle");
        }

        function test_needs_you_asks_plasma_for_attention() {
            compare(fakeChat.plasmoid.status, PlasmaCore.Types.ActiveStatus);
            tracker.track("request", "s-1", "r1");
            compare(tracker.kind, "needs");
            compare(fakeChat.plasmoid.status, PlasmaCore.Types.NeedsAttentionStatus, "shows itself from the system tray");
            tracker.track("resolved", "s-1", "r1");
            compare(fakeChat.plasmoid.status, PlasmaCore.Types.ActiveStatus);
        }

        function test_incognito_name_never_shows() {
            tracker.track("request", "s-incognito-9", "p2");
            compare(tracker.kind, "needs", "an incognito chat counts");
            verify(badge().visible);
            verify(tracker.line.indexOf("Secret") < 0);
            compare(tracker.line, "Waiting for your approval");
        }

        function test_error_and_new_reply_clear_when_the_chat_is_opened() {
            tracker.track("failed", "s-1", "");
            compare(tracker.kind, "error");
            verify(badge().visible);
            fakeChat.expanded = true;
            compare(tracker.kind, "idle", "opening the popup on the chat clears the error");
            fakeChat.expanded = false;
            tracker.track("reply", "s-1", "");
            compare(tracker.kind, "reply");
            fakeChat.expanded = true;
            compare(tracker.kind, "idle");
        }

        function test_a_reply_seen_on_screen_is_not_new() {
            fakeChat.expanded = true;
            tracker.track("reply", "s-1", "");
            compare(tracker.kind, "idle");
        }

        function test_priority_needs_over_error_over_working_over_reply() {
            tracker.track("reply", "s-1", "");
            fakeChat.activeRequestSessionId = "s-incognito-9";
            fakeChat.loading = true;
            compare(tracker.kind, "working");
            tracker.track("failed", "s-1", "");
            compare(tracker.kind, "error");
            tracker.track("request", "s-1", "p3");
            compare(tracker.kind, "needs");
        }

        function test_the_switch_off_hides_everything() {
            tracker.track("request", "s-1", "p4");
            verify(badge().visible);
            config.panelStatusEnabled = false;
            compare(tracker.kind, "idle");
            verify(!badge().visible);
            compare(tracker.line, "");
            tracker.track("failed", "s-1", "");
            compare(tracker.kind, "idle", "nothing is tracked while it is off");
            config.panelStatusEnabled = true;
            compare(tracker.kind, "idle", "and nothing comes back when it is turned on again");
        }

        function test_a_deleted_chat_is_forgotten() {
            tracker.track("failed", "s-1", "");
            fakeChat.sessionDeleted({"id": "s-1"}, 0);
            compare(tracker.kind, "idle");
        }

        function test_badge_colours_differ_per_state() {
            var seen = {};
            var kinds = ["needs", "error", "working", "reply"];
            for (var i = 0; i < kinds.length; i++) {
                spare.kind = kinds[i];
                seen[String(spare.tint)] = true;
                verify(spare.visible, kinds[i] + " shows the dot");
            }
            verify(Object.keys(seen).length >= 3, "the states do not all look alike");
            spare.kind = "idle";
            verify(!spare.visible);
        }
    }
}
