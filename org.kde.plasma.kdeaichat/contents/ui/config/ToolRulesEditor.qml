// Settings › Tools › Tool permissions, the tool-approval centre: every rule about which tool may run without
// asking ("Always allow") or never ("Never"), for all chats or for the chats of one project
// (chat/ToolRules.js has the rules). `page` is ConfigTools.qml, which owns the two saved values
// (cfg_toolsAlwaysAllowed, cfg_toolRulesJson). OpenCode and Pi keep their own permissions.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtCore
import org.kde.kirigami as Kirigami
import "../store" as Store
import "../chat/ToolRules.js" as ToolRules
import "MemoryList.js" as MemoryList

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

Kirigami.FormLayout {
    id: form

    property var page: null
    // {projectId: name}; read once from the chats folder (tests set it).
    property var projectNames: null

    objectName: "toolRulesEditor"

    readonly property var rules: form.page ? ToolRules.parse(form.page.cfg_toolsAlwaysAllowed, form.page.cfg_toolRulesJson) : ToolRules.parse("[]", "{}")
    readonly property var ruleRows: ToolRules.rows(form.rules)
    readonly property var scopes: [{"text": i18n("All chats"), "value": ""}].concat(Object.keys(form.projectNames || {}).map(function(id) {
        return {"text": i18n("Project “%1”", form.projectNames[id] || id), "value": id};
    }))
    readonly property var verdicts: [{"text": i18n("Always allow"), "value": "allow"}, {"text": i18n("Never"), "value": "deny"}]

    function scopeName(projectId) {
        if (projectId === "")
            return i18n("all chats");
        var name = (form.projectNames || {})[projectId];
        return name ? i18n("project “%1”", name) : i18n("a deleted project");
    }

    function save(next) {
        var saved = ToolRules.serialize(next);
        form.page.cfg_toolsAlwaysAllowed = saved.allowedJson;
        form.page.cfg_toolRulesJson = saved.rulesJson;
    }

    function setRule(projectId, tool, verdict) {
        form.save(ToolRules.set(form.rules, projectId, tool, verdict));
    }

    function clearAll() {
        form.save(ToolRules.parse("[]", "{}"));
    }

    readonly property Store.ChatStore chatIndex: Store.ChatStore {
        directory: typeof plasmoid !== "undefined" && plasmoid && String(plasmoid.id) !== ""
            ? decodeURIComponent(String(StandardPaths.writableLocation(StandardPaths.GenericDataLocation)).replace(/^file:\/\//, ""))
              + "/kdeaichat/chats/applet-" + plasmoid.id
            : ""
    }

    Component.onCompleted: {
        if (form.projectNames === null)
            form.projectNames = form.chatIndex.directory !== "" ? MemoryList.projectNames(form.chatIndex.loadProjects()) : {};
    }

    Kirigami.Separator {
        Kirigami.FormData.isSection: true
        Kirigami.FormData.label: i18n("Tool permissions")
    }

    ColumnLayout {
        objectName: "ruleList"
        // help: next
        Kirigami.FormData.label: i18n("Rules:")
        Kirigami.FormData.labelAlignment: Qt.AlignTop
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing

        QQC2.Label {
            objectName: "noRules"
            visible: form.ruleRows.length === 0
            text: i18n("None: every tool asks first.")
        }

        Repeater {
            model: form.ruleRows

            delegate: RowLayout {
                id: line

                required property var modelData

                objectName: "ruleRow"
                spacing: Kirigami.Units.smallSpacing

                QQC2.Label {
                    Layout.fillWidth: true
                    Layout.maximumWidth: Kirigami.Units.gridUnit * 16
                    elide: Text.ElideMiddle
                    textFormat: Text.PlainText
                    text: i18n("%1 in %2", line.modelData.tool, form.scopeName(line.modelData.projectId))
                }
                QQC2.ComboBox {
                    objectName: "ruleVerdict"
                    Accessible.name: i18n("Rule for %1", line.modelData.tool)
                    model: form.verdicts
                    textRole: "text"
                    valueRole: "value"
                    currentIndex: line.modelData.verdict === "deny" ? 1 : 0
                    onActivated: form.setRule(line.modelData.projectId, line.modelData.tool, currentValue)
                }
                QQC2.Button {
                    objectName: "ruleRemove"
                    text: i18n("Remove")
                    icon.name: "list-remove"
                    onClicked: form.setRule(line.modelData.projectId, line.modelData.tool, "ask")
                }
            }
        }
    }

    RowLayout {
        Kirigami.FormData.label: i18n("Add a rule:")
        spacing: Kirigami.Units.smallSpacing
        // help: next

        QQC2.TextField {
            id: toolField
            objectName: "ruleTool"
            Layout.preferredWidth: Kirigami.Units.gridUnit * 9
            placeholderText: i18n("Tool, such as web_search")
            Accessible.name: i18n("Tool name")
        }
        QQC2.ComboBox {
            id: scopeBox
            objectName: "ruleScope"
            model: form.scopes
            textRole: "text"
            valueRole: "value"
            Accessible.name: i18n("Where the rule applies")
        }
        QQC2.ComboBox {
            id: verdictBox
            objectName: "ruleNewVerdict"
            model: form.verdicts
            textRole: "text"
            valueRole: "value"
            Accessible.name: i18n("What the rule does")
        }
        QQC2.Button {
            objectName: "ruleAdd"
            text: i18n("Add")
            icon.name: "list-add"
            enabled: toolField.text.trim() !== ""
            onClicked: {
                form.setRule(scopeBox.currentValue || "", toolField.text.trim(), verdictBox.currentValue);
                toolField.text = "";
            }
        }
    }

    SettingHelp {
        text: i18n("Each use of a tool in a direct chat asks you first. “Always allow” lets a tool run without asking; “Never” keeps the AI from using it. A rule for a project counts for that project's chats and wins over one for all chats. “Always allow” on a request in a chat adds a rule here for the chat's project, or for all chats. Changing files and running commands always ask. Background tasks follow the same rules. OpenCode and Pi chats don't use these rules: OpenCode or Pi decides what asks you first, and with their default settings they may change files in the chat's folder without asking. Set up permissions in OpenCode or Pi if you want to be asked.")
    }

    QQC2.Button {
        objectName: "askAgainButton"
        Kirigami.FormData.label: i18n("Reset:")
        text: i18n("Remove all rules")
        icon.name: "edit-clear-history"
        enabled: form.ruleRows.length > 0
        onClicked: form.clearAll()
    }

    SettingHelp {
        text: i18n("Every tool asks first again.")
    }
}
