"""Agent tools for direct chats (kdeaichat/workspace_tools.py): everything stays inside the workspace folder,
changing files and running commands only when the widget says the user turned them on."""
import os
import sys
import time

import pytest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "org.kde.plasma.kdeaichat", "contents", "ui", "kdeaichat"))
import workspace_tools as wt  # noqa: E402


@pytest.fixture
def ws(tmp_path):
    root = tmp_path / "project"
    (root / "src").mkdir(parents=True)
    (root / "src" / "app.py").write_text("def hello():\n    return 'hi'\n")
    (root / "README.md").write_text("# Project\nhello world\n")
    (root / "node_modules").mkdir()
    (root / "node_modules" / "skip.js").write_text("hello")
    (tmp_path / "secret.txt").write_text("top secret")
    return root


def call(name, args, root, write=False, run=False):
    return wt.call(name, args, {"path": str(root), "write": write, "run": run})


def test_definitions_have_kinds_and_schemas():
    defs = {d["name"]: d for d in wt.definitions()}
    assert set(defs) == {"list_files", "read_file", "search_files", "write_file", "edit_file", "run_command"}
    assert {defs[n]["kind"] for n in ("list_files", "read_file", "search_files")} == {"read"}
    assert defs["write_file"]["kind"] == "write" and defs["run_command"]["kind"] == "run"
    assert all(d["inputSchema"]["type"] == "object" for d in defs.values())


def test_list_read_search(ws):
    out, err = call("list_files", {}, ws)
    assert not err and "src/" in out and "src/app.py" in out and "README.md" in out and "node_modules" not in out
    out, err = call("read_file", {"path": "src/app.py"}, ws)
    assert not err and out.startswith("def hello")
    out, err = call("read_file", {"path": "src/app.py", "start_line": 2, "max_lines": 1}, ws)
    assert out == "    return 'hi'"
    out, err = call("search_files", {"pattern": "hello"}, ws)
    assert not err and "README.md:2:" in out and "src/app.py:1:" in out and "skip.js" not in out
    out, err = call("search_files", {"pattern": "hello", "glob": "*.py"}, ws)
    assert "README" not in out
    out, err = call("search_files", {"pattern": "("}, ws)
    assert err and "regular expression" in out


@pytest.mark.skipif(not hasattr(os, "symlink") or os.name == "nt", reason="symlinks")
def test_search_does_not_follow_links_out_of_the_workspace(ws):
    os.symlink(ws.parent / "secret.txt", ws / "link.txt")
    os.symlink(ws / "README.md", ws / "inside.md")
    out, err = call("search_files", {"pattern": "secret|world"}, ws)
    assert not err and "top secret" not in out and "link.txt" not in out
    assert "inside.md:2:" in out  # a link that stays inside is still searched


@pytest.mark.parametrize("path", ["../secret.txt", "/etc/passwd", "src/../../secret.txt"])
def test_paths_outside_the_workspace_are_refused(ws, path):
    for name, args in (("read_file", {"path": path}), ("list_files", {"path": path}),
                       ("write_file", {"path": path, "content": "x"})):
        out, err = call(name, args, ws, write=True)
        assert err and "outside the workspace" in out, (name, out)
    assert (ws.parent / "secret.txt").read_text() == "top secret"


def test_symbolic_links_out_of_the_workspace_are_refused(ws):
    os.symlink(ws.parent / "secret.txt", ws / "link.txt")
    os.symlink(ws.parent, ws / "up")
    out, err = call("read_file", {"path": "link.txt"}, ws)
    assert err and "outside" in out
    out, err = call("write_file", {"path": "up/new.txt", "content": "x"}, ws, write=True)
    assert err and not (ws.parent / "new.txt").exists()


def test_writing_needs_the_switch(ws):
    out, err = call("write_file", {"path": "new.txt", "content": "x"}, ws)
    assert err and "turned off" in out and not (ws / "new.txt").exists()
    out, err = call("edit_file", {"path": "README.md", "old_text": "hello", "new_text": "bye"}, ws)
    assert err and "turned off" in out


