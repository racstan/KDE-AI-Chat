// Automatic fallback model (chat/DirectFallback.qml, chat/Fallback.js): the real direct request code against a
// fake XMLHttpRequest. A model that is rate-limited or down hands over to the next one of the list; a rejected
// key, a reply already on screen or the feature switched off does not.
import QtQuick
import QtTest
import "../../org.kde.plasma.kdeaichat/contents/ui/chat" as Chat

DirectChatFixture {
    id: root

    sendsQueued: true
    onRequest: function(cfg, sessionId, generation, tried) { direct.doDirectRequest(cfg, sessionId, generation, tried); }
    configuration: ({"contextRingEnabled": false, "contextMessageLimit": -1, "enableSystemPrompt": false, "disableStreaming": false,
                                  "requestTimeout": 0, "fallbackModelsEnabled": true,
                                  "fallbackModelsJson": JSON.stringify([{"provider": "q", "model": "backup-model"}, {"provider": "r", "model": "last-model"}])})
    readonly property var cfgs: ({"p": {"type": "openai-compat", "baseUrl": "https://p.test/v1", "apiKey": "k", "model": "main-model", "headers": {}},
                                  "q": {"type": "openai-compat", "baseUrl": "https://q.test/v1", "apiKey": "k2", "model": "q-default", "headers": {}},
                                  "r": {"type": "openai-compat", "baseUrl": "https://r.test/v1", "apiKey": "", "model": "x", "headers": {}}})
    providerConfig: function(p) { return Object.assign({"providerId": p}, root.cfgs[p] || {"found": false, "baseUrl": "", "apiKey": ""}); }

    Binding { target: root.direct; property: "directVariantRef"; value: directVariant }
    Chat.DirectVariant { id: directVariant; chat: root.chat }

    HarnessTestCase {
        name: "DirectFallback"

        function init() {
            root.xhrs = [];
            chat.messages = [{"id": "u1", "role": "user", "content": "Hello", "at": 1}];
            chat.loading = false;
            chat.activeXhr = null;
            chat.currentStreamIndex = -1;
            chat.currentStreamText = "";
            chat.errors = [];
            chat.sent = 0;
            root.configuration = Object.assign({}, root.configuration, {"fallbackModelsEnabled": true});
        }

        function start() {
            chat.loading = true;
            var generation = sender.beginRequest("s1");
            direct.doDirectRequest(Object.assign({"providerId": "p"}, root.cfgs.p), "s1", generation);
            compare(root.xhrs.length, 1);
        }
        function reply() { return chat.messages.filter(function(m) { return m.role === "assistant"; })[0]; }

        function test_a_rate_limited_model_hands_over_to_the_next_one() {
            start();
            root.xhrs[0].play(429, ["{\"error\": {\"message\": \"Rate limit exceeded\"}}"]);
            tryVerify(function() { return root.xhrs.length === 2; }, 1000, "the fallback model is asked");
            compare(root.xhrs[1].sent.model, "backup-model");
            compare(chat.errors.length, 0, "the first error is not shown as a failure");
            root.xhrs[1].play(200, root.textStream("Hi from the backup"));
            var answer = reply();
            verify(answer, "a reply");
            compare(answer.content, "Hi from the backup");
            compare(answer.model, "backup-model", "the reply names the model that answered");
            verify(JSON.stringify(answer.activity || answer).indexOf("couldn't answer") >= 0, "the reply says why another model answered");
            verify(!chat.loading);
        }

        function test_a_rejected_key_is_shown_not_handed_over() {
            start();
            root.xhrs[0].play(401, ["{\"error\": {\"message\": \"Invalid API key\"}}"]);
            wait(50);
            compare(root.xhrs.length, 1, "no fallback for a key problem");
            compare(chat.errors.length, 1);
        }

        function test_no_handover_once_the_reply_showed_or_when_off() {
            start();
            root.xhrs[0].status = 200;
            root.xhrs[0].responseText = root.textStream("Partial")[0];
            root.xhrs[0].readyState = 3;
            root.xhrs[0].onreadystatechange();
            root.xhrs[0].status = 0;
            root.xhrs[0].readyState = 4;
            root.xhrs[0].onreadystatechange();
            wait(50);
            compare(root.xhrs.length, 1, "part of the reply showed: no other model takes over");
            init();
            root.configuration = Object.assign({}, root.configuration, {"fallbackModelsEnabled": false});
            start();
            root.xhrs[0].play(503, ["Service Unavailable"]);
            wait(50);
            compare(root.xhrs.length, 1, "the feature is off");
        }

        function test_each_model_once_and_providers_without_a_key_skipped() {
            start();
            root.xhrs[0].play(503, ["Service Unavailable"]);
            tryVerify(function() { return root.xhrs.length === 2; }, 1000);
            root.xhrs[1].play(503, ["Service Unavailable"]);
            wait(50);
            compare(root.xhrs.length, 2, "r has no key: skipped, and nothing is asked twice");
            compare(chat.errors.length, 1, "the last failure is shown");
            verify(!chat.loading);
        }
    }
}
