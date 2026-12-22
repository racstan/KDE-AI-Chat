"""KDE Connect: devices, sharing text to a phone, and the Run-command entry for asking from the phone.

Nothing real is touched: kdeconnect-cli is a fake script (KDEAICHAT_KDECONNECT_CLI), the D-Bus session bus is a fake
server on a temporary socket (KDEAICHAT_KDECONNECT_BUS) and KDE Connect's config folder is a temporary one."""
import json
import os
import socket
import struct
import subprocess
import sys
import threading

import pytest

from kdeaichat import kdeconnect, kdeconnect_run, minidbus

UI = os.path.join(os.path.dirname(__file__), "..", "org.kde.plasma.kdeaichat", "contents", "ui")
HELPER = os.path.join(UI, "kde_ai_helper.py")
ASK = os.path.join(UI, "scripts", "kdeaichat-ask")

DEV = "c753f3c0f22243eb85f2954671be0a9c"
DEV2 = "abc_123"


def fake_cli(tmp_path, monkeypatch, body):
    path = tmp_path / "kdeconnect-cli"
    path.write_text("#!/bin/sh\n" + body + "\n")
    path.chmod(0o755)
    monkeypatch.setenv("KDEAICHAT_KDECONNECT_CLI", str(path))
    return path


def reply(mtype, serial, reply_serial, error=None, sig="", body=()):
    fields = {minidbus.REPLY_SERIAL: reply_serial}
    if error:
        fields[minidbus.ERROR_NAME] = error
        sig, body = "s", ("went wrong",)
    return minidbus.Message(mtype, 1, serial, fields, sig, body).encode()


def read_call(conn):
    buf = b""
    while len(buf) < 16:
        buf += conn.recv(4096)
    blen, flen = struct.unpack("<II", buf[4:8] + buf[12:16])
    total = (16 + flen + 7) // 8 * 8 + blen
    while len(buf) < total:
        buf += conn.recv(4096)
    return minidbus.decode(buf[:total])


class FakeBus:
    """Speaks just enough of the bus: login, Hello, one method call (recorded)."""

    def __init__(self, tmp_path, error=None):
        self.path = str(tmp_path / "bus")
        self.error = error
        self.calls = []
        self.auth = b""
        self.server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.server.bind(self.path)
        self.server.listen(1)
        self.thread = threading.Thread(target=self.serve, daemon=True)
        self.thread.start()

    def serve(self):
        conn, _ = self.server.accept()
        with conn:
            data = b""
            while b"\r\n" not in data:
                data += conn.recv(4096)
            self.auth = data.split(b"\r\n")[0]
            conn.sendall(b"OK 0123456789abcdef\r\n")
            data = data.split(b"\r\n", 1)[1]
            while len(data) < 7:   # no more than BEGIN: Hello may already be waiting behind it
                data += conn.recv(7 - len(data))
            assert data == b"BEGIN\r\n"
            hello = read_call(conn)
            assert hello.fields[minidbus.MEMBER] == "Hello"
            conn.sendall(reply(minidbus.METHOD_RETURN, 1, hello.serial, sig="s", body=(":1.7",)))
            call = read_call(conn)
            self.calls.append({"path": call.fields[minidbus.PATH], "interface": call.fields[minidbus.INTERFACE],
                               "member": call.fields[minidbus.MEMBER], "destination": call.fields[minidbus.DESTINATION],
                               "signature": call.sig, "text": call.body[0]})
            conn.sendall(reply(minidbus.ERROR if self.error else minidbus.METHOD_RETURN, 2, call.serial, self.error))

    def close(self):
        self.thread.join(5)
        self.server.close()


@pytest.fixture
def bus(tmp_path, monkeypatch):
    made = []

    def make(error=None):
        fake = FakeBus(tmp_path, error)
        made.append(fake)
        monkeypatch.setenv("KDEAICHAT_KDECONNECT_BUS", "unix:path=" + fake.path)
        return fake

    yield make
    for fake in made:
        fake.close()


def test_parse_devices_skips_noise_and_bad_ids():
    out = "%s Pixel 8\nabc_123 My  tablet\n0 devices found\nbad-id x\n\n" % DEV
    assert kdeconnect.parse_devices(out) == [{"id": DEV, "name": "Pixel 8"}, {"id": "abc_123", "name": "My  tablet"}]
    assert kdeconnect.parse_devices("") == []


def test_valid_id():
    assert kdeconnect.valid_id(DEV) and kdeconnect.valid_id("a_B9")
    for bad in ("", "a-b", "a b", "../x", "a\n", None, 5, "x" * 200):
        assert not kdeconnect.valid_id(bad)


def test_devices_uses_the_available_list(tmp_path, monkeypatch):
    fake_cli(tmp_path, monkeypatch, 'echo "$@" > %s/args; echo "%s Pixel 8"' % (tmp_path, DEV))
    result = kdeconnect.list_devices()
    assert result == {"installed": True, "devices": [{"id": DEV, "name": "Pixel 8"}], "error": ""}
    assert (tmp_path / "args").read_text().strip() == "-a --id-name-only"


