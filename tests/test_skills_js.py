"""Runs tests/js/skills.test.js (chat/Skills.js and the load_skill tool definition) in node."""
import os
import subprocess


def test_skills_js():
    script = os.path.join(os.path.dirname(__file__), "js", "skills.test.js")
    result = subprocess.run(["node", script], capture_output=True, text=True, timeout=60)
    assert result.returncode == 0, result.stdout + result.stderr
