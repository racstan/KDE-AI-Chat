"""Stress: Settings -> Storage backup / restore with hostile or odd backups and payloads. Temp folders only."""
import json
import os
import sys
import zipfile

import pytest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(__file__)), "org.kde.plasma.kdeaichat", "contents", "ui"))

from kdeaichat import backup, backup_zip, memory, qsettings_ini  # noqa: E402
from tests.test_backup import applet_dir, out, switch_to_empty_store, zip_with  # noqa: E402


def restore(capsys, path, directory, **extra):
    backup.COMMANDS["backup_restore"](dict({"path": path, "directory": directory, "mode": "merge"}, **extra))
    return out(capsys)


def test_restore_schedule_with_unhashable_id_does_not_crash(tmp_path, capsys, monkeypatch):
    root = switch_to_empty_store(monkeypatch, tmp_path)
    path = zip_with(tmp_path / "s.zip", {"schedules.v2.json": json.dumps({"schedules": [{"id": ["x"], "name": "n"}]})})
    result = restore(capsys, path, applet_dir(root))
    assert result["ok"] is True and result["schedulesSkipped"] == 1


@pytest.mark.parametrize("sched", [
    {"id": "a", "rules": "nope"}, {"id": "a", "rules": [5]}, {"id": "a", "rules": [{"kind": 5}]}, {"id": "a", "name": ["x"]},
    {"id": "a", "message": {"x": 1}}, {"id": "a" * 5000}, {"id": "a", "chatId": 5, "rules": None}, {"id": None}, 5, None, "str", [],
    {"id": "a", "rules": [{"kind": "daily", "times": ["99:99"]}]}, {"id": "a", "rules": [{"kind": "daily", "times": "09:00"}]},
])
def test_restore_odd_schedule_entries_never_traceback(tmp_path, capsys, monkeypatch, sched):
    root = switch_to_empty_store(monkeypatch, tmp_path)
    monkeypatch.setenv("KDEAICHAT_SYSTEMCTL", "true")
    path = zip_with(tmp_path / "s.zip", {"schedules.v2.json": json.dumps({"schedules": [sched]})})
    result = restore(capsys, path, applet_dir(root))
    assert result["ok"] is True


@pytest.mark.parametrize("mem", [5, None, "x", [], {"text": ["a"]}, {"text": "x" * 100000}, {"text": ""}, {"text": "   "}, {"id": {"a": 1}, "text": "t"},
                                 {"text": "t", "scope": {"x": 1}}, {"text": "t", "scope": "chat", "chatId": 5}, {"text": "t\u0000\n\r", "scope": "all"},
                                 {"text": "t", "created": "yesterday"}, {"text": "t", "created": 1e400}, {"text": "t", "pinned": "yes"}])
def test_restore_odd_memories_never_traceback(tmp_path, capsys, monkeypatch, mem):
    root = switch_to_empty_store(monkeypatch, tmp_path)
    path = zip_with(tmp_path / "m.zip", {"memory.json": json.dumps({"memories": [mem]})})
    result = restore(capsys, path, applet_dir(root))
    assert result["ok"] is True
    for m in memory.load():
        assert len(m["text"]) <= 20000


def test_restore_memory_cap(tmp_path, capsys, monkeypatch):
    root = switch_to_empty_store(monkeypatch, tmp_path)
    items = [{"id": "m-%016x" % i, "text": "memory number %d" % i, "scope": "all"} for i in range(memory.MAX_MEMORIES + 50)]
    path = zip_with(tmp_path / "m.zip", {"memory.json": json.dumps({"memories": items})})
    result = restore(capsys, path, applet_dir(root))
    assert result["memoriesAdded"] == memory.MAX_MEMORIES and result["memoriesSkipped"] == 50
    # twice: nothing new
    result = restore(capsys, path, applet_dir(root))
    assert result["memoriesAdded"] == 0


