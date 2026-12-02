"""Runs tests/js/side_chats.test.js (chat/SideChats.js: context cut, history, pruning) in node."""
import os
import subprocess


def test_side_chats():
    script = os.path.join(os.path.dirname(__file__), "js", "side_chats.test.js")
    result = subprocess.run(["node", script], capture_output=True, text=True, timeout=60)
    assert result.returncode == 0, result.stdout + result.stderr
