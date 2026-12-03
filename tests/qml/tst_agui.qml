// AG-UI agent mode, the parts with a screen: the Connection page's AG-UI section (address, key in the
// wallet, Test connection) and its feature switch, and AgUiMode.qml's rules for sending. The wallet and
// the agent's HTTP answer are fakes; nothing here touches the real wallet, config or a network.
// Screenshots: build/qml-screens/config-connection-agui-<theme>.png.
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui/store" as Store
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 820
    height: 900

    property QtObject plasmoid: QtObject {
        property QtObject configuration: QtObject {
            property string providersJson: "[]"
            property string provider: "openrouter"
            property string customProvidersJson: "[]"
            property bool useOpenCode: false
            property bool usePi: false
            property bool useAgUi: true
            property bool agUiEnabled: true
            property string agUiUrl: "http://127.0.0.1:8000/agent"
            property string agUiName: ""
        }
    }
    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(one, many, n) { return (n === 1 ? one : many).replace("%1", n); }

    Component {
        id: fakeWalletComponent
        Store.Wallet {
            property var store: ({})
            call: function(member, args, onReply, onError) {
                switch (member) {
                case "isEnabled": onReply(true); break;
                case "networkWallet": onReply("kdewallet"); break;
                case "open": onReply(3); break;
                case "close": onReply(0); break;
                case "hasFolder": onReply(true); break;
                case "createFolder": onReply(true); break;
                case "passwordList": onReply(Object.assign({}, store)); break;
                case "writePassword": store[args[2]] = args[3]; onReply(0); break;
                case "removeEntry": delete store[args[2]]; onReply(0); break;
                default: onError("unexpected " + member);
                }
            }
            int32: function(v) { return v; }
            int64: function(v) { return v; }
            bool_: function(v) { return v; }
        }
    }

    // A modeless stand-in for the widget root, enough for AgUiMode.validate().
    QtObject {
        id: stub
        property var plasmoid: root.plasmoid
    }
    Chat.AgUiMode { id: agMode; chat: stub }

    HarnessTestCase {
        id: testCase
        name: "AgUi"

        property var page: null
        readonly property string themeName: root.Kirigami.Theme.backgroundColor.hslLightness < 0.5 ? "dark" : "light"

        function open(enabled, saved) {
            root.plasmoid.configuration.agUiEnabled = enabled;
            var component = Qt.createComponent(Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/ConfigConnection.qml"));
            verify(component.status === Component.Ready, component.errorString());
            var wallet = fakeWalletComponent.createObject(root);
            page = component.createObject(root, Object.assign({"width": root.width, "height": root.height, "wallet": wallet,
                "cfg_useAgUi": true, "cfg_usePi": false, "cfg_useOpenCode": false, "cfg_agUiUrl": "http://127.0.0.1:8000/agent",
                "cfg_agUiName": "", "cfg_openCodeUrl": "http://127.0.0.1:9/v1", "cfg_openCodeProvider": "", "cfg_openCodeModel": "",
                "cfg_openCodeVariant": "", "cfg_piProvider": "", "cfg_piModel": "", "cfg_piThinking": "",
                "cfg_requestTimeout": 60, "cfg_disableStreaming": false}, saved || {}));
            verify(page !== null);
            return page;
        }

        function cleanup() {
            if (page) {
                var wallet = page.wallet;
                page.destroy();
                wallet.destroy();
            }
            page = null;
            wait(250);
        }

        function section(name) { return findChild(page.contentItem || page, name); }

        function fakeAgent(events, status, type) {
            return function() {
                return {readyState: 0, status: 0, responseText: "", headers: {}, resp: {},
                    open: function(m, u) { this.url = u; }, setRequestHeader: function(k, v) { this.headers[k] = v; },
                    getResponseHeader: function(k) { return this.resp[k] === undefined ? null : this.resp[k]; },
                    abort: function() { this.aborted = true; },
                    send: function(body) {
                        var x = this;
                        x.body = JSON.parse(body);
                        Qt.callLater(function() {
                            x.status = status; x.resp["Content-Type"] = type; x.readyState = 2; x.onreadystatechange();
                            x.responseText = events.map(function(e) { return "data: " + JSON.stringify(e) + "\n\n"; }).join("");
                            x.readyState = 3; x.onreadystatechange();
                        });
                    }};
            };
        }

        function test_the_choice_is_only_offered_while_the_feature_is_on() {
            open(false);
            compare(page.mode, "direct", "a saved AG-UI choice is ignored while the feature is off");
            verify(!section("agUiChoice").visible);
            verify(section("agUiOffNote").visible);
            verify(!section("agUiSection").visible);
            cleanup();
            open(true);
            compare(page.mode, "agui");
            verify(section("agUiChoice").visible);
            verify(!section("agUiOffNote").visible);
            verify(section("agUiSection").visible);
            verify(!section("piSection").visible);
            verify(!section("providersSection").visible);
            compare(page.cfg_agUiUrl, "http://127.0.0.1:8000/agent");
        }

        function test_choosing_agui_sets_the_mode_keys() {
            open(true, {"cfg_useAgUi": false});
            compare(page.mode, "direct");
            section("agUiChoice").toggle();
            section("agUiChoice").toggled();
            compare(page.cfg_useAgUi, true);
            compare(page.cfg_usePi, false);
            compare(page.mode, "agui");
        }

        function test_the_key_goes_to_the_wallet_only() {
            open(true);
            var field = section("agUiKey");
            field.text = "sekret";
            field.editingFinished();
            compare(field.text, "", "the typed key is cleared from the field");
            verify(section("agUiSection").keySaved);
            compare(section("agUiStatus").text, "Key kept: Apply or OK saves it in KWallet.");
            verify(page.wallet.store["ag-ui"] === undefined, "KWallet waits for Apply");
            // Apply: the page hands the key to the helper (a fake here), which writes KWallet.
            var sent = [];
            page.helperRunner = {"run": function(command, payload, done) {
                sent.push(command);
                page.wallet.store["ag-ui"] = payload.keys["ag-ui"];
                done(JSON.stringify({"status": "saved", "failed": []}), 0, "");
            }};
            page.saveConfig();
            compare(sent.join(), "wallet_keys_save");
            compare(page.wallet.store["ag-ui"], "sekret");
        }

        function test_check_says_it_works() {
            open(true);
            var ag = section("agUiSection");
            ag.xhrFactory = fakeAgent([{type: "RUN_STARTED"}, {type: "TEXT_MESSAGE_CHUNK", messageId: "m", delta: "OK"}, {type: "RUN_FINISHED"}], 200, "text/event-stream");
            mouseClick(section("agUiCheck"));
            tryVerify(function() { return ag.works; }, 3000);
            compare(section("agUiStatus").text, "It works. The agent answered: OK");
            wait(300);
            screenshot(page, "config-connection-agui-" + themeName);
        }

        function test_check_says_what_is_wrong() {
            open(true);
            var ag = section("agUiSection");
            ag.xhrFactory = fakeAgent([], 401, "text/plain");
            mouseClick(section("agUiCheck"));
            tryVerify(function() { return !ag.busy && ag.status !== ""; }, 3000);
            compare(ag.works, false);
            compare(ag.status, "The agent refused the key (HTTP 401). Check the key in Settings › Connection.");
            ag.url = "not a url";
            ag.check();
            compare(ag.status, "Enter the agent's address first. It starts with https:// or http://.");
        }

        function test_sending_needs_the_feature_and_an_address() {
            root.plasmoid.configuration.agUiEnabled = false;
            compare(agMode.validate(), "AG-UI agents are turned off in Settings › Features.");
            root.plasmoid.configuration.agUiEnabled = true;
            root.plasmoid.configuration.agUiUrl = "";
            compare(agMode.validate(), "Set the address of the AG-UI agent in Settings › Connection.");
            root.plasmoid.configuration.agUiUrl = "https://agent.example/run";
            compare(agMode.validate(), "");
            compare(agMode.address(), "https://agent.example/run");
            compare(agMode.agentName, "AG-UI agent");
            root.plasmoid.configuration.agUiName = "Helper";
            compare(agMode.agentName, "Helper");
        }
    }
}
