// Pi's extensions in the chat (chat/PiExtensions.qml, AgentPanel.qml, the "/" list) and in
// Settings › Connection (config/PiExtensionList.qml). The helper is a fake; no Pi runs.
import QtQuick
import QtQuick.Window
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat
import "../../org.kde.plasma.kdeaichat/contents/ui/config" as Config

Item {
    id: root
    width: 560
    height: 640

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(one, many, n) { return (n === 1 ? one : many).replace("%1", n); }

    property var asked: []
    property var answer: ({})
    property var waiting: null
    property bool hold: false
    readonly property QtObject fakeHelper: QtObject {
        function runHelper(command, payload, done) { run(command, payload, done); }
        function run(command, payload, done) {
            root.asked = root.asked.concat([{"command": command, "payload": payload}]);
            if (root.hold)
                root.waiting = done;
            else
                done(JSON.stringify(root.answer[command] || {}), 0, "");
        }
    }

    FakeChat { id: chat }
    Chat.PiExtensions { id: extensions; chat: root.piChat }
    // What PiExtensions reads of the root, on the fake chat.
    readonly property QtObject piChat: QtObject {
        property var projects: null
        property var store: root.fakeHelper
        property string currentSessionId: "a"
        property string openCodeWorkspaceCwd: ""
        property string chatInputText: ""
        property string folder: "/work"
        function getSessionProperty(id, key, fallback) { return folder; }
    }

    Rectangle { anchors.fill: parent; color: "white" }

    Config.PiExtensionList {
        id: list
        x: 10; y: 10
        width: 420
        helper: root.fakeHelper
    }

    Chat.Composer {
        id: composer
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        chat: chat
    }

    HarnessTestCase {
        id: tc
        name: "PiExtensions"

        function init() {
            root.asked = [];
            root.hold = false;
            root.answer = {"pi_commands": {"commands": [{"name": "plan", "description": "Toggle plan mode", "source": "extension"}]}};
            extensions._byFolder = ({});
            extensions._asking = ({});
            extensions._shown = ({});
            chat.calls = [];
            chat.plasmoid = {configuration: {perChatModelSettings: true, piProvider: "openai", piModel: "m"}};
            chat.sessions = [{value: "a", text: "Chat", source: "pi"}];
            chat.currentSessionId = "a";
            chat.piMode = true;
            chat.piExtensionsRef = extensions;
            composer.input.text = "";
            chat.focusInput();
            tryVerify(() => composer.input.activeFocus);
        }
        function names() { return composer.suggestions.entries.map(function(e) { return e.kind + ":" + e.name; }); }

        function test_1_pi_commands_are_listed_and_sent_to_pi() {
            keyClick("/");
            tryVerify(() => names().indexOf("agent:plan") > 0, 1000, names().join());
            compare(root.asked, [{"command": "pi_commands", "payload": {"directory": "/work"}}]);
            keyClick("p"); keyClick("l");
            compare(names().join(), "agent:plan");
            wait(300);
            screenshot(root.Window.window.contentItem, "pi-commands");
            keyClick(Qt.Key_Tab);
            compare(composer.input.text, "/plan ");
            composer.input.text = "/plan";
            keyClick(Qt.Key_Return);
            compare(chat.calls.filter(function(c) { return c.name === "send"; }).length, 1, "Pi runs it");
            compare(root.asked.length, 1, "asked once a minute at most");
        }

        function test_2_other_modes_do_not_list_them() {
            chat.piMode = false;
            keyClick("/");
            tryVerify(() => composer.suggestions.entries.length > 0);
            verify(names().join().indexOf("agent:") < 0);
            compare(root.asked.length, 0);
        }

        function test_3_a_command_goes_to_pi_as_typed() {
            verify(extensions.isCommand("a", "/plan"), "not known yet: left to Pi");
            extensions.load("a");
            verify(extensions.isCommand("a", "/plan now"));
            verify(!extensions.isCommand("a", "/etc/hosts?"));
            verify(!extensions.isCommand("a", "/planet"));
            verify(!extensions.isCommand("a", "please /plan"));
        }

        function test_4_status_and_panel_show_in_their_own_chat_only() {
            var panel = findChild(composer, "agentPanel");
            verify(!panel.visible);
            verify(extensions.take({type: "agent_status", key: "plan", text: "plan on"}, "a"));
            verify(extensions.take({type: "agent_panel", key: "todo", lines: ["1. Read the code", "2. Fix it"]}, "a"));
            verify(!extensions.take({type: "text_delta", delta: "x"}, "a"));
            tryVerify(() => panel.visible);
            compare(findChild(panel, "agentStatusText").text, "plan on");
            compare(findChild(panel, "agentPanelText").text, "1. Read the code\n2. Fix it");
            wait(100);
            screenshot(root.Window.window.contentItem, "pi-panel");
            chat.currentSessionId = "b";
            verify(!panel.visible);
            chat.currentSessionId = "a";
            extensions.take({type: "agent_status", key: "plan", text: ""}, "a");
            extensions.take({type: "agent_panel", key: "todo", lines: []}, "a");
            verify(!panel.visible);
        }

        function test_5_an_extension_never_replaces_what_you_write() {
            extensions.take({type: "agent_input", text: "from Pi"}, "a");
            compare(root.piChat.chatInputText, "from Pi");
            extensions.take({type: "agent_input", text: "again"}, "a");
            compare(root.piChat.chatInputText, "from Pi");
        }

        function test_6_settings_list_install_and_remove() {
            var tools = {"source": "npm:@me/pi-tools", "name": "@me/pi-tools", "kind": "npm", "version": "2.0.1", "updatable": true};
            var pinned = {"source": "npm:pinned@1.0.0", "name": "pinned", "kind": "npm", "version": "1.0.0", "updatable": false};
            root.answer = {"pi_extensions_list": {"packages": [], "files": ["plan-mode", "modes.ts"]}};
            list.active = true;
            compare(root.asked[0].command, "pi_extensions_list");
            verify(findChild(list, "piNoExtensions").visible);
            verify(findChild(list, "piOwnFiles").text.indexOf("plan-mode, modes.ts") > 0);
            verify(!findChild(list, "piExtensionInstall").enabled);

            findChild(list, "piExtensionField").text = " @me/pi-tools ";
            root.hold = true;
            mouseClick(findChild(list, "piExtensionInstall"));
            compare(root.asked[1], {"command": "pi_extension_change", "payload": {"action": "install", "name": "@me/pi-tools"}});
            verify(list.busy);
            verify(!findChild(list, "piExtensionInstall").enabled, "one at a time");
            compare(findChild(list, "piExtensionStatus").text, "Installing @me/pi-tools…");
            root.waiting(JSON.stringify({"ok": true, "code": "", "packages": [tools, pinned], "files": []}), 0, "");
            verify(!list.busy);
            compare(findChild(list, "piExtensionField").text, "");
            compare(findChildren(list, "piExtensionRow").length, 2);
            compare(findChild(list, "piExtensionName").text, "@me/pi-tools 2.0.1");
            compare(findChildren(list, "piExtensionUpdate").map(function(b) { return b.visible; }), [true, false]);
            wait(100);
            screenshot(root.Window.window.contentItem, "pi-extension-list");

            mouseClick(findChildren(list, "piExtensionRemove")[0]);
            compare(root.asked[2].payload, {"action": "remove", "source": "npm:@me/pi-tools"});
            root.waiting(JSON.stringify({"ok": false, "code": "failed", "message": "npm error", "packages": [tools], "files": []}), 0, "");
            verify(list.failed);
            compare(findChild(list, "piExtensionStatus").text, "Pi couldn't do it: npm error");
            compare(findChildren(list, "piExtensionRow").length, 1);
        }
    }
}
