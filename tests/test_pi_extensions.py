"""Pi's extensions (kdeaichat/pi_extensions.py): their list, changes through Pi's own commands, and
the commands they add. `pi` is a stand-in that logs its arguments; nothing is downloaded."""
import contextlib
import io
import json
import os
import stat
import sys

import pytest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "org.kde.plasma.kdeaichat", "contents", "ui"))
from kdeaichat import pi_extensions, pi_files  # noqa: E402

FAKE_PI = r'''#!/usr/bin/env python3
import json, os, sys
home = os.environ["PI_CODING_AGENT_DIR"]
with open(os.path.join(home, "calls.log"), "a") as f:
    f.write(json.dumps({"argv": sys.argv[1:], "cwd": os.getcwd()}) + "\n")
if "--mode" in sys.argv:
    print("not json", flush=True)
    print(json.dumps({"type": "extension_ui_request", "id": "1", "method": "setStatus", "statusKey": "x"}), flush=True)
    for line in sys.stdin:
        print(json.dumps({"type": "response", "command": "get_commands", "success": True, "data": {"commands": [
            {"name": "plan", "description": "Plan\n first", "source": "extension"}, {"name": "plan"},
            {"name": "skill:web", "source": "skill"}, {"name": "has space"}, {"name": 5}, "x"]}}), flush=True)
    sys.exit()
action, source = sys.argv[1:3]
if source == "npm:broken":
    print("\x1b[31mnpm error 404\x1b[0m https://me:secret@example.org/x " + os.path.expanduser("~") + "/.npm")
    sys.exit(1)
path = os.path.join(home, "settings.json")
data = json.load(open(path)) if os.path.exists(path) else {}
packages = data.setdefault("packages", [])
if action == "install":
    packages.append(source)
elif action == "remove":
    data["packages"] = [p for p in packages if (p["source"] if isinstance(p, dict) else p) != source]
json.dump(data, open(path, "w"))
'''


@pytest.fixture
def agent(tmp_path, monkeypatch):
    bindir, home = tmp_path / "bin", tmp_path / "agent"
    bindir.mkdir()
    home.mkdir()
    pi = bindir / "pi"
    pi.write_text(FAKE_PI)
    pi.chmod(pi.stat().st_mode | stat.S_IXUSR)
    monkeypatch.setenv("PATH", str(bindir) + os.pathsep + os.environ["PATH"])
    monkeypatch.setenv("PI_CODING_AGENT_DIR", str(home))
    return home


def _run(fn, payload=None):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        fn(payload or {})
    return json.loads(out.getvalue())


