"""Runs tests/js/opencode_v2.test.js (OpenCode 2.x support in backends/) in node."""
import os
import subprocess


def test_opencode_v2_js():
    script = os.path.join(os.path.dirname(__file__), "js", "opencode_v2.test.js")
    result = subprocess.run(["node", script], capture_output=True, text=True, timeout=60)
    assert result.returncode == 0, result.stdout + result.stderr
