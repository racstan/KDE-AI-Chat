"""Ask about my screen: kdeaichat/screenshot.py, `kdeaichat-ask --screenshot`, the inbox's rule for the picture
and the shortcut file. Spectacle is a stand-in script found through KDEAICHAT_SCREENSHOT_PATH."""
import base64
import configparser
import json
import os
import stat
import subprocess
import sys

import pytest

from kdeaichat import ask_inbox, desktop_integration as di, screenshot

UI = os.path.join(os.path.dirname(__file__), "..", "org.kde.plasma.kdeaichat", "contents", "ui")
ASK = os.path.join(UI, "scripts", "kdeaichat-ask")
HELPER = os.path.join(UI, "kde_ai_helper.py")


@pytest.fixture
def env(tmp_path, monkeypatch):
    runtime = tmp_path / "run"
    runtime.mkdir(mode=0o700)
    home = tmp_path / "home"
    home.mkdir()
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    monkeypatch.setenv("XDG_RUNTIME_DIR", str(runtime))
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("KDEAICHAT_ASK_DIR", str(tmp_path / "ask"))
    monkeypatch.setenv("KDEAICHAT_SCREENSHOT_PATH", str(bin_dir))
    return runtime, bin_dir, tmp_path


def fake_spectacle(bin_dir, body=None, log=None):
    """Logs its arguments, then writes a (fake) picture to the --output file unless `body` says otherwise."""
    log = log or bin_dir.parent / "spectacle.log"
    script = body or 'out=""\nwhile [ $# -gt 0 ]; do if [ "$1" = "--output" ]; then out="$2"; fi; shift; done\nprintf "\\211PNG-fake" > "$out"\n'
    tool = bin_dir / "spectacle"
    tool.write_text('#!/bin/sh\nprintf "%s\\n" "$*" >> ' + str(log) + "\n" + script)
    tool.chmod(0o755)
    return log


def run_ask(env, *args):
    runtime, bin_dir, tmp_path = env
    return subprocess.run([sys.executable, ASK, *args], capture_output=True, text=True,
                          env={**os.environ, "KDEAICHAT_SELECTION_PATH": str(bin_dir)})


def test_capture_runs_spectacle_on_the_active_window_into_a_private_file(env):
    runtime, bin_dir, tmp_path = env
    log = fake_spectacle(bin_dir)
    path = screenshot.capture()
    assert os.path.dirname(path) == str(runtime) and screenshot.NAME.match(os.path.basename(path))
    assert stat.S_IMODE(os.stat(path).st_mode) == 0o600 and open(path, "rb").read().endswith(b"PNG-fake")
    assert log.read_text().strip() == "--activewindow --background --nonotify --output " + path
    screenshot.capture("screen")
    assert "--fullscreen" in log.read_text().splitlines()[1]


def test_missing_spectacle_says_how_to_install_it(env):
    runtime, bin_dir, tmp_path = env
    with pytest.raises(screenshot.ScreenshotError) as error:
        screenshot.capture()
    assert error.value.code == "no-spectacle" and "Install it" in str(error.value)
    assert os.listdir(runtime) == []


def test_spectacle_that_makes_no_file_is_an_error_with_the_wayland_hint(env):
    runtime, bin_dir, tmp_path = env
    fake_spectacle(bin_dir, body="exit 0\n")
    with pytest.raises(screenshot.ScreenshotError) as error:
        screenshot.capture()
    assert error.value.code == "no-file" and "Wayland" in str(error.value)


def test_unsafe_runtime_folder_is_refused(env):
    runtime, bin_dir, tmp_path = env
    fake_spectacle(bin_dir)
    os.chmod(runtime, 0o755)
    with pytest.raises(screenshot.ScreenshotError) as error:
        screenshot.capture()
    assert error.value.code == "unsafe"


def test_command_leaves_the_picture_in_the_ask_inbox_without_sending(env):
    runtime, bin_dir, tmp_path = env
    fake_spectacle(bin_dir)
    assert run_ask(env, "--screenshot").returncode == 0
    items = ask_inbox.take_all()
    assert len(items) == 1 and items[0]["text"] == "" and items[0]["send"] is False and items[0]["notes"] == []
    assert len(items[0]["files"]) == 1 and screenshot.is_screenshot(items[0]["files"][0])


