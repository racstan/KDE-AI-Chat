"""After an update: the helper reads the installed version from disk (kdeaichat/package_info.py),
so the running widget can tell the user to restart Plasma (chat/UpdateRestart.qml)."""
import json
import os
import subprocess
import sys

UI = os.path.join(os.path.dirname(__file__), "..", "org.kde.plasma.kdeaichat", "contents", "ui")
sys.path.insert(0, UI)

from kdeaichat import package_info  # noqa: E402


def test_reads_the_version_of_its_own_package():
    with open(os.path.join(UI, "..", "..", "metadata.json"), encoding="utf-8") as f:
        expected = json.load(f)["KPlugin"]["Version"]
    assert package_info.installed_version() == expected
    out = subprocess.run([sys.executable, os.path.join(UI, "kde_ai_helper.py"), "package_version"],
                         capture_output=True, text=True, timeout=30)
    assert json.loads(out.stdout) == {"version": expected}


def test_unreadable_metadata_is_no_version(tmp_path):
    assert package_info.installed_version(str(tmp_path / "missing.json")) == ""
    bad = tmp_path / "bad.json"
    bad.write_text("not json")
    assert package_info.installed_version(str(bad)) == ""
    odd = tmp_path / "odd.json"
    odd.write_text(json.dumps(["x"]))
    assert package_info.installed_version(str(odd)) == ""
    top = tmp_path / "top.json"
    top.write_text(json.dumps({"Version": "9.9"}))
    assert package_info.installed_version(str(top)) == "9.9"


def test_restart_without_systemctl_says_so(monkeypatch, capsys):
    monkeypatch.setattr(package_info.shutil, "which", lambda name: None)
    started = []
    monkeypatch.setattr(package_info.subprocess, "Popen", lambda *a, **k: started.append(a))
    package_info.cmd_plasma_restart({})
    reply = json.loads(capsys.readouterr().out)
    assert reply["ok"] is False and "log out" in reply["message"]
    assert started == []


def test_restart_runs_systemd_in_its_own_session(monkeypatch, capsys):
    monkeypatch.setattr(package_info.shutil, "which", lambda name: "/usr/bin/systemctl")
    calls = []
    monkeypatch.setattr(package_info.subprocess, "Popen", lambda argv, **kw: calls.append((argv, kw)))
    package_info.cmd_plasma_restart({})
    assert json.loads(capsys.readouterr().out)["ok"] is True
    argv, kw = calls[0]
    assert argv == ["systemctl", "--user", "restart", "plasma-plasmashell.service"]
    assert kw["start_new_session"] is True
