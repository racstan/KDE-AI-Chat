"""Skills: folders with a SKILL.md (front matter with ``name:`` and ``description:``, then Markdown
instructions), the format Claude and OpenCode use. In a direct chat the AI sees the name and
description of each enabled skill and loads the instructions with the ``load_skill`` tool.

Skills are instructions only: nothing here runs a script, and files next to SKILL.md are only
named (never read) when a skill is loaded.

Where skills come from (``source`` of a skill):
  user       ~/.local/share/kdeaichat/skills/<name>/SKILL.md
  claude     ~/.claude/skills/<name>/SKILL.md
  opencode   ~/.config/opencode/skill/<name>/SKILL.md and .../skills/<name>/SKILL.md
  workspace  <workspace folder>/.claude/skills/<name>/SKILL.md   (only for a chat with a workspace folder)
A skill's id is ``<source>:<folder name>``. Tests replace the roots with KDEAICHAT_SKILLS_DIRS
(``source=path`` entries separated by os.pathsep; the workspace root still comes from the payload).

Commands (payload is JSON):
  skills_list  {workspace?, ensureFolder?}      -> {folder, skills: [{id, source, name, description, folder}]}
  skills_read  {id, workspace?}  -> {id, name, instructions, files: [relative names]}
                                    or {error}
Every path is resolved with realpath and must stay inside its root: a link that leads outside is
refused. SKILL.md is at most 100 KB, a name at most 64 characters, a description at most 1024.
"""
import json
import os
import re
from typing import Any, Dict, List, Optional, Tuple

from kdeaichat import chats, common

MAX_SKILL_BYTES = 100 * 1024
MAX_NAME = 64
MAX_DESCRIPTION = 1024
MAX_SKILLS_PER_ROOT = 200
MAX_FILES = 100
MAX_FILE_DEPTH = 3
SOURCES = ("user", "claude", "opencode", "workspace")
_FOLDER = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,127}\Z")
_ID = re.compile(r"^(user|claude|opencode|workspace):([A-Za-z0-9][A-Za-z0-9._-]{0,127})\Z")


def user_folder() -> str:
    return os.path.join(chats.data_root(), "skills")


def _roots(workspace: str = "") -> List[Tuple[str, str]]:
    """[(source, root folder)] in the order skills are listed."""
    override = os.environ.get("KDEAICHAT_SKILLS_DIRS")
    if override is not None:
        roots = []
        for item in override.split(os.pathsep):
            source, _, path = item.partition("=")
            if source in SOURCES and path:
                roots.append((source, path))
    else:
        config = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
        roots = [("user", user_folder()),
                 ("claude", os.path.expanduser("~/.claude/skills")),
                 ("opencode", os.path.join(config, "opencode", "skill")),
                 ("opencode", os.path.join(config, "opencode", "skills"))]
    if workspace:
        roots.append(("workspace", os.path.join(workspace, ".claude", "skills")))
    return roots


def _inside(path: str, root: str) -> bool:
    return path == root or path.startswith(root.rstrip(os.sep) + os.sep)


def _clean_value(value: str) -> str:
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
        value = value[1:-1]
    return value


def parse_front_matter(text: str) -> Tuple[Dict[str, str], str]:
    """(fields, body). Hand-made parser for the simple ``key: value`` front matter skills use: quoted
    values and ``>`` / ``|`` block values (indented lines) are understood; anything else is ignored."""
    text = text.lstrip("﻿").replace("\r\n", "\n").replace("\r", "\n")
    lines = text.split("\n")
    if not lines or lines[0].strip() != "---":
        return {}, text
    end = next((i for i in range(1, len(lines)) if lines[i].strip() in ("---", "...")), -1)
    if end < 0:
        return {}, text
    fields: Dict[str, str] = {}
    i = 1
    while i < end:
        line = lines[i]
        match = re.match(r"^([A-Za-z0-9_-]+)\s*:\s*(.*)$", line)
        i += 1
        if not match:
            continue
        key, value = match.group(1).lower(), match.group(2).strip()
        if value in (">", "|", ">-", "|-", ">+", "|+") or value == "":
            block = []
            while i < end and (lines[i].startswith((" ", "\t")) or lines[i].strip() == ""):
                block.append(lines[i].strip())
                i += 1
            value = " ".join(part for part in block if part)
        else:
            value = _clean_value(value)
        fields.setdefault(key, value)
    return fields, "\n".join(lines[end + 1:])


