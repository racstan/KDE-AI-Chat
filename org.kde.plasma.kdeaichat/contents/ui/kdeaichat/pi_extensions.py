"""Pi's extensions for the widget: the commands they add, and the installed packages.

  pi_commands           {directory}  the "/" commands Pi offers in that folder (extensions, skills, prompts)
  pi_extensions_list    {}           the packages in Pi's own settings and the extension files in its folder
  pi_extension_change   {action: install|update|remove, name | source}

Changes go through Pi's own commands (`pi install`, `pi update`, `pi remove`), for all folders
(~/.pi/agent), so a terminal shows the same. Install takes a bare npm package name only: no version,
git address or path. Update and remove take only a source that Pi's settings already list.
"""
import json
import os
import re
import subprocess
import threading
from typing import Any, Dict, List

from kdeaichat.pi_files import agent_dir, pi_env, read_json

NPM_NAME = re.compile(r"(?:@[a-z0-9][a-z0-9._~-]*/)?[a-z0-9][a-z0-9._~-]*")
EXACT_VERSION = re.compile(r"=?v?\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?")
ANSI = re.compile(r"\x1b(?:\[[0-?]*[ -/]*[@-~]|\][^\x07\x1b]*(?:\x07|\x1b\\))")
COMMANDS_TIMEOUT = 20
CHANGE_TIMEOUT = 300    # npm may have a lot to download
MAX_COMMANDS = 500


def _npm_parts(source: str):
    """("name", "version or range") of an npm: source."""
    spec = source[len("npm:"):].strip()
    at = spec.find("@", 1)
    return (spec, "") if at < 0 else (spec[:at], spec[at + 1:].strip())


def _without_login(source: str) -> str:
    return re.sub(r"([A-Za-z][A-Za-z0-9+.-]*://)[^/?#\s]*@", r"\1", source)


def _sources() -> List[str]:
    """The package sources in Pi's own settings, as written there."""
    found = []
    entries = read_json(os.path.join(agent_dir(), "settings.json")).get("packages")
    for entry in entries if isinstance(entries, list) else []:
        source = entry.get("source") if isinstance(entry, dict) else entry
        if isinstance(source, str) and source.strip() and source not in found:
            found.append(source)
    return found


def _package(source: str) -> Dict[str, Any]:
    text = source.strip()
    if text.startswith("npm:"):
        name, wanted = _npm_parts(text)
        version = ""
        if NPM_NAME.fullmatch(name):
            version = str(read_json(os.path.join(agent_dir(), "npm", "node_modules", name, "package.json")).get("version") or "")[:64]
        return {"source": source, "name": name, "kind": "npm", "version": version,
                "updatable": not EXACT_VERSION.fullmatch(wanted)}
    if re.match(r"(?:git:|git@|[a-z+]+://)", text):
        return {"source": source, "name": _without_login(re.sub(r"^git:", "", text)), "kind": "git", "version": "", "updatable": True}
    return {"source": source, "name": os.path.basename(text.rstrip("/")) or text, "kind": "local", "version": "", "updatable": False}


def _is_extension_folder(path: str) -> bool:
    if any(os.path.isfile(os.path.join(path, name)) for name in ("index.ts", "index.js")):
        return True
    manifest = read_json(os.path.join(path, "package.json")).get("pi")
    return isinstance(manifest, dict) and bool(manifest.get("extensions"))


def _own_files() -> List[str]:
    """The extensions the user put in Pi's extensions folder (as Pi finds them)."""
    folder = os.path.join(agent_dir(), "extensions")
    try:
        names = sorted(os.listdir(folder))
    except OSError:
        return []
    return [name for name in names if not name.startswith(".") and name != "node_modules"
            and (name.endswith((".ts", ".js")) if os.path.isfile(os.path.join(folder, name))
                 else _is_extension_folder(os.path.join(folder, name)))]


def _listing() -> Dict[str, Any]:
    return {"packages": [_package(source) for source in _sources()], "files": _own_files()}


def _problem(text: str) -> str:
    """The end of what Pi or npm printed, readable: no colours, no logins, no home folder."""
    lines = [line.strip() for line in _without_login(ANSI.sub("", text)).splitlines()]
    kept = [line for line in lines if line and "A complete log of this run" not in line]
    return "\n".join(kept[-6:]).replace(os.path.expanduser("~"), "~")[-600:]


