// Settings › Features: one switch, with a plain explanation, for every optional feature.
//
// The list is config/Features.js (add a feature there, see its header). This page is the only place
// that binds the master switches: the settings pages of the features keep the detailed options and
// show a note while their feature is off. When a feature is off its buttons, shortcuts and
// background work are gone (the rest of the widget reads the same keys).
//
// KRunner, the Dolphin entry, the selection shortcut and the quick-action shortcuts need small files outside the widget. On
// OK/Apply, saveConfig() asks the helper (desktop_sync) to install or remove them, with the
// KRunner word from the Desktop integration page (config/FeatureDraft.js); that page does the
// same, so the result is the same in either order.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami
import "store" as Store
import "config" as Config
import "config/Features.js" as Features
import "config/FeatureDraft.js" as Draft

// i18n() and plasmoid are provided by Plasma at runtime.
// qmllint disable unqualified

KCM.SimpleKCM {
    id: page
    // "Reset this page to defaults…" at the foot of the page.
    footer: Config.ResetPage { settingsPage: page }

    // One line for every entry of Features.js (a page can only save the keys it declares).
    property bool cfg_memoryEnabled: true
    property bool cfg_clickableAnswersEnabled: false
    property bool cfg_sideChatsEnabled: false
    property bool cfg_webFetchEnabled: false
    property bool cfg_voiceTtsEnabled: false
    property bool cfg_sttEnabled: false
    property bool cfg_krunnerEnabled: false
    property bool cfg_dolphinMenuEnabled: false
    property bool cfg_selectionShortcutEnabled: false
    property bool cfg_quickActionsEnabled: false
    property bool cfg_screenshotEnabled: false
    property bool cfg_kdeConnectEnabled: false
    property bool cfg_panelStatusEnabled: true
    property bool cfg_notificationReplyEnabled: false
    property bool cfg_watchesEnabled: false
    property bool cfg_backgroundTasksEnabled: false
    property bool cfg_agUiEnabled: false
    property bool cfg_acpEnabled: false
    property bool cfg_spendingEnabled: false
    property bool cfg_contextRingEnabled: true
    property bool cfg_agentToolsEnabled: false
    property bool cfg_skillsEnabled: false
    property bool cfg_fallbackModelsEnabled: false
    property bool cfg_subAgentsEnabled: false
    property bool cfg_visualsEnabled: true

    // The saved settings (tests pass their own).
    property var configuration: typeof plasmoid !== "undefined" && plasmoid ? plasmoid.configuration : null
    // Runs the helper's commands; tests pass a fake with run(command, payload, onDone).
    property var helperRunner: defaultRunner
    property string errorText: ""
    // The desktop switches as saved, to see what changed.
    property var savedDesktop: ({})
    readonly property var desktopKeys: ["krunnerEnabled", "dolphinMenuEnabled", "selectionShortcutEnabled", "quickActionsEnabled", "screenshotEnabled"]

    // Whether a feature shows for the search text (its title or its full explanation).
    function rowMatches(f) {
        var keys = Features.keyIds(f).map(function(id) { return shortcutKeys.keys(id); });
        return Features.matches(Features.title(f, i18n) + "\n" + Features.fill(i18n(f.explanation), keys), search.text);
    }
    readonly property int matchCount: {
        var n = 0;
        for (var i = 0; i < Features.features.length; i++)
            if (rowMatches(Features.features[i]))
                n++;
        return n;
    }

    function saved(key) {
        return configuration && configuration[key] !== undefined ? configuration[key] === true : (Features.byKey(key) || {"default": false})["default"];
    }

    function desktopSnapshot() {
        var out = {};
        for (let i = 0; i < desktopKeys.length; i++)
            out[desktopKeys[i]] = saved(desktopKeys[i]);
        return out;
    }

    function desktopChanged() {
        for (let i = 0; i < desktopKeys.length; i++) {
            if (page["cfg_" + desktopKeys[i]] !== savedDesktop[desktopKeys[i]])
                return true;
        }
        return false;
    }

    function shareDraft() {
        for (let i = 0; i < desktopKeys.length; i++)
            Draft.set(desktopKeys[i], page["cfg_" + desktopKeys[i]]);
    }

    // Called by Plasma on OK/Apply, before it saves the cfg_ values.
    function saveConfig() {
        shareDraft();
        if (page.cfg_watchesEnabled !== page.saved("watchesEnabled"))   // the timer follows the switch
            helperRunner.run("watch_sync", {"enabled": page.cfg_watchesEnabled}, null);
        if (page.cfg_backgroundTasksEnabled !== page.saved("backgroundTasksEnabled"))   // off stops running tasks
            helperRunner.run("task_sync", {"enabled": page.cfg_backgroundTasksEnabled}, null);
        if (page.cfg_kdeConnectEnabled !== page.saved("kdeConnectEnabled") && !page.cfg_kdeConnectEnabled)   // off: our phone command goes
            helperRunner.run("kdeconnect_commands", {"action": "remove"}, null);
        if (!desktopChanged())
            return;
        var now = {"krunnerEnabled": page.cfg_krunnerEnabled, "dolphinMenuEnabled": page.cfg_dolphinMenuEnabled,
                   "selectionShortcutEnabled": page.cfg_selectionShortcutEnabled,
                   "quickActionsEnabled": page.cfg_quickActionsEnabled,
                   "screenshotEnabled": page.cfg_screenshotEnabled,
                   "krunnerPrefix": configuration && configuration.krunnerPrefix ? configuration.krunnerPrefix : "ai"};
        var payload = Draft.desktopPayload(now, savedDesktop.krunnerEnabled !== page.cfg_krunnerEnabled);
        helperRunner.run("desktop_sync", payload, function(stdout, exitCode, stderr) { page.takeStatus(stdout); });
        savedDesktop = Object.assign({}, now);
    }

    function takeStatus(stdout) {
        try {
            const data = JSON.parse(String(stdout).trim().split("\n").pop());
            page.errorText = data.errors && data.errors.length > 0 ? data.errors.join(" ") : "";
        } catch (e) {
            page.errorText = i18n("Could not set this up. Try again.");
        }
    }

    // Cancel or close: what this page shared is dropped, the next dialog starts from the saved settings.
    // Every switch's key, not only the desktop ones: a switch writes its key on click (stress test tst_stress_features).
    Component.onDestruction: Draft.forget(desktopKeys.concat(Features.features.map(function(f) { return f.key; })))

    Component.onCompleted: {
        savedDesktop = desktopSnapshot();
        shareDraft();
    }

    Store.HelperRunner {
        id: defaultRunner
        helperPath: {
            var path = decodeURIComponent(String(Qt.resolvedUrl("kde_ai_helper.py")).replace(/^file:\/\//, ""));
            return path.endsWith("/contents/ui/kde_ai_helper.py") ? path : "";
        }
    }

    // The keys the desktop shortcuts have now (the explanations name them); Plasma owns them.
    Config.DesktopKeys {
        id: shortcutKeys
        runner: page.helperRunner
    }

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            opacity: 0.75
            text: i18n("Turn features on or off here. A feature that is off adds nothing to the chat: no buttons, no shortcuts and nothing running in the background. The options of each feature are on its own page.")
        }

        QQC2.Label {
            objectName: "featuresModesNote"
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            opacity: 0.75
            text: i18n("Features marked “Direct chats only” don't apply to OpenCode and Pi chats: those use OpenCode's or Pi's own tools, skills, MCP servers, extensions and permissions, set up in OpenCode or Pi. With their default settings they may change files in the chat's folder without asking.")
        }

        Kirigami.InlineMessage {
            objectName: "featuresError"
            Layout.fillWidth: true
            visible: page.errorText !== ""
            type: Kirigami.MessageType.Error
            text: page.errorText
        }

        Kirigami.SearchField {
            id: search
            objectName: "featuresSearch"
            Layout.fillWidth: true
            placeholderText: i18n("Search features")
            Accessible.name: i18n("Search features")
            Keys.onEscapePressed: text = ""
        }

        QQC2.Label {
            objectName: "featuresNoMatch"
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            opacity: 0.75
            visible: search.text.trim() !== "" && page.matchCount === 0
            text: i18n("No feature matches “%1”.", search.text.trim())
        }

        // Plain columns, no Kirigami.FormLayout: a Repeater directly in a FormLayout makes its layout
        // log TypeErrors, and the rows here are built from the registry.
        Repeater {
            model: Features.usedGroups()

            delegate: ColumnLayout {
                id: groupColumn
                required property var modelData
                readonly property var rowItems: Features.inGroup(groupColumn.modelData.id)
                // Hidden when the search leaves none of its rows.
                visible: rowItems.some(function(f) { return page.rowMatches(f); })
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                Kirigami.Heading {
                    objectName: "featureGroup-" + groupColumn.modelData.id
                    level: 3
                    text: i18n(groupColumn.modelData.title)
                }

                Kirigami.Separator {
                    Layout.fillWidth: true
                }

                Repeater {
                    model: groupColumn.rowItems

                    delegate: ColumnLayout {
                        id: row
                        required property var modelData
                        objectName: "feature-" + row.modelData.id
                        visible: page.rowMatches(row.modelData)
                        // The keys in use of this feature's shortcuts (none for most).
                        readonly property var keyTexts: Features.keyIds(row.modelData).map(function(id) { return shortcutKeys.keys(id); })
                        // [first sentence, the rest]: the rest is folded behind "More…".
                        readonly property var parts: Features.splitFirst(Features.fill(i18n(row.modelData.explanation), row.keyTexts))
                        property bool expanded: false
                        spacing: Kirigami.Units.smallSpacing

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Kirigami.Units.smallSpacing

                            QQC2.Switch {
                                objectName: "featureSwitch-" + row.modelData.id
                                Layout.fillWidth: true
                                text: Features.title(row.modelData, i18n)
                                checked: page["cfg_" + row.modelData.key] === true
                                onToggled: {
                                    page["cfg_" + row.modelData.key] = checked;
                                    Draft.set(row.modelData.key, checked);
                                }
                            }

                            QQC2.Label {
                                objectName: "featureDirectOnly-" + row.modelData.id
                                visible: row.modelData.directOnly === true
                                text: i18n("Direct chats only")
                                font: Kirigami.Theme.smallFont
                                color: Kirigami.Theme.textColor
                                opacity: 0.6
                            }
                        }

                        Config.SettingHelp {
                            objectName: "featureHelp-" + row.modelData.id
                            text: row.parts[0]
                            details: row.parts[1]
                            detailsTooltip: false
                        }

                        QQC2.Label {
                            objectName: "featureMore-" + row.modelData.id
                            // Also while searching, so a match in the folded part is seen.
                            visible: (row.expanded || search.text.trim() !== "") && row.parts[1] !== ""
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            font: Kirigami.Theme.smallFont
                            text: row.parts[1]
                        }

                        RowLayout {
                            objectName: "featureKeys-" + row.modelData.id
                            visible: row.keyTexts.length > 0
                            spacing: Kirigami.Units.smallSpacing

                            QQC2.Label {
                                objectName: "featureKeysText-" + row.modelData.id
                                text: i18n("Key in use: %1", Features.keyLabel(row.keyTexts))
                                font: Kirigami.Theme.smallFont
                            }

                            QQC2.Button {
                                objectName: "featureKeysChange-" + row.modelData.id
                                text: i18n("Change…")
                                icon.name: "configure-shortcuts"
                                Accessible.name: i18n("Change the key of: %1", i18n(row.modelData.title))
                                onClicked: shortcutKeys.openSettings()
                            }
                        }

                        QQC2.Label {
                            objectName: "featurePage-" + row.modelData.id
                            visible: row.expanded
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            font: Kirigami.Theme.smallFont
                            opacity: 0.7
                            text: i18n("More options: Settings › %1", i18n(row.modelData.page))
                        }

                        QQC2.Button {
                            objectName: "featureToggle-" + row.modelData.id
                            flat: true
                            text: row.expanded ? i18n("Less") : i18n("More…")
                            font: Kirigami.Theme.smallFont
                            Accessible.name: row.expanded ? i18n("Show less about: %1", i18n(row.modelData.title)) : i18n("Show more about: %1", i18n(row.modelData.title))
                            onClicked: row.expanded = !row.expanded
                        }
                    }
                }
            }
        }
    }
}
