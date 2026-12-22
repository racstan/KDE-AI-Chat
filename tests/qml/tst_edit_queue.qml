// Editing, retrying or regenerating while a reply streams and a message is queued: one request
// runs, the replaced one is aborted, the queued message stays and goes after the new reply. The
// real request code (chat/DirectRequest.qml, DirectToolRounds.qml, ReplyEvents.qml,
// SendController.qml, MessageEdits.qml) runs against a fake XMLHttpRequest that
// plays back streamed provider replies, with the real chat/QuestionCard.qml
// answering: tap an option, type an answer, dismiss, stop, or write something else.
import QtQuick
import QtTest

DirectChatFixture {
    id: root

    sendsQueued: true
    onRequest: function(cfg, sessionId, generation) { direct.sendDirectRequest(cfg, sessionId, generation, {}); }

    HarnessTestCase {
        id: tc
        name: "EditWhileQueued"

        function init() {
            root.xhrs = [];
            chat.messages = [{"id": "u1", "role": "user", "content": "First", "at": 1}];
            chat.loading = false;
            chat.activeXhr = null;
            chat.currentStreamIndex = -1;
            chat.currentStreamText = "";
            chat.errors = [];
            chat.sent = 0;
            chat.dropped = 0;
        }

        function roles() { return chat.messages.map(function(m) { return m.role; }).join(","); }

        // A reply is streaming (not finished) and "Second" waits in the queue.
        function streamingWithQueue() {
            chat.loading = true;
            var generation = sender.beginRequest("s1");
            direct.sendDirectRequest(root.cfg, "s1", generation, {});
            root.xhrs[0].status = 200;
            root.xhrs[0].responseText = root.textStream("Partial")[0];
            root.xhrs[0].readyState = 3;
            root.xhrs[0].onreadystatechange();
            chat.messages = chat.messages.concat([{"id": "q1", "role": "queued", "content": "Second", "at": 2}]);
            compare(root.xhrs.length, 1);
            verify(chat.loading);
        }

        function checkOneLive() {
            compare(root.xhrs.length, 2, "one new request, not two");
            verify(root.xhrs[0].aborted, "the replaced request was really aborted");
            verify(!root.xhrs[1].aborted);
            compare(roles(), "user,queued");
            verify(root.xhrs[1].sent.messages.map(function(m) { return m.content; }).join("|").indexOf("Second") < 0, "the queued message is not in the new request");
            // The new reply finishes; only now the queued message is sent.
            root.xhrs[1].play(200, root.textStream("Fresh"));
            compare(root.xhrs.length, 3);
            verify(root.xhrs[2].sent.messages.map(function(m) { return m.content; }).join("|").indexOf("Second") >= 0);
            verify(!root.xhrs[2].aborted);
            compare(roles().split(",").slice(0, 3).join(","), "user,assistant,user");
        }

        function test_regenerate_keeps_one_request_and_the_queue_goes_after() {
            streamingWithQueue();
            edits.regenerateResponse(1);
            checkOneLive();
        }

        function test_editing_the_prompt_keeps_one_request() {
            streamingWithQueue();
            chat.editingMessageIndex = 0;
            chat.editingDraft = "First, edited";
            edits.saveEditedMessage();
            checkOneLive();
            compare(chat.messages[0].content, "First, edited");
        }

        // Editing a finished reply changes it in place: the later turns stay and nothing is re-sent.
        function test_editing_a_reply_keeps_the_later_messages() {
            chat.messages = [{"id": "u1", "role": "user", "content": "First", "at": 1},
                             {"id": "a1", "role": "assistant", "content": "Reply with a typo", "at": 2},
                             {"id": "u2", "role": "user", "content": "Second", "at": 3},
                             {"id": "a2", "role": "assistant", "content": "Reply two", "at": 4}];
            chat.editingMessageIndex = 1;
            chat.editingDraft = "Reply, fixed";
            edits.saveEditedMessage();
            compare(roles(), "user,assistant,user,assistant");
            compare(chat.messages[1].content, "Reply, fixed");
            compare(chat.messages[3].content, "Reply two");
            compare(root.xhrs.length, 0, "nothing re-sent");
            compare(chat.dropped, 0);
        }

        // Editing an older reply while a newer one streams does not stop the stream.
        function test_editing_an_older_reply_keeps_the_stream() {
            chat.messages = [{"id": "u0", "role": "user", "content": "Zero", "at": 0},
                             {"id": "a0", "role": "assistant", "content": "Old reply", "at": 0},
                             {"id": "u1", "role": "user", "content": "First", "at": 1}];
            streamingWithQueue();
            chat.editingMessageIndex = 1;
            chat.editingDraft = "Old reply, fixed";
            edits.saveEditedMessage();
            verify(!root.xhrs[0].aborted, "the running reply goes on");
            verify(chat.loading);
            compare(chat.messages[1].content, "Old reply, fixed");
        }

        // Editing an earlier prompt drops the later turns and offers Undo.
        function test_editing_an_earlier_prompt_offers_undo() {
            chat.messages = [{"id": "u1", "role": "user", "content": "First", "at": 1},
                             {"id": "a1", "role": "assistant", "content": "Reply", "at": 2},
                             {"id": "u2", "role": "user", "content": "Second", "at": 3},
                             {"id": "a2", "role": "assistant", "content": "Reply two", "at": 4}];
            chat.editingMessageIndex = 0;
            chat.editingDraft = "First, edited";
            edits.saveEditedMessage();
            compare(chat.dropped, 1);
            compare(root.xhrs.length, 1, "the edited prompt is re-sent");
        }

        function test_retry_after_an_error_keeps_one_request() {
            streamingWithQueue();
            chat.messages = [chat.messages[0], {"role": "error", "content": "boom"}, chat.messages[2]];
            edits.retryFailedMessage(1);
            checkOneLive();
        }
    }
}
