"""Automatic fallback model: tests/js/fallback.test.js in node."""
import os
import subprocess


def test_fallback_rules_in_node():
    script = os.path.join(os.path.dirname(__file__), "js", "fallback.test.js")
    result = subprocess.run(["node", script], capture_output=True, text=True, timeout=60)
    assert result.returncode == 0, result.stdout + result.stderr
