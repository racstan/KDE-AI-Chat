"""Settings › Features: the registry (config/Features.js) and the page built from it.

Every entry must be a real setting (key in main.xml, default equal to main.xml and to Prefs.js), have a title and
an explanation, and belong to a known group and to a settings page that exists. The Features page must bind
exactly the registry's keys, and no other settings page may bind one of them (two pages writing one key would
overwrite each other when the dialog is applied).
"""
import glob
import json
import os
import re
import subprocess
import xml.etree.ElementTree as ET

ROOT = os.path.join(os.path.dirname(__file__), "..")
CONTENTS = os.path.join(ROOT, "org.kde.plasma.kdeaichat", "contents")
UI = os.path.join(CONTENTS, "ui")
MAIN_XML = os.path.join(CONTENTS, "config", "main.xml")


def _node(path, snippet):
    with open(path, encoding="utf-8") as f:
        source = f.read().replace(".pragma library", "")
    result = subprocess.run(["node", "-e", source + "\n" + snippet], capture_output=True, text=True, timeout=60, check=True)
    return json.loads(result.stdout)


def _registry():
    return _node(os.path.join(UI, "config", "Features.js"), "console.log(JSON.stringify({features: features, groups: groups}));")


def _main_xml_defaults():
    ns = "{http://www.kde.org/standards/kcfg/1.0}"
    out = {}
    for entry in ET.parse(MAIN_XML).getroot().iter(ns + "entry"):
        default = entry.find(ns + "default")
        out[entry.get("name")] = (entry.get("type"), (default.text or "").strip() if default is not None else "")
    return out


def _read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def test_every_entry_is_a_real_setting_with_words():
    registry = _registry()
    xml = _main_xml_defaults()
    prefs = _node(os.path.join(UI, "chat", "Prefs.js"), "console.log(JSON.stringify(featureDefaults));")
    group_ids = {g["id"] for g in registry["groups"]}
    page_names = set(re.findall(r'name:\s*i18n\("([^"]+)"\)', _read(os.path.join(CONTENTS, "config", "config.qml"))))
    seen_keys, seen_ids = set(), set()
    assert registry["features"]
    for f in registry["features"]:
        key = f["key"]
        assert key not in seen_keys and f["id"] not in seen_ids, key
        seen_keys.add(key)
        seen_ids.add(f["id"])
        assert key in xml, key + " is not an entry in main.xml"
        kind, default = xml[key]
        assert kind == "Bool", key
        assert (default == "true") == f["default"], "%s: main.xml %s, Features.js %s" % (key, default, f["default"])
        assert prefs.get(key) == f["default"], key + ": Prefs.js featureDefaults differs"
        assert f["title"].strip() and f["explanation"].strip(), key + " needs a title and an explanation"
        assert f["group"] in group_ids, key
        assert f["page"] in page_names, "%s: no settings page called %r" % (key, f["page"])
        if f["heavy"]:
            assert f["default"] is False, key + " is heavy or sends data, so it must start off"
    assert set(prefs) == seen_keys, "Prefs.js featureDefaults and Features.js list different keys"


def test_the_features_page_binds_exactly_the_registry_keys():
    keys = {f["key"] for f in _registry()["features"]}
    page = _read(os.path.join(UI, "ConfigFeatures.qml"))
    bound = set(re.findall(r"^\s*property\s+\w+\s+cfg_(\w+)\s*:", page, re.M))
    assert bound == keys


def test_no_master_key_is_bound_on_two_config_pages():
    keys = {f["key"] for f in _registry()["features"]}
    owners = {}
    for path in glob.glob(os.path.join(UI, "Config*.qml")):
        for name in re.findall(r"property\s+\w+\s+cfg_(\w+)\s*:", _read(path)):
            owners.setdefault(name, []).append(os.path.basename(path))
    for key in keys:
        assert owners.get(key) == ["ConfigFeatures.qml"], "%s is bound on %s" % (key, owners.get(key))
    for name, pages in owners.items():
        assert len(pages) == 1, "%s is bound on %s" % (name, pages)


def test_the_page_is_listed_and_every_old_page_has_its_off_note():
    assert 'source: "ConfigFeatures.qml"' in _read(os.path.join(CONTENTS, "config", "config.qml"))
    for name, notes in {"ConfigMemory.qml": ["memoryOffNote"], "ConfigTools.qml": ["webFetchNote"],
                        "ConfigVoice.qml": ["readAloudOffNote", "dictationOffNote"],
                        "ConfigDesktop.qml": ["krunnerOffNote", "dolphinOffNote", "selectionOffNote"]}.items():
        source = _read(os.path.join(UI, name))
        for note in notes:
            assert note in source, name + " lacks " + note
        assert "Settings › Features" in source


def test_a_draft_does_not_outlive_its_dialog():
    # Features page: KRunner on, then Cancel (the page forgets its keys). A later dialog that opens only the
    # Desktop page must see the saved setting (off), not the old draft.
    path = os.path.join(UI, "config", "FeatureDraft.js")
    out = _node(path, """
var saved = {krunnerEnabled: false, dolphinMenuEnabled: false, selectionShortcutEnabled: false, krunnerPrefix: "ai"};
set("krunnerEnabled", true); set("dolphinMenuEnabled", true); set("selectionShortcutEnabled", true);
set("krunnerPrefix", "ask");
forget(["krunnerEnabled", "dolphinMenuEnabled", "selectionShortcutEnabled"]);   // Features page destroyed
var featuresGone = desktopPayload(saved, false);
forget(["krunnerPrefix"]);                                                       // Desktop page destroyed
console.log(JSON.stringify({featuresGone: featuresGone, allGone: desktopPayload(saved, false)}));
""")
    assert out["featuresGone"]["krunner"] is False and out["featuresGone"]["prefix"] == "ask"
    assert out["allGone"] == {"krunner": False, "dolphin": False, "selection": False, "actions": False, "screenshot": False, "prefix": "ai", "restart_krunner": False}
    for name in ("ConfigFeatures.qml", "ConfigDesktop.qml"):
        assert "Component.onDestruction: Draft.forget(" in _read(os.path.join(UI, name)), name


def test_desktop_payload_is_the_same_whichever_page_asks():
    path = os.path.join(UI, "config", "FeatureDraft.js")
    out = _node(path, """
var saved = {krunnerEnabled: false, dolphinMenuEnabled: true, selectionShortcutEnabled: false, krunnerPrefix: "ai"};
var before = desktopPayload(saved, false);
set("krunnerEnabled", true); set("dolphinMenuEnabled", false); set("krunnerPrefix", "ask  ");
var after = desktopPayload(saved, true);
set("krunnerPrefix", "two words");
console.log(JSON.stringify({before: before, after: after, bad: desktopPayload(saved, false).prefix,
                            clean: [cleanPrefix(""), cleanPrefix(" x "), cleanPrefix("a".repeat(25)), cleanPrefix(undefined)]}));
""")
    assert out["before"] == {"krunner": False, "dolphin": True, "selection": False, "actions": False, "screenshot": False, "prefix": "ai", "restart_krunner": False}
    assert out["after"] == {"krunner": True, "dolphin": False, "selection": False, "actions": False, "screenshot": False, "prefix": "ask", "restart_krunner": True}
    assert out["bad"] == "ai"
    assert out["clean"] == ["ai", "x", "ai", "ai"]
