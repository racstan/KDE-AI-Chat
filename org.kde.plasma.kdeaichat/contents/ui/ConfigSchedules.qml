// Settings › Schedules: messages sent into a chat at set times, even with the
// widget closed (each schedule is a systemd user timer that runs the prompt in
// the background). Each schedule has its own on/off switch, editor
// (ScheduleDialog.qml) and history. There is no global switch. Nothing is a
// cfg_ setting: changes are a draft (config/ScheduleDraftService.qml) that
// Apply or OK saves (saveConfig) and Cancel drops; unsavedChanges lights up Apply.
import QtQuick
import QtCore
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami
import "config" as Config
import "config/ScheduleDraft.js" as Draft
import "store" as Store

// i18n() and plasmoid are provided by Plasma at runtime.
// qmllint disable unqualified

KCM.SimpleKCM {
    id: page

    readonly property var plasmoidObject: typeof plasmoid !== "undefined" ? plasmoid : null
    readonly property var configuration: plasmoidObject ? plasmoidObject.configuration : null
    // Tests replace the helper (run(command, payload, onDone)) and the network.
    property var runHelper: null
    property var xhrFactory: null
    // store/Wallet.qml, read only when "Describe when" needs a key; tests replace it.
    property var wallet: walletStore

    // The switch is in Settings › Features; here it is only read (the Watches section shows a note while it is off).
    property bool watchesOn: configuration ? configuration.watchesEnabled === true : false

    // "list", "edit" or "history".
    property string view: "list"
    property var historyItem: null
    property var historyState: null

    readonly property string dataDir: decodeURIComponent(String(StandardPaths.writableLocation(
        StandardPaths.GenericDataLocation)).replace(/^file:\/\//, "")) + "/kdeaichat"
    readonly property var sessions: {
        const raw = chatIndex.indexJson() || (configuration ? (configuration.chatSessionsJson || "[]") : "[]");
        try {
            const list = JSON.parse(raw);
            return Array.isArray(list) ? list : [];
        } catch (e) {
            return [];
        }
    }

    readonly property bool unsavedChanges: drafts.dirty || watches.dirty

    // Plasma calls this on Apply/OK.
    function saveConfig() {
        drafts.flush();
        watches.saveConfig();
    }

    function edit(item) {
        if (item)
            dialog.openItem(item);
        else
            dialog.openNew(Draft.chatChoices(sessions, "").length ? Draft.chatChoices(sessions, "")[0].id : "");
        view = "edit";
    }

    function showHistory(item) {
        historyItem = item;
        historyState = null;
        view = "history";
        scheduleService.history(item.id, function(result) {
            page.historyState = result.ok ? result.runState : {"history": [], "runCount": 0};
        });
    }

    Store.ChatStore {
        id: chatIndex
        directory: page.plasmoidObject && String(page.plasmoidObject.id) ? page.dataDir + "/chats/applet-" + page.plasmoidObject.id : ""
    }

    Store.Wallet {
        id: walletStore
    }

    Config.ScheduleService {
        id: scheduleService
        Component.onCompleted: {
            if (page.runHelper)
                run = page.runHelper;
            refresh();
        }
    }

    Config.ScheduleDraftService {
        id: drafts
        base: scheduleService
    }

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        ScheduleDialog {
            id: dialog
            visible: page.view === "edit"
            Layout.fillWidth: true
            service: drafts
            saveText: i18n("Done")
            sessions: page.sessions
            configuration: page.configuration
            wallet: page.wallet
            xhrFactory: page.xhrFactory
            onClosed: page.view = "list"
        }

        Config.ScheduleHistory {
            visible: page.view === "history"
            Layout.fillWidth: true
            title: page.historyItem ? page.historyItem.name : ""
            runState: page.historyState
            onCloseRequested: page.view = "list"
        }

        ColumnLayout {
            visible: page.view === "list"
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                QQC2.Button {
                    objectName: "newSchedule"
                    text: i18n("New schedule…")
                    icon.name: "list-add"
                    onClicked: page.edit(null)
                }
            }

            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                opacity: 0.7
                text: i18n("Schedules send their message into the chat at the set times, also when the widget is closed, while you are logged in. The answer appears in the chat, with a notification if you want one.")
            }

            Kirigami.InlineMessage {
                Layout.fillWidth: true
                visible: text !== ""
                type: Kirigami.MessageType.Error
                text: drafts.error || scheduleService.error
            }

            Kirigami.InlineMessage {
                objectName: "migrationError"
                Layout.fillWidth: true
                visible: scheduleService.migrationError !== ""
                type: Kirigami.MessageType.Warning
                text: i18n("Your old schedules could not be brought over, so they are not running. The old file was not changed. Reason: %1", scheduleService.migrationError)
            }

            Kirigami.PlaceholderMessage {
                objectName: "noSchedules"
                Layout.fillWidth: true
                visible: scheduleService.loaded && drafts.schedules.length === 0
                icon.name: "view-calendar"
                text: i18n("No schedules yet")
                explanation: i18n("A schedule sends a message into a chat at set times, e.g. “Fetch the latest news” every weekday at 09:00.")
            }

            Repeater {
                model: drafts.schedules
                delegate: Config.ScheduleRow {
                    required property var modelData
                    objectName: "scheduleRow"
                    item: modelData
                    chatTitle: Draft.chatTitle(page.sessions, modelData.chatId)
                    onEditRequested: page.edit(modelData)
                    onHistoryRequested: page.showHistory(modelData)
                    onDeleteRequested: drafts.remove(modelData.id)
                    onEnabledToggled: on => drafts.setEnabled(modelData, on)
                }
            }

            Config.WatchesSection {
                id: watches
                objectName: "watchesSection"
                Layout.fillWidth: true
                Layout.topMargin: Kirigami.Units.largeSpacing
                featureOn: page.watchesOn
                sessions: page.sessions
                runHelper: page.runHelper
            }
        }
    }
}
