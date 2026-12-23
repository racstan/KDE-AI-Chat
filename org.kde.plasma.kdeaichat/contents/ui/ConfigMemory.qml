// Settings › Memory: memory on or off for every chat (memoryEnabled, a
// plain setting saved on Apply), and the memories themselves: search, filter,
// add, edit, pin, turn on or off, delete (with Undo).
//
// The memories are never settings (no cfg_ property): they live in the
// helper's memory.json. Changes here are a draft (config/MemoryDraft.qml)
// that Apply or OK saves (saveConfig) and Cancel drops; unsavedChanges lights
// up Apply. The saved list comes from a store/MemoryStore.qml. Chat and project names for "where it
// applies" are read from this widget's chats folder (store/ChatStore.qml);
// a memory of a chat or project that isn't found shows as "One chat" /
// "One project".
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtCore
import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami
import "store" as Store
import "config" as Config
import "config/MemoryList.js" as MemoryList

// i18n() and plasmoid are provided by Plasma at runtime.
// qmllint disable unqualified

KCM.SimpleKCM {
    id: page
    // "Reset this page to defaults…" at the foot of the page.
    footer: Config.ResetPage { settingsPage: page }

    // The master switch is in Settings › Features; here it is only read.
    property bool memoryOn: plasmoidObject ? plasmoidObject.configuration.memoryEnabled !== false : true
    // Characters of memories sent with a message; 0 = no limit.
    property int cfg_memoryBudget: 2000

    readonly property var plasmoidObject: typeof plasmoid !== "undefined" ? plasmoid : null
    // Runs the helper's commands; a property so a test can pass a fake.
    property var helperRunner: defaultRunner
    // {chatId: title} and {projectId: name}; filled from the chats folder
    // unless a test sets them.
    property var chatTitles: null
    property var projectNames: null

    property string query: ""
    property string filter: "any"
    // The memories deleted since the Undo note showed (all of them come back with Undo; stress finding 30).
    property var lastDeleted: []

    readonly property var shown: MemoryList.visible(draft.list, query, filter, function(m) { return page.scopeText(m); })
    readonly property var offIds: MemoryList.disabledIds(draft.list)
    readonly property bool unsavedChanges: draft.dirty

    // Plasma calls this on Apply/OK, before it saves cfg_memoryBudget.
    function saveConfig() {
        draft.flush();
    }

    function scopeText(m) {
        var title = m.scope === "chat" ? (chatTitles || {})[m.chatId] : "";
        var name = m.scope === "project" ? (projectNames || {})[m.projectId] : "";
        if (m.scope === "chat")
            return title ? i18n("Chat “%1”", title) : i18n("One chat");
        if (m.scope === "project")
            return name ? i18n("Project “%1”", name) : i18n("One project");
        return i18n("All chats");
    }

    function addMemory() {
        var text = addField.text.trim();
        if (text === "")
            return;
        draft.add({"text": text, "scope": "all"}, function(ok) {
            if (ok)
                addField.text = "";
        });
    }

    function removeMemory(m) {
        lastDeleted = lastDeleted.concat([m]);
        undoTimer.restart();
        draft.remove(m.id, null);
    }

    // Undo is offered for a while after a delete.
    Timer {
        id: undoTimer
        interval: 15000
        onTriggered: page.lastDeleted = []
    }

    function undoDelete() {
        var list = lastDeleted;
        lastDeleted = [];
        if (list.length > 0)
            draft.restore(list, null);
    }

    // A budget saved outside the box's range is saved as the box shows it (0 or less = no limit).
    onCfg_memoryBudgetChanged: {
        if (cfg_memoryBudget > 0 && (cfg_memoryBudget < 200 || cfg_memoryBudget > 1000000))
            cfg_memoryBudget = Math.min(1000000, Math.max(200, cfg_memoryBudget));
    }

    function turnAllOn() {
        offIds.forEach(function(id) { draft.setEnabled(id, true, null); });
    }

    Config.MemoryDraft {
        id: draft
        store: savedMemories
    }

    Store.MemoryStore {
        id: savedMemories
        runHelper: function(command, payload, onDone) { page.helperRunner.run(command, payload, onDone); }
    }

    Store.HelperRunner {
        id: defaultRunner
        helperPath: {
            var path = decodeURIComponent(String(Qt.resolvedUrl("kde_ai_helper.py")).replace(/^file:\/\//, ""));
            return path.endsWith("/contents/ui/kde_ai_helper.py") ? path : "";
        }
    }

    // Only for reading the chat and project names.
    readonly property Store.ChatStore chatIndex: Store.ChatStore {
        directory: page.plasmoidObject && String(page.plasmoidObject.id) !== ""
            ? decodeURIComponent(String(StandardPaths.writableLocation(StandardPaths.GenericDataLocation)).replace(/^file:\/\//, ""))
              + "/kdeaichat/chats/applet-" + page.plasmoidObject.id
            : ""
    }

    Component.onCompleted: {
        if (chatTitles === null)
            chatTitles = MemoryList.chatTitles(page.chatIndex.indexJson());
        if (projectNames === null)
            projectNames = MemoryList.projectNames(page.chatIndex.loadProjects());
        savedMemories.load(null);
    }

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        Kirigami.InlineMessage {
            objectName: "memoryOffNote"
            Layout.fillWidth: true
            visible: !page.memoryOn
            text: i18n("Memory is off. Turn it on in Settings › Features. Your notes are kept.")
        }

        Kirigami.FormLayout {
            Layout.fillWidth: true

            RowLayout {
                Kirigami.FormData.label: i18n("Send per message:")
                enabled: page.memoryOn

                QQC2.SpinBox {
                    wheelEnabled: false // the wheel scrolls the page, never changes the number (stress finding 6)
                    Accessible.name: i18n("Send per message")
                    id: budgetSpin
                    objectName: "memoryBudgetSpin"
                    from: 200
                    to: 1000000
                    stepSize: 500
                    editable: true
                    enabled: page.cfg_memoryBudget > 0
                    value: page.cfg_memoryBudget > 0 ? page.cfg_memoryBudget : 2000
                    onValueModified: page.cfg_memoryBudget = value
                }
                QQC2.Label {
                    text: i18n("characters")
                }
                QQC2.CheckBox {
                    objectName: "memoryNoLimitCheck"
                    text: i18n("No limit")
                    checked: page.cfg_memoryBudget <= 0
                    onToggled: page.cfg_memoryBudget = checked ? 0 : budgetSpin.value
                }
            }

            Config.SettingHelp {
                text: i18n("The most memory text added to one message (a character is a letter, digit or space). A lower number keeps requests small and cheap; a higher one lets more memories through.")
                details: i18n("Pinned memories go first, then the ones that best fit your message, until this many characters are used. \"No limit\" sends every pinned memory and every one that fits.")
            }
        }

        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            opacity: 0.75
            text: i18n("Memories are notes you ask the assistant to keep. Only the ones that fit what you ask go with a message, with pinned ones and the ones already used in that chat. Save one with Remember under a message or /remember.")
        }

        Kirigami.InlineMessage {
            objectName: "memoryOffMessage"
            Layout.fillWidth: true
            visible: page.offIds.length > 0
            type: Kirigami.MessageType.Information
            text: i18np("1 memory is turned off and is never sent. Memories brought over from the old version start off.",
                        "%1 memories are turned off and are never sent. Memories brought over from the old version start off.", page.offIds.length)
            actions: [
                Kirigami.Action {
                    text: i18n("Turn on all")
                    icon.name: "checkmark"
                    onTriggered: page.turnAllOn()
                }
            ]
        }

        Kirigami.InlineMessage {
            objectName: "memoryDeletedMessage"
            Layout.fillWidth: true
            visible: page.lastDeleted.length > 0
            type: Kirigami.MessageType.Positive
            text: i18np("Memory deleted.", "%1 memories deleted.", page.lastDeleted.length)
            actions: [
                Kirigami.Action {
                    text: i18n("Undo")
                    icon.name: "edit-undo"
                    onTriggered: page.undoDelete()
                }
            ]
        }

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: savedMemories.lastError !== ""
            type: Kirigami.MessageType.Error
            text: i18n("The last change could not be saved: %1", savedMemories.lastError)
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            QQC2.TextField {
                Accessible.name: placeholderText
                id: addField
                objectName: "memoryAddField"
                Layout.fillWidth: true
                // While Memory is off a note can still be added; it says it waits (stress finding 13).
                placeholderText: page.memoryOn ? i18n("Add a memory for all chats…") : i18n("Add a memory (used once Memory is on)…")
                maximumLength: 4000
                // Enter is used here even when nothing is done, so it never presses the dialog's OK (stress finding 12).
                Keys.onPressed: function(event) { if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { accepted(); event.accepted = true; } }
                onAccepted: page.addMemory()
            }
            QQC2.Button {
                objectName: "memoryAddButton"
                text: i18n("Add")
                icon.name: "list-add"
                enabled: addField.text.trim() !== ""
                onClicked: page.addMemory()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            Kirigami.SearchField {
                Accessible.name: i18n("Search memories")
                objectName: "memorySearch"
                // Enter only searches; it never presses the dialog's OK (stress finding 12).
                Keys.onPressed: function(event) { if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) event.accepted = true; }
                Layout.fillWidth: true
                onTextChanged: page.query = text
            }
            QQC2.ComboBox {
                Accessible.name: i18n("Filter memories")
                objectName: "memoryFilter"
                textRole: "text"
                valueRole: "value"
                model: [
                    {"text": i18n("All memories"), "value": "any"},
                    {"text": i18n("For all chats"), "value": "all"},
                    {"text": i18n("For a project"), "value": "project"},
                    {"text": i18n("For one chat"), "value": "chat"},
                    {"text": i18n("Turned off"), "value": "off"}
                ]
                onActivated: page.filter = currentValue
            }
        }

        QQC2.Label {
            objectName: "memoryEmpty"
            Layout.fillWidth: true
            visible: page.shown.length === 0
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            opacity: 0.7
            text: !savedMemories.loaded ? i18n("Loading…")
                : draft.list.length === 0 ? i18n("No memories yet.") : i18n("No memories match.")
        }

        Repeater {
            model: page.shown

            delegate: ColumnLayout {
                id: item
                required property var modelData
                required property int index
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                Kirigami.Separator {
                    Layout.fillWidth: true
                    visible: item.index > 0
                }
                Config.MemoryRow {
                    Layout.fillWidth: true
                    memory: item.modelData
                    scopeText: page.scopeText(item.modelData)
                    onToggleEnabled: function(on) { draft.setEnabled(item.modelData.id, on, null); }
                    onTogglePinned: function(on) { draft.setPinned(item.modelData.id, on, null); }
                    onSaveText: function(text) { draft.update(item.modelData.id, {"text": text}, null); }
                    onRemove: page.removeMemory(item.modelData)
                }
            }
        }
    }
}
