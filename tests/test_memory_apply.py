"""memory_apply: Settings › Memory's draft saved in one command on OK/Apply (kdeaichat/memory_apply.py)."""
import json
import os
import sys
import tempfile
from unittest.mock import patch

import pytest

UI_DIR = os.path.join(os.path.dirname(os.path.dirname(__file__)), "org.kde.plasma.kdeaichat", "contents", "ui")
sys.path.insert(0, UI_DIR)

from kdeaichat import memory, memory_apply  # noqa: E402


@pytest.fixture
def data_home():
    with tempfile.TemporaryDirectory() as data, patch.dict(os.environ, {"XDG_DATA_HOME": data}):
        yield data


def run(capsys, module, command, payload=None):
    module.COMMANDS[command](payload or {})
    return json.loads(capsys.readouterr().out)


def seed(capsys, *texts):
    out = run(capsys, memory, "memory_add", {"items": [{"text": t, "scope": "all"} for t in texts]})
    return out["added"]


def test_deletes_updates_and_adds_in_one_go(data_home, capsys):
    a, b, c = seed(capsys, "A", "B", "C")
    out = run(capsys, memory_apply, "memory_apply", {
        "delete": [b],
        "update": [{"id": a, "text": "A2", "pinned": True}, {"id": c, "enabled": False}],
        "add": [{"text": "D", "scope": "all"}]})
    texts = [(m["text"], m["pinned"], m["enabled"]) for m in out["memories"]]
    assert texts == [("A2", True, True), ("C", False, False), ("D", False, True)]
    assert out["skipped"] == 0
    assert run(capsys, memory, "memory_list")["memories"] == out["memories"]


def test_keeps_what_the_widget_added_meanwhile_and_skips_stale_edits(data_home, capsys):
    a, b = seed(capsys, "A", "B")
    run(capsys, memory, "memory_delete", {"ids": [b]})  # deleted elsewhere while the page was open
    seed(capsys, "Remembered from a chat")
    out = run(capsys, memory_apply, "memory_apply", {"update": [{"id": b, "text": "B2"}, {"id": a, "text": "A"}],
                                                     "add": [{"text": "A", "scope": "all"}]})
    assert [m["text"] for m in out["memories"]] == ["A", "Remembered from a chat"]
    assert out["skipped"] == 2  # the edit of the gone memory and the copy of A


def test_an_edit_that_would_copy_another_memory_is_skipped(data_home, capsys):
    a, b = seed(capsys, "A", "B")
    out = run(capsys, memory_apply, "memory_apply", {"update": [{"id": b, "text": "a"}]})
    assert [m["text"] for m in out["memories"]] == ["A", "B"] and out["skipped"] == 1


def test_bad_input_changes_nothing(data_home, capsys):
    seed(capsys, "A")
    for payload in ({"delete": ["nope"]}, {"update": [{"id": "m-0000000000000000", "text": ""}]},
                    {"add": [{"text": "x", "scope": "galaxy"}]}, {"add": "x"}):
        with pytest.raises(ValueError):
            memory_apply.cmd_memory_apply(payload)
    assert [m["text"] for m in run(capsys, memory, "memory_list")["memories"]] == ["A"]


def test_nothing_to_do_writes_nothing(data_home, capsys):
    out = run(capsys, memory_apply, "memory_apply", {})
    assert out == {"memories": [], "skipped": 0}
    assert not os.path.exists(memory.memory_path())
