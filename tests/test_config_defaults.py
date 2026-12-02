"""config/ConfigDefaults.js matches main.xml (scripts/gen_config_defaults.py), and config/PageReset.js finds and
resets a page's changed settings but never the lists the user built."""
import json
import os
import subprocess

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
UI = os.path.join(ROOT, "org.kde.plasma.kdeaichat", "contents", "ui")


def test_defaults_file_is_up_to_date():
    result = subprocess.run(["python3", os.path.join(ROOT, "scripts", "gen_config_defaults.py"), "--check"])
    assert result.returncode == 0, "run scripts/gen_config_defaults.py after changing main.xml"


def _js(name):
    with open(os.path.join(UI, "config", name), encoding="utf-8") as f:
        return f.read().replace(".pragma library", "")


def test_page_reset_logic():
    driver = """
    var d = {"a": true, "n": 3, "s": "x", "providersJson": "[]", "fallbackModelsJson": "[]"};
    var page = {"cfg_a": false, "cfg_n": 3, "cfg_s": "x", "cfg_providersJson": "[1]", "cfg_fallbackModelsJson": "[2]",
                "cfg_unknown": 1, "cfg_aChanged": function() {}, "other": 5};
    var out = {"changed": changed(page, d, []), "has": hasSettings(page, d, []), "hasNone": hasSettings({"other": 1}, d, [])};
    out.kept = changed(page, d, ["a"]);
    page.cfg_n = "4";
    out.count = reset(page, d, changed(page, d, []));
    out.after = [page.cfg_a, page.cfg_n, page.cfg_providersJson, page.cfg_fallbackModelsJson];
    out.again = changed(page, d, []);
    console.log(JSON.stringify(out));
    """
    result = subprocess.run(["node", "-e", _js("PageReset.js") + driver], capture_output=True, text=True, check=True)
    out = json.loads(result.stdout)
    assert out["changed"] == ["a"]
    assert out["has"] is True and out["hasNone"] is False
    assert out["kept"] == []
    assert out["count"] == 2
    assert out["after"] == [True, 3, "[1]", "[2]"]
    assert out["again"] == []
