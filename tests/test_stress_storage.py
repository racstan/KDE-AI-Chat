"""Stress: Settings -> Storage helper (storage_usage / storage_remove): odd payloads, link loops, many files, odd names.
HOME and every XDG folder are temp folders (the real home is never measured or cleaned)."""
import json
import os
import sys

import pytest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(__file__)), "org.kde.plasma.kdeaichat", "contents", "ui"))

from kdeaichat import storage  # noqa: E402


@pytest.fixture
def env(tmp_path, monkeypatch):
    home = tmp_path / "home"
    home.mkdir()
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("XDG_DATA_HOME", str(home / "data"))
    monkeypatch.setenv("XDG_CACHE_HOME", str(home / "cache"))
    monkeypatch.setenv("XDG_RUNTIME_DIR", str(tmp_path / "run"))
    monkeypatch.setenv("HF_HUB_CACHE", str(tmp_path / "hf"))
    (tmp_path / "run").mkdir()
    units = tmp_path / "units"
    units.mkdir()
    monkeypatch.setenv("KDEAICHAT_UNIT_DIR", str(units))
    fake = tmp_path / "fake-systemctl"
    fake.write_text("#!/bin/sh\nexit 0\n")
    fake.chmod(0o755)
    monkeypatch.setenv("KDEAICHAT_SYSTEMCTL", str(fake))
    monkeypatch.setenv("KDEAICHAT_TTS_DIR", str(tmp_path / "run" / "kdeaichat-tts"))
    root = home / "data" / "kdeaichat"
    root.mkdir(parents=True)
    return tmp_path, home, root


def emit(fn, payload, capsys):
    fn(payload)
    return json.loads(capsys.readouterr().out)


@pytest.mark.parametrize("payload", [{}, {"item": None}, {"item": 5}, {"item": ["backups"]}, {"item": {"a": 1}}, {"item": "chats"}, {"item": "pictures"}, {"item": "memories"},
                                     {"item": "schedules"}, {"item": "other"}, {"item": "../backups"}, {"item": "BACKUPS"}, {"item": "backups "}, {"item": "backups", "confirm": "true"},
                                     {"item": "backups", "confirm": 1}, {"item": "backups", "confirm": None}, {"item": "backups"}])
def test_remove_without_a_valid_item_and_a_real_true_confirm_does_nothing(env, capsys, payload):
    tmp, home, root = env
    for d in ("chats/applet-1", "backups"):
        os.makedirs(root / d)
        (root / d / "f").write_text("keep")
    (root / "memory.json").write_text("{}")
    out = emit(storage.COMMANDS["storage_remove"], payload, capsys)
    assert out["type"] == "storage_error"
    assert (root / "chats/applet-1/f").exists() and (root / "backups/f").exists() and (root / "memory.json").exists()


def test_remove_backups_clears_contents_and_keeps_the_folder_and_neighbours(env, capsys):
    tmp, home, root = env
    os.makedirs(root / "backups" / "sub")
    (root / "backups" / "sub" / "x.zip").write_text("z" * 100)
    (root / "backups" / ".hidden").write_text("h")
    (root / "chats").mkdir()
    (root / "chats" / "keep").write_text("k")
    out = emit(storage.COMMANDS["storage_remove"], {"item": "backups", "confirm": True}, capsys)
    assert out["type"] == "storage_removed"
    assert os.listdir(root / "backups") == []
    assert (root / "chats" / "keep").exists()


def test_backups_folder_that_is_a_symlink_is_not_followed(env, capsys):
    tmp, home, root = env
    victim = tmp / "victim"
    victim.mkdir()
    (victim / "precious").write_text("p")
    os.symlink(str(victim), str(root / "backups"))
    emit(storage.COMMANDS["storage_remove"], {"item": "backups", "confirm": True}, capsys)
    assert (victim / "precious").exists()