def test_write_and_edit(ws):
    out, err = call("write_file", {"path": "docs/new.md", "content": "one\ntwo two\n"}, ws, write=True)
    assert not err and "Created" in out and (ws / "docs" / "new.md").read_text() == "one\ntwo two\n"
    out, err = call("edit_file", {"path": "docs/new.md", "old_text": "two", "new_text": "2"}, ws, write=True)
    assert err and "2 times" in out
    out, err = call("edit_file", {"path": "docs/new.md", "old_text": "one", "new_text": "1"}, ws, write=True)
    assert not err and (ws / "docs" / "new.md").read_text() == "1\ntwo two\n"
    out, err = call("write_file", {"path": "docs/new.md", "content": "z"}, ws, write=True)
    assert "Replaced" in out
    assert not [n for n in os.listdir(ws / "docs") if n.startswith(".kdeaichat-")]


def test_run_needs_the_switch_and_runs_in_the_folder(ws):
    out, err = call("run_command", {"command": "pwd"}, ws, write=True)
    assert err and "turned off" in out
    out, err = call("run_command", {"command": "pwd; echo oops >&2; exit 3"}, ws, run=True)
    assert not err and str(ws) in out and "[stderr]" in out and "[exit code 3]" in out


def test_a_command_that_runs_too_long_is_stopped_with_its_children(ws, tmp_path):
    marker = tmp_path / "late"
    start = time.time()
    out, err = call("run_command", {"command": f"(sleep 3; touch {marker}) & sleep 30", "timeout_seconds": 1}, ws, run=True)
    assert "stopped after 1 seconds" in out and time.time() - start < 10
    time.sleep(3.5)
    assert not marker.exists()


def test_no_or_missing_workspace(tmp_path):
    out, err = wt.call("list_files", {}, {"path": ""})
    assert err and "no workspace" in out
    out, err = wt.call("list_files", {}, {"path": str(tmp_path / "gone")})
    assert err and "doesn't exist" in out
    out, err = wt.call("nope", {}, {"path": str(tmp_path)})
    assert err and "Unknown tool" in out


def test_output_is_capped(ws):
    out, err = call("run_command", {"command": "head -c 100000 /dev/zero | tr '\\0' a"}, ws, run=True)
    assert len(out) < wt.MAX_RUN_OUTPUT + 200 and "characters left out" in out


def test_a_search_pattern_that_never_ends_is_stopped(ws, monkeypatch):
    monkeypatch.setattr(wt, "SEARCH_TIMEOUT", 2)
    (ws / "evil.txt").write_text("a" * 60 + "!\n")
    started = time.time()
    out, err = call("search_files", {"pattern": "(a+)+$"}, ws)
    assert err and "stopped" in out and time.time() - started < 10
    # the bridge goes on: a normal search still works
    out, err = call("search_files", {"pattern": "hello"}, ws)
    assert not err and "README.md:2: hello world" in out


def test_search_only_reads_the_start_of_a_very_long_line(ws):
    (ws / "long.txt").write_text("x" * (wt.MAX_SEARCH_LINE + 50) + "needle\n")
    out, err = call("search_files", {"pattern": "needle"}, ws)
    assert not err and out == "No matches."


def test_a_bad_pattern_is_reported(ws):
    out, err = call("search_files", {"pattern": "("}, ws)
    assert err and "valid regular expression" in out


def test_a_command_with_endless_output_is_capped_in_memory_and_time(ws):
    started = time.time()
    out, err = call("run_command", {"command": "head -c 300000000 /dev/zero | tr '\\0' a; echo done >&2", "timeout_seconds": 60}, ws, run=True)
    assert not err and "characters left out" in out and len(out) < wt.MAX_RUN_OUTPUT + 400
    assert "[exit code 0]" in out and out.count("left out") == 1 and time.time() - started < 50
