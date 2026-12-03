"""popout_window: the KWin script that keeps the pop-out chat above other windows and puts it back."""
import json
import os
import subprocess
import sys

import pytest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "org.kde.plasma.kdeaichat", "contents", "ui"))
from kdeaichat import minidbus, popout_window  # noqa: E402


class FakeBus:
    """Records KWin calls; answers like KWin would after running the script (or not at all)."""

    def __init__(self, answer=None, sid=3, fail=None):
        self.unique_name = ":1.42"
        self.calls = []
        self.answer = answer
        self.sid = sid
        self.fail = fail
        self.replied = []
        self.script = ""
        self.closed = False

    def __call__(self):
        return self

    def call(self, dest, path, iface, member, sig="", body=(), timeout=10.0):
        self.calls.append((path, member, body))
        if self.fail == member:
            raise minidbus.DBusError("refused")
        if member == "loadScript":
            with open(body[0], encoding="utf-8") as f:
                self.script = f.read()
            assert oct(os.stat(body[0]).st_mode & 0o777) == "0o600"
            return minidbus.Message(minidbus.METHOD_RETURN, body=(self.sid,))
        return minidbus.Message(minidbus.METHOD_RETURN, body=(True,))

    def read(self, timeout=None):
        # Another message first (ignored), then KWin's answer, then nothing.
        if self.answer is None:
            return None
        if not getattr(self, "_other_sent", False):
            self._other_sent = True
            return minidbus.Message(minidbus.SIGNAL, fields={minidbus.INTERFACE: "org.other", minidbus.MEMBER: "x"})
        answer, self.answer = self.answer, None
        return answer

    def reply(self, message, sig="", body=()):
        self.replied.append(message)

    def close(self):
        self.closed = True


def result_message(data):
    return minidbus.Message(minidbus.METHOD_CALL, fields={minidbus.INTERFACE: popout_window.INTERFACE, minidbus.MEMBER: "result"},
                            sig="s", body=(json.dumps(data),))


@pytest.fixture(autouse=True)
def runtime(tmp_path, monkeypatch):
    folder = tmp_path / "run"
    folder.mkdir(mode=0o700)
    monkeypatch.setenv("XDG_RUNTIME_DIR", str(folder))
    monkeypatch.setenv("KDEAICHAT_POPOUT_PID", "4242")
    return folder


def run(payload, bus, monkeypatch):
    monkeypatch.setattr(popout_window, "connect", bus)
    return popout_window.run(payload)


def test_found_window_reports_its_place_and_cleans_up(runtime, monkeypatch):
    bus = FakeBus(result_message({"found": True, "x": 10.4, "y": -1080, "width": 600, "height": 700, "keepAbove": True}))
    out = run({"title": "KDE AI Chat", "keepAbove": True, "position": {"x": 10, "y": -1080}}, bus, monkeypatch)
    assert out == {"ok": True, "found": True, "keepAbove": True, "x": 10, "y": -1080, "width": 600, "height": 700}
    members = [c[1] for c in bus.calls]
    assert members == ["loadScript", "run", "unloadScript"]
    assert bus.calls[1][0] == "/Scripting/Script3"
    assert len(bus.replied) == 1 and bus.closed
    assert list(runtime.iterdir()) == []  # the script file is gone
    assert '"pid": 4242' in bus.script and '"keepAbove": true' in bus.script and '"bus": ":1.42"' in bus.script


def test_title_is_escaped_in_the_script(monkeypatch):
    bus = FakeBus()
    run({"title": 'Chat "x" </script>; workspace.x()'}, bus, monkeypatch)
    params = bus.script.split("var P = ", 1)[1].split(";\nfunction send", 1)[0]
    assert json.loads(params)["title"] == 'Chat "x" </script>; workspace.x()'
    assert " " not in bus.script


def test_no_answer_means_not_found(monkeypatch):
    out = run({"title": "KDE AI Chat"}, FakeBus(), monkeypatch)
    assert out == {"ok": True, "found": False}


def test_keep_above_left_out_is_null(monkeypatch):
    bus = FakeBus()
    run({"title": "KDE AI Chat", "position": {"x": True, "y": 3}}, bus, monkeypatch)
    assert '"keepAbove": null' in bus.script and '"position": null' in bus.script and '"wait": false' in bus.script


@pytest.mark.parametrize("payload", [{}, {"title": ""}, {"title": "x" * 201}, {"title": "a", "keepAbove": "yes"}])
def test_bad_payload(payload, monkeypatch):
    bus = FakeBus()
    out = run(payload, bus, monkeypatch)
    assert out["ok"] is False and "loadScript" not in [c[1] for c in bus.calls]


def test_kwin_missing(monkeypatch):
    out = run({"title": "KDE AI Chat"}, FakeBus(fail="loadScript"), monkeypatch)
    assert out["ok"] is False and "Plasma" in out["error"]


def test_bus_missing(monkeypatch):
    def refuse():
        raise OSError("no bus")
    monkeypatch.setattr(popout_window, "connect", refuse)
    assert popout_window.run({"title": "KDE AI Chat"})["ok"] is False


def test_host_pid_walks_up_to_the_host(monkeypatch):
    monkeypatch.delenv("KDEAICHAT_POPOUT_PID")
    assert popout_window.host_pid() == 0  # pytest is not run by plasmashell


def test_script_is_valid_javascript(tmp_path):
    if not shutil_which("node"):
        pytest.skip("node is not installed")
    p = popout_window.params({"title": "KDE AI Chat", "keepAbove": False, "position": {"x": 5, "y": 6}, "wait": True}, ":1.9", 7)
    src = tmp_path / "s.js"
    src.write_text("var workspace={windowList:function(){return []},windowAdded:{connect:function(){}},screens:[]};"
                   "function callDBus(){};" + popout_window.script_text(p))
    subprocess.run(["node", str(src)], check=True)


def shutil_which(name):
    import shutil
    return shutil.which(name)
