"""chat/TimeFormat.js (run in node): which day a time is, for the day labels in the chat and the history."""
import json
import os
import re
import subprocess

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "org.kde.plasma.kdeaichat", "contents", "ui", "chat", "TimeFormat.js")


def _js(expr):
    with open(SRC, encoding="utf-8") as f:
        code = re.sub(r"^\.pragma library\s*", "", f.read())
    code += "\nprocess.stdout.write(JSON.stringify(%s));\n" % expr
    result = subprocess.run(["node", "-e", code], capture_output=True, text=True, env=dict(os.environ, TZ="Europe/Berlin"))
    assert result.returncode == 0, result.stderr
    return json.loads(result.stdout)


NOW = "new Date(2026, 2, 30, 10, 0).getTime()"   # the day after the spring daylight-saving change in Berlin


def test_day_kind():
    assert _js("dayKind(%s - 3600000, %s)" % (NOW, NOW)) == "today"
    assert _js("dayKind(new Date(2026, 2, 29, 0, 30).getTime(), %s)" % NOW) == "yesterday"   # a 23-hour day
    assert _js("dayKind(new Date(2026, 2, 28, 23, 59).getTime(), %s)" % NOW) == "date"
    assert _js("dayKind(0, %s)" % NOW) == ""
    assert _js("dayKind(undefined, %s)" % NOW) == ""
