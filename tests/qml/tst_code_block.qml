// chat/CodeBlock.qml: a block with a line wider than the chat gets a horizontal
// scroll bar and room for it, without the two scroll bars switching each
// other on and off (a binding loop that fired on every streamed token).
import QtQuick
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

Item {
    id: root
    width: 320
    height: 400

    function i18n(text) { return text; }

    Rectangle {
        anchors.fill: parent
        color: "white"
    }

    Loader {
        id: loader
        width: 300
        active: false
        sourceComponent: Chat.CodeBlock {
            width: 300
            language: "sh"
        }
    }

    HarnessTestCase {
        name: "CodeBlock"

        function longLine(n) {
            var s = "";
            for (var i = 0; i < n; i++)
                s += "word" + i + " ";
            return s;
        }

        function test_1_a_long_line_has_room_for_its_scroll_bar_and_no_binding_loop() {
            failOnWarning(/Binding loop/);
            loader.active = true;
            var block = loader.item;
            verify(block);
            // Grows as a reply streams in: one line, then a long one, then several lines.
            block.code = "ls";
            wait(20);
            block.code = "echo " + longLine(40);
            wait(20);
            block.code = "echo " + longLine(40) + "\necho two\necho three";
            wait(50);
            var scroll = findChild(block, "codeScroll");
            verify(scroll);
            verify(scroll.contentWidth > scroll.width, "the line is wider than the block");
            verify(scroll.availableHeight >= scroll.contentHeight - 1,
                   "the text fits above the scroll bar (" + scroll.availableHeight + " for " + scroll.contentHeight + ")");
            screenshot(root, "code-block-long-line");
            // Taller than the block too: both bars, still no loop.
            var many = "";
            for (var i = 0; i < 40; i++)
                many += "echo " + longLine(12) + "\n";
            block.code = many;
            wait(50);
            verify(scroll.contentHeight > scroll.availableHeight, "it scrolls down");
            verify(scroll.contentWidth > scroll.availableWidth, "and sideways");
            block.code = "short";
            wait(50);
            verify(scroll.availableHeight >= scroll.contentHeight - 1, "a short block shows all of it again");
            loader.active = false;
        }
    }
}
