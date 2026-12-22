"""Stress: Settings -> Schedules helper commands (schedule_save / delete / preview / list / history) with hostile and odd
schedules. Temp data and unit folders, fake systemctl: no real timer is ever made."""
import json
import os
import re

import pytest

from kdeaichat import schedule_store

BASE = {"name": "Stress", "chatId": "chat-1", "message": "hello", "rules": [{"kind": "weekly", "days": [1], "times": ["09:00"]}]}


def call(cmd, payload, capsys):
    try:
        getattr(schedule_store, "cmd_" + cmd)(payload)
    except Exception as e:  # noqa: BLE001
        capsys.readouterr()
        return e
    return json.loads(capsys.readouterr().out)


def units(env):
    out = {}
    if os.path.isdir(env.units):
        for n in os.listdir(env.units):
            with open(os.path.join(env.units, n)) as f:
                out[n] = f.read()
    return out


@pytest.mark.parametrize("schedule", [
    None, 5, "x", [], {}, {"id": None}, {"name": ["x"]}, dict(BASE, rules=None), dict(BASE, rules="x"), dict(BASE, rules=[]), dict(BASE, rules=[None]), dict(BASE, rules=[5]),
    dict(BASE, rules=[{}]), dict(BASE, rules=[{"kind": None}]), dict(BASE, rules=[{"kind": ["weekly"]}]), dict(BASE, rules=[{"kind": "weekly", "days": "x", "times": "x"}]),
    dict(BASE, rules=[{"kind": "weekly", "days": [99], "times": ["09:00"]}]), dict(BASE, rules=[{"kind": "weekly", "days": [-1], "times": ["09:00"]}]),
    dict(BASE, rules=[{"kind": "weekly", "days": [1.5], "times": ["09:00"]}]), dict(BASE, rules=[{"kind": "weekly", "days": [True], "times": ["09:00"]}]),
    dict(BASE, rules=[{"kind": "weekly", "days": [1], "times": ["25:00"]}]), dict(BASE, rules=[{"kind": "weekly", "days": [1], "times": ["9:0"]}]),
    dict(BASE, rules=[{"kind": "weekly", "days": [1], "times": ["09:00\nExecStart=/bin/evil"]}]), dict(BASE, rules=[{"kind": "weekly", "days": [1], "times": [None, 5, []]}]),
    dict(BASE, rules=[{"kind": "weekly", "days": [1], "times": ["09:00"] * 500}]), dict(BASE, rules=[BASE["rules"][0]] * 200),
    dict(BASE, rules=[{"kind": "once", "at": "not a date"}]), dict(BASE, rules=[{"kind": "once", "at": 5}]), dict(BASE, rules=[{"kind": "once", "at": "9999-12-31T23:59"}]),
    dict(BASE, rules=[{"kind": "once", "at": "0001-01-01T00:00"}]), dict(BASE, rules=[{"kind": "minutes", "everyMinutes": 0}]), dict(BASE, rules=[{"kind": "minutes", "everyMinutes": -5}]),
    dict(BASE, rules=[{"kind": "minutes", "everyMinutes": 10 ** 12}]), dict(BASE, rules=[{"kind": "minutes", "everyMinutes": "x"}]), dict(BASE, rules=[{"kind": "daily", "times": ["09:00"], "everyDays": 0}]),
    dict(BASE, rules=[{"kind": "daily", "times": ["09:00"], "everyDays": 10 ** 9}]), dict(BASE, rules=[{"kind": "monthly", "dayOfMonth": 32, "times": ["09:00"]}]),
    dict(BASE, name="n\nExecStart=/bin/evil"), dict(BASE, name="x" * 100000), dict(BASE, name=""), dict(BASE, name="   "), dict(BASE, name="😀 ‮"),
    dict(BASE, chatId="../../x"), dict(BASE, chatId="a b"), dict(BASE, chatId="x" * 1000), dict(BASE, chatId=None), dict(BASE, chatId=5),
    dict(BASE, message=""), dict(BASE, message="x" * 1000000), dict(BASE, message=["x"]), dict(BASE, message="\u0000"), dict(BASE, message="{{last_run}}" * 1000),
    dict(BASE, id="../../etc/x"), dict(BASE, id="a b"), dict(BASE, id="x" * 500), dict(BASE, id=5), dict(BASE, id="a\nb"), dict(BASE, id="-rf"), dict(BASE, id="a%i"), dict(BASE, id="a@b"),
    dict(BASE, enabled="yes"), dict(BASE, enabled=None), dict(BASE, notify=5), dict(BASE, mode={"x": 1}), dict(BASE, limits="x"), dict(BASE, limits={"maxRuns": -1}),
])
def test_save_never_raises_and_never_writes_hostile_unit_text(sched_env, capsys, schedule):
    out = call("schedule_save", {"schedule": schedule}, capsys)
    assert isinstance(out, dict), "raised %r for %r" % (out, str(schedule)[:120])
    assert out["ok"] in (True, False)
    for name, text in units(sched_env).items():
        assert not re.search(r"^ExecStart=(?!.*run_schedule|.*kde_ai_helper)", text, re.M) or name.endswith("@.service"), name
        assert "/bin/evil" not in text, "an injected command reached %s" % name
        assert name.startswith("kdeaichat-") and "/" not in name and name.count("..") == 0


