// Prompt templates: typing /<name> in the chat box replaces it with the
// template's text. Edits the JSON list kept in `promptTemplates`
// ([{name, prompt}]); `json` is the page's cfg_promptTemplates.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

ColumnLayout {
    id: editor

    property string json: "[]"
    readonly property var templates: {
        try {
            const list = JSON.parse(json || "[]");
            return Array.isArray(list) ? list : [];
        } catch (e) {
            return [];
        }
    }
    property int editingIndex: -1
    // The rows: the usable entries ({index, name, prompt}) of `templates`; other entries are kept as they
    // are but not shown (a null or a number in the saved list; stress finding 32).
    readonly property var rows: {
        var out = [];
        for (var i = 0; i < templates.length; i++) {
            var t = templates[i];
            if (t && typeof t === "object" && !Array.isArray(t))
                out.push({"index": i, "name": String(t.name || ""), "prompt": typeof t.prompt === "string" ? t.prompt : ""});
        }
        return out;
    }
    readonly property int maxNameLength: 64

    spacing: Kirigami.Units.smallSpacing

    function cleanName(text) {
        return String(text || "").trim().replace(/^\/+/, "").replace(/\s+/g, "-");
    }

    function store(list) {
        json = JSON.stringify(list);
    }

    // Why a template can't be saved as typed, or "" when it can.
    function problem(index, name, prompt) {
        var clean = cleanName(name);
        if (!clean)
            return i18n("Give the template a name.");
        if (clean.length > maxNameLength)
            return i18n("The name is too long: at most %1 characters.", maxNameLength);
        if (String(prompt || "").trim() === "")
            return i18n("Type the text that /%1 puts in the message box.", clean);
        for (var i = 0; i < rows.length; i++) {
            if (rows[i].name === clean && rows[i].index !== index)
                return i18n("There is already a template called /%1.", clean);
        }
        return "";
    }

    function save(index, name, prompt) {
        var list = templates.slice();
        var entry = {"name": cleanName(name), "prompt": String(prompt || "").trim()};
        if (problem(index, name, prompt) !== "")
            return;
        if (index >= 0 && index < list.length)
            list[index] = entry;
        else
            list.push(entry);
        store(list);
        editingIndex = -1;
    }

    function remove(index) {
        if (index < 0 || index >= templates.length)
            return;
        var list = templates.slice();
        list.splice(index, 1);
        store(list);
        editingIndex = -1;
    }

    Repeater {
        model: editor.rows

        delegate: RowLayout {
            id: row
            required property var modelData
            Layout.fillWidth: true
            visible: editor.editingIndex !== row.modelData.index

            QQC2.Label {
                text: "/" + row.modelData.name
                textFormat: Text.PlainText
                elide: Text.ElideRight
                Layout.maximumWidth: Kirigami.Units.gridUnit * 10
                font.family: "monospace"
            }
            QQC2.Label {
                Layout.fillWidth: true
                text: row.modelData.prompt
                textFormat: Text.PlainText
                elide: Text.ElideRight
                maximumLineCount: 1
                opacity: 0.7
            }
            QQC2.ToolButton {
                icon.name: "document-edit"
                onClicked: {
                    nameField.text = row.modelData.name;
                    promptField.text = row.modelData.prompt;
                    editor.editingIndex = row.modelData.index;
                }
                QQC2.ToolTip.visible: hovered
                QQC2.ToolTip.text: i18n("Edit")
                Accessible.name: i18n("Edit /%1", row.modelData.name)
            }
            QQC2.ToolButton {
                icon.name: "edit-delete"
                onClicked: editor.remove(row.modelData.index)
                QQC2.ToolTip.visible: hovered
                QQC2.ToolTip.text: i18n("Remove")
                Accessible.name: i18n("Remove /%1", row.modelData.name)
            }
        }
    }

    QQC2.Label {
        visible: editor.rows.length === 0 && editor.editingIndex < 0
        text: i18n("No templates yet.")
        opacity: 0.7
    }

    // One editor, used both for adding and for changing a template.
    GridLayout {
        Layout.fillWidth: true
        visible: editor.editingIndex !== -1
        columns: 2

        QQC2.TextField {
            id: nameField
            Layout.preferredWidth: Kirigami.Units.gridUnit * 8
            placeholderText: i18n("Name, e.g. review")
            maximumLength: editor.maxNameLength
            Accessible.name: i18n("Template name")
        }
        QQC2.TextField {
            id: promptField
            Layout.fillWidth: true
            placeholderText: i18n("Text that replaces /name")
            Accessible.name: i18n("Template text")
            // Enter is used here even when nothing is done, so it never presses the dialog's OK (stress finding 12).
            Keys.onPressed: function(event) { if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { accepted(); event.accepted = true; } }
            onAccepted: editor.save(editor.editingIndex, nameField.text, text)
        }
        Item { implicitWidth: 1 }
        QQC2.Label {
            objectName: "templateProblem"
            Layout.fillWidth: true
            visible: text !== "" && (nameField.text !== "" || promptField.text !== "")
            text: editor.problem(editor.editingIndex, nameField.text, promptField.text)
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: Kirigami.Theme.neutralTextColor
        }
        Item { implicitWidth: 1 }
        RowLayout {
            QQC2.Button {
                text: i18n("Save")
                icon.name: "document-save"
                enabled: editor.problem(editor.editingIndex, nameField.text, promptField.text) === ""
                onClicked: editor.save(editor.editingIndex, nameField.text, promptField.text)
            }
            QQC2.Button {
                text: i18n("Cancel")
                onClicked: editor.editingIndex = -1
            }
        }
    }

    QQC2.Button {
        visible: editor.editingIndex === -1
        text: i18n("Add template")
        icon.name: "list-add"
        onClicked: {
            nameField.text = "";
            promptField.text = "";
            editor.editingIndex = -2;
            nameField.forceActiveFocus();
        }
    }
}
