"""Background tasks: starting, stopping, the queue, retry and the switch (task_control.py), with a fake systemd-run."""
import json
import os

import pytest

from kdeaichat import task_control, task_store

FAKE_RUN = """#!/usr/bin/env python3
import os, sys
with open(os.environ["FAKE_RUN_LOG"], "a") as f:
    f.write(" ".join(sys.argv[1:]) + "\\n")
sys.exit(int(os.environ.get("FAKE_RUN_EXIT", "0")))
"""


@pytest.fixture
def env(sched_env, tmp_path, monkeypatch):
    fake = tmp_path / "fake-systemd-run"
    fake.write_text(FAKE_RUN)
    fake.chmod(0o755)
    monkeypatch.setenv("KDEAICHAT_SYSTEMD_RUN", str(fake))
    monkeypatch.setenv("FAKE_RUN_LOG", str(tmp_path / "run.log"))
    task_store.write_config(True)
    sched_env.run_log = str(tmp_path / "run.log")
    return sched_env


def runs(env):
    try:
        with open(env.run_log) as f:
            return [line.strip() for line in f]
    except FileNotFoundError:
        return []


def make(request="job"):
    return task_store.create({"request": request, "chatId": "s-1", "mode": "direct", "provider": "p", "model": "m"})["id"]


def test_start_runs_the_helper_in_a_transient_unit(env):
    tid = make()
    assert task_control.start(tid) == {"state": "running"}
    line = runs(env)[0]
    assert "--user" in line and "--unit=kdeaichat-task-" + tid in line and "task_run " + tid in line
    assert "RuntimeMaxSec=" in line
    task = task_store.get(tid)
    assert task["state"] == "running" and task["unit"] == "kdeaichat-task-" + tid
    assert env.calls() == []


def test_start_refused_while_off(env):
    tid = make()
    task_store.write_config(False)
    with pytest.raises(ValueError, match="turned off"):
        task_control.start(tid)
    assert runs(env) == []


def test_third_task_waits_and_starts_when_one_ends(env):
    ids = [make("job %d" % i) for i in range(3)]
    assert [task_control.start(i)["state"] for i in ids] == ["running", "running", "queued"]
    assert len(runs(env)) == 2
    assert task_control.stop(ids[0]) is True
    assert task_control.start_next() == [ids[2]]
    assert len(runs(env)) == 3


def test_stop_marks_state_first_and_stops_the_unit(env):
    tid = make()
    task_control.start(tid)
    assert task_control.stop(tid) is True
    assert task_store.get(tid)["state"] == "stopped"
    assert any(c == "stop kdeaichat-task-" + tid for c in env.calls()) or any("kdeaichat-task-" + tid in c and c.startswith("--user stop") for c in env.calls())
    assert task_control.stop(tid) is False                      # no longer active


def test_stop_queued_task_has_no_unit_to_stop(env):
    ids = [make() for _ in range(3)]
    for i in ids:
        task_control.start(i)
    assert task_control.stop(ids[2]) is True
    assert task_store.get(ids[2])["state"] == "stopped"


def test_retry_keeps_the_session_unless_fresh(env):
    tid = make()
    task_control.start(tid)
    task_store.update(tid, {"state": "failed", "sessionId": "ses_1", "calls": 7, "error": "x"})
    assert task_control.retry(tid)["state"] == "running"
    task = task_store.get(tid)
    assert task["sessionId"] == "ses_1" and task["calls"] == 0 and task["error"] == ""
    task_store.update(tid, {"state": "stopped"})
    task_control.retry(tid, fresh=True)
    assert task_store.get(tid)["sessionId"] == ""
    with pytest.raises(ValueError, match="still running"):
        task_control.retry(tid)


def test_falls_back_to_a_detached_process_without_systemd_run(env, monkeypatch):
    monkeypatch.setenv("KDEAICHAT_SYSTEMD_RUN", "none")
    launched = []

    class FakeProc:
        pid = 4242

    monkeypatch.setattr(task_control.subprocess, "Popen", lambda argv, **kw: launched.append((argv, kw)) or FakeProc())
    tid = make()
    assert task_control.start(tid)["state"] == "running"
    argv, kw = launched[0]
    assert argv[-2:] == ["task_run", tid] and kw["start_new_session"] is True
    assert task_store.get(tid)["unit"] == "pid:4242"
    killed = []
    monkeypatch.setattr(task_control.procs, "is_ours", lambda how: how.get("pid") == 4242)
    monkeypatch.setattr(task_control.os, "killpg", lambda pid, sig: killed.append(pid))
    task_control.stop(tid)
    assert killed == [4242]


def test_a_start_that_cannot_launch_fails_the_task(env, monkeypatch):
    monkeypatch.setenv("KDEAICHAT_SYSTEMD_RUN", "none")

    def boom(*a, **k):
        raise OSError("no python")

    monkeypatch.setattr(task_control.subprocess, "Popen", boom)
    tid = make()
    assert task_control.start(tid)["state"] == "failed"
    assert "could not be started" in task_store.get(tid)["error"]


def test_reconcile_marks_vanished_tasks_failed(env, monkeypatch):
    tid = make()
    task_control.start(tid)
    monkeypatch.setattr(task_control, "is_alive", lambda t: False)
    assert task_control.reconcile(now=task_store.get(tid)["startedAt"] + 5) == []     # still in its grace time
    assert task_control.reconcile(now=task_store.get(tid)["startedAt"] + 60) == [tid]
    assert task_store.get(tid)["state"] == "failed" and "interrupted" in task_store.get(tid)["error"]


def test_switching_off_stops_everything_and_keeps_notes(env):
    a, b = make(), make()
    task_control.start(a)
    task_control.start(b)
    task_store.append_note(a, "keep me")
    result = task_control.sync(False)
    assert sorted(result["stopped"]) == sorted([a, b])
    assert {task_store.get(i)["state"] for i in (a, b)} == {"stopped"}
    assert task_store.read_notes(a) == "keep me\n"
    assert task_store.read_config()["enabled"] is False
    assert task_control.sync(True)["started"] == []             # stopped tasks do not come back by themselves


def test_switching_on_starts_waiting_tasks(env):
    tid = make()
    task_store.write_config(False)
    assert task_control.sync(True)["started"] == [tid]


def test_commands(env, capsys):
    tid = make()
    task_control.cmd_task_start({"id": tid})
    assert json.loads(capsys.readouterr().out) == {"ok": True, "state": "running"}
    task_control.cmd_task_stop({"id": tid})
    assert json.loads(capsys.readouterr().out)["stopped"] is True
    task_control.cmd_task_sync({"enabled": False})
    assert json.loads(capsys.readouterr().out)["enabled"] is False
    task_control.cmd_task_start({"id": tid})
    assert json.loads(capsys.readouterr().out)["ok"] is False