def test_hostile_ids_never_escape_the_unit_or_run_state_folders(sched_env, capsys, tmp_path):
    for sid in ["../../x", "../x", "a/b", "/abs", "..", ".", "a\x00b"]:
        out = call("schedule_save", {"schedule": dict(BASE, id=sid)}, capsys)
        assert isinstance(out, dict)
    for root, dirs, files in os.walk(str(tmp_path)):
        for f in files:
            full = os.path.join(root, f)
            assert full.startswith(str(tmp_path)), full
    assert not os.path.exists(os.path.join(os.path.dirname(sched_env.units), "x"))
    assert not [n for n in os.listdir(str(tmp_path)) if n == "x"]


def test_save_many_schedules_then_delete_all(sched_env, capsys):
    ids = []
    for i in range(30):
        out = call("schedule_save", {"schedule": dict(BASE, id="s-%d" % i, name="S%d" % i)}, capsys)
        if not out["ok"]:
            break
        ids.append(out["schedule"]["id"])
    assert len(ids) > 10
    listing = call("schedules_list", {}, capsys)
    assert len(listing["schedules"]) == len(ids)
    for sid in ids:
        out = call("schedule_delete", {"id": sid}, capsys)
        assert out["ok"], out
    assert call("schedules_list", {}, capsys)["schedules"] == []
    left = [n for n in units(sched_env) if n.endswith(".timer")]
    assert left == [], "timers left after deleting every schedule: %s" % left


def test_save_beyond_the_maximum_is_refused_cleanly(sched_env, capsys, monkeypatch):
    cap = 12   # filling the real 500 took a minute
    monkeypatch.setattr(schedule_store, "MAX_SCHEDULES", cap)
    out = None
    for i in range(cap + 3):
        out = call("schedule_save", {"schedule": dict(BASE, id="s-%d" % i)}, capsys)
        assert isinstance(out, dict)
    assert out["ok"] is False
    assert len(call("schedules_list", {}, capsys)["schedules"]) == cap


@pytest.mark.parametrize("payload", [{}, {"id": None}, {"id": 5}, {"id": ["a"]}, {"id": "../x"}, {"id": "nope"}, {"id": ""}, {"id": "a" * 10000}, {"id": "a\x00"}])
def test_delete_and_history_odd_ids(sched_env, capsys, payload):
    for cmd in ("schedule_delete", "schedule_history"):
        out = call(cmd, payload, capsys)
        assert isinstance(out, dict), "%s raised %r for %r" % (cmd, out, payload)


@pytest.mark.parametrize("payload", [{}, {"rules": None}, {"rules": "x"}, {"rules": [None]}, {"rules": [{"kind": "weekly"}]}, {"rules": [{"kind": "weekly", "days": [1], "times": ["09:00"]}], "count": 10 ** 9},
                                     {"rules": [{"kind": "once", "at": "2999-01-01T00:00"}], "count": -1}, {"schedule": BASE}, {"schedule": None}])
def test_preview_odd_payloads(sched_env, capsys, payload):
    out = call("schedule_preview", payload, capsys)
    assert isinstance(out, dict), "preview raised %r for %r" % (out, payload)


def test_corrupt_store_is_reported_and_not_overwritten(sched_env, capsys):
    os.makedirs(sched_env.data, exist_ok=True)
    path = os.path.join(sched_env.data, "schedules.v2.json")
    for body in ("{bad", "[]", "null", "{\"schedules\": 5}", "\u0000", ""):
        with open(path, "w") as f:
            f.write(body)
        out = call("schedule_save", {"schedule": dict(BASE, id="new-1")}, capsys)
        with open(path) as f:
            after = f.read()
        assert after == body or body == "", "an unreadable schedule store (%r) was overwritten" % body
