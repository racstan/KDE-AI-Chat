"""kdeaichat/desktop_shortcuts.py: the live keys of the desktop shortcuts, read from kglobalshortcutsrc."""
import json
import os
import subprocess
import sys

from kdeaichat import desktop_shortcuts as ds

UI = os.path.join(os.path.dirname(__file__), "..", "org.kde.plasma.kdeaichat", "contents", "ui")
HELPER = os.path.join(UI, "kde_ai_helper.py")


def write(tmp_path, text):
    path = tmp_path / "kglobalshortcutsrc"
    path.write_text(text, encoding="utf-8")
    return str(path)


def test_missing_file_gives_the_defaults(tmp_path):
    keys = ds.live_keys(str(tmp_path / "nope"))
    assert keys["selection"] == {"keys": "Meta+Alt+A", "default": "Meta+Alt+A", "changed": False}
    assert keys["screenshot"]["keys"] == "Meta+Alt+S"
    assert [keys["action%d" % n]["keys"] for n in range(1, 6)] == ["Meta+Alt+%d" % n for n in range(1, 6)]


def test_krunner_key_is_read_and_defaults_to_both(tmp_path):
    assert ds.live_keys(str(tmp_path / "nope"))["krunner"] == {"keys": "Alt+Space or Alt+F2", "default": "Alt+Space or Alt+F2", "changed": False}
    path = write(tmp_path, "[services][org.kde.krunner.desktop]\n_launch=Meta+Space,Alt+Space\\tAlt+F2,KRunner\n")
    assert ds.live_keys(path)["krunner"]["keys"] == "Meta+Space"


def test_a_changed_key_is_read(tmp_path):
    path = write(tmp_path, "[services][kdeaichat-ask-selection.desktop]\n_launch=Ctrl+Alt+K,Meta+Alt+A,Ask KDE AI Chat\n")
    keys = ds.live_keys(path)
    assert keys["selection"] == {"keys": "Ctrl+Alt+K", "default": "Meta+Alt+A", "changed": True}
    assert keys["screenshot"]["changed"] is False


def test_several_keys_are_tab_separated(tmp_path):
    path = write(tmp_path, "[services][kdeaichat-action-2.desktop]\n_launch=Meta+Alt+2\\tCtrl+F2,Meta+Alt+2,Quick action 2\n"
                           "[services][kdeaichat-action-3.desktop]\n_launch=Meta+Alt+3\tCtrl+F3,Meta+Alt+3,x\n")
    keys = ds.live_keys(path)
    assert keys["action2"]["keys"] == "Meta+Alt+2 or Ctrl+F2"
    assert keys["action2"]["changed"] is True
    assert keys["action3"]["keys"] == "Meta+Alt+3 or Ctrl+F3"


def test_none_means_no_key(tmp_path):
    path = write(tmp_path, "[services][kdeaichat-ask-selection.desktop]\n_launch=none,Meta+Alt+A,Ask\n")
    assert ds.live_keys(path)["selection"] == {"keys": "", "default": "Meta+Alt+A", "changed": True}


def test_an_empty_or_unrelated_entry_falls_back(tmp_path):
    path = write(tmp_path, "[services][kdeaichat-ask-selection.desktop]\n_launch=,Meta+Alt+A,Ask\n"
                           "[services][other.desktop]\n_launch=Ctrl+F1,Ctrl+F1,Other\n")
    keys = ds.live_keys(path)
    assert keys["selection"]["keys"] == "Meta+Alt+A"
    assert keys["screenshot"]["keys"] == "Meta+Alt+S"


def test_a_comma_key_is_kept(tmp_path):
    path = write(tmp_path, "[services][kdeaichat-ask-selection.desktop]\n_launch=Meta+\\,,Meta+Alt+A,Ask\n")
    assert ds.live_keys(path)["selection"]["keys"] == "Meta+,"


def test_the_file_is_never_written(tmp_path):
    path = write(tmp_path, "[services][kdeaichat-ask-selection.desktop]\n_launch=Ctrl+Alt+K,Meta+Alt+A,Ask\n")
    before = os.stat(path).st_mtime_ns, open(path, encoding="utf-8").read()
    ds.live_keys(path)
    assert (os.stat(path).st_mtime_ns, open(path, encoding="utf-8").read()) == before


def test_the_helper_command(tmp_path):
    path = write(tmp_path, "[services][kdeaichat-ask-screenshot.desktop]\n_launch=Ctrl+Alt+S,Meta+Alt+S,Shot\n")
    env = dict(os.environ, KDEAICHAT_KGLOBALSHORTCUTS=path)
    result = subprocess.run([sys.executable, HELPER, "desktop_shortcuts"], capture_output=True, text=True, env=env, timeout=60)
    assert result.returncode == 0, result.stderr
    reply = json.loads(result.stdout)
    assert reply["type"] == "desktop_shortcuts"
    assert reply["shortcuts"]["screenshot"]["keys"] == "Ctrl+Alt+S"


def test_the_settings_command_is_kcmshell_first(monkeypatch):
    monkeypatch.setattr(ds.shutil, "which", lambda name: "/usr/bin/" + name)
    assert ds.settings_command() == ["kcmshell6", "kcm_keys"]
    monkeypatch.setattr(ds.shutil, "which", lambda name: "/usr/bin/systemsettings" if name == "systemsettings" else None)
    assert ds.settings_command() == ["systemsettings", "kcm_keys"]
    monkeypatch.setattr(ds.shutil, "which", lambda name: None)
    assert ds.settings_command() == []


def test_open_settings_reports_no_tool(monkeypatch, capsys):
    monkeypatch.setattr(ds, "settings_command", lambda: [])
    ds.cmd_open_shortcut_settings({})
    assert json.loads(capsys.readouterr().out) == {"type": "shortcut_settings", "ok": False}
