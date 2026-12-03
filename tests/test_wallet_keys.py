"""Helper command wallet_keys_save: the settings page's provider keys go to KWallet on OK/Apply (fake D-Bus)."""
import contextlib
import io
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "org.kde.plasma.kdeaichat", "contents", "ui"))
from kdeaichat import minidbus, wallet_keys  # noqa: E402


class Reply:
    def __init__(self, value):
        self.body = [] if value is None else [value]


class FakeWallet:
    def __init__(self, refuse=(), has_folder=True, open_handle=7):
        self.calls = []
        self.entries = {"old": "x"}
        self.refuse = set(refuse)
        self.has_folder = has_folder
        self.open_handle = open_handle
        self.closed = False

    def __call__(self):
        return self

    def call(self, dest, path, iface, member, sig="", body=(), timeout=10.0):
        assert dest == "org.kde.kwalletd6" and iface == "org.kde.KWallet"
        self.calls.append((member, body))
        if member == "networkWallet":
            return Reply("kdewallet")
        if member == "open":
            return Reply(self.open_handle)
        if member == "hasFolder":
            return Reply(self.has_folder)
        if member == "createFolder":
            self.has_folder = True
            return Reply(True)
        if member == "writePassword":
            if body[2] in self.refuse:
                return Reply(-1)
            self.entries[body[2]] = body[3]
            return Reply(0)
        if member == "removeEntry":
            self.entries.pop(body[2], None)
            return Reply(0)
        if member == "close":
            return Reply(0)
        raise AssertionError(member)

    def close(self):
        self.closed = True


def run(payload, fake, monkeypatch):
    monkeypatch.setattr(wallet_keys, "connect", fake)
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        wallet_keys.cmd_wallet_keys_save(payload)
    return json.loads(out.getvalue()), out.getvalue()


def test_writes_and_removes_and_never_prints_keys(monkeypatch):
    fake = FakeWallet()
    result, text = run({"folder": "KDEAIChat", "keys": {"openai": " sk-secret-1 ", "old": ""}}, fake, monkeypatch)
    assert result == {"status": "saved", "failed": [], "message": ""}
    assert fake.entries == {"openai": "sk-secret-1"}
    assert "sk-secret" not in text
    assert ("close", (7, False, "org.kde.plasma.kdeaichat")) in fake.calls and fake.closed
    assert all(body[1] == "KDEAIChat" for member, body in fake.calls if member in ("writePassword", "removeEntry"))


def test_creates_the_folder_when_missing(monkeypatch):
    fake = FakeWallet(has_folder=False)
    result, _ = run({"folder": "KDEAIChat-dev", "keys": {"nvidia": "k"}}, fake, monkeypatch)
    assert result["status"] == "saved"
    assert [c[0] for c in fake.calls][:4] == ["networkWallet", "open", "hasFolder", "createFolder"]


def test_reports_refused_entries(monkeypatch):
    fake = FakeWallet(refuse={"bad"})
    result, _ = run({"folder": "KDEAIChat", "keys": {"good": "a", "bad": "b"}}, fake, monkeypatch)
    assert result["status"] == "error" and result["failed"] == ["bad"]
    assert fake.entries["good"] == "a"


def test_unopened_wallet_fails_every_key(monkeypatch):
    fake = FakeWallet(open_handle=-1)
    result, _ = run({"folder": "KDEAIChat", "keys": {"a": "1", "b": "2"}}, fake, monkeypatch)
    assert result["status"] == "error" and result["failed"] == ["a", "b"]
    assert fake.closed


def test_unreachable_wallet(monkeypatch):
    def refuse():
        raise minidbus.DBusError("no bus")
    result, _ = run({"folder": "KDEAIChat", "keys": {"a": "1"}}, refuse, monkeypatch)
    assert result["status"] == "error" and "KWallet" in result["message"]


def test_rejects_bad_input(monkeypatch):
    fake = FakeWallet()
    for payload in ({"folder": "Other", "keys": {"a": "1"}},
                    {"folder": "KDEAIChat", "keys": {}},
                    {"folder": "KDEAIChat", "keys": {"a/b": "1"}},
                    {"folder": "KDEAIChat", "keys": {"a": "line\nbreak"}},
                    {"folder": "KDEAIChat", "keys": "nope"}):
        result, _ = run(payload, fake, monkeypatch)
        assert result["status"] == "error"
    assert fake.calls == []