def test_command_reports_missing_spectacle(env):
    result = run_ask(env, "--screenshot")
    assert result.returncode == 1 and "Spectacle is not installed" in result.stderr
    assert ask_inbox.take_all() == []


def test_inbox_accepts_only_our_pictures_from_the_runtime_folder(env):
    runtime, bin_dir, tmp_path = env
    ours = runtime / "kdeaichat_shot_1-abcd.png"
    ours.write_bytes(b"x")
    other = runtime / "secret.png"
    other.write_bytes(b"x")
    link = runtime / "kdeaichat_shot_2-abcd.png"
    link.symlink_to(other)
    kept, notes = ask_inbox.check_files([str(ours), str(other)])
    assert kept == [os.path.realpath(ours)] and notes == [{"reason": "outside", "name": "secret.png"}]
    assert ask_inbox.check_files([str(link)])[0] == []   # resolves to a file that is not ours by name


def test_shortcut_file_is_installed_and_removed_with_the_switch(env, monkeypatch):
    runtime, bin_dir, tmp_path = env
    for key, name in (("KDEAICHAT_KRUNNER_DIR", "krunner"), ("KDEAICHAT_DBUS_SERVICE_DIR", "dbus"),
                      ("KDEAICHAT_SERVICEMENU_DIR", "menus"), ("KDEAICHAT_APPLICATIONS_DIR", "apps")):
        monkeypatch.setenv(key, str(tmp_path / name))
    monkeypatch.setenv("KDEAICHAT_DESKTOP_STATE", str(tmp_path / "state.json"))
    status = di.sync(False, False, screenshot=True)
    assert status["screenshot"] is True and status["errors"] == [] and status["selection"] is False
    path = tmp_path / "apps" / "kdeaichat-ask-screenshot.desktop"
    parser = configparser.RawConfigParser(strict=False)
    parser.optionxform = str
    parser.read(path)
    entry = parser["Desktop Entry"]
    assert entry["X-KDE-Shortcuts"] == "Meta+Alt+S" and entry["Exec"].endswith("scripts/kdeaichat-ask --screenshot")
    assert entry["X-KDEAIChat-Managed"] == "true" and stat.S_IMODE(os.stat(path).st_mode) == 0o755
    assert json.loads((tmp_path / "state.json").read_text())["screenshot"] is True
    assert di.sync(False, False)["screenshot"] is False and not path.exists()


def test_shortcut_never_replaces_a_foreign_file(env, monkeypatch):
    runtime, bin_dir, tmp_path = env
    monkeypatch.setenv("KDEAICHAT_APPLICATIONS_DIR", str(tmp_path / "apps"))
    monkeypatch.setenv("KDEAICHAT_KRUNNER_DIR", str(tmp_path / "krunner"))
    monkeypatch.setenv("KDEAICHAT_DESKTOP_STATE", str(tmp_path / "state.json"))
    (tmp_path / "apps").mkdir()
    foreign = tmp_path / "apps" / "kdeaichat-ask-screenshot.desktop"
    foreign.write_text("[Desktop Entry]\nName=mine\n")
    status = di.sync(False, False, screenshot=True)
    assert status["screenshot"] is False and "not from KDE AI Chat" in status["errors"][0]
    assert foreign.read_text() == "[Desktop Entry]\nName=mine\n"


def test_helper_command_returns_the_result_or_the_error(env):
    runtime, bin_dir, tmp_path = env

    def run():
        out = subprocess.run([sys.executable, HELPER, "screenshot_take", base64.b64encode(b'{"mode": "window"}').decode()],
                             capture_output=True, text=True, env=dict(os.environ)).stdout
        return json.loads(out.strip().split("\n")[-1])

    assert run()["code"] == "no-spectacle"
    fake_spectacle(bin_dir)
    result = run()
    assert result["ok"] is True and screenshot.is_screenshot(result["path"])
