// Settings › Tools (t6, audit T1): the MCP servers as a list, one row per server with
// Edit and Remove, and "Add server". A row opens to its fields: a name, then either a
// program (command, arguments, environment) or a web address (URL, headers).
// `json` is the setting's text (toolServers); every change sends the new text with
// edited(). The JSON itself stays one click away ("Edit as JSON…" on the page).
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "McpServers.js" as McpServers
import "../chat" as Chat

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

ColumnLayout {
    id: list
    objectName: "mcpServerList"

    property string json: ""
    // Rows ({name, kind, command, args, env, url, headers, extra}); see McpServers.js.
    property var rows: []
    property bool valid: true
    // The row whose fields are open (-1: none).
    property int openIndex: -1
    // "Edit as JSON…" is on: the page shows its JSON box.
    property bool showJson: false
    // The text this list sent last: when `json` comes back as that, the rows stay as they are
    // (so typing keeps its place); any other text (JSON edited by hand) rebuilds them.
    property string _sent: "\u0000"
    // Counts the changes, so the row summaries follow typing.
    property int revision: 0

    signal edited(string json)

    function reload() {
        var parsed = McpServers.toRows(json);
        valid = parsed.ok;
        rows = parsed.rows;
        if (openIndex >= rows.length)
            openIndex = -1;
    }
    function commit() {
        revision++;
        _sent = McpServers.toJson(rows);
        edited(_sent);
    }
    // One field of row `index` changed (the row objects are changed in place, so typing keeps its place).
    function set(index, field, value) {
        rows[index][field] = value;
        commit();
    }
    function add() {
        var next = rows.slice();
        next.push(McpServers.newRow(rows));
        rows = next;
        openIndex = rows.length - 1;
        commit();
    }
    function remove(index) {
        var next = rows.slice();
        next.splice(index, 1);
        rows = next;
        openIndex = -1;
        commit();
    }

    onJsonChanged: if (json !== _sent) reload()
    Component.onCompleted: reload()

    spacing: Kirigami.Units.smallSpacing

    QQC2.Label {
        objectName: "mcpListInvalid"
        visible: !list.valid
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: Kirigami.Theme.negativeTextColor
        text: i18n("The servers' JSON has a mistake, so they can't be shown as a list. Fix it with “Edit as JSON…”.")
    }

    QQC2.Label {
        visible: list.valid && list.rows.length === 0
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        opacity: 0.7
        text: i18n("No servers yet.")
    }

    Repeater {
        model: list.valid ? list.rows : []

        delegate: Kirigami.AbstractCard {
            id: card
            required property var modelData
            required property int index
            readonly property bool open: list.openIndex === index
            property string kind: modelData.kind
            property string name: modelData.name

            objectName: "mcpServerRow"
            Layout.fillWidth: true

            contentItem: ColumnLayout {
                spacing: Kirigami.Units.smallSpacing

                RowLayout {
                    Layout.fillWidth: true
                    Kirigami.Icon {
                        source: card.kind === "web" ? "network-server" : "utilities-terminal"
                        Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                        Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        QQC2.Label {
                            objectName: "mcpRowName"
                            Layout.fillWidth: true
                            text: card.name
                            font.bold: true
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                        }
                        QQC2.Label {
                            Layout.fillWidth: true
                            text: McpServers.summary(list.revision >= 0 ? list.rows[card.index] || {} : {}) || (card.kind === "web" ? i18n("No address yet") : i18n("No program yet"))
                            elide: Text.ElideMiddle
                            textFormat: Text.PlainText
                            font.family: "monospace"
                            opacity: 0.7
                        }
                    }
                    Chat.IconToolButton {
                        objectName: "mcpRowEdit"
                        icon.name: card.open ? "collapse" : "document-edit"
                        text: card.open ? i18n("Close %1", card.name) : i18n("Edit %1", card.name)
                        onClicked: list.openIndex = card.open ? -1 : card.index
                    }
                    Chat.IconToolButton {
                        objectName: "mcpRowRemove"
                        icon.name: "list-remove"
                        text: i18n("Remove %1", card.name)
                        onClicked: list.remove(card.index)
                    }
                }

                // Label + field rows (not a FormLayout: the page's own help line explains the list).
                GridLayout {
                    visible: card.open
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: Kirigami.Units.smallSpacing

                    QQC2.Label {
                        text: i18n("Name:")
                        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                    }
                    QQC2.TextField {
                        objectName: "mcpName"
                        Layout.fillWidth: true
                        text: card.modelData.name
                        Accessible.name: i18n("Server name")
                        onTextEdited: { card.name = text; list.set(card.index, "name", text); }
                    }
                    // An empty or repeated name is saved under a free one (McpServers.savedNames).
                    Item { visible: nameHint.visible; implicitWidth: 1; implicitHeight: 1 }
                    QQC2.Label {
                        id: nameHint
                        objectName: "mcpNameHint"
                        readonly property string saved: (list.revision, McpServers.savedNames(list.rows)[card.index] || "")
                        visible: saved !== "" && saved !== card.name.trim()
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        font: Kirigami.Theme.smallFont
                        color: Kirigami.Theme.neutralTextColor
                        text: card.name.trim() === "" ? i18n("Needs a name; saved as \"%1\" for now.", saved)
                                                      : i18n("Another server has this name; saved as \"%1\".", saved)
                    }
                    QQC2.Label {
                        text: i18n("Runs as:")
                        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                    }
                    RowLayout {
                        QQC2.RadioButton {
                            objectName: "mcpKindProgram"
                            text: i18n("A program")
                            checked: card.kind !== "web"
                            onToggled: if (checked) { card.kind = "program"; list.set(card.index, "kind", "program"); }
                        }
                        QQC2.RadioButton {
                            objectName: "mcpKindWeb"
                            text: i18n("A web address")
                            checked: card.kind === "web"
                            onToggled: if (checked) { card.kind = "web"; list.set(card.index, "kind", "web"); }
                        }
                    }
                    QQC2.Label {
                        visible: card.kind !== "web"
                        text: i18n("Program:")
                        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                    }
                    QQC2.TextField {
                        objectName: "mcpCommand"
                        visible: card.kind !== "web"
                        Layout.fillWidth: true
                        placeholderText: "npx"
                        text: card.modelData.command
                        Accessible.name: i18n("Program to start")
                        onTextEdited: list.set(card.index, "command", text)
                    }
                    QQC2.Label {
                        visible: card.kind !== "web"
                        text: i18n("Arguments:")
                        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                    }
                    QQC2.TextField {
                        objectName: "mcpArgs"
                        visible: card.kind !== "web"
                        Layout.fillWidth: true
                        font.family: "monospace"
                        placeholderText: "-y @modelcontextprotocol/server-filesystem ~/Documents"
                        text: card.modelData.args
                        Accessible.name: i18n("Arguments, as on a command line")
                        onTextEdited: list.set(card.index, "args", text)
                    }
                    QQC2.Label {
                        visible: card.kind !== "web"
                        text: i18n("Environment:")
                        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                    }
                    QQC2.TextArea {
                        objectName: "mcpEnv"
                        visible: card.kind !== "web"
                        Layout.fillWidth: true
                        font.family: "monospace"
                        placeholderText: i18n("NAME=value, one per line")
                        text: card.modelData.env
                        Accessible.name: i18n("Environment variables, NAME=value, one per line")
                        Keys.onTabPressed: nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason)
                        onTextChanged: if (activeFocus) list.set(card.index, "env", text)
                    }
                    QQC2.Label {
                        visible: card.kind === "web"
                        text: i18n("Address:")
                        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                    }
                    QQC2.TextField {
                        objectName: "mcpUrl"
                        visible: card.kind === "web"
                        Layout.fillWidth: true
                        placeholderText: "https://example.com/mcp"
                        text: card.modelData.url
                        Accessible.name: i18n("Server address")
                        onTextEdited: list.set(card.index, "url", text)
                    }
                    QQC2.Label {
                        visible: card.kind === "web"
                        text: i18n("Headers:")
                        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                    }
                    QQC2.TextArea {
                        objectName: "mcpHeaders"
                        visible: card.kind === "web"
                        Layout.fillWidth: true
                        font.family: "monospace"
                        placeholderText: i18n("Name: value, one per line")
                        text: card.modelData.headers
                        Accessible.name: i18n("Headers, Name: value, one per line")
                        Keys.onTabPressed: nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason)
                        onTextChanged: if (activeFocus) list.set(card.index, "headers", text)
                    }
                }
            }
        }
    }

    RowLayout {
        QQC2.Button {
            objectName: "mcpAdd"
            visible: list.valid
            icon.name: "list-add"
            text: i18n("Add server")
            onClicked: list.add()
        }
        // Shows the page's JSON box (paste a Claude Desktop or VS Code config there).
        QQC2.Button {
            objectName: "editAsJson"
            checkable: true
            checked: list.showJson
            onToggled: list.showJson = checked
            icon.name: "code-context"
            text: i18n("Edit as JSON…")
        }
    }
}
