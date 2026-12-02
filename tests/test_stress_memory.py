"""Stress: Settings -> Memory helper commands (memory_add/update/delete/list) with odd payloads. Temp data folder."""
import json
import os
import sys

import pytest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(__file__)), "org.kde.plasma.kdeaichat", "contents", "ui"))

from kdeaichat import memory  # noqa: E402

C = memory.COMMANDS


@pytest.fixture(autouse=True)
def _home(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path / "data"))


def run(name, payload, capsys):
    """(result, error) where error is the exception class if the command raised."""
    try:
        C[name](payload)
    except Exception as e:  # noqa: BLE001
        capsys.readouterr()
        return None, e
    return json.loads(capsys.readouterr().out), None


def add(capsys, **item):
    result, err = run("memory_add", {"items": [item]}, capsys)
    assert err is None, err
    return result


@pytest.mark.parametrize("payload", [{}, {"items": None}, {"items": 5}, {"items": "x"}, {"items": {}}, {"items": [None]}, {"items": [5]}, {"items": ["x"]}, {"items": [[]]}, {"items": [{}]},
                                     {"items": [{"text": None}]}, {"items": [{"text": 5}]}, {"items": [{"text": ["a"]}]}, {"items": [{"text": ""}]}, {"items": [{"text": " \n\t "}]},
                                     {"items": [{"text": "a\u0000b"}]}, {"items": [{"text": "x" * 100000}]}, {"items": [{"text": "t", "scope": "nope"}]}, {"items": [{"text": "t", "scope": ["all"]}]},
                                     {"items": [{"text": "t", "scope": "project"}]}, {"items": [{"text": "t", "scope": "project", "projectId": "../x"}]},
                                     {"items": [{"text": "t", "scope": "chat", "chatId": "a/b"}]}, {"items": [{"text": "t", "scope": "chat", "chatId": "x" * 500}]},
                                     {"items": [{"text": "t", "sourceChatId": "$(x)"}]}, {"items": [{"text": "t", "created": float("nan")}]},
                                     {"items": [{"text": "t", "created": -5}]}, {"items": [{"text": "t", "created": 10 ** 30}]}, {"items": [{"text": "t", "created": "x"}]},
                                     {"items": [{"text": "t", "pinned": "maybe", "enabled": []}]}, {"items": [{"text": "t", "id": {"a": 1}}]}, {"items": [{"text": "t", "id": "m-../../x"}]}])
def test_memory_add_odd_payloads_only_raise_value_errors(payload, capsys):
    result, err = run("memory_add", payload, capsys)
    assert err is None or isinstance(err, ValueError), "%r raised %r" % (payload, err)
    if result:
        for m in result["memories"]:
            assert memory.normalize(m) == m


def test_add_skip_invalid_counts_them(capsys):
    items = [{"text": "ok one"}, None, {"text": ""}, {"text": "ok two"}, 5]
    result, err = run("memory_add", {"items": items, "skipInvalid": True}, capsys)
    assert err is None and len(result["added"]) == 2 and result["skipped"] == 3


def test_add_all_or_nothing_when_one_is_invalid(capsys):
    run("memory_add", {"items": [{"text": "good"}, {"text": ""}]}, capsys)
    result, _ = run("memory_list", {}, capsys)
    assert result["memories"] == [], "nothing saved when the batch had an invalid item"


def test_hostile_text_round_trips_exactly(capsys):
    text = "line1\nline2 \"q\" \\ $(x) `y`; rm -rf ~ 😀 עברית ‮ <b>&amp;</b> {{x}} %s"
    mem = add(capsys, text=text)["memories"][0]
    listed, _ = run("memory_list", {}, capsys)
    assert listed["memories"][0]["text"] == text
    assert mem["id"].startswith("m-")


def test_crlf_normalised_and_duplicates_merged_ignoring_case_and_spaces(capsys):
    add(capsys, text="Hello   World")
    result = add(capsys, text="hello world\r\n")
    assert len(result["memories"]) == 1 and len(result["existing"]) == 1
    result = add(capsys, text="hello world", scope="chat", chatId="c1")
    assert len(result["memories"]) == 2, "another scope is another memory"


def test_add_1000_then_the_1001st_is_refused(capsys):
    for start in range(0, memory.MAX_MEMORIES, memory.MAX_ITEMS_PER_CALL):
        result, err = run("memory_add", {"items": [{"text": "memory %d" % i} for i in range(start, start + memory.MAX_ITEMS_PER_CALL)]}, capsys)
        assert err is None, err
    assert len(result["memories"]) == 1000
    r2, err = run("memory_add", {"items": [{"text": "one too many"}]}, capsys)
    assert isinstance(err, ValueError)
    # an exact duplicate of an existing one is still fine when full
    r3, err = run("memory_add", {"items": [{"text": "memory 5"}]}, capsys)
    assert err is None and len(r3["existing"]) == 1


