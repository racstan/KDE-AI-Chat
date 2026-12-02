"""Stress: the "Reset this page" defaults of the settings pages must equal main.xml (what a fresh install has),
and a reset must cover every setting the page saves."""
import json
import os
import re
import subprocess
import xml.etree.ElementTree as ET

import pytest

ROOT = os.path.join(os.path.dirname(__file__), "..")
CONTENTS = os.path.join(ROOT, "org.kde.plasma.kdeaichat", "contents")
UI = os.path.join(CONTENTS, "ui")
NS = "{http://www.kde.org/standards/kcfg/1.0}"


def _xml():
    out = {}
    for e in ET.parse(os.path.join(CONTENTS, "config", "main.xml")).getroot().iter(NS + "entry"):
        d = e.find(NS + "default")
        out[e.get("name")] = (e.get("type"), (d.text or "").strip() if d is not None else "")
    return out


def _prefs():
    src = open(os.path.join(UI, "chat", "Prefs.js"), encoding="utf-8").read().replace(".pragma library", "")
    snippet = "console.log(JSON.stringify({app: appearancePageDefaults, chat: chatPageDefaults, defaults: defaults}));"
    r = subprocess.run(["node", "-e", src + "\n" + snippet], capture_output=True, text=True, timeout=60, check=True)
    return json.loads(r.stdout)


def _typed(kind, text):
    if kind == "Bool":
        return text == "true"
    if kind in ("Int", "UInt"):
        return int(text or 0)
    return text


@pytest.mark.parametrize("group", ["app", "chat", "defaults"])
def test_reset_defaults_match_main_xml(group):
    xml = _xml()
    bad = []
    for key, value in _prefs()[group].items():
        if key not in xml:
            bad.append("%s is not in main.xml" % key)
            continue
        if _typed(*xml[key]) != value:
            bad.append("%s: reset gives %r but main.xml default is %r" % (key, value, xml[key][1]))
    assert not bad, "\n".join(bad)


def _page_cfg_keys(page):
    text = open(os.path.join(UI, page), encoding="utf-8").read()
    return set(re.findall(r"property\s+\w+\s+cfg_(\w+)", text))


@pytest.mark.xfail(reason="BUG: Chat page 'Reset this page' skips incognitoAskBeforeLeaving (not in Prefs.chatPageDefaults)", strict=True)
def test_chat_reset_covers_every_setting_of_the_page():
    keys = _page_cfg_keys("ConfigChat.qml") - {"promptTemplates"}
    keys -= {"sendKey", "autoScroll", "timeFormat", "confirmDeleteChat", "newChatOnOpen"}   # reset by the behaviour form
    assert keys <= set(_prefs()["chat"]), sorted(keys - set(_prefs()["chat"]))
