// Settings › Schedules › Watches: the list of web-page watches, the add / edit form, Check now, pause and
// remove. The whole section is hidden while "Watch web pages" is off in Settings › Features (a one-line
// note is shown; the saved watches are kept). `/watch <address> …` in the chat leaves its values in a draft
// file (kdeaichat/watch_store.py); this section picks them up when it loads and puts them in the form, and
// never saves them by itself. Changes are a draft (config/WatchDraftService.qml) that the page's Apply/OK
// saves (saveConfig) and Cancel drops.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "WatchDraft.js" as Draft

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

ColumnLayout {
    id: section

    property bool featureOn: false
    property var sessions: []
    // Tests replace the helper: run(command, payload, onDone).
    property var runHelper: null
    property alias service: watchService
    readonly property bool dirty: drafts.dirty

    function saveConfig() {
        drafts.flush();
    }
    readonly property bool editing: editor.visible
    property string editingId: ""

    function openNew(values) {
        section.editingId = "";
        editor.error = "";
        // A new watch writes into no chat until one is picked: from Settings, the "first" chat is just the last one used.
        editor.draft = Draft.fromItem(values || {"chatId": ""});
        editor.visible = true;
    }

    function openItem(item) {
        section.editingId = item.id;
        editor.error = "";
        editor.draft = Draft.fromItem(item);
        editor.visible = true;
    }

    function load() {
        if (!section.featureOn)
            return;
        drafts.refresh();
        drafts.takeDraft(function(draft) {
            if (draft)
                section.openNew(draft);
        });
    }

    function save(values) {
        editor.saving = true;
        var done = function(data) {
            editor.saving = false;
            if (data.ok)
                editor.visible = false;
            else
                editor.error = data.error || i18n("The watch could not be saved.");
        };
        if (section.editingId !== "")
            drafts.update(section.editingId, values, done);
        else
            drafts.add(values, done);
    }

    property bool _ready: false
    spacing: Kirigami.Units.smallSpacing
    onFeatureOnChanged: if (_ready) load()
    Component.onCompleted: {
        _ready = true;
        load();
    }

    WatchService {
        id: watchService
        override: section.runHelper
    }

    WatchDraftService {
        id: drafts
        base: watchService
    }

    Kirigami.Separator {
        Layout.fillWidth: true
    }

    Kirigami.Heading {
        level: 3
        text: i18n("Watch web pages")
    }

    QQC2.Label {
        objectName: "watchesOff"
        Layout.fillWidth: true
        visible: !section.featureOn
        wrapMode: Text.Wrap
        opacity: 0.7
        text: i18n("Watching web pages is off. Turn it on in Settings › Features.")
    }

    ColumnLayout {
        Layout.fillWidth: true
        visible: section.featureOn
        spacing: Kirigami.Units.smallSpacing

        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            opacity: 0.7
            text: i18n("A watch checks a public web page on a schedule, also when the widget is closed, and tells you when it changes, a price drops below your number or a text appears. A failed check is retried later and later (up to a day).")
        }

        RowLayout {
            Layout.fillWidth: true
            visible: !editor.visible
            Item { Layout.fillWidth: true }
            QQC2.Button {
                objectName: "newWatch"
                text: i18n("New watch…")
                icon.name: "list-add"
                onClicked: section.openNew(null)
            }
        }

        WatchEditor {
            id: editor
            visible: false
            Layout.fillWidth: true
            sessions: section.sessions
            onSaveRequested: values => section.save(values)
            onCancelRequested: editor.visible = false
        }

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: text !== ""
            type: Kirigami.MessageType.Error
            text: drafts.error || watchService.error
        }

        Kirigami.PlaceholderMessage {
            objectName: "noWatches"
            Layout.fillWidth: true
            visible: drafts.loaded && drafts.watches.length === 0 && !editor.visible
            icon.name: "view-visible"
            text: i18n("No watches yet")
            explanation: i18n("Add one, or type /watch and an address in a chat.")
        }

        Repeater {
            model: drafts.watches
            delegate: WatchRow {
                required property var modelData
                objectName: "watchRow"
                visible: !editor.visible
                item: modelData
                checking: drafts.checking[modelData.id] === true
                onEditRequested: section.openItem(modelData)
                onRemoveRequested: drafts.remove(modelData.id)
                onCheckRequested: drafts.check(modelData.id)
                onEnabledToggled: on => drafts.update(modelData.id, {"enabled": on})
            }
        }
    }
}
