"""watch_validate and watches_apply: Settings' watch draft saved in one command on OK/Apply."""
import json

from kdeaichat import watch_apply, watch_store

PRICE = {"name": "Headphones", "url": "https://shop.example/p/1", "kind": "below", "anchor": "Price", "threshold": 80,
         "intervalMinutes": 60}


def call(cmd, payload, capsys):
    watch_apply.COMMANDS[cmd](payload)
    return json.loads(capsys.readouterr().out)


def test_validate_saves_nothing(sched_env, capsys):
    out = call("watch_validate", {"watch": PRICE}, capsys)
    assert out["ok"] and out["watch"]["name"] == "Headphones" and "id" not in out["watch"]
    assert watch_store.read()["watches"] == []
    bad = call("watch_validate", {"watch": dict(PRICE, url="file:///etc/passwd")}, capsys)
    assert bad["ok"] is False and "http and https" in bad["error"]
    gone = call("watch_validate", {"watch": PRICE, "id": "w-aaaaaaaaaa"}, capsys)
    assert gone["ok"] is False


def test_apply_adds_updates_and_removes_at_once(sched_env, capsys):
    a = watch_store.add(PRICE)
    b = watch_store.add(dict(PRICE, name="Other"))
    out = call("watches_apply", {"remove": [b["id"]], "update": [{"id": a["id"], "enabled": False}],
                                 "add": [dict(PRICE, name="New", kind="appears", needle="in stock")]}, capsys)
    assert out["ok"] and out["errors"] == []
    names = [(w["name"], w["enabled"]) for w in watch_store.read()["watches"]]
    assert names == [("Headphones", False), ("New", True)]


def test_a_bad_change_is_skipped_and_named(sched_env, capsys):
    a = watch_store.add(PRICE)
    out = call("watches_apply", {"update": [{"id": "w-bbbbbbbbbb", "name": "Gone"}, {"id": a["id"], "intervalMinutes": 5}],
                                 "add": [dict(PRICE, name="Fine")]}, capsys)
    assert [e["name"] for e in out["errors"]] == ["Gone", ""]
    assert [w["name"] for w in watch_store.read()["watches"]] == ["Headphones", "Fine"]
    assert watch_store.read()["watches"][0]["intervalMinutes"] == 60


def test_too_many_changes_are_refused(sched_env, capsys):
    out = call("watches_apply", {"remove": ["w-x"] * 500}, capsys)
    assert out["ok"] is False
