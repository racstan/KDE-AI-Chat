// Charts and diagrams in replies: chat/ChartBlock.qml draws `chart` blocks natively, chat/MermaidBlock.qml shows the
// picture the helper made (here a recorded one, no process), an invalid spec stays a code block and
// Settings › Features › Charts and diagrams (visualsEnabled) off keeps both as code.
import QtQuick
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 560
    height: 760

    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(one, many, n) { return (n === 1 ? one : many).replace("%1", n); }

    FakeChat { id: fakeChat }

    Rectangle { anchors.fill: parent; color: Kirigami.Theme.backgroundColor }

    readonly property string bar: '{"type":"bar","title":"Replies per day","labels":["Mon","Tue","Wed","Thu","Fri"],"series":[{"name":"Short","values":[4,7,3,9,5]},{"name":"Long","values":[2,3,6,1,4]}]}'
    readonly property string pie: '{"type":"pie","title":"Where the time goes","labels":["Reading","Writing","Meetings","Other"],"series":[{"values":[40,25,20,15]}]}'
    readonly property string line: '{"type":"line","labels":["Jan","Feb","Mar","Apr"],"series":[{"name":"Total","values":[1200,2500,1800,4200]}]}'

    function fenced(language, code) { return "Here you go:\n\n```" + language + "\n" + code + "\n```\n"; }

    Component {
        id: bodyComponent
        Chat.MessageBody { width: 520; chat: fakeChat }
    }

    Column {
        id: holder
        x: 20
        y: 10
        width: 520
        spacing: 10
    }

    HarnessTestCase {
        name: "Visuals"

        property var body: null

        function show(text) {
            if (body) body.destroy();
            body = createTemporaryObject(bodyComponent, holder, {"text": text});
            wait(50);
            return body;
        }

        function init() {
            fakeChat.plasmoid = {"configuration": {"firstRunDismissed": true}};
        }

        function test_bar_chart() {
            show(fenced("chart", root.bar));
            var block = findChild(body, "chartBlock");
            verify(block !== null);
            compare(block.title, "Replies per day");
            compare(findChild(block, "chartDraw").spec.series.length, 2);
            compare(findChild(block, "chartLegend").visible, true);
            tryVerify(function() { return block.height > 100; });
            wait(300);
            screenshot(root, "visuals-bar-chart");
        }

        function test_pie_chart() {
            show(fenced("chart", root.pie));
            var block = findChild(body, "chartBlock");
            verify(block !== null);
            compare(findChild(block, "chartDraw").spec.type, "pie");
            wait(300);
            screenshot(root, "visuals-pie-chart");
        }

        function test_line_chart_in_dark_text_still_draws() {
            show(fenced("chart", root.line));
            verify(findChild(body, "chartBlock") !== null);
            wait(300);
            screenshot(root, "visuals-line-chart");
        }

        function test_invalid_spec_stays_code() {
            show(fenced("chart", '{"type":"bar","series":[{"values":["x"]}]}'));
            compare(findChild(body, "chartBlock"), null);
            verify(findChild(body, "codeBlock") !== null);
            show(fenced("chart", "not json at all"));
            compare(findChild(body, "chartBlock"), null);
            verify(findChild(body, "codeBlock") !== null);
        }

        function test_switch_off_keeps_code_and_starts_nothing() {
            fakeChat.plasmoid = {"configuration": {"firstRunDismissed": true, "visualsEnabled": false}};
            show(fenced("chart", root.bar) + "\n" + fenced("mermaid", "graph TD; A-->B"));
            compare(findChild(body, "chartBlock"), null);
            compare(findChild(body, "mermaidBlock"), null);
            compare(findChildren(body, "codeBlock").length, 2);
        }

        function test_a_streaming_reply_stays_plain() {
            body = createTemporaryObject(bodyComponent, holder, {"text": fenced("chart", root.bar), "streaming": true});
            compare(findChild(body, "chartBlock"), null);
        }

        function test_mermaid_ready_and_larger_view() {
            var calls = [];
            var block = createTemporaryObject(mermaidComponent, holder, {"code": "flowchart LR\n A-->B", "chat": fakeChat,
                "runHelper": function(command, payload, onDone) {
                    calls.push({"command": command, "payload": payload});
                    onDone(JSON.stringify({"type": "visuals", "ok": true, "path": Qt.resolvedUrl("../fixtures/mermaid-flow.png").toString().replace("file://", ""),
                                           "width": 1180, "height": 384, "cached": true, "error": "", "code": ""}), 0, "");
                }});
            compare(calls.length, 1);
            compare(calls[0].command, "visuals_render");
            compare(calls[0].payload.kind, "mermaid");
            compare(block.status, "ready");
            var image = findChild(block, "mermaidImage");
            verify(image !== null);
            tryCompare(image, "status", Image.Ready);
            verify(image.width <= block.width);
            wait(200);
            screenshot(root, "visuals-mermaid");
            verify(findChild(block, "visualCode").visible === false);
            mouseClick(findChild(block, "visualShowCode"));
            compare(findChild(block, "visualCode").visible, true);
            mouseClick(findChild(block, "visualShowCode"));
            mouseClick(findChild(block, "visualOpenLarger"));
            tryCompare(block.viewer, "visible", true);
            block.viewer.close();
        }

        function test_mermaid_failure_shows_code_and_reason() {
            var block = createTemporaryObject(mermaidComponent, holder, {"code": "flowchart LR\n A-->B", "chat": fakeChat,
                "runHelper": function(command, payload, onDone) {
                    onDone(JSON.stringify({"type": "visuals", "ok": false, "error": "Qt WebEngine is not installed.", "code": "no-webengine"}), 0, "");
                }});
            compare(block.status, "failed");
            compare(findChild(block, "visualCode").visible, true);
            compare(findChild(block, "visualOpenLarger").visible, false);
            verify(findChild(block, "visualNote").text.indexOf("Qt WebEngine is not installed.") >= 0);
        }

        function test_mermaid_helper_down_shows_code() {
            var block = createTemporaryObject(mermaidComponent, holder, {"code": "flowchart LR\n A-->B", "chat": fakeChat,
                "runHelper": function(command, payload, onDone) { onDone("", 1, "helper unavailable"); }});
            compare(block.status, "failed");
            compare(findChild(block, "visualCode").visible, true);
        }

        function test_large_chart_view() {
            show(fenced("chart", root.bar));
            var block = findChild(body, "chartBlock");
            mouseClick(findChild(block, "visualOpenLarger"));
            tryCompare(block.viewer, "visible", true);
            block.viewer.close();
        }
    }

    Component {
        id: mermaidComponent
        Chat.MermaidBlock { width: 520 }
    }
}
