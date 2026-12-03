"""klipper_clip: the clipboard through Klipper when no clipboard tool is installed, and its use as the fallback."""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "org.kde.plasma.kdeaichat", "contents", "ui"))
from kdeaichat import klipper_clip, minidbus, quick_actions, selection  # noqa: E402


class FakeKlipper:
    def __init__(self, text="from klipper", fail=False):
        self.text, self.fail, self.calls = text, fail, []

    def __call__(self):
        if self.fail:
            raise OSError("no bus")
        return self

    def call(self, dest, path, iface, member, sig="", body=(), timeout=10.0):
        self.calls.append((dest, path, iface, member, body))
        if member == "getClipboardContents":
            return minidbus.Message(minidbus.METHOD_RETURN, body=(self.text,))
        self.text = body[0]
        return minidbus.Message(minidbus.METHOD_RETURN)

    def close(self):
        pass


def test_get_and_set(monkeypatch):
    fake = FakeKlipper()
    monkeypatch.setattr(klipper_clip, "connect", fake)
    assert klipper_clip.get() == "from klipper"
    assert klipper_clip.get(4) == "from"
    assert klipper_clip.set_text("answer") is True
    assert fake.text == "answer"
    assert fake.calls[-1][:4] == ("org.kde.klipper", "/klipper", "org.kde.klipper.klipper", "setClipboardContents")


def test_unreachable(monkeypatch):
    monkeypatch.setattr(klipper_clip, "connect", FakeKlipper(fail=True))
    assert klipper_clip.get() is None
    assert klipper_clip.set_text("x") is False


def test_no_tools_falls_back_to_klipper(monkeypatch, tmp_path):
    monkeypatch.delenv("KDEAICHAT_SELECTION_PATH", raising=False)
    monkeypatch.setenv("PATH", str(tmp_path))  # no wl-paste, xclip or xsel
    fake = FakeKlipper("copied text")
    monkeypatch.setattr(klipper_clip, "connect", fake)
    assert selection.read_selection() == ("copied text", "clipboard")
    assert selection.read_selection(primary_only=True) == ("", None)  # quick actions never use the clipboard
    assert quick_actions.copy("the result") == "klipper"
    assert fake.text == "the result"


def test_tests_with_fake_tools_never_reach_klipper(monkeypatch, tmp_path):
    monkeypatch.setenv("KDEAICHAT_SELECTION_PATH", str(tmp_path))
    monkeypatch.setattr(klipper_clip, "connect", FakeKlipper(fail=True))
    called = []
    monkeypatch.setattr(klipper_clip, "get", lambda *a: called.append(1))
    assert selection.read_clipboard() == ""
    assert quick_actions.copy("x") == ""
    assert called == []
