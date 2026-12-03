"""schedule_check and schedules_apply: Settings › Schedules' draft saved in one command on OK/Apply."""
import json
import os

from kdeaichat import schedule_apply, schedule_store

OWNER = {"name": "Latest news", "chatId": "chat-news", "message": "Fetch the news",
         "rules": [{"kind": "weekly", "days": [1], "times": ["16:00"]}]}


def call(module, cmd, payload, capsys):
    getattr(module, "cmd_" + cmd)(payload)
    return json.loads(capsys.readouterr().out)


def listed(capsys):
    return [s["id"] for s in call(schedule_store, "schedules_list", {}, capsys)["schedules"]]


def test_check_saves_nothing_and_gives_an_id(sched_env, capsys):
    out = call(schedule_apply, "schedule_check", {"schedule": OWNER}, capsys)
    assert out["ok"] and out["schedule"]["id"] and out["nextRuns"] and out["summary"]
    assert listed(capsys) == []
    assert not os.path.exists(sched_env.units)
    bad = call(schedule_apply, "schedule_check", {"schedule": dict(OWNER, rules=[{"kind": "once", "at": "2020-01-01T10:00"}])}, capsys)
    assert bad["ok"] is False and "never" in bad["error"]


def test_apply_saves_and_deletes_with_one_sync(sched_env, capsys):
    call(schedule_store, "schedule_save", {"schedule": dict(OWNER, id="old-1")}, capsys)
    calls_before = len(sched_env.calls())
    checked = call(schedule_apply, "schedule_check", {"schedule": dict(OWNER, name="New")}, capsys)["schedule"]
    out = call(schedule_apply, "schedules_apply", {"save": [checked], "delete": ["old-1"]}, capsys)
    assert out["ok"] and out["saved"] == [checked["id"]] and out["removed"] == ["old-1"]
    assert listed(capsys) == [checked["id"]]
    assert os.path.exists(os.path.join(sched_env.units, "kdeaichat-sched-%s.timer" % checked["id"]))
    assert not os.path.exists(os.path.join(sched_env.units, "kdeaichat-sched-old-1.timer"))
    assert sched_env.calls()[calls_before:].count("--user daemon-reload") == 1


def test_a_bad_schedule_is_skipped_and_named(sched_env, capsys):
    good = dict(OWNER, id="good-1")
    bad = dict(OWNER, id="bad-1", name="Broken", rules=[{"kind": "once", "at": "2020-01-01T10:00"}])
    out = call(schedule_apply, "schedules_apply", {"save": [bad, good]}, capsys)
    assert out["ok"] is False and out["saved"] == ["good-1"]
    assert out["errors"][0]["id"] == "bad-1" and out["errors"][0]["name"] == "Broken"
    assert listed(capsys) == ["good-1"]


def test_bad_input_changes_nothing(sched_env, capsys):
    out = call(schedule_apply, "schedules_apply", {"delete": ["../x"]}, capsys)
    assert out["ok"] is False
    out = call(schedule_apply, "schedules_apply", {"save": "nope"}, capsys)
    assert out["ok"] is False
    assert listed(capsys) == []
