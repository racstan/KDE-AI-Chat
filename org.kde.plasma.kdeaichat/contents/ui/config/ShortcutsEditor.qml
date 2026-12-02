// The chat's keyboard shortcuts, one row each (Settings › Appearance): the
// label, the key (click it, then press the new keys) and a Reset button that
// shows only when the key is not the default. A shortcut that has the same
// key as another, or takes a key the chat already uses, gets a warning.
//
// `value` is the chatShortcuts setting: JSON of the changed keys {id: keys},
// "" when all are at their defaults. ShortcutList.js has the list, the
// clash check and what the chat reads the keys with.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kquickcontrols as KQuickControls
import "../chat/ShortcutList.js" as ShortcutList

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

ColumnLayout {
    id: editor

    // The chatShortcuts setting (JSON text).
    property string value: ""
    // The warnings by shortcut id: {id: text}.
    readonly property var problems: editor.warningsFor(editor.value)

    // The labels as literal i18n() calls, so they get extracted for translation.
    function labelFor(id) {
        var labels = {
            "newChat": i18n("New chat"),
            "incognito": i18n("New incognito chat (never saved)"),
            "searchChats": i18n("Search all chats"),
            "history": i18n("Show or hide the history"),
            "info": i18n("Show or hide the chat info panel"),
            "focusInput": i18n("Focus the message input"),
            "stop": i18n("Stop the reply; cancel an edit"),
            "regenerate": i18n("Regenerate the last reply"),
            "copyReply": i18n("Copy the last reply"),
            "nextChat": i18n("Next chat"),
            "prevChat": i18n("Previous chat"),
            "settings": i18n("Open the settings"),
            "editLast": i18n("Edit your last message"),
            "quote": i18n("Quote the picked message in your next one"),
            "readAloud": i18n("Read aloud the selected text or the picked message; stop reading"),
            "browseUp": i18n("Previous message (input empty, or after clicking the chat)"),
            "browseDown": i18n("Next message; past the latest, back to the input"),
            "firstMessage": i18n("Jump to the first message"),
            "latestMessage": i18n("Jump to the latest message")
        };
        return labels[id] || id;
    }

    // The warning text of every shortcut that clashes (a pair warns both sides).
    function warningsFor(overrides) {
        var out = {};
        ShortcutList.clashes(overrides).forEach(function(c) {
            if (c.kind === "reserved") {
                out[c.id] = i18n("%1 is already used by the chat itself. Pick another key.", c.key);
            } else {
                out[c.id] = i18n("Same key as \"%1\". Only one of them will work.", editor.labelFor(c.other));
                if (out[c.other] === undefined)
                    out[c.other] = i18n("Same key as \"%1\". Only one of them will work.", editor.labelFor(c.id));
            }
        });
        return out;
    }

    // Sets the key of one shortcut ("" or the default key: back to the default).
    function setKeys(id, keys) {
        editor.value = ShortcutList.withKeys(editor.value, id, keys);
    }

    spacing: Kirigami.Units.smallSpacing

    Repeater {
        model: ShortcutList.shortcuts

        delegate: ColumnLayout {
            id: row

            required property var modelData
            readonly property string current: ShortcutList.keysFor(modelData.id, editor.value)
            readonly property var currentVar: current
            readonly property bool changed: ShortcutList.normalize(current) !== ShortcutList.normalize(modelData.keys)

            // The key button shows what is in use; a Reset (or an edit elsewhere) changes `current`.
            onCurrentChanged: {
                if (String(keyItem.keySequence) !== row.current)
                    keyItem.keySequence = row.current;
            }

            Layout.fillWidth: true
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                QQC2.Label {
                    objectName: "shortcutRow"
                    text: editor.labelFor(row.modelData.id)
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 14
                }

                KQuickControls.KeySequenceItem {
                    id: keyItem
                    objectName: "shortcutKeys_" + row.modelData.id
                    keySequence: row.currentVar
                    showClearButton: false
                    checkForConflictsAgainst: KQuickControls.ShortcutType.None
                    Accessible.name: i18n("Key for: %1", editor.labelFor(row.modelData.id))
                    onKeySequenceModified: editor.setKeys(row.modelData.id, String(keyItem.keySequence))
                }

                QQC2.Button {
                    objectName: "shortcutReset_" + row.modelData.id
                    visible: row.changed
                    icon.name: "edit-undo"
                    text: i18n("Reset")
                    Accessible.name: i18n("Reset the key for: %1", editor.labelFor(row.modelData.id))
                    onClicked: editor.setKeys(row.modelData.id, "")
                }
            }

            QQC2.Label {
                objectName: "shortcutWarning_" + row.modelData.id
                visible: editor.problems[row.modelData.id] !== undefined
                text: editor.problems[row.modelData.id] || ""
                color: Kirigami.Theme.negativeTextColor
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                Layout.maximumWidth: Kirigami.Units.gridUnit * 28
            }
        }
    }
}
