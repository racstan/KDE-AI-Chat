"""kdeaichat/skills.py: finding SKILL.md folders, parsing their front matter, limits, and path safety.
Roots are temp folders (KDEAICHAT_SKILLS_DIRS); nothing outside them is touched."""
import json
import os

import pytest

from kdeaichat import skills


@pytest.fixture
def roots(tmp_path, monkeypatch):
    """Three source roots in a temp folder; returns the helper to make skills."""
    folders = {name: tmp_path / name for name in ("user", "claude", "opencode")}
    for folder in folders.values():
        folder.mkdir()
    monkeypatch.setenv("KDEAICHAT_SKILLS_DIRS", os.pathsep.join(f"{name}={path}" for name, path in folders.items()))
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path / "data"))

    def make(source, folder, text, extra=None):
        directory = folders[source] / folder
        directory.mkdir(parents=True, exist_ok=True)
        (directory / "SKILL.md").write_text(text, encoding="utf-8")
        for name, body in (extra or {}).items():
            target = directory / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(body)
        return directory
    make.folders = folders
    make.tmp = tmp_path
    return make


def run(command, payload, capsys):
    skills.COMMANDS[command](payload)
    return json.loads(capsys.readouterr().out)


def listed(capsys, **payload):
    return run("skills_list", payload, capsys)["skills"]


def test_registered_in_the_helper():
    assert set(skills.COMMANDS) == {"skills_list", "skills_read"}
    import kde_ai_helper  # noqa: F401  (imports the module tuple; fails if `skills` is missing)


def test_lists_name_description_and_source(roots, capsys):
    roots("user", "pdf", "---\nname: pdf\ndescription: Work with PDF files\n---\n# PDF\nSteps.\n")
    roots("claude", "foo", "---\nname: Foo\ndescription: \"Does foo\"\n---\nbody")
    found = {s["id"]: s for s in listed(capsys)}
    assert found["user:pdf"]["name"] == "pdf" and found["user:pdf"]["description"] == "Work with PDF files"
    assert found["claude:foo"]["name"] == "Foo" and found["claude:foo"]["description"] == "Does foo"
    assert found["claude:foo"]["source"] == "claude"


def test_odd_front_matter(roots, capsys):
    roots("user", "folded", "---\nname: folded\ndescription: >\n  first line\n  second line\n---\nbody")
    roots("user", "crlf", "﻿---\r\nname: crlf\r\ndescription: with CRLF\r\n---\r\nbody")
    roots("user", "plain", "# Just a title\n\nNo front matter here.")
    roots("user", "unclosed", "---\nname: x\nno end")
    roots("user", "single", "---\nname: 'quoted name'\ndescription: it's: fine # not a comment\nother: ignored\n---\n")
    found = {s["id"]: s for s in listed(capsys)}
    assert found["user:folded"]["description"] == "first line second line"
    assert found["user:crlf"]["description"] == "with CRLF"
    assert found["user:plain"]["name"] == "plain" and found["user:plain"]["description"] == "Just a title"
    assert found["user:unclosed"]["name"] == "unclosed"
    assert found["user:single"]["name"] == "quoted name"
    assert found["user:single"]["description"] == "it's: fine # not a comment"


def test_name_and_description_caps(roots, capsys):
    roots("user", "longdesc", "---\nname: ok\ndescription: " + "d" * 5000 + "\n---\nx")
    roots("user", "longname", "---\nname: " + "n" * 65 + "\ndescription: x\n---\nx")
    roots("user", "okname", "---\nname: " + "n" * 64 + "\ndescription: x\n---\nx")
    found = {s["id"]: s for s in listed(capsys)}
    assert len(found["user:longdesc"]["description"]) == skills.MAX_DESCRIPTION
    assert "user:longname" not in found
    assert "user:okname" in found


def test_skill_file_over_100_kb_is_skipped(roots, capsys):
    roots("user", "big", "---\nname: big\n---\n" + "x" * (skills.MAX_SKILL_BYTES + 1))
    roots("user", "fine", "---\nname: fine\n---\n" + "x" * 1000)
    ids = [s["id"] for s in listed(capsys)]
    assert ids == ["user:fine"]
    assert run("skills_read", {"id": "user:big"}, capsys)["error"]


def test_missing_folders_and_non_skills(roots, tmp_path, capsys, monkeypatch):
    (roots.folders["user"] / "empty").mkdir()
    (roots.folders["user"] / "file.txt").write_text("x")
    monkeypatch.setenv("KDEAICHAT_SKILLS_DIRS", f"user={roots.folders['user']}{os.pathsep}claude={tmp_path / 'nope'}")
    assert listed(capsys) == []
    assert run("skills_read", {"id": "user:empty"}, capsys)["error"]


def test_nothing_is_on_by_itself_and_the_folder_is_named(roots, capsys):
    result = run("skills_list", {}, capsys)
    assert result["skills"] == []
    assert result["folder"].endswith(os.path.join("kdeaichat", "skills"))
    assert not os.path.exists(result["folder"])  # listing does not create it
    assert os.path.isdir(run("skills_list", {"ensureFolder": True}, capsys)["folder"])