def cmd_pi_extensions_list(payload: Dict[str, Any]) -> None:
    print(json.dumps(_listing()))


def cmd_pi_extension_change(payload: Dict[str, Any]) -> None:
    action = payload.get("action")
    if action == "install":
        name = re.sub(r"^npm:", "", str(payload.get("name") or "").strip())
        if len(name) > 214 or not NPM_NAME.fullmatch(name):
            print(json.dumps({"ok": False, "code": "name"}))
            return
        source = "npm:" + name
        if any(p["kind"] == "npm" and p["name"] == name for p in _listing()["packages"]):
            print(json.dumps({"ok": False, "code": "installed"}))
            return
    elif action in ("update", "remove"):
        source = str(payload.get("source") or "")
        if source not in _sources() or source.startswith("-"):
            print(json.dumps({"ok": False, "code": "unknown"}))
            return
    else:
        print(json.dumps({"ok": False, "code": "action"}))
        return
    folder = agent_dir()
    os.makedirs(folder, mode=0o700, exist_ok=True)
    try:
        # In Pi's own folder: a relative local source is read against it, and no project's settings apply.
        done = subprocess.run(["pi", action, source, "--no-approve"], cwd=folder, env=pi_env(), stdin=subprocess.DEVNULL,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=CHANGE_TIMEOUT)
    except FileNotFoundError:
        print(json.dumps({"ok": False, "code": "nopi"}))
        return
    except subprocess.TimeoutExpired:
        print(json.dumps({"ok": False, "code": "timeout"}))
        return
    reply = {"ok": done.returncode == 0, "code": "" if done.returncode == 0 else "failed"}
    if done.returncode != 0:
        reply["message"] = _problem(done.stdout.decode("utf-8", "replace"))
    print(json.dumps(dict(reply, **_listing())))


def parse_commands(reply: Dict[str, Any]) -> List[Dict[str, str]]:
    """The widget's list from Pi's answer to get_commands."""
    found, seen = [], set()
    data = reply.get("data")
    entries = data.get("commands") if isinstance(data, dict) else None
    for entry in entries if isinstance(entries, list) else []:
        name = entry.get("name") if isinstance(entry, dict) else None
        if not isinstance(name, str) or not re.fullmatch(r"[^\s/]{1,100}", name) or name in seen:
            continue
        seen.add(name)
        found.append({"name": name, "description": " ".join(str(entry.get("description") or "").split())[:200],
                      "source": str(entry.get("source") or "")[:20]})
    return found[:MAX_COMMANDS]


def cmd_pi_commands(payload: Dict[str, Any]) -> None:
    """Asks a Pi that keeps no session; no message is sent, so no model is used."""
    folder = os.path.expanduser(str(payload.get("directory") or "").strip()) or os.path.expanduser("~")
    if not os.path.isabs(folder) or not os.path.isdir(folder):
        print(json.dumps({"commands": [], "error": "folder"}))
        return
    try:
        proc = subprocess.Popen(["pi", "--mode", "rpc", "--no-session"], cwd=folder, env=pi_env(),
                                stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    except OSError:
        print(json.dumps({"commands": [], "error": "nopi"}))
        return
    timer = threading.Timer(COMMANDS_TIMEOUT, proc.kill)
    timer.start()
    result: Dict[str, Any] = {"commands": [], "error": "noanswer"}
    try:
        proc.stdin.write(b'{"type":"get_commands","id":"kdeaichat"}\n')
        proc.stdin.flush()
        for line in proc.stdout:
            try:
                event = json.loads(line)
            except ValueError:
                continue
            if isinstance(event, dict) and event.get("type") == "response" and event.get("command") == "get_commands":
                result = {"commands": parse_commands(event)}
                break
    except OSError:
        pass
    finally:
        timer.cancel()
        proc.terminate()
        try:
            proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
    print(json.dumps(result))


COMMANDS = {
    "pi_commands": cmd_pi_commands,
    "pi_extensions_list": cmd_pi_extensions_list,
    "pi_extension_change": cmd_pi_extension_change,
}