def test_no_binary_and_failing_binary(tmp_path, monkeypatch):
    monkeypatch.setenv("KDEAICHAT_KDECONNECT_CLI", str(tmp_path / "missing"))
    result = kdeconnect.list_devices()
    assert result["installed"] is False and result["devices"] == [] and "not installed" in result["error"]
    fake_cli(tmp_path, monkeypatch, "exit 3")
    assert kdeconnect.list_devices()["error"] == "KDE Connect did not answer."


def test_share_text_goes_over_dbus_not_argv(tmp_path, bus):
    fake = bus()
    text = "Line one\nsecret äö 中"
    assert kdeconnect.share_text(DEV, text) == {"ok": True, "error": ""}
    fake.thread.join(5)
    assert fake.calls == [{"path": "/modules/kdeconnect/devices/%s/share" % DEV, "interface": "org.kde.kdeconnect.device.share",
                           "member": "shareText", "destination": "org.kde.kdeconnect", "signature": "s", "text": text}]
    assert fake.auth == b"\0AUTH EXTERNAL " + str(os.getuid()).encode().hex().encode()


def test_share_text_reports_a_missing_phone(bus):
    fake = bus("org.freedesktop.DBus.Error.UnknownObject")
    result = kdeconnect.share_text(DEV, "hello")
    assert result["ok"] is False and "not connected" in result["error"]
    fake.thread.join(5)


def test_share_text_refuses_bad_input_without_calling(monkeypatch):
    monkeypatch.setenv("KDEAICHAT_KDECONNECT_BUS", "unix:path=/nonexistent/bus")
    assert kdeconnect.share_text("a;b", "x")["ok"] is False
    assert kdeconnect.share_text(DEV, "   ")["ok"] is False
    assert "too long" in kdeconnect.share_text(DEV, "x" * (kdeconnect.MAX_TEXT + 1))["error"]
    assert kdeconnect.share_text(DEV, "x\0y")["ok"] is False  # reaches the bus code, which refuses null


def test_share_text_without_a_bus(monkeypatch):
    monkeypatch.setenv("KDEAICHAT_KDECONNECT_BUS", "unix:path=/nonexistent/bus")
    result = kdeconnect.share_text(DEV, "hello")
    assert result["ok"] is False and "KDE Connect" in result["error"]


def run_helper(command, payload, env):
    import base64
    full = dict(os.environ, **env)
    done = subprocess.run([sys.executable, HELPER, command, base64.b64encode(json.dumps(payload).encode()).decode()],
                          capture_output=True, text=True, timeout=30, env=full)
    return json.loads(done.stdout.strip().splitlines()[-1])


def test_helper_commands_are_registered(tmp_path):
    cli = tmp_path / "cli"
    cli.write_text("#!/bin/sh\necho '%s Pixel 8'\n" % DEV)
    cli.chmod(0o755)
    env = {"KDEAICHAT_KDECONNECT_CLI": str(cli)}
    assert run_helper("kdeconnect_installed", {}, env) == {"type": "kdeconnect_installed", "installed": True}
    out = run_helper("kdeconnect_devices", {}, env)
    assert out["type"] == "kdeconnect_devices" and out["devices"] == [{"id": DEV, "name": "Pixel 8"}]
    out = run_helper("kdeconnect_share_text", {"device": "bad id", "text": "x"}, env)
    assert out["type"] == "kdeconnect_share" and out["ok"] is False


# ---- Run command entry --------------------------------------------------------------------------------------------

@pytest.fixture
def config(tmp_path, monkeypatch):
    folder = tmp_path / "kdeconnect"
    folder.mkdir()
    monkeypatch.setenv("KDEAICHAT_KDECONNECT_CONFIG_DIR", str(folder))
    return folder


def make_device(config, device, commands=None, extra=""):
    folder = config / device / "kdeconnect_runcommand"
    folder.mkdir(parents=True)
    if commands is not None:
        folder.joinpath("config").write_text("[General]\n" + extra + kdeconnect_run.format_line(commands))
    return folder / "config"


def stored(path):
    return kdeconnect_run.parse_commands(path.read_text().splitlines(keepends=True))


def test_format_roundtrip_matches_qsettings_style():
    commands = {"x": {"name": "A \"b\"", "command": "echo 'hi' \\ there"}}
    line = kdeconnect_run.format_line(commands)
    assert line.startswith('commands="@ByteArray({\\"x\\":') and line.endswith('"\n')
    assert kdeconnect_run.parse_commands([line]) == commands
    # a bare form is read too
    assert kdeconnect_run.parse_commands(['commands=@ByteArray({"a":{"name":"n","command":"c"}})\n']) == {"a": {"name": "n", "command": "c"}}
    assert kdeconnect_run.parse_commands(["other=1\n"]) == {}
    assert kdeconnect_run.parse_commands(["commands=garbage\n"]) is None