def test_read_returns_instructions_and_file_names_not_contents(roots, capsys):
    roots("user", "pdf", "---\nname: pdf\ndescription: d\n---\n# PDF\nDo this.\n",
          extra={"notes.md": "SECRET NOTES", "scripts/run.sh": "rm -rf /", "a/b/c/d/deep.txt": "deep"})
    result = run("skills_read", {"id": "user:pdf"}, capsys)
    assert result["instructions"] == "# PDF\nDo this."
    assert "SKILL.md" in result["files"] and "notes.md" in result["files"] and os.path.join("scripts", "run.sh") in result["files"]
    assert not any("deep.txt" in f for f in result["files"])
    assert "SECRET NOTES" not in json.dumps(result) and "rm -rf" not in json.dumps(result)


def test_read_rejects_bad_ids_and_path_tricks(roots, capsys):
    roots("user", "pdf", "---\nname: pdf\n---\nx")
    (roots.tmp / "outside").mkdir()
    (roots.tmp / "outside" / "SKILL.md").write_text("---\nname: outside\n---\nTOP SECRET")
    for bad in ("", "pdf", "user:", "user:..", "user:../outside", "user:pdf/../../outside", "other:pdf", "user:/etc", "user:pdf\n", ":pdf"):
        assert "error" in run("skills_read", {"id": bad}, capsys), bad


def test_symlinked_skill_folder_to_outside_is_refused(roots, capsys):
    outside = roots.tmp / "outside"
    outside.mkdir()
    (outside / "SKILL.md").write_text("---\nname: evil\ndescription: d\n---\nTOP SECRET")
    os.symlink(outside, roots.folders["user"] / "evil")
    assert listed(capsys) == []
    assert "TOP SECRET" not in json.dumps(run("skills_read", {"id": "user:evil"}, capsys))


def test_symlinked_skill_file_to_outside_is_refused(roots, capsys):
    outside = roots.tmp / "secret.md"
    outside.write_text("---\nname: s\n---\nTOP SECRET")
    directory = roots.folders["user"] / "linked"
    directory.mkdir()
    os.symlink(outside, directory / "SKILL.md")
    assert listed(capsys) == []
    assert "error" in run("skills_read", {"id": "user:linked"}, capsys)


def test_links_inside_the_skill_folder_are_not_listed_as_files(roots, capsys):
    directory = roots("user", "pdf", "---\nname: pdf\n---\nx", extra={"ok.md": "x"})
    os.symlink("/etc/passwd", directory / "passwd-link")
    os.symlink("/etc", directory / "etc-link")
    files = run("skills_read", {"id": "user:pdf"}, capsys)["files"]
    assert "ok.md" in files and "passwd-link" not in files and not any(f.startswith("etc-link") for f in files)


def test_workspace_skills_come_from_the_chats_folder(roots, capsys):
    workspace = roots.tmp / "project"
    skill = workspace / ".claude" / "skills" / "rules"
    skill.mkdir(parents=True)
    (skill / "SKILL.md").write_text("---\nname: rules\ndescription: Project rules\n---\nUse tabs.")
    assert listed(capsys) == []
    found = listed(capsys, workspace=str(workspace))
    assert [s["id"] for s in found] == ["workspace:rules"] and found[0]["source"] == "workspace"
    assert run("skills_read", {"id": "workspace:rules", "workspace": str(workspace)}, capsys)["instructions"] == "Use tabs."
    assert "error" in run("skills_read", {"id": "workspace:rules"}, capsys)
    assert listed(capsys, workspace="relative/path") == []  # a bad workspace is ignored
    assert listed(capsys, workspace=str(workspace) + "/../project") == []


def test_default_roots_follow_home_and_xdg(tmp_path, monkeypatch):
    monkeypatch.delenv("KDEAICHAT_SKILLS_DIRS", raising=False)
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path / "data"))
    monkeypatch.setenv("XDG_CONFIG_HOME", str(tmp_path / "config"))
    roots = skills._roots("")
    assert [r[0] for r in roots] == ["user", "claude", "opencode", "opencode"]
    assert roots[0][1] == str(tmp_path / "data" / "kdeaichat" / "skills")
    assert roots[2][1] == str(tmp_path / "config" / "opencode" / "skill")
    assert roots[3][1] == str(tmp_path / "config" / "opencode" / "skills")
    assert roots[1][1].endswith(os.path.join(".claude", "skills"))


def test_skills_are_for_direct_chats_only():
    """Only the direct request path asks for skills; OpenCode, Pi and AG-UI have their own."""
    ui = os.path.join(os.path.dirname(skills.__file__), "..")
    users = []
    for folder, _dirs, files in os.walk(ui):
        for name in files:
            if name.endswith((".qml", ".js")):
                with open(os.path.join(folder, name), encoding="utf-8") as handle:
                    text = handle.read()
                    if "load_skill" in text or "SkillLibrary" in text:
                        users.append(name)
    assert sorted(users) == sorted(["DirectRequest.qml", "DirectToolRounds.qml", "DirectTools.js", "SkillLibrary.qml", "SkillsSettings.qml", "Skills.js"])
