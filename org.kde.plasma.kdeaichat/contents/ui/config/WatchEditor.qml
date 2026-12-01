// The form for one watch: name, address, what to wait for (page changes / price below / text appears),
// how often, which chat gets a line, and whether to notify. Save and Cancel. The helper checks the values
// again (kdeaichat/watch_store.py) and its sentence is shown when it refuses. The form is a FormLayout
// of single fields only; no Repeater is inside it.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "WatchDraft.js" as Draft

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

ColumnLayout {
    id: editor

    property var draft: Draft.blank("")
    property var sessions: []
    property string error: ""
    property bool saving: false
    readonly property var chats: {
        var out = [];
        (sessions || []).forEach(function(s) {
            if (s && s.value && !s.archived && String(s.value).indexOf("s-incognito-") !== 0)
                out.push({"id": String(s.value), "title": String(s.text || "").trim() || i18n("New Chat")});
        });
        return out;
    }
    readonly property string missing: Draft.problem(draft)

    signal saveRequested(var values)
    signal cancelRequested()

    function set(key, value) {
        var next = Object.assign({}, editor.draft);
        next[key] = value;
        editor.draft = next;
    }

    function chatNames() {
        return [i18n("No chat: notify only")].concat(editor.chats.map(function(c) { return c.title; }));
    }

    spacing: Kirigami.Units.smallSpacing

    Kirigami.FormLayout {
        Layout.fillWidth: true

        QQC2.TextField {
            objectName: "watchNameField"
            Kirigami.FormData.label: i18n("Name:")
            Layout.fillWidth: true
            placeholderText: i18n("Headphones price")
            text: editor.draft.name
            onTextEdited: editor.set("name", text)
        }
        QQC2.TextField {
            objectName: "watchUrlField"
            Kirigami.FormData.label: i18n("Web address:")
            Layout.fillWidth: true
            placeholderText: "https://"
            inputMethodHints: Qt.ImhUrlCharactersOnly
            text: editor.draft.url
            onTextEdited: editor.set("url", text)
        }
        QQC2.ComboBox {
            objectName: "watchKindField"
            Kirigami.FormData.label: i18n("Tell me when:")
            Layout.fillWidth: true
            model: [i18n("The page changes"), i18n("A price drops below…"), i18n("A text appears…")]
            currentIndex: Math.max(0, Draft.KINDS.indexOf(editor.draft.kind))
            onActivated: index => editor.set("kind", Draft.KINDS[index])
        }
        QQC2.TextField {
            objectName: "watchThresholdField"
            Kirigami.FormData.label: i18n("Price below:")
            Layout.fillWidth: true
            visible: editor.draft.kind === "below"
            placeholderText: "80"
            inputMethodHints: Qt.ImhFormattedNumbersOnly
            text: editor.draft.threshold
            onTextEdited: editor.set("threshold", text)
        }
        QQC2.TextField {
            objectName: "watchAnchorField"
            Kirigami.FormData.label: i18n("Price is after the text:")
            Layout.fillWidth: true
            visible: editor.draft.kind === "below"
            placeholderText: i18n("Optional, for example “Price”. Without it the first price on the page is used.")
            text: editor.draft.anchor
            onTextEdited: editor.set("anchor", text)
        }
        QQC2.TextField {
            objectName: "watchNeedleField"
            Kirigami.FormData.label: i18n("Text:")
            Layout.fillWidth: true
            visible: editor.draft.kind === "appears"
            placeholderText: i18n("in stock")
            text: editor.draft.needle
            onTextEdited: editor.set("needle", text)
        }
        QQC2.ComboBox {
            objectName: "watchIntervalField"
            Kirigami.FormData.label: i18n("Check every:")
            Layout.fillWidth: true
            model: Draft.INTERVALS.map(function(i) { return i18n(i.label); })
            currentIndex: Draft.intervalIndex(editor.draft.intervalMinutes)
            onActivated: index => editor.set("intervalMinutes", Draft.INTERVALS[index].minutes)
        }
        QQC2.ComboBox {
            objectName: "watchChatField"
            Kirigami.FormData.label: i18n("Write a line in:")
            Layout.fillWidth: true
            model: editor.chatNames()
            currentIndex: Draft.chatIndex(editor.chats, editor.draft.chatId)
            onActivated: index => editor.set("chatId", index === 0 ? "" : editor.chats[index - 1].id)
        }
        QQC2.CheckBox {
            objectName: "watchNotifyField"
            Kirigami.FormData.label: i18n("Notification:")
            text: i18n("Show a desktop notification")
            checked: editor.draft.notify !== false
            onToggled: editor.set("notify", checked)
        }
    }

    QQC2.Label {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        opacity: 0.7
        text: i18n("Nothing is sent to an AI: the page is fetched as plain text on this computer. A change ignores spaces, clock times, dates and counters.")
    }

    Kirigami.InlineMessage {
        objectName: "watchError"
        Layout.fillWidth: true
        visible: editor.error !== ""
        type: Kirigami.MessageType.Error
        text: editor.error
    }

    RowLayout {
        Layout.fillWidth: true
        Item { Layout.fillWidth: true }
        QQC2.Button {
            objectName: "watchCancel"
            text: i18n("Cancel")
            onClicked: editor.cancelRequested()
        }
        QQC2.Button {
            objectName: "watchSave"
            text: i18n("Save")
            icon.name: "document-save"
            highlighted: true
            enabled: editor.missing === "" && !editor.saving
            onClicked: editor.saveRequested(Draft.forSave(editor.draft))
        }
    }
}
