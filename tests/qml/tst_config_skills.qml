// Settings › Tools › Skills (config/SkillsSettings.qml): the found skills with their sources and a switch each,
// Reload, Open skills folder, the hint when none are found and the note while the feature is off. The helper
// and the file manager are stand-ins.
import QtQuick
import QtQuick.Layouts
import QtTest
import org.kde.kirigami as Kirigami

Item {
    id: root
    width: 560
    height: 520

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(singular, plural, count) {
        return (count === 1 ? singular : plural).replace("%1", count);
    }

    property var helperCalls: []
    property var opened: []
    property var found: []
    QtObject {
        id: helper
        function run(command, payload, onDone) {
            root.helperCalls = root.helperCalls.concat([{"command": command, "payload": payload}]);
            onDone(JSON.stringify({"folder": "/home/me/.local/share/kdeaichat/skills", "skills": root.found}), 0, "");
        }
    }
    QtObject {
        id: page
        property string cfg_skillsOnJson: "[\"user:pdf\"]"
        property var helperRunner: helper
    }

    Rectangle {
        anchors.fill: parent
        color: Kirigami.Theme.backgroundColor
    }

    HarnessTestCase {
        id: tc
        name: "ConfigSkills"

        readonly property url uiDir: Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/")
        property var form: null

        function open(enabled) {
            var component = Qt.createComponent(uiDir + "config/SkillsSettings.qml");
            verify(component.status === Component.Ready, component.errorString());
            form = component.createObject(root, {"width": root.width, "owner": page, "configuration": {"skillsEnabled": enabled},
                                                 "openUrl": function(url) { root.opened = root.opened.concat([url]); }});
            verify(form !== null);
            return form;
        }
        function init() {
            root.helperCalls = [];
            root.opened = [];
            page.cfg_skillsOnJson = "[\"user:pdf\"]";
            root.found = [
                {"id": "user:pdf", "source": "user", "name": "pdf", "description": "Work with PDF files: read, merge, split and fill in forms, and a very long description that goes on and on so it has to be cut short"},
                {"id": "claude:review", "source": "claude", "name": "review", "description": "Review code"},
                {"id": "opencode:deploy", "source": "opencode", "name": "deploy", "description": "Deploy the app"}
            ];
        }
        function cleanup() {
            if (form)
                form.destroy();
            form = null;
            wait(50);
        }
        function switches() {
            var out = [];
            (function walk(item) {
                if (!item) return;
                if (item.objectName === "skillSwitch") out.push(item);
                var kids = item.children || [];
                for (var i = 0; i < kids.length; i++) walk(kids[i]);
            })(form);
            return out;
        }

        function test_lists_every_skill_with_its_source_and_switch() {
            open(true);
            tryCompare(form, "loaded", true);
            compare(root.helperCalls[0].command, "skills_list");
            var s = switches();
            compare(s.length, 3);
            verify(s[0].text.indexOf("pdf") === 0 && s[0].text.indexOf("Your skills folder") > 0);
            verify(s[1].text.indexOf("Claude skills folder") > 0);
            verify(s[2].text.indexOf("OpenCode skills folder") > 0);
            compare(s[0].checked, true);
            compare(s[1].checked, false);   // found skills of other folders are off until switched on
            compare(s[2].checked, false);
            wait(100);
            screenshot(root, "config-skills");
        }

        function test_switching_one_on_and_off_saves_the_list() {
            open(true);
            tryCompare(form, "loaded", true);
            wait(100);   // the rows take their places
            mouseClick(switches()[1]);
            compare(JSON.parse(page.cfg_skillsOnJson).sort(), ["claude:review", "user:pdf"]);
            mouseClick(switches()[0]);
            compare(JSON.parse(page.cfg_skillsOnJson), ["claude:review"]);
        }

        function test_reload_asks_again() {
            open(true);
            tryCompare(form, "loaded", true);
            root.found = [];
            mouseClick(findChild(form, "reloadSkills"));
            compare(root.helperCalls.length, 2);
            compare(switches().length, 0);
            tryCompare(findChild(form, "noSkills"), "visible", true);
        }

        function test_no_skills_shows_how_to_add_one() {
            root.found = [];
            open(true);
            tryCompare(form, "loaded", true);
            verify(findChild(form, "noSkills").visible);
            verify(findChild(form, "noSkills").text.indexOf("SKILL.md") > 0);
            wait(100);
            screenshot(root, "config-skills-empty");
        }

        function test_open_folder_makes_sure_it_exists_then_opens_it() {
            open(true);
            tryCompare(form, "loaded", true);
            mouseClick(findChild(form, "openSkillsFolder"));
            compare(root.helperCalls[1].payload.ensureFolder, true);
            compare(root.opened, ["file:///home/me/.local/share/kdeaichat/skills"]);
        }

        function test_off_shows_a_note_and_asks_nothing() {
            open(false);
            wait(100);
            compare(root.helperCalls.length, 0);
            verify(findChild(form, "skillsOffNote").visible);
            compare(switches().length, 0);
        }
    }
}
