// Settings › Tools, while Settings › Features › Agent tools is on: what the AI may do in a direct chat's
// workspace folder (kdeaichat/workspace_tools.py). Reading is always allowed there; changing files and
// running commands each need a tick here and then the user's OK for every single call. `page` is
// ConfigTools.qml, which owns the saved values (cfg_agentToolsWrite, cfg_agentToolsRun).
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

Kirigami.FormLayout {
    id: form

    property var page: null

    objectName: "agentToolsOptions"
    visible: typeof plasmoid !== "undefined" && plasmoid ? plasmoid.configuration.agentToolsEnabled === true : false

    Kirigami.Separator {
        Kirigami.FormData.isSection: true
        Kirigami.FormData.label: i18n("Agent tools")
    }

    QQC2.Label {
        Layout.fillWidth: true
        Layout.maximumWidth: Kirigami.Units.gridUnit * 28
        wrapMode: Text.Wrap
        text: i18n("In a direct chat with a workspace folder (chat settings or project), the AI can list, read and search the files in that folder, and nothing outside it.")
    }

    QQC2.CheckBox {
        objectName: "agentToolsWrite"
        Kirigami.FormData.label: i18n("Also allow:")
        text: i18n("Creating and changing files")
        checked: form.page ? form.page.cfg_agentToolsWrite : false
        onToggled: form.page.cfg_agentToolsWrite = checked
    }

    SettingHelp {
        text: i18n("The AI may write new files and edit existing ones in the workspace folder. Each change shows what it does and waits for you to allow it; there is no “Always allow”.")
    }

    QQC2.CheckBox {
        objectName: "agentToolsRun"
        text: i18n("Running commands")
        checked: form.page ? form.page.cfg_agentToolsRun : false
        onToggled: form.page.cfg_agentToolsRun = checked
    }

    SettingHelp {
        text: i18n("The AI may run shell commands in the workspace folder (for example tests or a build), at most 5 minutes each. A command can do anything you can, so read it before you allow it; each one asks you first.")
    }
}
