// Stress test: Settings -> Tools (MCP server JSON, web search choice and key, always-allowed list). Helper and bridge are stand-ins.
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import org.kde.kirigami as Kirigami

Item {
    id: root
    width: 820
    height: 1000

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(singular, plural, count) { return (count === 1 ? singular : plural).replace("%1", count); }

    property var helperCalls: []
    property var bridgeCalls: []
    property string bridgeReply: ""
    property string keyReply: "{\"status\":\"saved\"}"

    QtObject {
        id: helper
        function run(command, payload, onDone) {
            root.helperCalls = root.helperCalls.concat([{"command": command, "payload": payload}]);
            if (command === "tools_bridge_start")
                onDone(JSON.stringify({"status": "started", "port": 41234, "token": "secret-token"}), 0, "");
            else if (command === "tools_key_set")
                onDone(root.keyReply, 0, "");
            else if (command === "tools_key_status")
                onDone("{\"brave\": true, \"tavily\": 5}", 0, "");
            else if (onDone)
                onDone("{}", 0, "");
        }
    }
    function makeXhr() {
        var x = {"readyState": 0, "status": 0, "responseText": "", "url": "", "timeout": 0,
            "open": function(method, url) { x.url = url; },
            "setRequestHeader": function() {},
            "send": function(body) {
                root.bridgeCalls = root.bridgeCalls.concat([{"url": x.url, "body": JSON.parse(body)}]);
                x.status = 200;
                x.responseText = root.bridgeReply !== "" ? root.bridgeReply : JSON.stringify({"tools": [], "errors": []});
                x.readyState = 4;
                x.onreadystatechange();
            }};
        return x;
    }

    Rectangle { anchors.fill: parent; color: Kirigami.Theme.backgroundColor }

    HarnessTestCase {
        id: tc
        name: "StressTools"
        readonly property url uiDir: Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/")
        property var page: null

        function open(cfg, width) {
            var component = Qt.createComponent(uiDir + "ConfigTools.qml");
            verify(component.status === Component.Ready, component.errorString());
            page = component.createObject(root, Object.assign({"width": width || root.width, "height": root.height, "helperRunner": helper, "toolXhrFactory": root.makeXhr}, cfg || {}));
            verify(page !== null);
            wait(30);
            return page;
        }
        function init() { root.helperCalls = []; root.bridgeCalls = []; root.bridgeReply = ""; root.keyReply = "{\"status\":\"saved\"}"; }
        function cleanup() { if (page) page.destroy(); page = null; wait(100); }
        function named(n) { var w = findChild(page, n); verify(w, n); return w; }

        function test_server_json_feedback_for_odd_text() {
            open();
            var area = named("serversArea"), st = named("serversStatus");
            var cases = {"": "Valid. No servers.", "   \n ": "Valid. No servers.", "{}": "Valid. No servers.", "[]": "it must be an object", "null": "it must be an object",
                         "5": "it must be an object", "\"x\"": "it must be an object", "{": "Not valid JSON", "{'a':1}": "Not valid JSON", "{\"a\":{}}": "can't be used: a.",
                         "{\"a\":{},\"a\":{}}": "can't be used: a.", "{\"mcpServers\":{\"a\":{},\"b\":{}}}": "can't be used: a, b.", "{\"ok\":{\"command\":\"x\"},\"f\":{\"url\":\"ftp://x\"}}": "can't be used: f.", "{\"mcpServers\":5}": "can't be used: mcpServers.",
                         "{\"mcpServers\":null}": "can't be used: mcpServers.", "\u0000": "Not valid JSON", "{\"__proto__\":{\"x\":1}}": "Valid JSON"};
            for (var text in cases) {
                area.text = text;
                verify(st.text.indexOf(cases[text]) >= 0, JSON.stringify(text) + " -> " + st.text);
            }
        }
        function test_huge_server_text_and_many_servers() {
            open();
            var servers = {};
            for (var i = 0; i < 500; i++) servers["s" + i] = {"command": "x", "args": ["a".repeat(100)]};
            named("serversArea").text = JSON.stringify(servers);
            compare(page.parsedServers.count, 500);
            named("serversArea").text = "{\"a\":\"" + "x".repeat(1000000) + "\"}";
            compare(page.parsedServers.count, 1);
            named("serversArea").text = "[".repeat(100000);
            compare(page.parsedServers.ok, false);
            wait(100);
        }
        function test_check_with_invalid_json_is_disabled() {
            open();
            named("serversArea").text = "{bad";
            compare(named("checkButton").enabled, false);
            named("serversArea").text = "{\"a\":{}}";
            compare(named("checkButton").enabled, true);
        }
        function test_check_with_hostile_server_names_shows_them_as_plain_text() {
            open({"cfg_webSearchProvider": "none"});
            page.webFetchOn = false;
            var names = ["<b>x</b>", "a\nb", "\"; rm -rf ~ $(x) `y`", "😀", "x".repeat(2000)];
            var servers = {};
            names.forEach(function(n) { servers[n] = {"command": "x"}; });
            named("serversArea").text = JSON.stringify(servers);
            root.bridgeReply = JSON.stringify({"tools": [{"name": "t", "server": names[0]}], "errors": [{"server": names[1], "message": "<i>boom</i>\n" + "z".repeat(5000)}]});
            named("checkButton").clicked();
            tryVerify(() => named("checkResults").visible, 3000);
            var rows = findChildren(page, "checkRow");
            compare(rows.length, names.length);
            rows.forEach(function(r) { compare(r.textFormat, Text.PlainText); });
            wait(100);
            screenshot(page, "stress-tools-hostile-names");
        }
        function test_check_with_bridge_garbage() {
            open();
            named("serversArea").text = "{\"a\":{}}";
            var replies = ["", "not json", "null", "[]", "{\"tools\": 5}", "{\"tools\": [{}], \"errors\": [{}]}", "{\"tools\": {}, \"errors\": \"x\"}"];
            replies.forEach(function(r) {
                root.bridgeReply = r;
                named("checkButton").clicked();
                wait(60);
                verify(page !== null);
            });
            // the page must leave the "Checking…" state for every reply
            compare(page.checking, false, "still checking after a garbage reply");
        }
        function test_json_null_replies_do_not_throw() {
            open({"cfg_webSearchProvider": "brave"});
            root.keyReply = "null";
            named("keyField").text = "k";
            named("saveKeyButton").clicked();
            page.saveConfig();
            compare(page.keyMessageIsError, true);
            root.keyReply = "{\"status\":\"saved\"}";
            named("serversArea").text = "{\"a\":{}}";
            root.bridgeReply = "{\"tools\":[null,{\"name\":\"t\",\"server\":\"a\"}],\"errors\":[null]}";
            named("checkButton").clicked();
            tryCompare(page, "checking", false, 3000);
            compare(page.checkRows.length, 1);
            compare(page.checkRows[0].ok, true);
        }
        function test_broken_json_message_says_where() {
            open();
            named("serversArea").text = "{\n\"a\": {,}";
            var t = named("serversStatus").text;
            verify(t.indexOf("JSON.parse") < 0, t);
        }
        function test_search_provider_unknown_value_and_cycle() {
            open({"cfg_webSearchProvider": "bogus"});
            compare(named("searchCombo").currentIndex, 0);
            compare(page.cfg_webSearchProvider, "bogus");
            var c = named("searchCombo");
            for (var i = 0; i < c.count; i++) { c.currentIndex = i; c.activated(i); compare(page.cfg_webSearchProvider, c.currentValue); }
            for (var n = 0; n < 60; n++) { c.currentIndex = n % c.count; c.activated(n % c.count); }
        }
        function test_key_row_visible_only_for_services_that_need_a_key() {
            open();
            var c = named("searchCombo");
            ["none", "searxng", "brave", "tavily"].forEach(function(v) {
                page.cfg_webSearchProvider = v;
                compare(named("keyField").visible, v === "brave" || v === "tavily", v);
                compare(named("searxField").visible, v === "searxng", v);
            });
        }
        function test_save_key_hostile_values_clear_the_field_and_go_only_to_the_helper() {
            open({"cfg_webSearchProvider": "brave"});
            var odd = ["  sk-secret-123  ", "a\nb", "x".repeat(5000), "\"; rm -rf ~ $(x) `y`", "😀"];
            odd.forEach(function(k) {
                root.helperCalls = [];
                named("keyField").text = k;
                named("saveKeyButton").clicked();
                compare(named("keyField").text, "", "the key is cleared from the field at once");
                page.saveConfig();
                var call = root.helperCalls.filter(function(c) { return c.command === "tools_key_set"; })[0];
                verify(call, "helper call");
                compare(call.payload.key, k);
            });
            for (var name in page)
                if (typeof page[name] === "string")
                    verify(page[name].indexOf("sk-secret-123") < 0, "the key is kept in page." + name);
            verify(page.cfg_toolServers.indexOf("sk-secret-123") < 0);
        }
        function test_save_whitespace_key_does_nothing_and_remove_is_empty_key() {
            open({"cfg_webSearchProvider": "tavily"});
            named("keyField").text = "   ";
            named("saveKeyButton").clicked();
            compare(root.helperCalls.filter(function(c) { return c.command === "tools_key_set"; }).length, 0);
            page.keyStatus = {"brave": false, "tavily": true};
            named("removeKeyButton").clicked();
            page.saveConfig();
            var call = root.helperCalls.filter(function(c) { return c.command === "tools_key_set"; })[0];
            compare(call.payload.key, "");
            compare(call.payload.name, "tavily");
        }
        function test_save_key_with_each_kind_of_reply() {
            open({"cfg_webSearchProvider": "brave"});
            ["", "garbage", "{}", "{\"status\":\"error\",\"message\":\"KWallet is locked.\"}", "{\"status\":\"error\"}", "[]"].forEach(function(r) {
                root.keyReply = r;
                named("keyField").text = "k";
                named("saveKeyButton").clicked();
                page.saveConfig();
                wait(30);
                verify(named("keyStatusLabel").text !== "", r);
                compare(named("keyStatusLabel").text === "The key is saved.", false, "reply " + JSON.stringify(r) + " must not say saved");
            });
        }
        function test_key_status_garbage_from_helper_is_booleans_only() {
            open({"cfg_webSearchProvider": "tavily"});
            compare(page.keyStatus.tavily, false, "5 is not a saved key");
            compare(page.keyStatus.brave, true);
        }
        function test_searxng_address_is_not_checked_on_the_page() {
            open({"cfg_webSearchProvider": "searxng"});
            var bad = ["javascript:alert(1)", "file:///etc/passwd", "ftp://x", "no scheme.example.org", "http://has space/", "http://127.0.0.1:8080", "", "x".repeat(10000), "http://user:pass@host/"];
            bad.forEach(function(u) { named("searxField").text = u; compare(page.cfg_searxngUrl, u); });
            // informational finding: no message tells the user the address is unusable
            var field = named("searxField");
            field.text = "javascript:alert(1)";
            verify(findChild(page, "searxError") !== null && findChild(page, "searxError").visible);
        }
        // The tools of the rule list (config/ToolRulesEditor.qml), as shown.
        function ruleTools() {
            var out = [];
            (function walk(item) {
                if (item.objectName === "ruleRow" && item.visible) out.push(item.children[0].text);
                for (var i = 0; i < (item.children || []).length; i++) walk(item.children[i]);
            })(page);
            return out;
        }
        function test_allowed_list_with_odd_json() {
            var cases = {"[]": [], "": [], "{bad": [], "null": [], "{}": [], "\"x\"": [], "[\"a\",\"b\"]": ["a in all chats", "b in all chats"],
                         "[1,null,{\"a\":1}]": [], "[\"<b>x</b>\"]": ["<b>x</b> in all chats"]};
            for (var j in cases) {
                open({"cfg_toolsAlwaysAllowed": j});
                wait(20);
                compare(ruleTools(), cases[j], j);
                compare(named("noRules").visible, cases[j].length === 0, j);
                compare(named("askAgainButton").enabled, cases[j].length > 0, j);
                page.destroy(); page = null; wait(20);
            }
        }
        function test_rule_json_garbage_shows_no_rules() {
            ["{bad", "[]", "null", "{\"deny\": 5, \"projects\": [1]}", "{\"projects\": {\"p\": {\"allow\": [null, {}]}}}"].forEach(function(j) {
                open({"cfg_toolRulesJson": j});
                wait(20);
                compare(ruleTools(), [], j);
                page.destroy(); page = null; wait(20);
            });
        }
        function test_ask_again_clears() {
            open({"cfg_toolsAlwaysAllowed": "[\"a\",\"b\"]"});
            named("askAgainButton").clicked();
            compare(page.cfg_toolsAlwaysAllowed, "[]");
            compare(named("askAgainButton").enabled, false);
        }
        function test_nothing_secret_is_a_cfg_property() {
            open();
            for (var name in page)
                if (name.indexOf("cfg_") === 0)
                    verify(!/apikey|token|password|sessions|messages|key$/i.test(name), name);
        }
        function test_screens() {
            var servers = {}; for (var i = 0; i < 40; i++) servers["server-" + i] = {"command": "x", "args": ["a".repeat(80)], "env": {"K": "v"}};
            open({"cfg_toolServers": JSON.stringify(servers, null, 2), "cfg_webSearchProvider": "searxng", "cfg_searxngUrl": "https://x.example/" + "p/".repeat(100),
                  "cfg_toolsAlwaysAllowed": JSON.stringify(["mcp__" + "t".repeat(300), "a"])});
            wait(300);
            screenshot(page, "stress-tools-wide");
            page.destroy(); page = null; wait(30);
            open({"cfg_toolServers": JSON.stringify(servers, null, 2), "cfg_webSearchProvider": "brave"}, 420);
            wait(300);
            screenshot(page, "stress-tools-narrow");
            // Nothing sticks out past the right edge of a 420 px page.
            var names = ["serversArea", "keyField", "saveKeyButton", "removeKeyButton"];
            for (var n = 0; n < names.length; n++) {
                var w = named(names[n]);
                while (w.parent && !(w instanceof QQC2.ScrollView) && names[n] === "serversArea")
                    w = w.parent;
                // The JSON box shows only with "Edit as JSON…" (t6); the list stands in for it.
                if (names[n] === "serversArea" && !w.visible)
                    w = named("mcpServerList");
                var right = w.mapToItem(page, w.width, 0).x;
                verify(right <= page.width, names[n] + " ends at " + right + " of " + page.width);
            }
        }
    }
}
