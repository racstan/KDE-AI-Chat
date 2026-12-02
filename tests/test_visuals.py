"""kdeaichat/visuals.py: payload checks, cache key, the renderer run with a fake command (no WebEngine needed),
the timeout kill and the missing-WebEngine answer."""
import json
import os
import subprocess
import sys
import time

import pytest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "org.kde.plasma.kdeaichat", "contents", "ui"))
from kdeaichat import visuals  # noqa: E402

FAKE = r'''
import os, struct, sys, time, zlib
args = sys.argv[sys.argv.index("--") + 1:]
page, out = args[0], args[1]
mode = os.environ.get("FAKE_MODE", "ok")
open(os.environ["FAKE_LOG"], "a").write(open(page).read() + "\n---\n" + " ".join(sys.argv) + "\n")
if mode == "fail":
    print("qml: visuals: the diagram has a syntax error")
    sys.exit(3)
if mode == "sleep":
    open(os.environ["FAKE_PID"], "w").write(str(os.getpid()))
    time.sleep(60)
if mode == "nothing":
    sys.exit(0)
def chunk(kind, data):
    body = kind + data
    return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))
png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 7, 5, 8, 2, 0, 0, 0)) + chunk(b"IEND", b"")
open(out, "wb").write(png)
'''


@pytest.fixture
def env(tmp_path, monkeypatch):
    fake = tmp_path / "fake_qml.py"
    fake.write_text(FAKE)
    engine = tmp_path / "QtWebEngine"
    engine.mkdir()
    monkeypatch.setenv("KDEAICHAT_VISUALS_CACHE", str(tmp_path / "cache"))
    monkeypatch.setenv("KDEAICHAT_VISUALS_QML", "%s %s" % (sys.executable, fake))
    monkeypatch.setenv("KDEAICHAT_VISUALS_WEBENGINE_DIRS", str(engine))
    monkeypatch.setenv("FAKE_LOG", str(tmp_path / "fake.log"))
    monkeypatch.setenv("FAKE_PID", str(tmp_path / "fake.pid"))
    monkeypatch.setenv("KDEAICHAT_VISUALS_TIMEOUT", "20")
    return tmp_path


def job(text="graph TD; A-->B", theme="light"):
    return {"kind": "mermaid", "text": text, "theme": theme}


def test_payload_validation(env):
    for bad in ({"text": ""}, {"text": "   "}, {"text": 5}, {"kind": "chart", "text": "x"}, {"text": "x", "theme": "blue"},
                {"text": "x" * (visuals.MAX_TEXT + 1)}, {}):
        with pytest.raises(visuals.VisualsError) as error:
            visuals.validate(bad)
        assert error.value.code == "bad-payload"
    assert visuals.validate({"text": "graph TD; A-->B"}) == {"kind": "mermaid", "text": "graph TD; A-->B", "theme": "light"}


def test_cache_key_depends_on_text_and_theme():
    a = visuals.cache_key("mermaid", "graph TD; A-->B", "light")
    assert len(a) == 32 and a == visuals.cache_key("mermaid", "graph TD; A-->B", "light")
    assert a != visuals.cache_key("mermaid", "graph TD; A-->B", "dark")
    assert a != visuals.cache_key("mermaid", "graph TD; A-->C", "light")


def test_render_writes_cache_and_second_call_does_not_run(env):
    first = visuals.render(job())
    assert first["ok"] and not first["cached"] and (first["width"], first["height"]) == (7, 5)
    assert first["path"].startswith(str(env / "cache")) and os.path.isfile(first["path"])
    assert not [n for n in os.listdir(env / "cache") if n.startswith("work-")], "the temporary folder is removed"
    runs = open(env / "fake.log").read().count("---")
    second = visuals.render(job())
    assert second["cached"] and second["path"] == first["path"]
    assert open(env / "fake.log").read().count("---") == runs
    assert not visuals.render(job(theme="dark"))["cached"]


def test_text_is_in_the_page_not_on_the_command_line(env):
    visuals.render(job('graph TD; A["</script><b>x"]-->B'))
    log = open(env / "fake.log").read()
    page, command = log.split("---\n")
    assert "graph TD" not in command
    assert "mermaid.min.js" in page and "</script><b>x" not in page and "\\u003c/script" in page
    assert "securityLevel" in page and "Content-Security-Policy" in page


def test_failure_reason_is_passed_on(env, monkeypatch):
    monkeypatch.setenv("FAKE_MODE", "fail")
    with pytest.raises(visuals.VisualsError) as error:
        visuals.render(job())
    assert error.value.code == "failed" and "syntax error" in str(error.value)
    monkeypatch.setenv("FAKE_MODE", "nothing")
    with pytest.raises(visuals.VisualsError) as error:
        visuals.render(job("graph TD; B-->C"))
    assert "no picture" in str(error.value)


def test_timeout_kills_the_renderer(env, monkeypatch):
    monkeypatch.setenv("FAKE_MODE", "sleep")
    monkeypatch.setenv("KDEAICHAT_VISUALS_TIMEOUT", "1")
    started = time.time()
    with pytest.raises(visuals.VisualsError) as error:
        visuals.render(job())
    assert error.value.code == "timeout" and time.time() - started < 15
    pid = int(open(env / "fake.pid").read())
    time.sleep(0.2)
    with pytest.raises(ProcessLookupError):
        os.kill(pid, 0)


def test_missing_webengine_or_qml(env, monkeypatch):
    monkeypatch.setenv("KDEAICHAT_VISUALS_WEBENGINE_DIRS", str(env / "nope"))
    assert "Qt WebEngine" in visuals.availability()
    with pytest.raises(visuals.VisualsError) as error:
        visuals.render(job())
    assert error.value.code == "no-webengine"
    monkeypatch.delenv("KDEAICHAT_VISUALS_QML")
    monkeypatch.setenv("PATH", str(env))
    assert "qml6" in visuals.availability()


def test_prune_keeps_the_newest(env):
    folder = visuals.cache_dir()
    now = time.time()
    names = ["%032x.png" % i for i in range(5)]
    for i, name in enumerate(names):
        path = os.path.join(folder, name)
        open(path, "wb").close()
        os.utime(path, (now - i * 10, now - i * 10))
    old = os.path.join(folder, "f" * 32 + ".png")
    open(old, "wb").close()
    os.utime(old, (now - 40 * 24 * 3600,) * 2)
    open(os.path.join(folder, "other.txt"), "w").close()
    visuals.prune(folder, now)
    left = set(os.listdir(folder))
    assert old.split("/")[-1] not in left and "other.txt" in left and set(names) <= left


def test_commands_print_json(env, capsys):
    visuals.COMMANDS["visuals_status"]({})
    status = json.loads(capsys.readouterr().out)
    assert status == {"type": "visuals_status", "available": True, "reason": ""}
    visuals.COMMANDS["visuals_render"](job())
    result = json.loads(capsys.readouterr().out)
    assert result["type"] == "visuals" and result["ok"] and result["code"] == ""
    visuals.COMMANDS["visuals_render"]({"text": ""})
    assert json.loads(capsys.readouterr().out)["code"] == "bad-payload"


def test_helper_registers_the_commands():
    helper = os.path.join(os.path.dirname(__file__), "..", "org.kde.plasma.kdeaichat", "contents", "ui", "kde_ai_helper.py")
    result = subprocess.run([sys.executable, helper, "visuals_status"], capture_output=True, text=True, timeout=30)
    assert result.returncode == 0 and '"visuals_status"' in result.stdout