def _one_line(text: str) -> str:
    return re.sub(r"\s+", " ", text).strip()


def _first_line(body: str) -> str:
    for line in body.split("\n"):
        line = line.strip().lstrip("#").strip()
        if line:
            return line
    return ""


def _skill_file(root: str, folder: str) -> Optional[Tuple[str, str]]:
    """(skill folder, SKILL.md) as real paths when the folder is a skill inside `root`, else None."""
    if not _FOLDER.match(folder):
        return None
    real_root = os.path.realpath(root)
    directory = os.path.realpath(os.path.join(real_root, folder))
    if not _inside(directory, real_root) or directory == real_root or not os.path.isdir(directory):
        return None
    path = os.path.realpath(os.path.join(directory, "SKILL.md"))
    if not _inside(path, directory) or not os.path.isfile(path):
        return None
    try:
        if os.path.getsize(path) > MAX_SKILL_BYTES:
            return None
    except OSError:
        return None
    return directory, path


def _load(source: str, root: str, folder: str) -> Optional[Dict[str, Any]]:
    found = _skill_file(root, folder)
    if not found:
        return None
    try:
        with open(found[1], "r", encoding="utf-8", errors="replace") as handle:
            text = handle.read(MAX_SKILL_BYTES + 1)
    except OSError:
        return None
    fields, body = parse_front_matter(text)
    name = _one_line(fields.get("name", "")) or folder
    if len(name) > MAX_NAME or any(ord(ch) < 32 for ch in name):
        return None
    description = _one_line(fields.get("description", "")) or _first_line(body)
    return {"id": source + ":" + folder, "source": source, "name": name, "description": description[:MAX_DESCRIPTION],
            "folder": found[0], "body": body}


def _workspace(payload: Dict[str, Any]) -> str:
    try:
        path = common.safe_path(payload.get("workspace"), allow_empty=True)
    except ValueError:
        return ""
    return path if path and os.path.isdir(path) else ""


def _scan(workspace: str) -> List[Dict[str, Any]]:
    skills: List[Dict[str, Any]] = []
    seen = set()
    for source, root in _roots(workspace):
        try:
            names = sorted(os.listdir(root))
        except OSError:
            continue
        count = 0
        for folder in names:
            skill = _load(source, root, folder)
            if skill and skill["id"] not in seen:
                seen.add(skill["id"])
                skills.append(skill)
                count += 1
                if count >= MAX_SKILLS_PER_ROOT:
                    break
    return skills


def _files(directory: str) -> List[str]:
    """Names of the files in a skill folder (not their contents); links are skipped."""
    out: List[str] = []
    for current, dirs, names in os.walk(directory, followlinks=False):
        relative = os.path.relpath(current, directory)
        depth = 0 if relative == "." else relative.count(os.sep) + 1
        dirs[:] = sorted(d for d in dirs if not os.path.islink(os.path.join(current, d)) and depth < MAX_FILE_DEPTH - 1)
        for name in sorted(names):
            if not os.path.islink(os.path.join(current, name)) and len(out) < MAX_FILES:
                out.append(name if relative == "." else os.path.join(relative, name))
    return out


def _print(result: Dict[str, Any]) -> None:
    print(json.dumps(result, ensure_ascii=False))


def cmd_skills_list(payload: Dict[str, Any]) -> None:
    if payload.get("ensureFolder") is True:  # the settings page's "Open skills folder" needs it to exist
        try:
            common.ensure_private_dir(user_folder())
        except OSError:
            pass
    skills = [{key: skill[key] for key in ("id", "source", "name", "description", "folder")} for skill in _scan(_workspace(payload))]
    _print({"folder": user_folder(), "skills": skills})


def cmd_skills_read(payload: Dict[str, Any]) -> None:
    match = _ID.match(str(payload.get("id", "")))
    if not match:
        _print({"error": "Unknown skill."})
        return
    source, folder = match.groups()
    for root_source, root in _roots(_workspace(payload)):
        if root_source != source:
            continue
        skill = _load(source, root, folder)
        if skill:
            _print({"id": skill["id"], "name": skill["name"], "instructions": skill["body"].strip(), "files": _files(skill["folder"])})
            return
    _print({"error": "This skill was not found."})


COMMANDS = {
    "skills_list": cmd_skills_list,
    "skills_read": cmd_skills_read,
}
