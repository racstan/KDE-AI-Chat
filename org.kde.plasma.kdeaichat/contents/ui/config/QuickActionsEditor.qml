// The five quick actions of Settings › Desktop integration › Actions: for each one a name, the instruction
// the AI gets and what happens with the result. `value` is the page's cfg_quickActionsJson (see
// config/QuickActions.js). The fields are filled once (and again after "Reset to defaults" or when the saved
// value arrives), not on every key press, so typing never loses its place. Plain columns, no form:
// a Repeater directly in a form layout makes it log TypeErrors.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "QuickActions.js" as Actions

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

ColumnLayout {
    id: editor

    property string value: Actions.defaultsJson
    // False while the Quick actions switch is off: the fields stay visible but cannot be changed.
    property bool active: true
    // The keys the five shortcuts have now (DesktopKeys.qml); null shows the defaults.
    property var shortcutKeys: null
    // What the fields show; set at load and on reset only.
    property var shown: Actions.parse(value)
    property bool _typing: false

    spacing: Kirigami.Units.largeSpacing

    onValueChanged: {
        if (!_typing)
            shown = Actions.parse(value);
    }

    function change(index, field, text) {
        var list = Actions.parse(value);
        list[index][field] = text;
        _typing = true;
        value = Actions.serialize(list);
        _typing = false;
    }

    function reset() {
        value = Actions.defaultsJson;
    }

    Repeater {
        model: Actions.COUNT

        delegate: ColumnLayout {
            id: row
            required property int index
            objectName: "quickAction-" + (row.index + 1)
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            // The fields are set here, not bound: typing or choosing replaces a binding, and a reset must still work.
            function fill() {
                var action = editor.shown[row.index];
                nameField.text = action.name;
                modeBox.currentIndex = action.mode === "chat" ? 1 : 0;
                instructionArea.text = action.instruction;
            }
            Component.onCompleted: row.fill()
            Connections {
                target: editor
                function onShownChanged() { row.fill(); }
            }

            Kirigami.Heading {
                level: 4
                text: editor.shortcutKeys ? editor.shortcutKeys.keys("action" + (row.index + 1)) : i18n("Meta+Alt+%1", row.index + 1)
            }

            RowLayout {
                Layout.fillWidth: true

                QQC2.TextField {
                    id: nameField
                    objectName: "quickActionName-" + (row.index + 1)
                    Accessible.name: i18n("Name of action %1", row.index + 1)
                    enabled: editor.active
                    maximumLength: Actions.MAX_NAME
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 10
                    onTextEdited: editor.change(row.index, "name", text)
                    // An empty name is not kept: the field shows the name that is saved.
                    onEditingFinished: {
                        if (text.trim() === "") {
                            editor.change(row.index, "name", "");
                            text = Actions.parse(editor.value)[row.index].name;
                        }
                    }
                }

                QQC2.ComboBox {
                    id: modeBox
                    objectName: "quickActionMode-" + (row.index + 1)
                    Accessible.name: i18n("What happens with the result of action %1", row.index + 1)
                    enabled: editor.active
                    textRole: "text"
                    valueRole: "value"
                    model: [{"text": i18n("Copy the result"), "value": "copy"}, {"text": i18n("Show in a new chat"), "value": "chat"}]
                    onActivated: editor.change(row.index, "mode", String(currentValue))
                }
            }

            QQC2.TextArea {
                id: instructionArea
                objectName: "quickActionInstruction-" + (row.index + 1)
                Keys.onTabPressed: nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason)
                Keys.onBacktabPressed: nextItemInFocusChain(false).forceActiveFocus(Qt.BacktabFocusReason)
                Accessible.name: i18n("Instruction of action %1", row.index + 1)
                Layout.fillWidth: true
                Layout.preferredHeight: Kirigami.Units.gridUnit * 4
                enabled: editor.active
                wrapMode: TextEdit.Wrap
                onTextChanged: {
                    if (text.length > Actions.MAX_INSTRUCTION)
                        text = text.substring(0, Actions.MAX_INSTRUCTION);
                    else if (activeFocus)
                        editor.change(row.index, "instruction", text);
                }
                // An empty instruction is not kept: the field shows the one that is saved.
                onActiveFocusChanged: {
                    if (!activeFocus && text.trim() === "") {
                        editor.change(row.index, "instruction", "");
                        text = Actions.parse(editor.value)[row.index].instruction;
                    }
                }
            }

            QQC2.Label {
                Layout.alignment: Qt.AlignRight
                text: i18n("%1 of %2 characters", instructionArea.text.length, Actions.MAX_INSTRUCTION)
                font: Kirigami.Theme.smallFont
                opacity: 0.7
            }
        }
    }

    QQC2.Button {
        objectName: "quickActionsReset"
        text: i18n("Reset the actions to the defaults")
        icon.name: "edit-reset"
        enabled: editor.active && !Actions.isDefault(editor.value)
        onClicked: editor.reset()
    }
}
