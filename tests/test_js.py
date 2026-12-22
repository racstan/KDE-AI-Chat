"""Runs every tests/js/*.test.js in node: one test per file. A new file there is picked up by itself."""
import glob
import os
import subprocess

import pytest

JS = os.path.join(os.path.dirname(__file__), "js")
FILES = sorted(os.path.basename(path) for path in glob.glob(os.path.join(JS, "*.test.js")))
# Files whose expected texts hold clock times.
ENV = {"chat_export.test.js": {"TZ": "UTC"}}


@pytest.mark.parametrize("name", FILES)
def test_js(name):
    result = subprocess.run(["node", os.path.join(JS, name)], capture_output=True, text=True, encoding="utf-8", timeout=60,
                            env=dict(os.environ, **ENV.get(name, {})))
    assert result.returncode == 0, result.stdout + result.stderr