def test_add_items_per_call_limit(capsys):
    result, err = run("memory_add", {"items": [{"text": "m%d" % i} for i in range(memory.MAX_ITEMS_PER_CALL + 1)]}, capsys)
    assert isinstance(err, ValueError)


def test_update_odd_payloads(capsys):
    mid = add(capsys, text="orig")["added"][0]
    for payload in [{}, {"id": None}, {"id": "m-zzzz"}, {"id": mid, "text": ""}, {"id": mid, "text": None}, {"id": mid, "text": "x" * 100000},
                    {"id": mid, "scope": "project"}, {"id": mid, "scope": "chat", "chatId": "../"}, {"id": mid, "pinned": []}, {"id": mid, "enabled": {"a": 1}}, {"id": [mid]}, {"id": "m-" + "0" * 16}]:
        result, err = run("memory_update", payload, capsys)
        assert err is None or isinstance(err, ValueError), "%r raised %r" % (payload, err)
    listed, _ = run("memory_list", {}, capsys)
    assert listed["memories"][0]["text"] == "orig"


def test_update_into_a_duplicate_is_refused(capsys):
    a = add(capsys, text="aaa")["added"][0]
    add(capsys, text="bbb")
    result, err = run("memory_update", {"id": a, "text": "BBB"}, capsys)
    assert isinstance(err, ValueError)


def test_update_changes_scope_and_clears_stale_ids(capsys):
    mid = add(capsys, text="x", scope="chat", chatId="c1")["added"][0]
    result, err = run("memory_update", {"id": mid, "scope": "all"}, capsys)
    assert err is None
    assert result["memory"]["chatId"] == "" and result["memory"]["scope"] == "all"


def test_delete_odd_payloads(capsys):
    add(capsys, text="keep")
    for payload in [{}, {"ids": None}, {"ids": "x"}, {"ids": [None]}, {"ids": ["m-1"]}, {"ids": [5]}, {"chatIds": ["../"]}, {"projectIds": [[]]}, {"ids": [[]]},
                    {"ids": ["m-" + "0" * 16] * 5000}, {"ids": {"a": 1}}]:
        result, err = run("memory_delete", payload, capsys)
        assert err is None or isinstance(err, ValueError), "%r raised %r" % (payload, err)
    listed, _ = run("memory_list", {}, capsys)
    assert len(listed["memories"]) == 1


def test_delete_by_chat_and_project_scopes(capsys):
    add(capsys, text="a", scope="chat", chatId="c1")
    add(capsys, text="b", scope="chat", chatId="c2")
    add(capsys, text="c", scope="project", projectId="p-1")
    add(capsys, text="d")
    result, err = run("memory_delete", {"chatIds": ["c1"], "projectIds": ["p-1"]}, capsys)
    assert [m["text"] for m in result["memories"]] == ["b", "d"]


def test_corrupt_store_is_not_overwritten(capsys):
    memory._private_folder()
    for body in ("{bad", "[]", "{\"memories\": 5}", "\u0000\u0000", ""):
        with open(memory.memory_path(), "w") as f:
            f.write(body)
        result, err = run("memory_add", {"items": [{"text": "new"}]}, capsys)
        assert err is not None, "adding to a corrupt store (%r) must fail rather than overwrite it" % body
        with open(memory.memory_path()) as f:
            assert f.read() == body, "the unreadable store was overwritten"


def test_store_with_junk_entries_is_cleaned_not_fatal(capsys):
    memory._private_folder()
    with open(memory.memory_path(), "w") as f:
        json.dump({"memories": [5, None, {"text": "x"}, {"id": "m-" + "a" * 16, "text": "ok"}, {"id": "m-" + "a" * 16, "text": "dup id"}]}, f)
    result, err = run("memory_list", {}, capsys)
    assert err is None and [m["text"] for m in result["memories"]] == ["ok"]


def test_store_over_16mb_is_refused_not_loaded(capsys):
    memory._private_folder()
    with open(memory.memory_path(), "w") as f:
        f.write("x" * (memory.MAX_STORE_BYTES + 1))
    result, err = run("memory_list", {}, capsys)
    assert isinstance(err, ValueError)


def test_files_are_private(capsys):
    add(capsys, text="secret-ish")
    assert oct(os.stat(memory.memory_path()).st_mode & 0o777) == "0o600"
    assert oct(os.stat(os.path.dirname(memory.memory_path())).st_mode & 0o777) == "0o700"


def test_symlinked_store_is_not_followed(capsys, tmp_path):
    memory._private_folder()
    victim = tmp_path / "victim.json"
    victim.write_text("precious")
    os.symlink(str(victim), memory.memory_path())
    run("memory_add", {"items": [{"text": "x"}]}, capsys)
    assert victim.read_text() == "precious"


@pytest.mark.xfail(reason="BUG: memory_add with created=1e999 (JSON infinity) raises OverflowError instead of ValueError/ignoring it; _created() only catches TypeError/ValueError", strict=True)
def test_created_infinity_is_ignored(capsys):
    result, err = run("memory_add", {"items": [{"text": "t", "created": float("inf")}]}, capsys)
    assert err is None
