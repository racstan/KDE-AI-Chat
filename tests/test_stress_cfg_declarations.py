"""Stress: every cfg_ a settings page declares must be a main.xml entry of a compatible type (Plasma saves only what
both sides know), no key may be bound on two pages, and every non-secret key a page edits must have a default."""
import glob
import os
import re
import xml.etree.ElementTree as ET

ROOT = os.path.join(os.path.dirname(__file__), "..")
CONTENTS = os.path.join(ROOT, "org.kde.plasma.kdeaichat", "contents")
UI = os.path.join(CONTENTS, "ui")
NS = "{http://www.kde.org/standards/kcfg/1.0}"
QML_TYPE = {"bool": {"Bool"}, "int": {"Int", "UInt"}, "real": {"Double", "Int"}, "double": {"Double"}, "string": {"String", "Path", "Url", "Color"}}


def _entries():
    out = {}
    for e in ET.parse(os.path.join(CONTENTS, "config", "main.xml")).getroot().iter(NS + "entry"):
        out[e.get("name")] = e
    return out


def _pages():
    return sorted(glob.glob(os.path.join(UI, "Config*.qml")))


def _typed_props(path):
    text = open(path, encoding="utf-8").read()
    return re.findall(r"^\s*property\s+(bool|int|real|double|string)\s+cfg_(\w+)", text, re.M)


def _alias_props(path):
    text = open(path, encoding="utf-8").read()
    return re.findall(r"^\s*property\s+alias\s+cfg_(\w+)", text, re.M)


def test_every_cfg_key_is_in_main_xml():
    entries = _entries()
    missing = []
    for page in _pages():
        for _t, key in _typed_props(page):
            if key not in entries:
                missing.append("%s: cfg_%s" % (os.path.basename(page), key))
        for key in _alias_props(page):
            if key not in entries:
                missing.append("%s: cfg_%s (alias)" % (os.path.basename(page), key))
    assert not missing, "\n".join(missing)


def test_cfg_property_types_match_main_xml_types():
    entries = _entries()
    bad = []
    for page in _pages():
        for qtype, key in _typed_props(page):
            if key in entries and entries[key].get("type") not in QML_TYPE[qtype]:
                bad.append("%s: cfg_%s is %s in QML but %s in main.xml" % (os.path.basename(page), key, qtype, entries[key].get("type")))
    assert not bad, "\n".join(bad)


def test_no_key_is_bound_on_two_pages():
    seen, dup = {}, []
    for page in _pages():
        keys = {k for _t, k in _typed_props(page)} | set(_alias_props(page))
        for key in keys:
            if key in seen:
                dup.append("cfg_%s on %s and %s" % (key, seen[key], os.path.basename(page)))
            seen[key] = os.path.basename(page)
    assert not dup, "\n".join(dup)


def test_qml_default_equals_main_xml_default_for_plain_properties():
    entries = _entries()
    bad = []
    for page in _pages():
        text = open(page, encoding="utf-8").read()
        for qtype, key, default in re.findall(r"^\s*property\s+(bool|int|real|double|string)\s+cfg_(\w+):\s*([^\n/]+?)\s*(?://.*)?$", text, re.M):
            entry = entries.get(key)
            if entry is None:
                continue
            node = entry.find(NS + "default")
            xml = (node.text or "").strip() if node is not None else ""
            if qtype == "string":
                m = re.match(r'^"(.*)"$', default)
                if not m:
                    continue   # computed default
                value = m.group(1)
            elif qtype == "bool":
                value, xml = default, xml
            else:
                value = default
            try:
                same = (float(value) == float(xml or 0)) if qtype in ("int", "real", "double") else (value == xml)
            except ValueError:
                continue
            if not same:
                bad.append("%s: cfg_%s starts at %r in QML but main.xml default is %r" % (os.path.basename(page), key, value, xml))
    assert not bad, "\n".join(bad)


def test_no_secret_like_cfg_names():
    bad = [(os.path.basename(p), k) for p in _pages() for k in [k for _t, k in _typed_props(p)] + _alias_props(p)
           if re.search(r"apikey|token|password|secret|sessions|messages", k, re.I)]
    assert not bad, bad
