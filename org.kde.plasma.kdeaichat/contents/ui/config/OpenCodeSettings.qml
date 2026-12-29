// Harness settings for OpenCode: the server address, starting/stopping a
// server the widget owns, and the default provider and model, read from the
// server's /config/providers, and the model's variant when the server reports
// any for it (only the variant NAMES are read from that answer: it also carries
// the user's API keys, which are never kept).
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "../components" as Components
import "../Security.js" as Sec
import "../Variants.js" as Variants
import "../chat" as Chat
import "../backends/OpenCodeBackend.js" as OpenCodeBackend
import "../backends/OpenCodeCatalog.js" as OpenCodeCatalog

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

Kirigami.FormLayout {
    id: oc

    property string url: ""
    property string version: "auto"  // "auto", "1" or "2": which OpenCode the server runs
    property string provider: ""
    property string model: ""
    property string variant: ""      // the variant's name ("" = none)
    property var helper: null        // store/HelperRunner.qml
    property var wallet: null        // store/Wallet.qml: holds the 2.x server password
    property bool active: false      // loads the server's providers when true

    property var providers: []
    property var modelsByProvider: ({})
    property var variantsByModel: ({})   // "provider/model" -> variant names
    readonly property var variants: Variants.fromOpenCodeNames(variantsByModel[provider + "/" + model])
    property string status: ""
    property string detected: ""      // "1" or "2": the OpenCode the last check found at the address
    property string found: ""         // "Found OpenCode 2 (version 2.1.0)." after a check
    property bool busy: false
    property string _autoStarted: ""  // the address this page already started OpenCode for (once per address)
    // A server on this computer, which the page may start itself (as a chat does when it sends).
    readonly property bool local: /^https?:\/\/(127\.0\.0\.1|localhost|\[::1\])(:\d+)?(\/|$)/i.test(serverRoot())
    // Provider, Model and Variant are shown only from the server's own list: never a saved
    // choice the server hasn't confirmed (none answering, the other version, still checking).
    readonly property bool loaded: providers.length > 0
    property int _check: 0           // the current check; answers to an older one are dropped
    property var _providersXhr: null
    readonly property string effective: version === "auto" ? detected : version   // the version in use: "1", "2" or ""
    readonly property bool passwordSaved: !!wallet && !!(wallet.keys || {})["opencode-server"]

    property alias openCodeConnection: connection   // for tests (they pass a stub probe)

    // Which OpenCode (1.x or 2.x) answers, and its password.
    Chat.OpenCodeConnection {
        id: connection
        forcedVersion: oc.version
        walletKeys: oc.wallet ? oc.wallet.keys : ({})
        runHelper: function(command, payload, done) { oc.helper.run(command, payload, function(stdout) { done(stdout); }); }
        reloadKeys: function(done) { oc.wallet.load(function() { done(); }); }
    }

    function savePassword(value) {
        if (!wallet)
            return;
        wallet.write("opencode-server", value, function(ok) {
            oc.status = ok ? (value ? i18n("Password kept: Apply or OK saves it in KWallet.") : i18n("Password removed: Apply or OK removes it from KWallet."))
                           : (wallet.statusMessage ? wallet.statusMessage() : i18n("KWallet is not available."));
            if (ok)
                oc.refresh();
        });
    }

    onActiveChanged: if (active) refresh()
    Component.onCompleted: if (active) refresh()

    function serverRoot() {
        var value = String(url || "").replace(/\/$/, "");
        return value.slice(-3) === "/v1" ? value.slice(0, -3) : value;
    }

    function port() {
        var match = /:(\d+)/.exec(String(url || "").replace(/^[a-z]+:\/\//i, ""));
        return match ? Number(match[1]) : 4096;
    }

    // Picks `providerId` and keeps the model when that provider has it.
    function choose(providerId, preferredModel) {
        var models = modelsByProvider[providerId] || [];
        var next = preferredModel || model;
        if (models.length > 0 && models.indexOf(next) < 0)
            next = models[0];
        if (providerId !== provider || (next || "") !== model)
            variant = "";
        provider = providerId;
        model = next || "";
    }

    function applyProviders(obj) {
        var parsed = OpenCodeCatalog.parse(obj);
        var ids = parsed.providers.map(function(p) { return p.id; });
        modelsByProvider = parsed.modelsByProvider;
        variantsByModel = parsed.variants;
        providers = ids;
        if (ids.length === 0) {
            status = i18n("The server answered but has no providers configured.");
            return;
        }
        var chosen = ids.indexOf(provider) >= 0 ? provider : ids[0];
        choose(chosen, model || ((obj && obj["default"]) || {})[chosen] || "");
        status = (found ? found + " " : "") + i18np("Connected. %1 provider available.", "Connected. %1 providers available.", ids.length);
    }

    // "Found OpenCode 2 (version 2.1.0)." for a look that found a server, else "".
    function foundText(result) {
        if (result.actual !== "1" && result.actual !== "2")
            return "";
        return result.version ? i18n("Found OpenCode v%1 (version %2).", result.actual, result.version)
                              : i18n("Found OpenCode v%1.", result.actual);
    }

    function refresh() {
        if (!Sec.validateHttpUrl(serverRoot())) {
            status = i18n("Enter an http:// or https:// address.");
            return;
        }
        status = i18n("Checking the OpenCode server…");
        found = "";
        detected = "";
        providers = [];
        var check = ++_check;
        connection.detect(serverRoot(), function(result) {
            if (!oc || check !== oc._check)
                return;
            if (connection.mismatch(result)) {
                oc.providers = [];
                oc.detected = result.actual;
                oc.status = i18nc("%1 and %2 are v1 or v2", "OpenCode %1 runs at this address, but %2 is chosen above. Choose Automatic or %1; to use %2 as well, give it its own address (another port, such as http://127.0.0.1:4097) and press Start.",
                                  "v" + result.actual, result.actual === "2" ? "v1" : "v2");
                return;
            }
            oc.found = oc.foundText(result);
            oc.detected = result.actual === "1" || result.actual === "2" ? result.actual : "";
            var refused = result.kind === "v2-auth" || result.kind === "v2-denied";
            if (refused && oc.local && oc._autoStarted !== oc.serverRoot() && oc.helper) {
                oc._autoStarted = oc.serverRoot();   // the helper knows the password of a server it started without KWallet
                oc.runServer("opencode_server_start");
            } else if (result.kind === "v1" || result.kind === "v2" || result.kind === "v2-auth" || result.kind === "v2-denied") {
                if (refused) {
                    oc.providers = [];
                    oc.status = oc.found + " " + connection.describe(result, serverRoot());
                } else {
                    oc.loadProviders(check);
                }
            } else if ((result.kind === "down" || result.kind === "timeout") && oc.local && oc._autoStarted !== oc.serverRoot() && oc.helper) {
                oc._autoStarted = oc.serverRoot();   // not running yet: start it to load the list, once
                oc.runServer("opencode_server_start");
            } else {
                oc.providers = [];
                oc.status = result.kind === "down" || result.kind === "timeout" ? i18n("No OpenCode server is answering at this address.")
                                                                                 : connection.describe(result, serverRoot());
            }
        });
    }

    // Qt's XMLHttpRequest ignores `timeout`, so this Timer ends a provider list that never comes.
    readonly property Timer _providersGuard: Timer {
        interval: 15000
        onTriggered: {
            var xhr = oc._providersXhr;
            oc._providersXhr = null; oc._check++; oc.providers = [];
            if (xhr) xhr.abort();
            oc.status = (oc.found ? oc.found + " " : "") + i18n("OpenCode answered but didn't send its providers in time. Try Check again.");
        }
    }

    function loadProviders(check) {
        var api = connection.api || OpenCodeBackend.V1;
        var target = Sec.validateHttpUrl(api.url(serverRoot(), api.catalogPaths[0], ""));
        var xhr = new XMLHttpRequest();
        xhr.open("GET", target, true);
        if (connection.auth()) xhr.setRequestHeader("Authorization", connection.auth());
        _providersXhr = xhr;
        _providersGuard.restart();
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE || !oc || (check !== undefined && check !== oc._check))   // !oc: the page was closed
                return;
            oc._providersGuard.stop(); oc._providersXhr = null;
            if (xhr.status >= 200 && xhr.status < 300) {
                try {
                    oc.applyProviders(api.catalog(JSON.parse(xhr.responseText)));
                } catch (e) {
                    oc.status = i18n("The server sent a reply that isn't JSON.");
                }
            } else {
                oc.providers = [];
                oc.status = xhr.status > 0 ? i18n("The server answered with HTTP %1.", xhr.status)
                                           : i18n("No OpenCode server is answering at this address.");
            }
        };
        xhr.send();
    }

    function runServer(command) {
        if (!helper)
            return;
        busy = true;
        status = command === "opencode_server_start" ? i18n("Starting OpenCode…") : i18n("Stopping OpenCode…");
        helper.run(command, {"port": port(), "version": version}, function(stdout, exitCode, stderr) {
            if (!oc)
                return;   // the page was closed meanwhile
            oc.busy = false;
            var result = {};
            try { result = JSON.parse(stdout); } catch (e) { result = {"status": "error", "message": stderr || stdout}; }
            var messages = {"started": i18n("OpenCode started."), "already-running": i18n("OpenCode is already running."),
                            "stopped": i18n("OpenCode stopped.")};
            if (command === "opencode_server_start") connection.takeAnswer(oc.serverRoot(), result);
            oc.status = messages[result.status] || result.message || i18n("OpenCode: %1", result.status);
            if ((result.status === "started" || result.status === "already-running") && result.password === true && oc.wallet)
                oc.wallet.load(function() { oc.refresh(); });   // the helper made a password and put it in KWallet
            else if (result.status === "started" || result.status === "already-running")
                oc.refresh();
        });
    }

    QQC2.Label {
        objectName: "asksFirstNote"
        Layout.fillWidth: true
        Layout.maximumWidth: Kirigami.Units.gridUnit * 28
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        text: i18n("By default OpenCode changes files and runs most commands without asking you first; its own permission settings decide. Choose a folder you have a backup of.")
    }

    QQC2.ComboBox {
        id: versionBox
        objectName: "openCodeVersion"
        Accessible.name: Kirigami.FormData.label
        Kirigami.FormData.label: i18n("Version:")
        Layout.fillWidth: true
        textRole: "text"
        valueRole: "value"
        model: [{"text": i18n("Automatic"), "value": "auto"}, {"text": "v1", "value": "1"}, {"text": "v2", "value": "2"}]
        displayText: currentIndex === 0 && oc.detected ? i18nc("%1 is v1 or v2", "Automatic (%1 found)", "v" + oc.detected) : currentText
        currentIndex: Math.max(0, ["auto", "1", "2"].indexOf(oc.version))  // not indexOfValue: -1 before the list is filled
        onActivated: {
            oc.version = currentValue;
            oc.refresh();
        }
    }

    SettingHelp {
        text: i18n("Automatic looks at which OpenCode answers at the address below and shows it here. If you have both v1 and v2, choose one: Start then starts that version.")
    }

    QQC2.TextField {
        objectName: "openCodeAddress"
        Accessible.name: Kirigami.FormData.label
        Kirigami.FormData.label: i18n("Server address:")
        Layout.fillWidth: true
        text: oc.url
        placeholderText: "http://127.0.0.1:4096"
        onTextEdited: oc.url = text
        onEditingFinished: oc.refresh()
    }

    SettingHelp {
        text: i18n("Where the OpenCode program can be reached on this computer. Keep the suggested address unless you started OpenCode on another port.")
    }

    RowLayout {
        Kirigami.FormData.label: i18n("Server:")
        spacing: Kirigami.Units.smallSpacing

        QQC2.Button {
            text: i18n("Start")
            icon.name: "media-playback-start"
            enabled: !oc.busy
            onClicked: oc.runServer("opencode_server_start")
        }
        QQC2.Button {
            text: i18n("Stop")
            icon.name: "media-playback-stop"
            enabled: !oc.busy
            onClicked: oc.runServer("opencode_server_stop")
            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.text: i18n("Stops a server started by this widget. Servers you started yourself keep running.")
        }
        QQC2.Button {
            text: i18n("Check")
            icon.name: "view-refresh"
            enabled: !oc.busy
            onClicked: oc.refresh()
        }
        QQC2.BusyIndicator {
            visible: oc.busy
            running: visible
            Layout.preferredHeight: Kirigami.Units.iconSizes.medium
        }
    }

    SettingHelp {
        text: i18n("OpenCode has to be running for these chats. Start runs it in the background; Check looks whether it answers.")
    }

    RowLayout {
        objectName: "openCodePasswordRow"
        Kirigami.FormData.label: i18n("Server password:")
        visible: oc.effective !== "1"
        spacing: Kirigami.Units.smallSpacing

        QQC2.TextField {
            id: passwordField
            objectName: "openCodePassword"
            Accessible.name: i18n("Server password")
            Layout.fillWidth: true
            echoMode: TextInput.Password
            placeholderText: oc.passwordSaved ? i18n("Saved in KWallet") : i18n("Only OpenCode v2 needs one")
            enabled: !!oc.wallet
            onEditingFinished: {
                if (text !== "") {
                    oc.savePassword(text);
                    text = "";
                }
            }
        }
        QQC2.Button {
            text: i18n("Remove")
            icon.name: "edit-delete"
            visible: oc.passwordSaved
            onClicked: oc.savePassword("")
        }
    }

    SettingHelp {
        objectName: "openCodePasswordHelp"
        visible: oc.effective !== "1"
        text: i18n("OpenCode v2 servers ask for a password: the OPENCODE_PASSWORD the server was started with. Type it here once; it is kept in KDE Wallet, never in a file. When this widget starts the server itself it makes and keeps one for you.")
    }

    // Instead of the three choices while the server hasn't sent its list: what is saved, and why.
    SettingHelp {
        objectName: "openCodeSavedChoice"
        Kirigami.FormData.label: i18n("Provider and model:")
        visible: !oc.loaded
        text: oc.provider || oc.model
            ? i18n("Saved: %1. To change them, start OpenCode (Start above): the lists come from OpenCode.", [oc.provider, oc.model, oc.variant].filter(function(x) { return !!x; }).join(" › "))
            : i18n("Start OpenCode (Start above) to choose them: the lists come from OpenCode.")
    }

    QQC2.ComboBox {
        objectName: "openCodeProvider"
        Accessible.name: Kirigami.FormData.label
        Kirigami.FormData.label: i18n("Provider:")
        Layout.fillWidth: true
        visible: oc.loaded
        model: oc.providers
        currentIndex: Math.max(0, model.indexOf(oc.provider))
        onActivated: oc.choose(currentText, "")
    }

    SettingHelp {
        visible: oc.loaded
        text: i18n("The AI service OpenCode uses. The list shows the services OpenCode has keys for; add another one in OpenCode (opencode auth login).")
    }

    Components.ModelPicker {
        objectName: "openCodeModel"
        Kirigami.FormData.label: i18n("Model:")
        Layout.fillWidth: true
        visible: oc.loaded
        model: oc.modelsByProvider[oc.provider] || []
        value: oc.model
        onPicked: function(id) { oc.variant = ""; oc.model = id; }
    }

    SettingHelp {
        visible: oc.loaded
        text: i18n("The AI model new OpenCode chats use. Each chat can choose another one in its Chat info panel if per-chat model settings are on.")
    }

    Components.VariantPicker {
        objectName: "variantPicker"
        Kirigami.FormData.label: i18n("Variant:")
        Layout.fillWidth: true
        visible: oc.loaded && oc.variants.length > 0
        variants: oc.variants
        value: oc.variant
        onPicked: function(id) { oc.variant = id; }
    }

    SettingHelp {
        visible: oc.loaded && oc.variants.length > 0
        text: i18n("How hard the model thinks before answering. More thinking helps with hard tasks, but is slower and costs more.")
    }

    QQC2.Label {
        textFormat: Text.PlainText
        objectName: "openCodeStatus"
        Kirigami.FormData.label: i18n("Status:")
        Layout.fillWidth: true
        Layout.maximumWidth: Kirigami.Units.gridUnit * 28   // a long warning wraps instead of widening the window
        visible: oc.status !== ""
        text: oc.status
        wrapMode: Text.Wrap
        opacity: 0.8
    }
}
