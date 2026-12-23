"""OpenCode event relay: passes an OpenCode server's event stream on to the widget, and ends it when asked.

OpenCode never ends its event stream, and Qt 6.12 doesn't close the connection of a request that was stopped,
so after a few replies every connection Qt allows to OpenCode was taken. The widget therefore reads the events
through this relay (all other requests go to OpenCode directly); bridge_http.py explains how a stream is ended.

Every request but /health needs `Authorization: Bearer <token>`. The port and token are written to the state
file given as the only argument (mode 0600); opencode_bridge.py starts this script and reads them there.

Routes:
  GET  /health
  GET  /events          headers X-Target (OpenCode's event address), X-Target-Authorization (optional) and
                        X-Stream-Id. Answers with OpenCode's status and stream, byte for byte.
  POST /streams/close   {id}
  POST /shutdown

Exits after SERVER_IDLE seconds without a stream. Nothing is logged or stored. Stdlib only.
"""
import http.client
import os
import socket
import sys
import time
from urllib.parse import urlsplit

# Started with `python -I`: only this file's own folder is added.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from bridge_http import JsonHandler, serve, stop_serving, streams  # noqa: E402

SERVER_IDLE = float(os.environ.get("KDEAICHAT_OPENCODE_SERVER_IDLE", 10 * 60))
CONNECT_TIMEOUT = 15
last_activity = time.monotonic()


def open_events(target, authorization):
    """(connection, its socket, response) of OpenCode's event stream."""
    parts = urlsplit(target)
    if parts.scheme not in ("http", "https") or not parts.hostname:
        raise ValueError("not a web address")
    kind = http.client.HTTPSConnection if parts.scheme == "https" else http.client.HTTPConnection
    connection = kind(parts.hostname, parts.port, timeout=CONNECT_TIMEOUT)
    try:
        headers = {"Accept": "text/event-stream"}
        if authorization:
            headers["Authorization"] = authorization
        connection.request("GET", (parts.path or "/") + ("?" + parts.query if parts.query else ""), headers=headers)
        sock = connection.sock      # the connection lets go of it when the response has no length
        response = connection.getresponse()
        sock.settimeout(None)       # a long tool run may send nothing for minutes
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_KEEPALIVE, 1)
        return connection, sock, response
    except BaseException:
        connection.close()
        raise


class Handler(JsonHandler):
    max_body = 4096

    def do_GET(self):
        global last_activity
        if self.path == "/health":
            return self._reply(200, {"ok": True})
        if not self._authorised():
            return
        if self.path != "/events":
            return self._reply(404, {"error": "not found"})
        last_activity = time.monotonic()
        try:
            connection, sock, response = open_events(self.headers.get("X-Target", ""), self.headers.get("X-Target-Authorization", ""))
        except (OSError, ValueError, http.client.HTTPException) as exc:
            return self._reply(502, {"error": "OpenCode's events can't be read: " + type(exc).__name__})

        def end():
            try:
                sock.shutdown(socket.SHUT_RDWR)     # wakes the read below
            except OSError:
                pass
        stream_id = self.headers.get("X-Stream-Id", "")[:128]
        try:
            if not streams.add(stream_id, end):
                return self._reply(410, {"error": "the stream was closed"})
            self._start_stream(response.getheader("Content-Type") or "text/event-stream", response.status)
            while True:
                try:
                    data = response.read1(65536)
                except (OSError, ValueError, http.client.HTTPException):
                    data = b""      # OpenCode went away, or end() was called
                self._send_part(data)
                if not data:
                    break
        except OSError:
            self.close_connection = True
        finally:
            streams.remove(stream_id, end)
            response.close()
            connection.close()
            last_activity = time.monotonic()

    def do_POST(self):
        if not self._authorised():
            return
        payload = self._payload()
        if payload is None:
            return
        if self.path == "/streams/close":
            return self._close_stream(payload)
        if self.path == "/shutdown":
            return self._shut_down(stop_serving)
        self._reply(404, {"error": "not found"})


def janitor():
    while True:
        time.sleep(min(30, max(0.2, SERVER_IDLE / 4)))
        if not len(streams) and time.monotonic() - last_activity > SERVER_IDLE:
            return stop_serving()


if __name__ == "__main__":
    serve(Handler, stop_serving, janitor)
