// Settings for AG-UI agent mode: the agent's address, an optional key (kept in
// KWallet under "ag-ui", never in a file), the name shown on replies, and a
// test that sends one short message to the agent.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "../backends/AgUiBackend.js" as AgUiBackend
import "../backends/AgUiEvents.js" as AgUiEvents
import "../backends/DirectBackend.js" as DirectBackend
import "../chat" as Chat

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

Kirigami.FormLayout {
    id: ag

    property string url: ""
    property string agentName: ""
    property var wallet: null        // store/Wallet.qml: holds the key (entry "ag-ui")
    // A test passes a fake XMLHttpRequest factory.
    property var xhrFactory: function() { return new XMLHttpRequest(); }

    property string status: ""
    property bool busy: false
    property bool works: false
    readonly property bool keySaved: !!wallet && !!(wallet.keys || {})["ag-ui"]
    property var currentCheck: null

    Chat.WatchdogTimers { id: timers }

    function saveKey(value) {
        if (!wallet)
            return;
        wallet.write("ag-ui", value, function(ok) {
            ag.works = false;
            ag.status = ok ? (value ? i18n("Key kept: Apply or OK saves it in KWallet.") : i18n("Key removed: Apply or OK removes it from KWallet."))
                           : (wallet.statusMessage ? wallet.statusMessage() : i18n("KWallet is not available."));
        });
    }

    function checkText(result) {
        if (result.kind === "works")
            return result.asked ? i18n("It works. The agent answered and asked for an approval.")
                : result.answer ? i18n("It works. The agent answered: %1", result.answer) : i18n("It works. The agent finished the run.");
        if (result.kind === "timeout")
            return i18n("The agent didn't finish in 30 seconds.");
        return result.message;
    }

    function check() {
        var address = url.trim();
        if (!/^https?:\/\/[^\s\/?#]+/i.test(address)) {
            works = false;
            status = i18n("Enter the agent's address first. It starts with https:// or http://.");
            return;
        }
        busy = true;
        works = false;
        status = i18n("Sending one short message to the agent…");
        currentCheck = AgUiBackend.check({"url": address, "key": wallet && wallet.keys ? String(wallet.keys["ag-ui"] || "") : "",
                                          "name": agentName, "xhrFactory": xhrFactory, "parserFactory": DirectBackend.createSseParser,
                                          "mapperFactory": AgUiEvents.createEventMapper, "timers": timers}, function(result) {
            ag.busy = false;
            ag.works = result.ok;
            ag.status = ag.checkText(result);
            ag.currentCheck = null;
        });
    }

    QQC2.TextField {
        objectName: "agUiAddress"
        Accessible.name: Kirigami.FormData.label
        Kirigami.FormData.label: i18n("Address:")
        Layout.fillWidth: true
        text: ag.url
        placeholderText: "https://example.com/agent"
        inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoPredictiveText
        onTextEdited: { ag.url = text; ag.works = false; }
    }

    SettingHelp {
        text: i18n("The web address of the agent's AG-UI endpoint. Your messages, pictures and attached files are sent there. An http:// address is fine for an agent on this computer or your own network.")
    }

    RowLayout {
        Kirigami.FormData.label: i18n("Key:")
        spacing: Kirigami.Units.smallSpacing

        QQC2.TextField {
            objectName: "agUiKey"
            Accessible.name: i18n("Key")
            Layout.fillWidth: true
            echoMode: TextInput.Password
            placeholderText: ag.keySaved ? i18n("Saved in KWallet") : i18n("Only if the agent asks for one")
            enabled: !!ag.wallet
            onEditingFinished: {
                if (text !== "") {
                    ag.saveKey(text);
                    text = "";
                }
            }
        }
        QQC2.Button {
            text: i18n("Remove")
            icon.name: "edit-delete"
            visible: ag.keySaved
            onClicked: ag.saveKey("")
        }
    }

    SettingHelp {
        text: i18n("Some agents ask for a key. Type it here once; it is sent as a bearer token and kept in KDE Wallet, never in a file.")
    }

    QQC2.TextField {
        objectName: "agUiName"
        Accessible.name: Kirigami.FormData.label
        Kirigami.FormData.label: i18n("Name:")
        Layout.fillWidth: true
        text: ag.agentName
        placeholderText: i18n("AG-UI agent")
        onTextEdited: ag.agentName = text
    }

    SettingHelp {
        text: i18n("How the agent is called in your chats. Leave it empty to use “AG-UI agent”.")
    }

    RowLayout {
        Kirigami.FormData.label: i18n("Test:")
        spacing: Kirigami.Units.smallSpacing

        QQC2.Button {
            objectName: "agUiCheck"
            text: i18n("Test connection")
            icon.name: "view-refresh"
            enabled: !ag.busy
            onClicked: ag.check()
            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.text: i18n("Sends one short message to the agent")
        }
        QQC2.BusyIndicator {
            visible: ag.busy
            running: visible
            Layout.preferredHeight: Kirigami.Units.iconSizes.medium
        }
    }

    SettingHelp {
        text: i18n("There is no way to ask an AG-UI agent about itself, so this sends one short message (“Reply with OK.”) and shows what comes back.")
    }

    QQC2.Label {
        objectName: "agUiStatus"
        textFormat: Text.PlainText
        Kirigami.FormData.label: i18n("Status:")
        Layout.fillWidth: true
        Layout.maximumWidth: Kirigami.Units.gridUnit * 28   // a long warning wraps instead of widening the window
        visible: ag.status !== ""
        text: ag.status
        wrapMode: Text.Wrap
        opacity: 0.8
    }
}
