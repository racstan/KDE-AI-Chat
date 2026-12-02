"""Runs tests/js/clickable_answers.test.js (backends/ClickableAnswers.js and the tool definitions) in node."""
import os
import subprocess


def test_clickable_answers():
    script = os.path.join(os.path.dirname(__file__), "js", "clickable_answers.test.js")
    result = subprocess.run(["node", script], capture_output=True, text=True, timeout=60)
    assert result.returncode == 0, result.stdout + result.stderr