def test_add_keeps_the_users_commands_and_other_lines(config):
    mine = {"u1": {"name": "Suspend", "command": "systemctl suspend"}}
    path = make_device(config, DEV, mine, extra="other=keep\n")
    (config / "trusted_devices").write_text("[%s]\nname=x\n" % DEV)
    result = kdeconnect_run.apply("add", {DEV: "Pixel 8"})
    assert result["errors"] == [] and result["devices"] == [{"id": DEV, "name": "Pixel 8", "present": True}]
    data = stored(path)
    assert data["u1"] == mine["u1"]
    entry = data[kdeconnect_run.ENTRY_ID]
    assert entry["name"] == "Ask KDE AI Chat" and entry["command"] == kdeconnect_run.ask_command()
    assert entry["command"].endswith("kdeaichat-ask --clipboard") and "--send" not in entry["command"]
    assert "other=keep\n" in path.read_text()
    assert kdeconnect_run.apply("add")["errors"] == []  # again: still one entry
    assert len(stored(path)) == 2


def test_remove_only_removes_ours(config):
    path = make_device(config, DEV, {"u1": {"name": "Lock", "command": "loginctl lock-session"}})
    kdeconnect_run.apply("add")
    assert kdeconnect_run.is_present(DEV)
    result = kdeconnect_run.apply("remove")
    assert result["devices"][0]["present"] is False
    assert stored(path) == {"u1": {"name": "Lock", "command": "loginctl lock-session"}}
    mtime = path.stat().st_mtime_ns
    kdeconnect_run.apply("remove")  # nothing to do: file untouched
    assert path.stat().st_mtime_ns == mtime


def test_add_creates_config_and_skips_unpaired(config):
    make_device(config, DEV2)  # a folder with no config file yet
    (config / "stranger" / "kdeconnect_runcommand").mkdir(parents=True)
    (config / "trusted_devices").write_text("[%s]\n" % DEV2)
    result = kdeconnect_run.apply("add")
    assert [d["id"] for d in result["devices"]] == [DEV2] and result["devices"][0]["present"]
    assert not (config / "stranger" / "kdeconnect_runcommand" / "config").exists()
    assert (config / DEV2 / "kdeconnect_runcommand" / "config").read_text().startswith("[General]\n")


def test_unreadable_commands_are_left_alone(config):
    path = make_device(config, DEV)
    path.write_text("[General]\ncommands=not json\n")
    result = kdeconnect_run.apply("add")
    assert result["errors"] and "left as it is" in result["errors"][0]
    assert path.read_text() == "[General]\ncommands=not json\n"


def test_status_changes_nothing(config):
    path = make_device(config, DEV, {"u1": {"name": "n", "command": "c"}})
    before = path.read_text()
    result = kdeconnect_run.apply("status")
    assert result["devices"][0]["present"] is False and path.read_text() == before


def test_ask_command_quotes_paths_and_helper_command(config):
    make_device(config, DEV, {})
    out = run_helper("kdeconnect_commands", {"action": "add"},
                     {"KDEAICHAT_KDECONNECT_CONFIG_DIR": str(config), "KDEAICHAT_KDECONNECT_CLI": "/nonexistent"})
    assert out["type"] == "kdeconnect_commands" and out["devices"][0]["present"] is True and out["errors"] == []


# ---- kdeaichat-ask --clipboard ------------------------------------------------------------------------------------

def fake_paste(folder, clipboard, primary="PRIMARY"):
    path = folder / "wl-paste"
    path.write_text("#!/bin/sh\ncase \"$*\" in *primary*) printf %%s '%s' ;; *) printf %%s '%s' ;; esac\n" % (primary, clipboard))
    path.chmod(0o755)


def test_ask_clipboard_opens_a_new_chat_and_never_sends(tmp_path, monkeypatch):
    tools = tmp_path / "bin"
    tools.mkdir()
    fake_paste(tools, "copied on the phone")
    env = dict(os.environ, KDEAICHAT_SELECTION_PATH=str(tools), KDEAICHAT_ASK_DIR=str(tmp_path / "ask"), WAYLAND_DISPLAY="w")
    done = subprocess.run([sys.executable, ASK, "--clipboard"], env=env, capture_output=True, text=True, timeout=30)
    assert done.returncode == 0, done.stderr
    files = list((tmp_path / "ask").glob("ask-*.json"))
    assert len(files) == 1
    item = json.loads(files[0].read_text())
    assert item["text"] == "copied on the phone" and item["newChat"] is True and item["send"] is False


def test_ask_clipboard_empty_fails(tmp_path):
    tools = tmp_path / "bin"
    tools.mkdir()
    fake_paste(tools, "", primary="not used")
    env = dict(os.environ, KDEAICHAT_SELECTION_PATH=str(tools), KDEAICHAT_ASK_DIR=str(tmp_path / "ask"), WAYLAND_DISPLAY="w")
    done = subprocess.run([sys.executable, ASK, "--clipboard"], env=env, capture_output=True, text=True, timeout=30)
    assert done.returncode == 1 and "clipboard is empty" in done.stderr
    assert not list((tmp_path / "ask").glob("ask-*.json"))
