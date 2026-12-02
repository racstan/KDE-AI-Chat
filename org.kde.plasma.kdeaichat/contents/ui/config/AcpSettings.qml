// Settings for ACP mode (Settings › Connection while "Through an ACP agent" is chosen): the agent's command
// (run without a shell, in the chat's folder), the name shown on its replies, and Check, which starts the
// agent once through the helper (`acp_check`, kdeaichat/acp_bridge.py) and says what it is and can do.
// The page owns the saved values (cfg_acpCommand, cfg_acpName).
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

Kirigami.FormLayout {
    id: acp

    property string command: ""
    property string agentName: ""
    // Runs the helper's commands: run(command, payload, onDone(stdout)).
    property var helper: null

    property string status: ""
    property bool busy: false
    property bool works: false

    // Agents known to speak ACP, as the command each needs. "" = the user's own command. OpenCode and Pi are
    // not listed: they have their own built-in modes (a saved "opencode acp" still works, as "Another agent").
    readonly property var presets: [
        {"text": "Gemini CLI", "command": "gemini --acp"},
        {"text": "Goose", "command": "goose acp"},
        {"text": "Codex (Zed's adapter)", "command": "npx -y @zed-industries/codex-acp"},
        {"text": "Claude Code (Zed's adapter)", "command": "npx -y @zed-industries/claude-code-acp"},
        {"text": i18n("Another agent"), "command": ""}
    ]

    function presetIndex() {
        for (var i = 0; i < acp.presets.length - 1; i++)
            if (acp.presets[i].command === acp.command.trim())
                return i;
        return acp.presets.length - 1;
    }

    function check() {
        if (acp.command.trim() === "") {
            acp.works = false;
            acp.status = i18n("Enter the agent's command first.");
            return;
        }
        if (!acp.helper) {
            acp.status = i18n("The check can't run here.");
            return;
        }
        acp.busy = true;
        acp.works = false;
        acp.status = i18n("Starting the agent…");
        acp.helper.run("acp_check", {"command": acp.command.trim()}, function(stdout) {
            acp.busy = false;
            var result = {};
            try { result = JSON.parse(stdout); } catch (e) { result = {"ok": false, "message": i18n("The helper gave no answer.")}; }
            acp.works = result.ok === true;
            if (!acp.works) {
                acp.status = String(result.message || i18n("The agent didn't answer."));
                return;
            }
            var lines = [i18n("It works: %1 %2.", result.name || i18n("the agent"), result.version || "")];
            lines.push(result.canList ? i18n("It can list its earlier sessions, so the session browser works.")
                                      : i18n("It can't list its earlier sessions: the session browser stays empty."));
            if ((result.auth || []).length > 0)
                lines.push(i18n("If it asks you to log in, do that once in a terminal: %1.", result.auth.join(", ")));
            acp.status = lines.join("\n");
        });
    }

    QQC2.ComboBox {
        id: presetBox
        objectName: "acpPreset"
        Kirigami.FormData.label: i18n("Agent:")
        Accessible.name: i18n("ACP agent")
        model: acp.presets
        textRole: "text"
        currentIndex: acp.presetIndex()
        onActivated: function(index) {
            if (acp.presets[index].command !== "")
                acp.command = acp.presets[index].command;
            acp.works = false;
            acp.status = "";
        }
        // help: next
    }

    QQC2.TextField {
        objectName: "acpCommand"
        Kirigami.FormData.label: i18n("Command:")
        Accessible.name: i18n("The ACP agent's command")
        Layout.fillWidth: true
        Layout.maximumWidth: Kirigami.Units.gridUnit * 24
        placeholderText: "gemini --acp"
        text: acp.command
        onTextEdited: {
            acp.command = text;
            acp.works = false;
        }
    }

    SettingHelp {
        text: i18n("The program that runs the agent in ACP mode, with its options. It is started on this computer, without a shell, in the chat's folder (or a folder of its own), and has to be installed and logged in already. It uses its own model and settings, and asks before it changes things.")
    }

    QQC2.TextField {
        objectName: "acpName"
        Kirigami.FormData.label: i18n("Name in chats:")
        Accessible.name: i18n("The ACP agent's name in chats")
        Layout.fillWidth: true
        Layout.maximumWidth: Kirigami.Units.gridUnit * 16
        placeholderText: i18n("ACP agent")
        text: acp.agentName
        onTextEdited: acp.agentName = text
    }

    SettingHelp {
        text: i18n("Shown on the agent's replies. Empty: “ACP agent”.")
    }

    RowLayout {
        Kirigami.FormData.label: i18n("Check:")
        QQC2.Button {
            objectName: "acpCheck"
            text: i18n("Check the agent")
            icon.name: "dialog-ok-apply"
            enabled: !acp.busy
            onClicked: acp.check()
        }
        QQC2.BusyIndicator {
            running: acp.busy
            visible: acp.busy
            Layout.preferredHeight: Kirigami.Units.iconSizes.medium
        }
    }

    QQC2.Label {
        objectName: "acpStatus"
        visible: acp.status !== ""
        Layout.fillWidth: true
        Layout.maximumWidth: Kirigami.Units.gridUnit * 28
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        text: acp.status
        color: acp.works ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.textColor
    }

    SettingHelp {
        text: i18n("Starts the agent once (nothing is sent to a model) and says whether it answers.")
    }
}