def _calls(agent):
    log = agent / "calls.log"
    return [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []


def test_list_shows_packages_and_own_files(agent):
    (agent / "settings.json").write_text(json.dumps({"packages": [
        "npm:@me/pi-tools", {"source": "npm:pinned@1.2.3", "skills": []}, "git:https://u:pw@example.org/a/b", "./mine", 7]}))
    installed = agent / "npm" / "node_modules" / "@me" / "pi-tools"
    installed.mkdir(parents=True)
    (installed / "package.json").write_text('{"version": "2.0.1"}')
    own = agent / "extensions"
    (own / "with-index").mkdir(parents=True)
    (own / "with-index" / "index.ts").write_text("")
    (own / "manifest").mkdir()
    (own / "manifest" / "package.json").write_text('{"pi": {"extensions": ["./a.ts"]}}')
    (own / "just-a-folder").mkdir()
    for name in ("one.ts", "notes.md", ".hidden.ts"):
        (own / name).write_text("")
    reply = _run(pi_extensions.cmd_pi_extensions_list)
    assert [(p["name"], p["kind"], p["version"], p["updatable"]) for p in reply["packages"]] == [
        ("@me/pi-tools", "npm", "2.0.1", True), ("pinned", "npm", "", False),
        ("https://example.org/a/b", "git", "", True), ("mine", "local", "", False)]
    assert reply["files"] == ["manifest", "one.ts", "with-index"]


def test_list_without_pi_settings_is_empty(agent):
    assert _run(pi_extensions.cmd_pi_extensions_list) == {"packages": [], "files": []}
    (agent / "settings.json").write_text("{broken")
    assert _run(pi_extensions.cmd_pi_extensions_list) == {"packages": [], "files": []}


def test_install_update_and_remove_run_pis_own_commands(agent):
    reply = _run(pi_extensions.cmd_pi_extension_change, {"action": "install", "name": " npm:@me/pi-tools "})
    assert reply["ok"] is True and [p["name"] for p in reply["packages"]] == ["@me/pi-tools"]
    assert _run(pi_extensions.cmd_pi_extension_change, {"action": "install", "name": "@me/pi-tools"})["code"] == "installed"
    assert _run(pi_extensions.cmd_pi_extension_change, {"action": "update", "source": "npm:@me/pi-tools"})["ok"] is True
    reply = _run(pi_extensions.cmd_pi_extension_change, {"action": "remove", "source": "npm:@me/pi-tools"})
    assert reply["ok"] is True and reply["packages"] == []
    assert [c["argv"] for c in _calls(agent)] == [[a, "npm:@me/pi-tools", "--no-approve"] for a in ("install", "update", "remove")]
    assert {c["cwd"] for c in _calls(agent)} == {os.path.realpath(agent)}


@pytest.mark.parametrize("name", ["", "--help", "a b", "x;id", "../x", "/abs", "git:github.com/a/b", "https://x.y/z", "pkg@1.0.0",
                                  "Upper", ".hidden", "@scope", "x" * 215, "a\nb"])
def test_only_a_bare_npm_name_is_installed(agent, name):
    assert _run(pi_extensions.cmd_pi_extension_change, {"action": "install", "name": name}) == {"ok": False, "code": "name"}
    assert _calls(agent) == []


def test_only_a_listed_package_is_changed(agent):
    for action in ("update", "remove"):
        assert _run(pi_extensions.cmd_pi_extension_change, {"action": action, "source": "npm:other"})["code"] == "unknown"
    assert _run(pi_extensions.cmd_pi_extension_change, {"action": "config"})["code"] == "action"
    assert _calls(agent) == []


def test_a_failure_says_why_without_logins(agent):
    reply = _run(pi_extensions.cmd_pi_extension_change, {"action": "install", "name": "broken"})
    assert reply["ok"] is False and reply["code"] == "failed"
    assert reply["message"] == "npm error 404 https://example.org/x ~/.npm"


def test_no_pi_is_said(agent, monkeypatch, tmp_path):
    monkeypatch.setattr(pi_extensions, "pi_env", lambda: {"PATH": str(tmp_path / "none")})
    assert _run(pi_extensions.cmd_pi_extension_change, {"action": "install", "name": "x"})["code"] == "nopi"
    assert _run(pi_extensions.cmd_pi_commands, {"directory": str(tmp_path)})["error"] == "nopi"


def test_commands_come_from_a_pi_without_a_session(agent, tmp_path):
    reply = _run(pi_extensions.cmd_pi_commands, {"directory": str(tmp_path)})
    assert reply == {"commands": [{"name": "plan", "description": "Plan first", "source": "extension"},
                                  {"name": "skill:web", "description": "", "source": "skill"}]}
    assert _calls(agent) == [{"argv": ["--mode", "rpc", "--no-session"], "cwd": os.path.realpath(tmp_path)}]
    assert _run(pi_extensions.cmd_pi_commands, {"directory": "/no/such/folder"})["error"] == "folder"


def test_the_stamp_changes_with_the_extensions(agent):
    before = pi_files.extensions_stamp()
    (agent / "settings.json").write_text('{"defaultModel": "x"}')
    assert pi_files.extensions_stamp() == before, "Pi writes other settings itself"
    (agent / "settings.json").write_text('{"packages": ["npm:x"]}')
    assert pi_files.extensions_stamp() != before
