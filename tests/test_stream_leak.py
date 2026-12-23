"""Many replies in a row on real Qt: no connection may stay open after a reply (tests/qml/stream_leak.qml).

Qt 6.12's XMLHttpRequest.abort() keeps the connection and Qt allows six per server, so a leak stops the chat
at the sixth reply (GitHub issue 20). Skipped where Qt's `qml` runner isn't installed.
"""
import os
import shutil
import socket
import subprocess
import sys
import time

import pytest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "org.kde.plasma.kdeaichat", "contents", "ui"))
from kdeaichat import opencode_bridge, pi_bridge  # noqa: E402

QML = next((p for p in (shutil.which("qml6"), "/usr/lib/qt6/bin/qml", "/usr/lib64/qt6/bin/qml") if p and os.access(p, os.X_OK)), None)
ROUNDS = "9"


def _play(kind, bridge, server=""):
    env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_FORCE_STDERR_LOGGING="1")
    done = subprocess.run([QML, os.path.join(ROOT, "tests", "qml", "stream_leak.qml"), "--", kind,
                           f"http://127.0.0.1:{bridge['port']}", bridge["token"], server, ROUNDS],
                          env=env, capture_output=True, text=True, timeout=90)
    assert "ALL ROUNDS ANSWERED" in done.stderr and "ERROR" not in done.stderr, done.stderr


@pytest.mark.skipif(QML is None, reason="Qt 6 qml runner not installed")
def test_opencode_answers_every_message(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path))
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        port = s.getsockname()[1]
    server = subprocess.Popen([sys.executable, os.path.join(ROOT, "scripts", "dev-opencode-mock.py"), str(port)], stdout=subprocess.DEVNULL)
    try:
        for _ in range(100):
            with socket.socket() as s:
                if s.connect_ex(("127.0.0.1", port)) == 0:
                    break
            time.sleep(0.05)
        _play("opencode", opencode_bridge.ensure_bridge(), f"http://127.0.0.1:{port}")
    finally:
        opencode_bridge.bridge.stop()
        server.kill()
        server.wait()


@pytest.mark.skipif(QML is None, reason="Qt 6 qml runner not installed")
def test_pi_answers_every_message(tmp_path, monkeypatch):
    (tmp_path / "bin").mkdir()
    os.symlink(os.path.join(ROOT, "scripts", "dev-pi-mock.py"), tmp_path / "bin" / "pi")
    monkeypatch.setenv("PATH", str(tmp_path / "bin") + os.pathsep + os.environ["PATH"])
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path / "data"))
    monkeypatch.setenv("KDEAICHAT_PI_MOCK_FIXTURE", os.path.join(ROOT, "tests", "fixtures", "pi-0.84-ollama-write.jsonl"))
    try:
        _play("pi", pi_bridge.ensure_bridge())
    finally:
        pi_bridge.bridge.stop()
