"""Background tasks: the store, notes, limits, the approval files and the commands (task_store.py, task_approval.py)."""
import json
import os

import pytest

from kdeaichat import task_approval, task_store


@pytest.fixture
def on(sched_env):
    task_store.write_config(True)
    return sched_env


def make(**over):
    raw = {"request": "Research the best terminal font and summarise", "chatId": "s-1", "mode": "direct",
           "provider": "p", "model": "m"}
    raw.update(over)
    return task_store.create(raw)


def test_off_by_default_and_refuses(sched_env):
    assert task_store.read_config()["enabled"] is False
    with pytest.raises(ValueError, match="turned off"):
        make()


def test_create_and_list(on):
    task = make()
    assert task["id"].startswith("t-") and task["state"] == "queued" and task["title"].startswith("Research")
    assert task_store.get(task["id"])["request"].startswith("Research")
    assert [t["id"] for t in task_store.list_tasks()] == [task["id"]]
    mode = os.stat(task_store.task_dir(task["id"])).st_mode & 0o777
    assert mode == 0o700


@pytest.mark.parametrize("over,words", [({"chatId": "s-incognito-abc"}, "Incognito"), ({"incognito": True}, "Incognito"),
                                        ({"request": "  "}, "Write what"), ({"mode": "x"}, "Choose a mode"),
                                        ({"projectDir": "relative/dir"}, "project folder")])
def test_bad_tasks_are_refused(on, over, words):
    with pytest.raises(ValueError, match=words):
        make(**over)
    assert task_store.list_tasks() == []


def test_bad_ids_never_touch_the_disk(on):
    for bad in ("../x", "t-", "", "t-AB", "t-abcdef/../.."):
        with pytest.raises(ValueError):
            task_store.task_dir(bad)


def test_update_only_settable_fields(on):
    task = make()
    task_store.update(task["id"], {"state": "running", "request": "hacked", "id": "t-other0000"})
    now = task_store.get(task["id"])
    assert now["state"] == "running" and now["request"].startswith("Research") and now["id"] == task["id"]
    assert task_store.update("t-nothere01", {"state": "done"}) is None


def test_claim_respects_the_parallel_limit(on):
    ids = [make(request="job %d" % i)["id"] for i in range(3)]
    assert task_store.claim(ids[0]) and task_store.claim(ids[1])
    assert task_store.claim(ids[2]) is None          # 2 at once
    task_store.update(ids[0], {"state": "done"})
    assert task_store.claim(ids[2])["state"] == "running"
    assert task_store.claim(ids[2]) is None            # not queued any more


def test_limits_are_clamped(on):
    cfg = task_store.write_config(True, {"maxParallel": 99, "maxMinutes": 10, "maxCalls": "x"})
    assert cfg["limits"]["maxParallel"] == 2 and cfg["limits"]["maxMinutes"] == 10 and cfg["limits"]["maxCalls"] == 40


def test_remove_needs_a_stopped_task(on):
    task = make()
    with pytest.raises(ValueError, match="Stop"):
        task_store.remove(task["id"])
    task_store.update(task["id"], {"state": "stopped"})
    assert task_store.remove(task["id"]) is True and task_store.get(task["id"]) is None
    assert task_store.remove(task["id"]) is False


def test_notes_append_cap_and_context(on):
    tid = make()["id"]
    task_store.append_note(tid, "first")
    task_store.append_note(tid, "second")
    assert task_store.read_notes(tid) == "first\n\nsecond\n"
    task_store.write_notes(tid, "x" * 9000 + "END")
    ctx = task_store.notes_for_context(tid)
    assert ctx["cut"] is True and len(ctx["text"]) == 8000 and ctx["text"].endswith("END")
    with pytest.raises(ValueError, match="too long"):
        task_store.write_notes(tid, "y" * (64 * 1024 + 1))
    task_store.write_notes(tid, "y" * (64 * 1024 - 100))
    with pytest.raises(ValueError, match="too long"):
        task_store.append_note(tid, "z" * 2000)
    assert oct(os.stat(os.path.join(task_store.task_dir(tid), "notes.md")).st_mode & 0o777) == "0o600"


def test_log_is_capped(on):
    tid = make()["id"]
    for i in range(3000):
        task_store.log(tid, "step", n=i, pad="p" * 100)
    rows = task_store.read_log(tid, 5000)
    assert rows[-1]["n"] == 2999 and len(rows) < 3000
    assert os.path.getsize(os.path.join(task_store.task_dir(tid), "log.jsonl")) <= 200 * 1024 + 300


def test_approval_round_trip(on):
    tid = make()["id"]
    rid = task_approval.request(tid, "fetch_url", "https://example.com")
    assert task_approval.read_pending(tid)["id"] == rid
    assert task_approval.answer(tid, "r-wrong", True) is False      # a stale card
    assert task_approval.answer(tid, rid, True) is True
    assert task_approval.wait(tid, rid, 5, sleep=lambda s: None) == "allow"
    assert task_approval.read_pending(tid) is None                  # cleared


def test_approval_timeout_stop_and_deny(on):
    tid = make()["id"]
    clock = iter(range(0, 10000, 100))
    rid = task_approval.request(tid, "t", "s")
    assert task_approval.wait(tid, rid, 250, sleep=lambda s: None, clock=lambda: next(clock)) == "timeout"
    rid = task_approval.request(tid, "t", "s")
    assert task_approval.wait(tid, rid, 99, stopped=lambda: True, sleep=lambda s: None) == "stopped"
    rid = task_approval.request(tid, "t", "s")
    task_approval.answer(tid, rid, False)
    assert task_approval.wait(tid, rid, 99, sleep=lambda s: None) == "deny"


def test_commands_print_json(on, capsys):
    task_store.cmd_task_add({"request": "do it", "chatId": "s-1", "mode": "pi"})
    out = json.loads(capsys.readouterr().out)
    assert out["ok"] and out["task"]["mode"] == "pi"
    task_store.cmd_task_get({"id": out["task"]["id"]})
    got = json.loads(capsys.readouterr().out)
    assert got["ok"] and got["pending"] is None and got["notes"] == ""
    task_store.cmd_task_list({})
    assert json.loads(capsys.readouterr().out)["enabled"] is True
    task_store.cmd_task_add({"request": "x", "chatId": "s-incognito-1", "mode": "pi"})
    assert json.loads(capsys.readouterr().out)["ok"] is False


def test_update_can_be_limited_to_a_state_so_a_stop_is_never_undone(on):
    task = make()
    task_store.claim(task["id"])
    task_store.update(task["id"], {"state": "stopped", "statusText": "Stopped by you."})
    # a runner that did not see the stop yet tries to say it is running / waiting again
    assert task_store.update(task["id"], {"state": "needs_you"}, only_if_state=("running",)) is None
    assert task_store.update(task["id"], {"state": "running", "statusText": ""}, only_if_state=("needs_you",)) is None
    assert task_store.get(task["id"])["state"] == "stopped"
    assert task_store.get(task["id"])["statusText"] == "Stopped by you."
    running = make(request="Another request to run")
    task_store.claim(running["id"])
    assert task_store.update(running["id"], {"state": "needs_you"}, only_if_state=("running",))["state"] == "needs_you"
