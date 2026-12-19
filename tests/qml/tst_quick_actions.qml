// Quick actions on selected text: the runner (chat/QuickActions.qml), the Actions editor
// (config/QuickActionsEditor.qml) inside Settings › Desktop integration, the switch on Settings › Features and
// the ask-inbox path. The provider's answer, the helper, the notifier and the chat are stand-ins.
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui/config/QuickActions.js" as Actions
import "../../org.kde.plasma.kdeaichat/contents/ui/config/FeatureDraft.js" as Draft
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 760
    height: 900

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }

    property var requests: []
    property var answer: ({"status": 200, "body": {"choices": [{"message": {"content": "Better words."}}]}})
    function makeXhr() {
        var x = {headers: {}, readyState: 0, status: 0, responseText: ""};
        x.open = function(method, url) { x.method = method; x.url = url; };
        x.setRequestHeader = function(k, v) { x.headers[k] = v; };
        x.send = function(body) {
            root.requests = root.requests.concat([{url: x.url, body: JSON.parse(body)}]);
            Qt.callLater(function() {
                x.status = root.answer.status;
                x.responseText = JSON.stringify(root.answer.body);
                x.readyState = 4;
                x.onreadystatechange();
            });
        };
        return x;
    }

    property var helperCalls: []
    property bool copyWorks: true
    function runHelper(command, payload, onDone) {
        helperCalls = helperCalls.concat([{command: command, payload: payload}]);
        if (onDone)
            onDone(JSON.stringify({"type": "quick_action_copied", "ok": root.copyWorks, "tool": "wl-copy"}), 0, "");
    }

    property var notices: []
    QtObject {
        id: notifier
        function quickAction(kind, name, detail) { root.notices = root.notices.concat([{kind: kind, name: name, detail: detail}]); }
    }

    QtObject {
        id: fakeChat
        property string currentSessionId: "open"
        property bool hasProvider: true
        property var provider: ({"type": "openai-compat", "baseUrl": "https://api.example.com/v1", "apiKey": "key", "model": "m", "found": true, "headers": null})
        function getProviderConfig(id, sessionId) { return provider; }
    }

    readonly property var settings: ({
        "quickActionsEnabled": true, "quickActionsJson": Actions.defaultsJson, "requestTimeout": 60, "provider": "p",
        "providersJson": JSON.stringify([{"id": "p", "name": "P", "type": "openai-compat", "baseUrl": "https://api.example.com/v1", "model": "m"}])
    })

    Component {
        id: runnerComponent
        Chat.QuickActions {
            chat: fakeChat
            config: root.settings
            notifierRef: notifier
            runHelper: root.runHelper
            xhrFactory: root.makeXhr
            localeName: "de_DE"
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Kirigami.Theme.backgroundColor
    }

    HarnessTestCase {
        id: tc
        name: "QuickActions"

        readonly property url uiDir: Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/")
        property var page: null

        function runner(extra) {
            return createTemporaryObject(runnerComponent, tc, extra || {});
        }
        function init() {
            root.requests = [];
            root.helperCalls = [];
            root.notices = [];
            root.copyWorks = true;
            root.answer = {"status": 200, "body": {"choices": [{"message": {"content": "Better words."}}]}};
            fakeChat.provider = {"type": "openai-compat", "baseUrl": "https://api.example.com/v1", "apiKey": "key", "model": "m", "found": true, "headers": null};
            Draft.reset();
        }
        function cleanup() {
            if (page)
                page.destroy();
            page = null;
            wait(50);
        }

        function test_1_copy_action_asks_with_the_instruction_as_system_and_copies_the_answer() {
            var quick = runner();
            compare(quick.run(1, "  helo wrld  "), "", "nothing for the caller to do");
            tryCompare(root, "helperCalls", root.helperCalls);   // settle
            tryVerify(function() { return root.notices.length === 1; }, 3000);
            compare(root.requests.length, 1);
            var body = root.requests[0].body;
            compare(body.stream, false);
            compare(body.model, "m");
            compare(body.messages[0].role, "system");
            verify(body.messages[0].content.indexOf("Rewrite the text so it is clearer") === 0);
            verify(body.messages[0].content.indexOf("de_DE") > 0);
            compare(body.messages[1], {"role": "user", "content": "helo wrld"});
            compare(root.helperCalls.length, 1);
            compare(root.helperCalls[0].command, "quick_action_copy");
            compare(root.helperCalls[0].payload, {"text": "Better words."});
            compare(root.notices[0].kind, "copied");
            compare(root.notices[0].name, "Rewrite");
            verify(JSON.stringify(root.notices).indexOf("Better words") < 0, "the notification never carries the text");
        }

        function test_2_explain_opens_a_new_chat_message_and_asks_nothing() {
            var quick = runner();
            var first = quick.run(4, "a hard sentence");
            verify(first.indexOf("Explain what the text means") === 0);
            verify(first.indexOf("```\na hard sentence\n```") > 0);
            wait(100);
            compare(root.requests.length, 0);
            compare(root.helperCalls.length, 0);
            compare(root.notices.length, 0);
        }

        function test_3_switch_off_does_nothing_at_all() {
            var quick = runner({"config": Object.assign({}, root.settings, {"quickActionsEnabled": false})});
            compare(quick.run(1, "words"), "");
            compare(quick.run(4, "words"), "");
            wait(100);
            compare(root.requests.length + root.helperCalls.length + root.notices.length, 0);
        }

        function test_4_no_provider_says_so_and_sends_nothing() {
            var quick = runner();
            fakeChat.provider = {"type": "openai-compat", "baseUrl": "https://api.example.com/v1", "apiKey": "", "model": "m", "found": true, "headers": null};
            quick.run(2, "words");
            compare(root.notices.map(n => n.kind), ["noProvider"]);
            var none = runner({"config": Object.assign({}, root.settings, {"providersJson": "[]", "provider": ""})});
            none.run(2, "words");
            compare(root.notices.map(n => n.kind), ["noProvider", "noProvider"]);
            compare(root.requests.length, 0);
        }

        function test_5_a_failed_request_is_reported_without_the_text() {
            root.answer = {"status": 401, "body": {"error": {"message": "bad key"}}};
            runner().run(3, "private words");
            tryVerify(function() { return root.notices.length === 1; }, 3000);
            compare(root.notices[0].kind, "failed");
            verify(root.notices[0].detail.indexOf("private") < 0);
            compare(root.helperCalls.length, 0);
        }

        function test_6_no_clipboard_tool_is_reported() {
            root.copyWorks = false;
            runner().run(5, "bonjour");
            tryVerify(function() { return root.notices.length === 1; }, 3000);
            compare(root.notices[0].kind, "noClipboard");
        }

        function test_7_an_empty_text_or_answer_is_not_acted_on() {
            var quick = runner();
            quick.run(1, "   ");
            root.answer = {"status": 200, "body": {"choices": [{"message": {"content": "  "}}]}};
            quick.run(1, "words");
            tryVerify(function() { return root.notices.length === 1; }, 3000);
            compare(root.notices[0].kind, "failed");
            compare(root.helperCalls.length, 0);
        }

        function openPage(file, props) {
            var component = Qt.createComponent(uiDir + file);
            verify(component.status === Component.Ready, component.errorString());
            page = component.createObject(root, Object.assign({"width": root.width, "height": root.height}, props || {}));
            verify(page !== null);
            wait(50);
            return page;
        }

        function test_8_the_editor_shows_five_actions_and_edits_the_one_value() {
            openPage("config/QuickActionsEditor.qml", {"value": Actions.defaultsJson});
            for (var n = 1; n <= 5; n++)
                verify(findChild(page, "quickAction-" + n) !== null);
            compare(findChild(page, "quickActionName-1").text, "Rewrite");
            compare(findChild(page, "quickActionName-5").text, "Translate");
            compare(findChild(page, "quickActionMode-4").currentValue, "chat");
            compare(findChild(page, "quickActionMode-1").currentValue, "copy");
            compare(findChild(page, "quickActionsReset").enabled, false, "nothing to reset yet");
            var field = findChild(page, "quickActionName-2");
            field.forceActiveFocus();
            field.text = "Proofread";
            field.textEdited();
            var saved = Actions.parse(page.value);
            compare(saved[1].name, "Proofread");
            compare(saved[0].name, "Rewrite");
            compare(findChild(page, "quickActionName-2").text, "Proofread", "typing does not rebuild the field");
            var mode = findChild(page, "quickActionMode-3");
            mode.currentIndex = 1;
            mode.activated(1);
            compare(Actions.parse(page.value)[2].mode, "chat");
            var instruction = findChild(page, "quickActionInstruction-1");
            instruction.forceActiveFocus();
            instruction.text = "Make it formal.";
            compare(Actions.parse(page.value)[0].instruction, "Make it formal.");
            // Tab leaves the instruction (it types no tab character).
            keyClick(Qt.Key_Tab);
            verify(!instruction.activeFocus, "Tab moves on");
            compare(instruction.text, "Make it formal.");
            compare(findChild(page, "quickActionsReset").enabled, true);
            mouseClick(findChild(page, "quickActionsReset"));
            compare(page.value, Actions.defaultsJson);
            compare(findChild(page, "quickActionName-2").text, "Fix grammar");
            compare(findChild(page, "quickActionInstruction-1").text.indexOf("Rewrite the text"), 0);
            compare(findChild(page, "quickActionMode-3").currentValue, "copy");
        }

        function test_9_an_inactive_editor_cannot_be_changed() {
            openPage("config/QuickActionsEditor.qml", {"value": Actions.defaultsJson, "active": false});
            compare(findChild(page, "quickActionName-1").enabled, false);
            compare(findChild(page, "quickActionInstruction-1").enabled, false);
            compare(findChild(page, "quickActionMode-1").enabled, false);
            compare(findChild(page, "quickActionsReset").enabled, false);
        }

        function test_10_the_desktop_page_has_the_actions_section_and_a_note_while_off() {
            openPage("ConfigDesktop.qml", {"helperRunner": {"run": function(c, p, done) { done(JSON.stringify({"type": "desktop_status", "errors": []}), 0, ""); }}});
            var note = findChild(page, "actionsOffNote");
            compare(note.visible, true);
            compare(note.text, "Quick actions are off. Turn them on in Settings › Features.");
            var editor = findChild(page, "actionsEditor");
            compare(editor.active, false);
            compare(page.cfg_quickActionsJson, Actions.defaultsJson);
        }

        function test_11_the_features_page_has_the_switch_and_syncs_the_actions() {
            var calls = [];
            openPage("ConfigFeatures.qml", {"helperRunner": {"run": function(c, p, done) { calls.push({c: c, p: p}); done(JSON.stringify({"type": "desktop_status", "errors": []}), 0, ""); }},
                                            "configuration": {}});
            var sw = findChild(page, "featureSwitch-quickActions");
            verify(sw !== null);
            compare(sw.checked, false);
            compare(findChild(page, "featurePage-quickActions").text, "More options: Settings › Desktop integration");
            sw.toggle();
            sw.toggled();
            compare(page.cfg_quickActionsEnabled, true);
            page.saveConfig();
            // The page also reads the live desktop keys (desktop_shortcuts); only one sync is sent.
            var syncs = calls.filter(function(call) { return call.c === "desktop_sync"; });
            compare(syncs.length, 1);
            compare(syncs[0].p.actions, true);
            compare(syncs[0].p.selection, false);
        }
    }
}