def test_restore_memory_json_wrong_shapes(tmp_path, capsys, monkeypatch):
    root = switch_to_empty_store(monkeypatch, tmp_path)
    for body in ("[]", "5", "null", "\"x\"", "{\"memories\": 5}", "{\"memories\": {\"a\": 1}}"):
        path = zip_with(tmp_path / "m.zip", {"memory.json": body})
        assert restore(capsys, path, applet_dir(root))["ok"] is True


def test_restore_chat_index_with_hostile_meta(tmp_path, capsys, monkeypatch):
    root = switch_to_empty_store(monkeypatch, tmp_path)
    directory = applet_dir(root)
    metas = [{"value": "a", "text": "x" * 100000, "source": {"x": 1}}, {"value": "b", "text": "\u0000\n", "projectId": ["p"]}, 5, None, "s",
             {"value": ["c"]}, {"value": "a"}, {"value": "d" * 500}]
    index = tmp_path / "index.ini"
    qsettings_ini.write_values(str(index), {"version": "1", "sessions": json.dumps(metas)})
    chat = tmp_path / "c.ini"
    qsettings_ini.write_values(str(chat), {"messages": "[]"})
    path = zip_with(tmp_path / "x.zip", {"chats/index.ini": index.read_text(), "chats/chat-a.ini": chat.read_text(), "chats/chat-b.ini": chat.read_text()})
    result = restore(capsys, path, directory)
    assert result["ok"] is True and result["chatsAdded"] == 2


@pytest.mark.parametrize("messages", ["{\"a\":1}", "5", "null", "\"s\"", "[1,2,3]", "[{\"role\":\"user\"}]", "x" * 1000])
def test_restore_chat_with_odd_messages_value(tmp_path, capsys, monkeypatch, messages):
    root = switch_to_empty_store(monkeypatch, tmp_path)
    directory = applet_dir(root)
    index = tmp_path / "index.ini"
    qsettings_ini.write_values(str(index), {"version": "1", "sessions": json.dumps([{"value": "a"}])})
    chat = tmp_path / "c.ini"
    qsettings_ini.write_values(str(chat), {"messages": messages})
    path = zip_with(tmp_path / "x.zip", {"chats/index.ini": index.read_text(), "chats/chat-a.ini": chat.read_text()})
    result = restore(capsys, path, directory)
    assert result["ok"] is True
    # a chat that is not a list of messages must not be added as a usable chat
    if messages in ("{\"a\":1}", "5", "null", "\"s\"") and result["chatsAdded"]:
        pytest.fail("a chat whose messages value is %s was restored" % messages)


def test_restore_chat_with_non_object_messages_is_refused(tmp_path, capsys, monkeypatch):
    root = switch_to_empty_store(monkeypatch, tmp_path)
    directory = applet_dir(root)
    index = tmp_path / "index.ini"
    qsettings_ini.write_values(str(index), {"version": "1", "sessions": json.dumps([{"value": "a"}])})
    chat = tmp_path / "c.ini"
    qsettings_ini.write_values(str(chat), {"messages": "[1,2,3]"})
    path = zip_with(tmp_path / "x.zip", {"chats/index.ini": index.read_text(), "chats/chat-a.ini": chat.read_text()})
    assert restore(capsys, path, directory)["chatsAdded"] == 0


def test_restore_destination_symlinks_are_not_followed(tmp_path, capsys, monkeypatch):
    root = switch_to_empty_store(monkeypatch, tmp_path)
    directory = applet_dir(root)
    os.makedirs(directory)
    victim = tmp_path / "victim"
    victim.mkdir()
    os.symlink(str(victim), os.path.join(directory, "attachments"))
    index = tmp_path / "index.ini"
    qsettings_ini.write_values(str(index), {"version": "1", "sessions": json.dumps([{"value": "a"}])})
    chat = tmp_path / "c.ini"
    qsettings_ini.write_values(str(chat), {"messages": "[]"})
    path = zip_with(tmp_path / "x.zip", {"chats/index.ini": index.read_text(), "chats/chat-a.ini": chat.read_text(), "chats/attachments/a/f.txt": "PWNED"})
    restore(capsys, path, directory)
    assert os.listdir(str(victim)) == [], "a restore wrote through a symlinked attachments folder: %s" % os.listdir(str(victim))


