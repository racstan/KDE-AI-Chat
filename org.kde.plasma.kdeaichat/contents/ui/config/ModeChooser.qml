// The first choice on the Connection page: where messages go. `mode` is
// "direct", "opencode", "pi" or "agui"; chosen(mode) is emitted when the user picks
// another one, and the page decides what that changes.
import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

Kirigami.FormLayout {
    id: chooser

    property string mode: "direct"
    // Settings → Features → AG-UI agents: the AG-UI choice is only offered while it is on.
    property bool agUiEnabled: false
    signal chosen(string mode)

    QQC2.RadioButton {
        Kirigami.FormData.label: i18n("Send messages:")
        text: i18n("Directly to a provider")
        checked: chooser.mode === "direct"
        onToggled: if (checked) chooser.chosen("direct")
    }
    SettingHelp {
        text: i18n("The usual choice: the widget talks to an AI service (such as OpenAI, Anthropic or OpenRouter) or to a model running on your own computer (such as Ollama).")
    }
    QQC2.RadioButton {
        text: i18n("Through OpenCode")
        checked: chooser.mode === "opencode"
        onToggled: if (checked) chooser.chosen("opencode")
    }
    SettingHelp {
        text: i18n("For coding help: OpenCode, a separate program, does the work and can read and change files in the chat's folder. It has to be installed.")
    }
    QQC2.RadioButton {
        text: i18n("Through Pi")
        checked: chooser.mode === "pi"
        onToggled: if (checked) chooser.chosen("pi")
    }
    SettingHelp {
        text: i18n("Like OpenCode, but with the Pi coding agent, which also has to be installed. A chat keeps the way it was started; this choice is for new chats.")
    }
    QQC2.RadioButton {
        objectName: "agUiChoice"
        visible: chooser.agUiEnabled
        text: i18n("Through an AG-UI agent")
        checked: chooser.mode === "agui"
        onToggled: if (checked) chooser.chosen("agui")
    }
    SettingHelp {
        visible: chooser.agUiEnabled
        text: i18n("For an agent that is already running somewhere and speaks AG-UI, such as one built with LangGraph, Mastra, CrewAI or the Claude Agent SDK. You give its web address below.")
    }
    SettingHelp {
        objectName: "agUiOffNote"
        visible: !chooser.agUiEnabled
        text: i18n("AG-UI agents are turned off. Turn them on in Settings → Features to chat with one.")
    }

    Kirigami.Separator {
        Kirigami.FormData.isSection: true
        Kirigami.FormData.label: chooser.mode === "opencode" ? "OpenCode" : chooser.mode === "agui" ? "AG-UI" : "Pi"
        visible: chooser.mode !== "direct"
    }
}
