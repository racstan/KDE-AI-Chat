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
            Accessible.name: Kirigami.FormData.label
            Kirigami.FormData.label: i18n("Name:")
            Layout.fillWidth: true
            placeholderText: i18n("Headphones price")
            text: editor.draft.name
            onTextEdited: editor.set("name", text)
        }
        SettingHelp {
            text: i18n("A name to recognise the watch in the list and in the alert. Leave it empty to use the site name.")
        }
        QQC2.TextField {
            objectName: "watchUrlField"
            Accessible.name: Kirigami.FormData.label
            Kirigami.FormData.label: i18n("Web address:")
            Layout.fillWidth: true
            placeholderText: "https://"
            inputMethodHints: Qt.ImhUrlCharactersOnly
            text: editor.draft.url
            onTextEdited: editor.set("url", text)
        }
        SettingHelp {
            text: i18n("The page to watch. Only public web addresses work; addresses on your own computer or network are refused.")
        }
        QQC2.ComboBox {
            objectName: "watchKindField"
            Accessible.name: Kirigami.FormData.label
            Kirigami.FormData.label: i18n("Tell me when:")
            Layout.fillWidth: true
            model: [i18n("The page changes"), i18n("A price drops below…"), i18n("A text appears…")]
            currentIndex: Math.max(0, Draft.KINDS.indexOf(editor.draft.kind))
            onActivated: index => editor.set("kind", Draft.KINDS[index])
        }
        SettingHelp {
            text: i18n("A change means the text of the page is different from last time (clock times, dates and counters are ignored). A price drops below a number you give, or a text you give shows up on the page.")
        }
        QQC2.TextField {
            objectName: "watchThresholdField"
            Accessible.name: Kirigami.FormData.label
            Kirigami.FormData.label: i18n("Price below:")
            Layout.fillWidth: true
            visible: editor.draft.kind === "below"
            placeholderText: "80"
            inputMethodHints: Qt.ImhFormattedNumbersOnly
            text: editor.draft.threshold
            onTextEdited: editor.set("threshold", text)
        }
        SettingHelp {
            visible: editor.draft.kind === "below"
            text: i18n("You are told when the price on the page is lower than this number, for example 80.")
        }
        QQC2.TextField {
            objectName: "watchAnchorField"
            Accessible.name: Kirigami.FormData.label
            Kirigami.FormData.label: i18n("Price is after the text:")
            Layout.fillWidth: true
            visible: editor.draft.kind === "below"
            placeholderText: i18n("Optional, for example “Price”. Without it the first price on the page is used.")
            text: editor.draft.anchor
            onTextEdited: editor.set("anchor", text)
        }
        SettingHelp {
            visible: editor.draft.kind === "below"
            text: i18n("The price is the first number after this text on the page. Leave it empty to use the first price-like number on the page.")
        }
        QQC2.TextField {
            objectName: "watchNeedleField"
            Accessible.name: Kirigami.FormData.label
            Kirigami.FormData.label: i18n("Text:")
            Layout.fillWidth: true
            visible: editor.draft.kind === "appears"
            placeholderText: i18n("in stock")
            text: editor.draft.needle
            onTextEdited: editor.set("needle", text)
        }
        SettingHelp {
            visible: editor.draft.kind === "appears"
            text: i18n("You are told when this text is on the page. Capital letters do not matter.")
        }
        QQC2.ComboBox {
            objectName: "watchIntervalField"
            Accessible.name: Kirigami.FormData.label
            Kirigami.FormData.label: i18n("Check every:")
            Layout.fillWidth: true
            model: Draft.INTERVALS.map(function(i) { return i18n(i.label); })
            currentIndex: Draft.intervalIndex(editor.draft.intervalMinutes)
            onActivated: index => editor.set("intervalMinutes", Draft.INTERVALS[index].minutes)
        }
        SettingHelp {
            text: i18n("How often the page is checked, from 15 minutes to a day. After a failed check the wait grows (up to a day) until the page answers again.")
        }
        QQC2.ComboBox {
            objectName: "watchChatField"
            Accessible.name: Kirigami.FormData.label
            Kirigami.FormData.label: i18n("Write a line in:")
            Layout.fillWidth: true
            model: editor.chatNames()
            currentIndex: Draft.chatIndex(editor.chats, editor.draft.chatId)
            onActivated: index => editor.set("chatId", index === 0 ? "" : editor.chats[index - 1].id)
        }
        SettingHelp {
            text: i18n("The chat that gets a line when something happens. Choose no chat to only get a notification. Incognito chats are not offered.")
        }
        QQC2.CheckBox {
            objectName: "watchNotifyField"
            Kirigami.FormData.label: i18n("Notification:")
            text: i18n("Show a desktop notification")
            checked: editor.draft.notify !== false
            onToggled: editor.set("notify", checked)
        }
        SettingHelp {
            text: i18n("Show a desktop notification with the name and what happened. Turn it off to only get the line in the chat.")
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
