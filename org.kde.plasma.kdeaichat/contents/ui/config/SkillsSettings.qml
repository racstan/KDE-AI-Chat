// Settings › Tools › Skills: the skills found on this computer, each with a switch for direct chats
// (kdeaichat/skills.py; the chat side is chat/SkillLibrary.qml). `owner` is ConfigTools.qml, which owns the
// saved value cfg_skillsOnJson (a JSON list of skill ids) and the helper runner.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "../chat/Skills.js" as Skills

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

Kirigami.FormLayout {
    id: form

    property var owner: null
    // The saved settings (tests pass their own).
    property var configuration: typeof plasmoid !== "undefined" && plasmoid ? plasmoid.configuration : null
    // Opens a folder in the file manager; tests replace it.
    property var openUrl: function(url) { Qt.openUrlExternally(url); }

    // What the helper found: [{id, source, name, description}], and the folder for your own skills.
    property var skills: []
    property string folder: ""
    property bool loaded: false
    readonly property bool featureOn: configuration ? configuration.skillsEnabled === true : false
    // The skills on in the settings (a workspace folder's skills are on in that chat and not listed here).
    readonly property var onIds: Skills.parseOn(form.owner ? form.owner.cfg_skillsOnJson : "[]")

    objectName: "skillsSettings"

    function sourceLabel(source) {
        return source === "claude" ? i18n("Claude skills folder")
             : source === "opencode" ? i18n("OpenCode skills folder")
             : i18n("Your skills folder");
    }

    function reload(ensureFolder, then) {
        if (!form.owner || !form.featureOn)
            return;
        form.owner.helperRunner.run("skills_list", {"workspace": "", "ensureFolder": ensureFolder === true}, function(stdout) {
            var result = {};
            try { result = JSON.parse(String(stdout).trim().split("\n").pop()) || {}; } catch (e) { result = {}; }
            form.skills = Array.isArray(result.skills) ? result.skills : [];
            form.folder = String(result.folder || "");
            form.loaded = true;
            if (then)
                then();
        });
    }

    function setOn(id, on) {
        var ids = form.onIds.filter(function(item) { return item !== id; });
        if (on)
            ids.push(id);
        form.owner.cfg_skillsOnJson = JSON.stringify(ids);
    }

    Component.onCompleted: reload(false)
    onFeatureOnChanged: reload(false)

    Kirigami.Separator {
        Kirigami.FormData.isSection: true
        Kirigami.FormData.label: i18n("Skills")
    }

    Kirigami.InlineMessage {
        objectName: "skillsOffNote"
        Layout.fillWidth: true
        visible: !form.featureOn
        text: i18n("Skills are off. Turn them on in Settings › Features.")
    }

    QQC2.Label {
        Layout.fillWidth: true
        Layout.maximumWidth: Kirigami.Units.gridUnit * 28
        visible: form.featureOn
        wrapMode: Text.Wrap
        text: i18n("A skill is a folder with a SKILL.md file that tells the AI how to do a job. Switch on the skills a direct chat may use. Skills are only instructions: nothing in them is run.")
    }

    RowLayout {
        Kirigami.FormData.label: i18n("Your skills folder:")
        visible: form.featureOn
        QQC2.Label {
            objectName: "skillsFolder"
            Layout.fillWidth: true
            elide: Text.ElideMiddle
            text: form.folder !== "" ? form.folder : "~/.local/share/kdeaichat/skills"
        }
        QQC2.Button {
            objectName: "openSkillsFolder"
            text: i18n("Open skills folder")
            icon.name: "folder-open"
            onClicked: {
                form.reload(true, function() { form.openUrl("file://" + form.folder); });
            }
        }
        QQC2.Button {
            objectName: "reloadSkills"
            text: i18n("Reload")
            icon.name: "view-refresh"
            onClicked: form.reload(false)
        }
    }

    SettingHelp {
        visible: form.featureOn
        text: i18n("Put one folder per skill here, each with a SKILL.md inside. Skills in ~/.claude/skills and ~/.config/opencode/skill are listed too, and stay off until you switch them on. A chat with a workspace folder also uses the skills in that folder's .claude/skills.")
    }

    QQC2.Label {
        objectName: "noSkills"
        Layout.fillWidth: true
        Layout.maximumWidth: Kirigami.Units.gridUnit * 28
        visible: form.featureOn && form.loaded && form.skills.length === 0
        wrapMode: Text.Wrap
        text: i18n("No skills found yet. To add one, make a folder in your skills folder (for example “summarize”) and put a SKILL.md in it that starts with a name: line and a description: line.")
    }

    ColumnLayout {
        Layout.fillWidth: true
        visible: form.featureOn && form.skills.length > 0
        spacing: Kirigami.Units.smallSpacing

        Repeater {
            model: form.featureOn ? form.skills : []

            delegate: ColumnLayout {
                id: row
                required property var modelData
                Layout.fillWidth: true
                Layout.maximumWidth: Kirigami.Units.gridUnit * 28
                spacing: 0

                QQC2.Switch {
                    objectName: "skillSwitch"
                    Layout.fillWidth: true
                    text: row.modelData.name + "  ·  " + form.sourceLabel(row.modelData.source)
                    checked: form.onIds.indexOf(row.modelData.id) >= 0
                    onToggled: form.setOn(row.modelData.id, checked)
                }
                QQC2.Label {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.gridUnit * 2
                    elide: Text.ElideRight
                    maximumLineCount: 2
                    wrapMode: Text.Wrap
                    font: Kirigami.Theme.smallFont
                    opacity: 0.8
                    text: row.modelData.description
                }
            }
        }
    }

    SettingHelp {
        visible: form.featureOn && form.skills.length > 0
        text: i18n("The AI sees the name and a line about each skill that is on, and reads its full instructions only when it needs them. Only direct chats use skills: OpenCode and Pi have their own.")
    }
}
