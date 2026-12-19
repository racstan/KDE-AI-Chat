// t6 (audit T1): Settings › Tools shows the MCP servers as a list; the JSON stays the setting.
import QtQuick
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui/config" as Config

Item {
    id: root
    width: 640
    height: 560

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }

    Rectangle { anchors.fill: parent; color: Kirigami.Theme.backgroundColor }

    property string saved: ""
    Config.McpServerList {
        id: list
        width: parent.width
        json: root.saved
        onEdited: json => root.saved = json
    }

    HarnessTestCase {
        name: "McpServerList"
        when: windowShown

        function init() {
            root.saved = "";
            list.openIndex = -1;
        }

        function test_1_rows_from_json() {
            root.saved = JSON.stringify({"files": {"command": "npx", "args": ["-y", "server-fs", "/home/me/my docs"]},
                                         "web": {"url": "https://mcp.example.com"}});
            compare(list.rows.length, 2);
            var rows = findChildren(list, "mcpServerRow");
            compare(rows.length, 2);
            compare(findChild(rows[0], "mcpRowName").text, "files");
            compare(findChild(rows[0], "mcpRowEdit").Accessible.name, "Edit files");
            screenshot(root, "mcp-server-list");
        }

        function test_2_add_edit_and_remove_write_the_json() {
            findChild(list, "mcpAdd").clicked();
            compare(list.openIndex, 0, "the new row opens");
            var row = findChildren(list, "mcpServerRow")[0];
            var command = findChild(row, "mcpCommand");
            verify(command.visible);
            command.forceActiveFocus();
            keyClick(Qt.Key_N); keyClick(Qt.Key_P); keyClick(Qt.Key_X);
            compare(JSON.parse(root.saved), {"server": {"command": "npx"}});
            verify(command.activeFocus, "typing keeps its place");
            var args = findChild(row, "mcpArgs");
            args.text = "-y 'my server'";
            args.textEdited();
            compare(JSON.parse(root.saved).server.args, ["-y", "my server"]);
            findChild(row, "mcpKindWeb").toggled();
            findChild(row, "mcpKindWeb").checked = true;
            findChild(row, "mcpKindWeb").toggled();
            verify(findChild(row, "mcpUrl").visible);
            verify(!findChild(row, "mcpCommand").visible);
            screenshot(root, "mcp-server-list-editing");
            findChild(row, "mcpRowRemove").clicked();
            compare(root.saved, "");
            compare(list.rows.length, 0);
        }

        function test_3_broken_json_says_so() {
            root.saved = "{ nope";
            verify(!list.valid);
            verify(findChild(list, "mcpListInvalid").visible);
            verify(!findChild(list, "mcpAdd").visible);
        }
    }
}
