"""Runs tests/js/mcp_servers.test.js (config/McpServers.js: the MCP server list editor's JSON round trip) in node."""
import os
import subprocess


def test_mcp_servers():
    script = os.path.join(os.path.dirname(__file__), "js", "mcp_servers.test.js")
    result = subprocess.run(["node", script], capture_output=True, text=True, timeout=60)
    assert result.returncode == 0, result.stdout + result.stderr
