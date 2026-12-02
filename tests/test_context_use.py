"""The context use circle's numbers: tests/js/context_use.test.js in node."""
import os
import subprocess


def test_context_use_in_node():
    script = os.path.join(os.path.dirname(__file__), "js", "context_use.test.js")
    result = subprocess.run(["node", script], capture_output=True, text=True, timeout=60)
    assert result.returncode == 0, result.stdout + result.stderr
