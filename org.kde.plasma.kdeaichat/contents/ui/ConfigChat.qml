// Settings › Chat: how much history is sent, chat names, questions, the
// default workspace of new chats, per-chat model settings and prompt
// templates, then how the chat behaves (config/BehaviourSettings.qml: the
// send key, following new text, times, asking before deleting, a new chat on
// opening). The instructions sent before every chat are on the Personality
// page. Each chat can add its own instructions and workspace in its chat settings.
import QtQuick
import QtCore
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Dialogs
import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami
import "config" as Config
import "chat/Prefs.js" as Prefs
import "chat/ShortcutList.js" as ShortcutList
import "chat/DisplayPath.js" as Paths

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

KCM.SimpleKCM {
    id: page
    // "Reset this page to defaults…" at the foot of the page.
    footer: Config.ResetPage { settingsPage: page }

    // The chat shortcuts as saved (Settings › Appearance), for the texts that name a key.
    readonly property string chatShortcuts: typeof plasmoid !== "undefined" && plasmoid && plasmoid.configuration && typeof plasmoid.configuration.chatShortcuts === "string" ? plasmoid.configuration.chatShortcuts : ""

    // Not an alias: a value saved outside the box's range (1000 from an old config) stays as it is
    // until the box is changed (stress finding 32).
    property int cfg_contextMessageLimit: -1
    property int cfg_replyLimit: 0
    property alias cfg_autoNameChats: autoNameCheck.checked
    property alias cfg_allowAskUser: askUserCheck.checked
    property alias cfg_incognitoAskBeforeLeaving: incognitoAskCheck.checked
    property alias cfg_promptTemplates: templates.json
    // The full path is saved; the field shows it as ~/... under the home folder.
    property string cfg_openCodeWorkspaceCwd: ""
    readonly property string home: StandardPaths.writableLocation(StandardPaths.HomeLocation)
    property alias cfg_perChatModelSettings: perChatSwitch.checked
    // "chat" or "main" (see chat/EffectiveConfig.js).
    property string cfg_perChatPriority: "chat"
    property alias cfg_warnModelSwitchCache: warnModelSwitchCheck.checked
    property alias cfg_sendKey: behaviour.sendKey
    property alias cfg_autoScroll: behaviour.autoScroll
    property alias cfg_timeFormat: behaviour.timeFormat
    property alias cfg_confirmDeleteChat: behaviour.confirmDelete
    property alias cfg_newChatOnOpen: behaviour.newChatOnOpen

    // "Reset this page to defaults…" (config/ResetPage.qml, the footer) calls this after its own reset (not the templates).
    function resetPage() {
        Prefs.resetPage(page, Prefs.chatPageDefaults);
        chatWinsRadio.checked = true;
        behaviour.resetAll();
    }

    FolderDialog {
        id: workspaceDialog
        title: i18n("Default workspace for new chats")
        onAccepted: {
            var path = selectedFolder.toString();
            if (path.indexOf("file://") === 0)
                path = decodeURIComponent(path.substring(7));
            page.cfg_openCodeWorkspaceCwd = path;
        }
    }

    ColumnLayout {
        Kirigami.FormLayout {
            id: chatForm
            Layout.fillWidth: true

            Config.ResetRow {
                Kirigami.FormData.label: i18n("Earlier messages sent:")
                changed: page.cfg_contextMessageLimit !== -1
                onReset: page.cfg_contextMessageLimit = -1

                QQC2.SpinBox {
                    wheelEnabled: false // the wheel scrolls the page, never changes the number (stress finding 6)
                    id: limitSpin
                    from: -1
                    to: 99
                    value: Math.max(-1, Math.min(99, page.cfg_contextMessageLimit))
                    onValueModified: page.cfg_contextMessageLimit = value
                    editable: true
                    textFromValue: function(value) {
                        return value < 0 ? i18n("All (up to 100)") : String(value);
                    }
                    valueFromText: function(text) {
                        var number = parseInt(text, 10);
                        return isNaN(number) ? -1 : number;
                    }
                    Accessible.name: i18n("Number of earlier messages sent with each request")
                }
            }

            Config.SettingHelp {
                text: i18n("How much of the conversation the AI sees each time you write. More lets it remember what was said earlier in the chat; fewer is faster and cheaper.")
                details: i18n("The AI keeps nothing between messages: the earlier messages are sent again with every new one. Long chats set to \"All\" use more of your provider's allowance.")
            }

            Config.ResetRow {
                Kirigami.FormData.label: i18n("Longest reply:")
                changed: page.cfg_replyLimit !== 0
                onReset: page.cfg_replyLimit = 0

                QQC2.SpinBox {
                    objectName: "replyLimitSpin"
                    wheelEnabled: false
                    from: 0
                    to: 1000000
                    stepSize: 1024
                    value: Math.max(0, Math.min(1000000, page.cfg_replyLimit))
                    onValueModified: page.cfg_replyLimit = value
                    editable: true
                    textFromValue: function(value) {
                        return value <= 0 ? i18n("Automatic") : String(value);
                    }
                    valueFromText: function(text) {
                        var number = parseInt(text, 10);
                        return isNaN(number) ? 0 : number;
                    }
                    Accessible.name: i18n("The most tokens one reply may have")
                }
            }

            Config.SettingHelp {
                text: i18n("The most tokens one reply may have in direct chats, thinking included (1000 tokens are about 750 words). Raise it if long replies stop too early.")
                details: i18n("Automatic sets no limit for a model on your computer or your own network, and 4096 tokens for online providers. A limit above what the model supports can make an online provider refuse the request. A chat's own Response length comes before this.")
            }

            Config.ResetRow {
                Kirigami.FormData.label: i18n("Chat names:")
                changed: !autoNameCheck.checked
                onReset: autoNameCheck.checked = true

                QQC2.CheckBox {
                    id: autoNameCheck
                    text: i18n("Let the model name new chats")
                }
            }

            Config.SettingHelp {
                text: i18n("After your first message, the AI gives the chat a short title for the chat list. Turn this off to name chats yourself.")
            }

            Config.ResetRow {
                Kirigami.FormData.label: i18n("Questions:")
                changed: !askUserCheck.checked
                onReset: askUserCheck.checked = true

                QQC2.CheckBox {
                    id: askUserCheck
                    objectName: "askUserCheck"
                    text: i18n("Let the AI ask me questions")
                }
            }

            Config.SettingHelp {
                text: i18n("When it needs a choice or a missing detail, the AI can ask you in the chat and wait for your answer. Applies to chats with a provider; the agent modes ask in their own way.")
            }

            Config.ResetRow {
                Kirigami.FormData.label: i18n("Incognito chats:")
                changed: !incognitoAskCheck.checked
                onReset: incognitoAskCheck.checked = true

                QQC2.CheckBox {
                    id: incognitoAskCheck
                    objectName: "incognitoAskCheck"
                    text: i18n("Ask before leaving one that has messages")
                }
            }

            Config.SettingHelp {
                text: i18n("An incognito chat (the button next to New chat, or %1) is never saved: when you leave it, its messages are gone. With this on, you are asked first.", ShortcutList.keysFor("incognito", page.chatShortcuts))
            }

            RowLayout {
                Kirigami.FormData.label: i18n("Default workspace for new chats:")
                spacing: Kirigami.Units.smallSpacing

                QQC2.TextField {
                    id: workspaceField
                    objectName: "defaultWorkspaceField"
                    Layout.fillWidth: true
                    Layout.minimumWidth: Kirigami.Units.gridUnit * 8
                    maximumLength: 4096
                    text: Paths.tilde(page.cfg_openCodeWorkspaceCwd, page.home)
                    onTextEdited: page.cfg_openCodeWorkspaceCwd = Paths.expand(text, page.home)
                    placeholderText: i18n("No workspace")
                    Accessible.name: i18n("Default workspace for new chats")
                }
                QQC2.Button {
                    icon.name: "folder-open"
                    onClicked: workspaceDialog.open()
                    Accessible.name: i18n("Choose a folder")
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: i18n("Choose a folder")
                }
            }

            Config.FolderCheck {
                id: workspaceCheck
                path: page.cfg_openCodeWorkspaceCwd.trim()
            }
            Config.SettingHelp {
                objectName: "workspaceMissing"
                visible: workspaceCheck.path !== "" && workspaceCheck.known && !workspaceCheck.exists
                text: i18n("There is no folder here. New chats would get a workspace that doesn't exist, so OpenCode and Pi couldn't start in it. Choose an existing folder.")
                color: Kirigami.Theme.negativeTextColor
            }

            Config.SettingHelp {
                text: i18n("A folder on your computer that new chats work in, for example a project you are coding. Copied into a chat when it is created. Leave empty for no workspace. Each chat can change its own in the bar above the chat.")
                details: i18n("The agent modes (OpenCode and Pi) read and change files in this folder.")
            }

            Kirigami.Separator {
                Kirigami.FormData.isSection: true
                Kirigami.FormData.label: i18n("Model settings per chat")
            }

            Config.ResetRow {
                Kirigami.FormData.label: i18n("Chats:")
                changed: perChatSwitch.checked
                onReset: perChatSwitch.checked = false

                QQC2.Switch {
                    id: perChatSwitch
                    objectName: "perChatSwitch"
                    text: i18n("Let chats have their own model settings")
                    Accessible.description: i18n("When off, every chat uses the model settings from Settings. A chat's own settings are kept but ignored.")
                }
            }

            Config.SettingHelp {
                text: perChatSwitch.checked
                    ? i18n("A chat can choose its own provider and model in its Chat info panel. The way it sends messages (directly, OpenCode or Pi) stays the one it was started with.")
                    : i18n("Every chat uses the provider and model from Settings (a chat always keeps the way it was started: directly, OpenCode or Pi). Any model settings a chat already has are kept, and come back if you turn this on.")
            }

            QQC2.RadioButton {
                id: chatWinsRadio
                objectName: "chatWinsRadio"
                visible: perChatSwitch.checked
                Kirigami.FormData.label: i18n("When they differ:")
                text: i18n("This chat's settings win")
                checked: page.cfg_perChatPriority !== "main"
                onClicked: page.cfg_perChatPriority = "chat"
                // help: next
            }

            QQC2.RadioButton {
                id: mainWinsRadio
                objectName: "mainWinsRadio"
                visible: perChatSwitch.checked
                text: i18n("Main settings win")
                checked: page.cfg_perChatPriority === "main"
                onClicked: page.cfg_perChatPriority = "main"
            }

            Config.SettingHelp {
                visible: perChatSwitch.checked
                text: chatWinsRadio.checked
                    ? i18n("A chat that has its own settings uses them; anything it leaves empty comes from the main settings.")
                    : i18n("The main settings are used. A chat's own settings only fill in what the main settings leave empty, such as a model.")
            }

            Config.ResetRow {
                Kirigami.FormData.label: i18n("Switching models:")
                changed: !warnModelSwitchCheck.checked
                onReset: warnModelSwitchCheck.checked = true

                QQC2.CheckBox {
                    id: warnModelSwitchCheck
                    objectName: "warnModelSwitchCheck"
                    text: i18n("Warn that switching models resets the provider's cache")
                }
            }

            Config.SettingHelp {
                text: i18n("A provider keeps the start of a conversation cached, so later messages cost fewer input tokens. Switching a chat to another model starts that cache over, so the next message may use more input tokens. The warning shows in the status line above the message box for a few seconds.")
            }

            Kirigami.Separator {
                Kirigami.FormData.isSection: true
                Kirigami.FormData.label: i18n("Prompt templates")
            }

            Config.SettingHelp {
                objectName: "templatesHelp"
                text: i18n("A template is a message you use often, saved under a short name. In the chat box, type / and the name (for example /summarize) and the saved text appears, ready to edit or send. Typing / alone lists your templates and the built-in commands.")
            }

            Config.TemplatesEditor {
                id: templates
                Kirigami.FormData.label: i18n("Insert with /name:")
                Kirigami.FormData.labelAlignment: Qt.AlignTop
                Layout.fillWidth: true
            }

            Config.SettingHelp {
                text: i18n("Add a template with a short name and the text it stands for.")
            }
        }

        Config.BehaviourSettings {
            id: behaviour
            Layout.fillWidth: true
            twinFormLayouts: [chatForm]
        }
    }
}
