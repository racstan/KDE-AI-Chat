"""Tool permissions: chat/ToolRules.js in node (tests/js/tool_rules.test.js), the same decisions in
kdeaichat/tool_rules.py for background tasks, and tasks skipping a tool set to "Never"."""
import itertools
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "org.kde.plasma.kdeaichat", "contents", "ui"))
from kdeaichat import task_run, tool_rules  # noqa: E402

SCRIPT = os.path.join(ROOT, "tests", "js", "tool_rules.test.js")


def test_tool_rules_in_node():
    result = subprocess.run(["node", SCRIPT], capture_output=True, text=True, timeout=60)
    assert result.returncode == 0, result.stdout + result.stderr


def test_python_decides_like_the_widget(tmp_path):
    configs = [("[]", "{}"), ('["a", "b"]', '{"deny": ["c"], "projects": {"p": {"allow": ["c"], "deny": ["a"]}}}'),
               ('["a"]', '{"deny": ["a", "b"], "projects": {"q": {"allow": ["b"], "deny": ["b"]}}}'), ("bad", "{bad")]
    cases = [{"allowed": a, "rules": r, "project": p, "tool": t}
             for (a, r), p, t in itertools.product(configs, ["", "p", "q", "x"], ["a", "b", "c", "d"])]
    path = tmp_path / "cases.json"
    path.write_text(json.dumps(cases))
    out = subprocess.run(["node", SCRIPT, str(path)], capture_output=True, text=True, timeout=60, check=True).stdout
    widget = json.loads(out)
    python = [tool_rules.decide(tool_rules.parse({"toolsAlwaysAllowed": c["allowed"], "toolRulesJson": c["rules"]}), c["project"], c["tool"])
              for c in cases]
    assert python == widget


def test_tasks_get_the_lists_for_their_project():
    config = {"toolsAlwaysAllowed": '["a", "b"]', "toolRulesJson": '{"deny": ["c"], "projects": {"p1": {"allow": ["c"], "deny": ["a"]}}}'}
    assert task_run.always_allowed(config) == ["a", "b"] and task_run.denied(config) == ["c"]
    assert task_run.always_allowed(config, {"id": "p1"}) == ["b", "c"] and task_run.denied(config, {"id": "p1"}) == ["a"]
    assert task_run.always_allowed({"toolsAlwaysAllowed": '["a", 3, "b"]'}) == ["a", "b"]
    assert task_run.denied({}) == []
