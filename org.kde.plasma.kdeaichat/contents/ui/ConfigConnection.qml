// Settings › Connection: how chats reach a model, and everything that way
// needs, on one page. The choice at the top (a provider directly, OpenCode or
// Pi or an AG-UI agent) decides which section is shown below it; the other modes' settings stay
// saved. Each chat can override the model in its own chat settings.
//
//   Directly to a provider: the provider list (keys in KWallet, never in the
//     config), time limit, streaming.
//   Through OpenCode: server address and controls, provider, model and variant.
//   Through Pi: provider, model and thinking level.
//   Through an AG-UI agent: address, key (KWallet), name, a test (only while Settings › Features has it on).
// A model's variant (reasoning level) has a picker only when the model has
// variants; the direct providers' variants are chosen in the provider editor.
import QtQuick
import QtQuick.Layouts
import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami
import "store" as Store
import "config" as Config
import "config/LocalServers.js" as LocalServers

// i18n() and plasmoid are provided by Plasma at runtime.
// qmllint disable unqualified

KCM.SimpleKCM {
    id: page
    // "Reset this page to defaults…" at the foot of the page.
    footer: Config.ResetPage { settingsPage: page; keep: ["provider", "imageProvider", "walletKeysRevision"] }

    property bool cfg_useOpenCode: false
    property bool cfg_usePi: false
    property bool cfg_useAgUi: false
    property bool cfg_useAcp: false
    property alias cfg_acpCommand: acp.command
    property alias cfg_acpName: acp.agentName
    property alias cfg_agUiUrl: agUi.url
    property alias cfg_agUiName: agUi.agentName
    property alias cfg_openCodeUrl: openCode.url
    property alias cfg_openCodeVersion: openCode.version
    property alias cfg_openCodeProvider: openCode.provider
    property alias cfg_openCodeModel: openCode.model
    property alias cfg_openCodeVariant: openCode.variant
    property alias cfg_piProvider: pi.provider
    property alias cfg_piModel: pi.model
    property alias cfg_piThinking: pi.thinking
    // 0 means no time limit.
    property alias cfg_requestTimeout: requests.timeout
    property alias cfg_disableStreaming: requests.disableStreaming
    property alias cfg_fallbackModelsJson: fallbackForm.json
    // The provider list and its keys wait for Apply/OK like everything else (Cancel drops them).
    property alias cfg_providersJson: providersDraft.providersJson
    property alias cfg_provider: providersDraft.provider
    property alias cfg_imageProvider: providersDraft.imageProvider
    property alias cfg_walletKeysRevision: providersDraft.walletKeysRevision
    // Keys aren't cfg_ settings: this lights up Apply, and Plasma asks before leaving the page.
    readonly property bool unsavedChanges: walletDraft.dirty

    readonly property var configuration: typeof plasmoid !== "undefined" && plasmoid ? plasmoid.configuration : null
    // Settings › Features has the switch; this page only reads it (the saved value).
    readonly property bool agUiEnabled: !!configuration && configuration.agUiEnabled === true
    readonly property bool acpEnabled: !!configuration && configuration.acpEnabled === true
    readonly property string mode: cfg_useOpenCode ? "opencode" : (cfg_usePi ? "pi" : (cfg_useAgUi && agUiEnabled ? "agui"
                                   : (cfg_useAcp && acpEnabled ? "acp" : "direct")))
    // The direct mode (API keys), OpenCode (a 2.x server's password) and AG-UI (the agent's key) use the wallet.
    // (A property so a test can pass a fake.)
    property Store.Wallet wallet: Store.Wallet {}
    property bool walletRequested: false
    // Runs the helper's commands (Pi's model list, the OpenCode server); a property so a test can pass a fake.
    property var helperRunner: defaultRunner

    // Plasma calls this on Apply/OK before it saves the cfg_ properties.
    function saveConfig() {
        if (!walletDraft.dirty)
            return;
        providersDraft.walletKeysRevision += 1;
        walletDraft.flush();
    }

    Config.ProvidersDraft {
        id: providersDraft
        source: page.configuration
    }

    Config.WalletDraft {
        id: walletDraft
        wallet: page.wallet
        helper: page.helperRunner
    }

    function setMode(next) {
        cfg_useOpenCode = next === "opencode";
        cfg_usePi = next === "pi";
        cfg_useAgUi = next === "agui";
        cfg_useAcp = next === "acp";
    }

    function loadWalletForDirectMode() {
        if ((mode === "direct" || mode === "opencode" || mode === "agui") && !walletRequested) {
            walletRequested = true;
            wallet.load();
        }
    }

    onModeChanged: loadWalletForDirectMode()
    Component.onCompleted: loadWalletForDirectMode()

    Store.HelperRunner {
        id: defaultRunner
        helperPath: {
            var path = decodeURIComponent(String(Qt.resolvedUrl("kde_ai_helper.py")).replace(/^file:\/\//, ""));
            return path.endsWith("/contents/ui/kde_ai_helper.py") ? path : "";
        }
    }

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        Config.ModeChooser {
            id: chooser
            objectName: "modeChooser"
            Layout.fillWidth: true
            mode: page.mode
            agUiEnabled: page.agUiEnabled
            acpEnabled: page.acpEnabled
            twinFormLayouts: [openCode, pi, agUi, acp, requests, fallbackForm]
            onChosen: function(next) { page.setMode(next); }
        }

        Config.ProvidersPanel {
            id: providersPanel
            objectName: "providersSection"
            Layout.fillWidth: true
            Layout.maximumWidth: Kirigami.Units.gridUnit * 40
            Layout.alignment: Qt.AlignHCenter
            visible: page.mode === "direct"
            configuration: providersDraft
            wallet: walletDraft
        }

        Config.SettingHelp {
            objectName: "providersHelp"
            visible: page.mode === "direct"
            Layout.fillWidth: true
            Layout.maximumWidth: Kirigami.Units.gridUnit * 40
            Layout.alignment: Qt.AlignHCenter
            text: i18n("A provider is an AI service, or an AI program on your computer. Add one with the web address and key its website gives you (a program on your own computer usually needs none). The default one answers new chats.")
            details: i18n("Picture services for /image (such as AI Horde) have their own list; they never answer chats.")
        }

        Config.LocalServers {
            objectName: "localServers"
            Layout.fillWidth: true
            Layout.maximumWidth: Kirigami.Units.gridUnit * 40
            Layout.alignment: Qt.AlignHCenter
            visible: page.mode === "direct"
            active: page.mode === "direct"
            helper: page.helperRunner
            providers: providersPanel.providers
            busy: providersPanel.editingIndex >= 0
            onUseServer: function(server) {
                var made = LocalServers.providerFor(server);
                providersPanel.skipModelFetch = made.needsKey;
                providersPanel.addFromPreset(made.presetId, made.overrides);
                if (made.needsKey)
                    providersPanel.setStatus(i18n("This server asks for a key. Enter it, then Save; the models are listed after that."), "info");
            }
        }

        Config.RequestOptions {
            id: requests
            objectName: "requestsSection"
            Layout.fillWidth: true
            visible: page.mode === "direct"
        }

        Config.FallbackModels {
            id: fallbackForm
            objectName: "fallbackSection"
            Layout.fillWidth: true
            configuration: providersDraft
            visible: page.mode === "direct" && !!page.configuration && page.configuration.fallbackModelsEnabled === true
        }

        Config.OpenCodeSettings {
            id: openCode
            objectName: "openCodeSection"
            Layout.fillWidth: true
            visible: page.mode === "opencode"
            active: page.mode === "opencode"
            helper: page.helperRunner
            wallet: walletDraft
        }

        Config.PiSettings {
            id: pi
            objectName: "piSection"
            Layout.fillWidth: true
            visible: page.mode === "pi"
            active: page.mode === "pi"
            helper: page.helperRunner
        }

        Config.AgUiSettings {
            id: agUi
            objectName: "agUiSection"
            Layout.fillWidth: true
            visible: page.mode === "agui"
            wallet: walletDraft
        }

        Config.AcpSettings {
            id: acp
            objectName: "acpSection"
            Layout.fillWidth: true
            visible: page.mode === "acp"
            helper: page.helperRunner
        }
    }
}