def test_restore_member_declaring_a_small_size_but_big_data(tmp_path, capsys, monkeypatch):
    root = switch_to_empty_store(monkeypatch, tmp_path)
    monkeypatch.setattr(backup_zip, "MAX_JSON", 1000)
    path = zip_with(tmp_path / "x.zip", {"memory.json": json.dumps({"memories": [{"text": "x" * 5000}]})})
    result = restore(capsys, path, applet_dir(root))
    assert result["ok"] is False


@pytest.mark.filterwarnings("ignore:Duplicate name:UserWarning")
def test_restore_duplicate_member_names(tmp_path, capsys, monkeypatch):
    root = switch_to_empty_store(monkeypatch, tmp_path)
    path = str(tmp_path / "dup.zip")
    with zipfile.ZipFile(path, "w") as z:
        z.writestr("manifest.json", json.dumps({"format": 1, "app": "kdeaichat"}))
        z.writestr("memory.json", json.dumps({"memories": [{"text": "first"}]}))
        z.writestr("memory.json", json.dumps({"memories": [{"text": "second"}]}))
    assert restore(capsys, path, applet_dir(root))["ok"] in (True, False)


@pytest.mark.parametrize("payload", [{}, {"path": ""}, {"path": None}, {"path": 5}, {"path": "/nonexistent/x.zip"}, {"path": "relative.zip"},
                                     {"path": "~/x.zip"}, {"path": "/etc/passwd"}, {"path": "/tmp\u0000x"}, {"path": ["a"]}, {"path": "x" * 10000}])
def test_inspect_and_restore_with_bad_paths(tmp_path, capsys, monkeypatch, payload):
    root = switch_to_empty_store(monkeypatch, tmp_path)
    backup.COMMANDS["backup_inspect"](payload)
    assert out(capsys)["ok"] is False
    backup.COMMANDS["backup_restore"](dict(payload, directory=applet_dir(root), mode="merge"))
    assert out(capsys)["ok"] is False


@pytest.mark.parametrize("dest", ["", None, 5, ["x"], "/", "relative.zip", "/proc/x.zip", "x" * 5000, "/tmp/\u0000x"])
def test_create_with_bad_dest(chat_env, capsys, tmp_path, dest):
    backup.COMMANDS["backup_create"]({"directory": chat_env.dir, "dest": dest, "settings": {}})
    result = out(capsys)
    assert result["ok"] is False, result


def test_create_dest_through_symlink_and_overwrite(chat_env, capsys, tmp_path):
    target = tmp_path / "keep.txt"
    target.write_text("precious")
    link = tmp_path / "link.zip"
    os.symlink(str(target), str(link))
    backup.COMMANDS["backup_create"]({"directory": chat_env.dir, "dest": str(link), "settings": {}})
    result = out(capsys)
    # os.replace swaps the symlink itself; the file it pointed to must stay intact
    assert target.read_text() == "precious"
    assert result["ok"] is True


def test_create_into_a_folder_that_does_not_exist_makes_it(chat_env, capsys, tmp_path):
    dest = tmp_path / "a" / "b" / "c" / "x.zip"
    backup.COMMANDS["backup_create"]({"directory": chat_env.dir, "dest": str(dest), "settings": {}})
    assert out(capsys)["ok"] is True and dest.exists()


@pytest.mark.parametrize("settings", [None, 5, "x", [], [["a", 1]], {"a": {"b": 1}}, {"": 1}, {"1x": 1}, {"ok": None}, {"ok": float("nan")}, {"ok": [1]},
                                      {"providersJson": "not json"}, {"providersJson": "[1,2]"}, {"providersJson": "{\"headers\":{\"Authorization\":\"x\"}}"},
                                      {"toolServers": json.dumps([{"name": "m", "headers": {"A": "B"}, "env": {"API_KEY": "sk-zzz"}, "url": "http://x"}])},
                                      {"x" * 100: 1}, {"big": "y" * (2 * 1024 * 1024)}, {"sk": "sk-abcdef"}, {"note": " Bearer abc"}, {"note": "ghp_abcdef"}])
