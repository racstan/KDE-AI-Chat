"""backends/HttpDeadline.js against real sockets, under Qt 6's qmltestrunner.

QML's XMLHttpRequest ignores `timeout` (Qt 6.11), so a server that accepts the connection and never
answers hung requests forever. A local server here does exactly that (/silent), sends a reply slowly
(/trickle: a byte every 150 ms) or answers at once (/fast); a generated QML test arms the deadline
on real requests to it.
"""
import os
import socketserver
import tempfile
import threading
import time

import pytest

from tests import test_qml as qml

REQUIRED, RUNNER, ROOT = qml.REQUIRED, qml.RUNNER, qml.ROOT

UI = os.path.join(ROOT, "org.kde.plasma.kdeaichat", "contents", "ui")
JS = os.path.join(UI, "backends", "HttpDeadline.js")


class _Handler(socketserver.BaseRequestHandler):
    def handle(self):
        request = self.request.recv(65536).decode("latin-1")
        path = request.split(" ")[1] if " " in request else ""
        if path.startswith("/silent"):
            time.sleep(8)
            return
        body = b"abcdefgh"
        head = b"HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nConnection: close\r\nContent-Length: %d\r\n\r\n" % len(body)
        if path == "/fast":
            self.request.sendall(head + body)
            return
        self.request.sendall(head)
        try:
            for byte in body:
                time.sleep(0.15)
                self.request.sendall(bytes([byte]))
        except OSError:
            pass  # the request was aborted (the time limit ran out)


class _Server(socketserver.ThreadingTCPServer):
    daemon_threads = True
    allow_reuse_address = True


QML = r'''
import QtQuick
import QtTest
import "%(js)s" as HttpDeadline
import "%(ui)s/backends/DirectBackend.js" as DirectBackend
import "%(ui)s/backends/DirectStream.js" as DirectStream
import "%(ui)s/backends/OpenCodeProbe.js" as OpenCodeProbe
import "%(ui)s/ProviderCheck.js" as ProviderCheck

TestCase {
    name: "HttpDeadline"
    readonly property string base: "http://127.0.0.1:%(port)d"

    function request(path, ms, idle) {
        var r = {"timedOut": false, "done": false, "status": -1, "text": "", "finishes": 0, "at": 0};
        var started = Date.now();
        var xhr = new XMLHttpRequest();
        function finish(timedOut) {
            r.finishes++;
            if (r.done) return;
            r.done = true; r.timedOut = timedOut; r.at = Date.now() - started;
            r.status = xhr.status; r.text = timedOut ? "" : String(xhr.responseText);
        }
        xhr.open("GET", base + path, true);
        xhr.onreadystatechange = function() { if (xhr.readyState === 4) finish(false); };
        HttpDeadline.arm(xhr, ms, function() { finish(true); }, {"idle": idle});
        xhr.send();
        return r;
    }

    function test_silent_server_times_out() {
        var r = request("/silent", 400, false);
        tryVerify(function() { return r.done; }, 3000, "a silent server no longer hangs the request");
        verify(r.timedOut);
        verify(r.at >= 350 && r.at < 2000, r.at);
    }

    function test_idle_limit_lets_a_slow_reply_finish() {
        var r = request("/trickle", 500, true);
        tryVerify(function() { return r.done; }, 5000);
        verify(!r.timedOut, "data kept arriving within the limit");
        compare(r.text, "abcdefgh");
    }

    function test_total_limit_cuts_a_slow_reply() {
        var r = request("/trickle", 500, false);
        tryVerify(function() { return r.done; }, 3000);
        verify(r.timedOut);
    }

    function test_fast_reply_is_not_touched_later() {
        var r = request("/fast", 300, false);
        tryVerify(function() { return r.done; }, 3000);
        verify(!r.timedOut);
        compare(r.text, "abcdefgh");
        wait(500);
        compare(r.finishes, 1, "no time-out after the reply");
    }

    function test_factory_makes_timeout_and_ontimeout_work() {
        var r = {"timedOut": false, "calls": 0, "status": -1};
        var xhr = HttpDeadline.create();
        xhr.open("GET", base + "/silent", true);
        xhr.timeout = 400;
        xhr.ontimeout = function() { r.timedOut = true; r.calls++; };
        xhr.onreadystatechange = function() { if (xhr.readyState === 4) { r.calls++; r.status = xhr.status; } };
        xhr.send();
        tryVerify(function() { return r.timedOut; }, 3000);
        wait(100);
        compare(r.status, 0, "the request was aborted");
        var fast = HttpDeadline.create(), text = "";
        fast.open("GET", base + "/trickle", true);
        fast.timeout = 500;
        fast.ontimeout = function() { text = "timed out"; };
        fast.onreadystatechange = function() { if (fast.readyState === 4) text = String(fast.responseText); };
        fast.send();
        tryVerify(function() { return text !== ""; }, 5000);
        compare(text, "abcdefgh", "a reply that keeps arriving is not cut");
    }

    // The modules that used to hang, as the widget calls them (with HttpDeadline.create).
    function test_direct_send_to_a_silent_provider_ends_with_an_error() {
        var events = [];
        DirectBackend.send({"type": "openai", "baseUrl": base + "/silent/v1", "model": "m", "messages": [{"role": "user", "content": "hi"}],
                            "thinkFactory": DirectStream.createThinkSplitter, "xhrFactory": HttpDeadline.create, "timeoutMs": 500,
                            "onEvent": function(e) { events.push(e); }});
        tryVerify(function() { return events.some(function(e) { return e.type === "done"; }); }, 4000, "the send ends by itself");
        var error = events.filter(function(e) { return e.type === "error"; })[0];
        verify(error && error.message.indexOf("timed out") >= 0, JSON.stringify(events));
    }

    function test_provider_check_and_opencode_look_time_out() {
        var listed = null, looked = null;
        ProviderCheck.listModels({"id": "x", "type": "openai", "baseUrl": base + "/silent/v1"}, "k", function(r) { listed = r; },
                                 {"xhrFactory": HttpDeadline.create, "timeout": 500});
        OpenCodeProbe.probe({"xhrFactory": HttpDeadline.create, "baseUrl": base + "/silent", "timeout": 300}, function(r) { looked = r; });
        tryVerify(function() { return listed !== null && looked !== null; }, 4000);
        verify(!listed.ok, JSON.stringify(listed));
        compare(looked.kind, "timeout");
    }

    function test_no_limit_is_a_no_op() {
        var xhr = new XMLHttpRequest();
        var handle = HttpDeadline.arm(xhr, 0, function() {});
        handle.touch(); handle.clear();
        verify(!xhr.onreadystatechange, "nothing wrapped");
    }
}
'''


@pytest.mark.skipif(RUNNER is None and not REQUIRED, reason="Qt 6 qmltestrunner not installed")
def test_http_deadline_with_real_sockets():
    server = _Server(("127.0.0.1", 0), _Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "tst_http_deadline.qml")
            with open(path, "w") as handle:
                handle.write(QML % {"js": "file://" + os.path.abspath(JS), "ui": "file://" + os.path.abspath(UI), "port": server.server_address[1]})
            output = qml._run(path, dict(os.environ))
            assert "0 failed" in output, output
    finally:
        server.shutdown()
        server.server_close()
