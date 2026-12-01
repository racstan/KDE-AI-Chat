"""Runs tests/js/shortcut_list.test.js (chat/ShortcutList.js: overrides, key matching, clashes) in node."""
import os
import subprocess


def test_shortcut_list():
    script = os.path.join(os.path.dirname(__file__), "js", "shortcut_list.test.js")
    result = subprocess.run(["node", script], capture_output=True, text=True, timeout=60)
    assert result.returncode == 0, result.stdout + result.stderr
