// Settings › Desktop integration: ask the widget from KRunner, from Dolphin and about selected text, and the
// five quick actions on selected text (Meta+Alt+1 … 5).
//
// They need small files outside the widget (a KRunner plugin, a Dolphin menu entry, shortcuts), so they are
// opt-in. The four switches are on the Features page (config/Features.js); this page keeps the KRunner word
// and tells which ones are off. On OK/Apply, saveConfig() asks the helper (desktop_sync) to install the files
// of the switches that are on and to remove those of the switches that are off, with the switches as the
// Features page has them (config/FeatureDraft.js); the Features page does the same, so it works in either
// order. Nothing here holds a secret; the helper only ever touches its own files (see
// kdeaichat/desktop_integration.py).
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami
import "store" as Store
import "config" as Config
import "config/FeatureDraft.js" as Draft

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

KCM.SimpleKCM {
    id: page
    // "Reset this page to defaults…" at the foot of the page.
    footer: Config.ResetPage { settingsPage: page }

    property alias cfg_krunnerPrefix: prefixField.text
    property alias cfg_quickActionsJson: actionsEditor.value
    // The saved switches (set on the Features page); here they are only read.
    readonly property var configuration: typeof plasmoid !== "undefined" && plasmoid ? plasmoid.configuration : null
    property bool krunnerOn: configuration ? configuration.krunnerEnabled === true : false
    property bool dolphinOn: configuration ? configuration.dolphinMenuEnabled === true : false
    property bool selectionOn: configuration ? configuration.selectionShortcutEnabled === true : false
    property bool actionsOn: configuration ? configuration.quickActionsEnabled === true : false
    property bool screenshotOn: configuration ? configuration.screenshotEnabled === true : false
    property bool kdeConnectOn: configuration ? configuration.kdeConnectEnabled === true : false

    // Runs the helper's commands; tests pass a fake with run(command, payload, onDone).
    property var helperRunner: defaultRunner
    // What the last desktop_sync/desktop_status said (null until it arrives).
    property var status: null
    property string errorText: ""
    // The prefix as the runner will use it: one word, no spaces.
    readonly property string cleanPrefix: Draft.cleanPrefix(prefixField.text)
    readonly property bool prefixValid: String(prefixField.text).trim() === "" || String(prefixField.text).trim() === cleanPrefix

    // Called by Plasma on OK/Apply, before it saves the cfg_ values.
    function saveConfig() {
        // A word KRunner cannot use is not saved as typed: the box shows the word in use.
        if (String(prefixField.text).trim() !== "")
            prefixField.text = cleanPrefix;
        Draft.set("krunnerPrefix", cleanPrefix);
        var krunner = Draft.get("krunnerEnabled", page.krunnerOn) === true;
        helperRunner.run("desktop_sync", Draft.desktopPayload({"krunnerEnabled": page.krunnerOn, "dolphinMenuEnabled": page.dolphinOn,
                                                              "selectionShortcutEnabled": page.selectionOn, "quickActionsEnabled": page.actionsOn, "screenshotEnabled": page.screenshotOn,
                                                              "krunnerPrefix": cleanPrefix},
                                                             status === null || status.krunner !== krunner),
                         function(stdout, exitCode, stderr) { page.takeStatus(stdout); });
    }

    function takeStatus(stdout) {
        try {
            const data = JSON.parse(String(stdout).trim().split("\n").pop());
            page.status = data;
            page.errorText = data.errors && data.errors.length > 0 ? data.errors.join(" ") : "";
        } catch (e) {
            page.errorText = i18n("Could not set this up. Try again.");
        }
    }

    // The keys of the desktop shortcuts now (Plasma owns them; "Change…" opens its Shortcuts page).
    readonly property var shortcutRows: {
        var rows = [];
        if (page.selectionOn)
            rows.push({"id": "selection", "name": i18n("Ask about selected text")});
        if (page.screenshotOn)
            rows.push({"id": "screenshot", "name": i18n("Ask about my screen")});
        if (page.actionsOn) {
            for (let n = 1; n <= 5; n++)
                rows.push({"id": "action" + n, "name": i18n("Quick action %1", n)});
        }
        return rows;
    }

    // Cancel or close: the KRunner word shared with the Features page is dropped.
    Component.onDestruction: Draft.forget(["krunnerPrefix"])

    onCleanPrefixChanged: Draft.set("krunnerPrefix", cleanPrefix)

    Component.onCompleted: {
        // A saved word that cannot be used shows (and is saved as) the word in use.
        if (String(prefixField.text).trim() !== "" && !prefixValid)
            prefixField.text = cleanPrefix;
        helperRunner.run("desktop_status", {}, function(stdout) { page.takeStatus(stdout); });
    }

    Store.HelperRunner {
        id: defaultRunner
        helperPath: {
            var path = decodeURIComponent(String(Qt.resolvedUrl("kde_ai_helper.py")).replace(/^file:\/\//, ""));
            return path.endsWith("/contents/ui/kde_ai_helper.py") ? path : "";
        }
    }

    Config.DesktopKeys {
        id: liveKeys
        runner: page.helperRunner
    }

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            opacity: 0.75
            text: i18n("Ask KDE AI Chat from other places on your desktop. These add small files outside the widget, so all are off until you turn them on in Settings › Features, and the files are removed again when you turn them off. The widget has to be on your panel or desktop to receive the question. Turn these off before you remove the widget, or the files stay behind.")
        }

        Kirigami.InlineMessage {
            objectName: "desktopError"
            Layout.fillWidth: true
            visible: page.errorText !== ""
            type: Kirigami.MessageType.Error
            text: page.errorText
        }

        Kirigami.FormLayout {
            Layout.fillWidth: true

            Kirigami.InlineMessage {
                objectName: "krunnerOffNote"
                Kirigami.FormData.label: i18n("KRunner:")
                Layout.fillWidth: true
                visible: !page.krunnerOn
                text: i18n("Asking from KRunner is off. Turn it on in Settings › Features.")
            }

            QQC2.TextField {
                Accessible.name: Kirigami.FormData.label
                id: prefixField
                objectName: "krunnerPrefix"
                Kirigami.FormData.label: i18n("Word to type first:")
                enabled: page.krunnerOn
                maximumLength: 24
                placeholderText: "ai"
                Layout.preferredWidth: Kirigami.Units.gridUnit * 8
            }

            Config.SettingHelp {
                text: page.prefixValid ? i18n("KRunner only offers to ask KDE AI Chat when what you type starts with this word and a space. Use one short word with no spaces.")
                                       : i18n("Use one word without spaces. “%1” will be used instead.", page.cleanPrefix)
            }

            Kirigami.InlineMessage {
                objectName: "dolphinOffNote"
                Kirigami.FormData.label: i18n("Dolphin:")
                Layout.fillWidth: true
                visible: !page.dolphinOn
                text: i18n("The Dolphin menu entry is off. Turn it on in Settings › Features.")
            }

            Kirigami.InlineMessage {
                objectName: "selectionOffNote"
                Kirigami.FormData.label: i18n("Selected text:")
                Layout.fillWidth: true
                visible: !page.selectionOn
                text: i18n("The selected-text shortcut is off. Turn it on in Settings › Features.")
            }
        }

        QQC2.Label {
            objectName: "desktopStatus"
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            opacity: 0.75
            visible: page.status !== null
            text: page.status === null ? "" : i18n("Installed now: KRunner %1, Dolphin %2, shortcut %3, quick actions %4.",
                  page.status.krunner ? i18n("yes") : i18n("no"), page.status.dolphin ? i18n("yes") : i18n("no"),
                  page.status.selection ? i18n("yes") : i18n("no"), page.status.actions ? i18n("yes") : i18n("no"))
        }

        Kirigami.Heading {
            level: 3
            text: i18n("Shortcuts")
        }

        Kirigami.Separator {
            Layout.fillWidth: true
        }

        QQC2.Label {
            objectName: "shortcutsIntro"
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            opacity: 0.75
            text: page.shortcutRows.length > 0 ? i18n("These keys work in any app. KDE keeps them, so they are changed in System Settings › Shortcuts; the keys shown here are the ones in use now.")
                                               : i18n("The shortcuts of the features you turn on in Settings › Features are listed here, with their keys.")
        }

        Repeater {
            model: page.shortcutRows

            delegate: RowLayout {
                id: keyRow
                required property var modelData
                Layout.fillWidth: true
                spacing: Kirigami.Units.largeSpacing

                QQC2.Label {
                    text: keyRow.modelData.name
                    Layout.fillWidth: true
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 12
                    elide: Text.ElideRight
                }

                QQC2.Label {
                    objectName: "shortcutKey-" + keyRow.modelData.id
                    text: liveKeys.keys(keyRow.modelData.id)
                    font.bold: true
                }

                QQC2.Button {
                    objectName: "shortcutChange-" + keyRow.modelData.id
                    text: i18n("Change…")
                    icon.name: "configure-shortcuts"
                    Accessible.name: i18n("Change the key of: %1", keyRow.modelData.name)
                    onClicked: liveKeys.openSettings()
                }
            }
        }

        Kirigami.Heading {
            level: 3
            text: i18n("Actions")
        }

        Kirigami.Separator {
            Layout.fillWidth: true
        }

        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            opacity: 0.75
            text: i18n("Select text in any app and press the key of an action (%1 to %2 now) to run it on the text. The selected text is sent to the AI provider you set up, and nothing else is kept. “Copy the result” puts the answer on the clipboard and tells you; paste it yourself with Ctrl+V. “Show in a new chat” opens the chat with the question and the answer. The keys can be changed in System Settings › Shortcuts.", liveKeys.keys("action1"), liveKeys.keys("action5"))
        }

        Kirigami.InlineMessage {
            objectName: "actionsOffNote"
            Layout.fillWidth: true
            visible: !page.actionsOn
            text: i18n("Quick actions are off. Turn them on in Settings › Features.")
        }

        Config.QuickActionsEditor {
            id: actionsEditor
            objectName: "actionsEditor"
            Layout.fillWidth: true
            active: page.actionsOn
            shortcutKeys: liveKeys
        }

        Config.KdeConnectSetup {
            id: kdeConnectSetup
            objectName: "kdeConnectSetup"
            Layout.fillWidth: true
            active: page.kdeConnectOn
            runner: page.helperRunner
        }
    }
}