def test_symlink_inside_backups_is_removed_itself_not_its_target(env, capsys):
    tmp, home, root = env
    victim = tmp / "victim"
    victim.mkdir()
    (victim / "precious").write_text("p")
    os.makedirs(root / "backups")
    os.symlink(str(victim), str(root / "backups" / "link"))
    emit(storage.COMMANDS["storage_remove"], {"item": "backups", "confirm": True}, capsys)
    assert (victim / "precious").exists() and not os.path.lexists(root / "backups" / "link")


def test_symlink_loop_and_deep_tree_do_not_hang_usage(env, capsys):
    tmp, home, root = env
    os.makedirs(root / "other" / "a")
    os.symlink(str(root / "other"), str(root / "other" / "a" / "loop"))
    deep = root / "other"
    for i in range(60):
        deep = deep / "d"
    os.makedirs(deep)
    out = emit(storage.COMMANDS["storage_usage"], {}, capsys)
    assert out["type"] == "storage_usage"


def test_many_small_files_and_odd_names(env, capsys):
    tmp, home, root = env
    os.makedirs(root / "backups")
    for i in range(1500):
        (root / "backups" / ("f%d" % i)).write_text("x")
    for name in ["sp ace", "new\nline", "q\"uote", "$(x)", "日本語", "-rf", "é" * 100, "😀"]:
        (root / "backups" / name).write_text("x")
    out = emit(storage.COMMANDS["storage_usage"], {}, capsys)
    assert {i["id"]: i for i in out["items"]}["backups"]["size"] > 0
    out = emit(storage.COMMANDS["storage_remove"], {"item": "backups", "confirm": True}, capsys)
    assert out["type"] == "storage_removed" and out["freed"] > 0
    assert os.listdir(root / "backups") == []


def test_unreadable_folder_is_reported_not_fatal(env, capsys):
    tmp, home, root = env
    os.makedirs(root / "other" / "locked")
    (root / "other" / "locked" / "f").write_text("x")
    os.chmod(root / "other" / "locked", 0)
    try:
        out = emit(storage.COMMANDS["storage_usage"], {}, capsys)
        assert out["type"] == "storage_usage"
        out = emit(storage.COMMANDS["storage_remove"], {"item": "caches", "confirm": True}, capsys)
        assert out["type"] in ("storage_removed", "storage_error")
    finally:
        os.chmod(root / "other" / "locked", 0o700)


def test_data_folder_missing_entirely(env, capsys):
    tmp, home, root = env
    os.rmdir(root)
    out = emit(storage.COMMANDS["storage_usage"], {}, capsys)
    assert out["type"] == "storage_usage" and out["total"] == 0 and out["root_exists"] is False
    out = emit(storage.COMMANDS["storage_remove"], {"item": "caches", "confirm": True}, capsys)
    assert out["type"] in ("storage_removed", "storage_error")


def test_caches_removal_leaves_chats_and_never_touches_real_home(env, capsys):
    tmp, home, root = env
    os.makedirs(root / "run")
    (root / "run" / "x").write_text("x")
    (root / "chats" / "applet-1").mkdir(parents=True)
    (root / "chats" / "applet-1" / "chat-a.ini").write_text("[General]\n")
    (root / "debug.log").write_text("log")
    out = emit(storage.COMMANDS["storage_remove"], {"item": "caches", "confirm": True}, capsys)
    assert out["type"] == "storage_removed"
    assert (root / "chats" / "applet-1" / "chat-a.ini").exists()
    assert not (root / "debug.log").exists() and not (root / "run" / "x").exists()
    for spec in storage.cache_specs():
        assert str(home) in spec[1] or str(tmp) in spec[1], "cache path outside the test folders: " + spec[1]


def test_sizes_are_real_file_sizes_not_blocks(tmp_path):
    from kdeaichat import storage
    (tmp_path / "m.json").write_text("x" * 10)
    (tmp_path / "sub").mkdir()
    (tmp_path / "sub" / "n.json").write_text("y" * 5)
    assert storage._Meter().size(str(tmp_path)) == 15
