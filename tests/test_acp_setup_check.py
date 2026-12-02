"""Setup check in ACP mode (kdeaichat/diagnostics.py, diag_agents.check_acp): the agent's program is found or
the row says why not; nothing is started."""
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "org.kde.plasma.kdeaichat", "contents", "ui"))
from kdeaichat import diag_agents, diagnostics  # noqa: E402


def test_installed_program_is_ok():
    rows = diag_agents.check_acp(sys.executable + " -m agent")
    assert rows == [{"id": "acp-program", "area": "acp", "status": "ok", "code": "acp-ok", "args": [sys.executable]}]


def test_missing_or_empty_command_is_an_error():
    for command in ("no-such-agent-xyz acp", "", "bad 'quote"):
        rows = diag_agents.check_acp(command)
        assert len(rows) == 1 and rows[0]["status"] == "error" and rows[0]["code"] == "acp-missing"
        assert rows[0]["args"][0]


def test_run_checks_uses_acp_command_in_acp_mode_only():
    rows = diagnostics.run_checks({"mode": "acp", "acpCommand": "no-such-agent-xyz acp"})
    assert [r["code"] for r in rows if r["area"] == "acp"] == ["acp-missing"]
    rows = diagnostics.run_checks({"mode": "pi", "acpCommand": "no-such-agent-xyz acp"})
    assert not [r for r in rows if r["area"] == "acp"]