def test_create_with_odd_settings_never_leaks(chat_env, capsys, tmp_path, settings):
    dest = str(tmp_path / "b.zip")
    backup.COMMANDS["backup_create"]({"directory": chat_env.dir, "dest": dest, "settings": settings})
    result = out(capsys)
    assert result["ok"] is True, result
    with zipfile.ZipFile(dest) as z:
        blob = z.read("settings.json").decode()
    for secret in ("sk-zzz", "sk-abcdef", "Bearer abc", "ghp_abcdef", "Authorization"):
        assert secret not in blob


def test_create_many_chats(chat_env, capsys, tmp_path):
    for i in range(300):
        chat_env.add_chat("c%d" % i, [{"id": "1", "role": "user", "content": "hi %d" % i}])
    dest = str(tmp_path / "b.zip")
    backup.COMMANDS["backup_create"]({"directory": chat_env.dir, "dest": dest, "settings": {}})
    result = out(capsys)
    assert result["ok"] and result["contents"]["chats"] == 300
    backup.COMMANDS["backup_inspect"]({"path": dest})
    assert out(capsys)["counts"]["chats"] == 300


def test_round_trip_unicode_and_newlines(chat_env, capsys, tmp_path, monkeypatch):
    text = "héllo 😀 עברית\n\"quotes\" \\ back; $(x) `y` end"
    chat_env.add_chat("u1", [{"id": "1", "role": "user", "content": text}])
    dest = str(tmp_path / "b.zip")
    backup.COMMANDS["backup_create"]({"directory": chat_env.dir, "dest": dest, "settings": {}})
    out(capsys)
    root = switch_to_empty_store(monkeypatch, tmp_path)
    result = restore(capsys, dest, applet_dir(root))
    assert result["chatsAdded"] == 1
    raw = qsettings_ini.read_value(os.path.join(applet_dir(root), "chat-u1.ini"), "messages", "[]")
    assert json.loads(raw)[0]["content"] == text


def test_plain_errors_for_broken_files(tmp_path, capsys):
    from kdeaichat import import_chats
    bad = tmp_path / "conversations.json"
    bad.write_text('{"a": "unterminated')
    import_chats.COMMANDS["import_run"]({"path": str(bad), "directory": str(tmp_path / "applet-1")})
    err = out(capsys)["error"]
    assert err == "This file isn't a valid export (it is not complete JSON)."
    notzip = tmp_path / "b.zip"
    notzip.write_text("nope")
    backup.COMMANDS["backup_inspect"]({"path": str(notzip)})
    assert "zip" in out(capsys)["error"]


def test_import_chatgpt_with_odd_timestamp_and_no_id_is_kept(tmp_path, capsys, monkeypatch):
    from kdeaichat import import_chats
    root = switch_to_empty_store(monkeypatch, tmp_path)
    conv = {"title": "T", "create_time": "not-a-number", "current_node": "b", "mapping": {
        "a": {"parent": None, "message": {"author": {"role": "user"}, "content": {"content_type": "text", "parts": ["hi"]}}},
        "b": {"parent": "a", "message": {"author": {"role": "assistant"}, "content": {"content_type": "text", "parts": ["yo"]}}}}}
    f = tmp_path / "conversations.json"
    f.write_text(json.dumps([conv]))
    directory = applet_dir(root)
    import_chats.COMMANDS["import_run"]({"path": str(f), "directory": directory})
    assert out(capsys)["imported"] == 1
    import_chats.COMMANDS["import_run"]({"path": str(f), "directory": directory})
    assert out(capsys)["existing"] == 1
