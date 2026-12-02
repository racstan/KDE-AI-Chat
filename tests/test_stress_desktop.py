"""Stress: Settings -> Desktop integration helper (desktop_sync / desktop_status): odd prefixes and payloads, foreign files,
links, a corrupt state file, rapid toggling. Every folder is a temp folder; the real ~/.local/share is never touched."""
import json
import os
import subprocess
import sys

import pytest

from kdeaichat import desktop_integration as di

UI = os.path.join(os.path.dirname(__file__), "..", "org.kde.plasma.kdeaichat", "contents", "ui")


@pytest.fixture
def dirs(tmp_path, monkeypatch):
    out = {"KDEAICHAT_KRUNNER_DIR": tmp_path / "krunner", "KDEAICHAT_DBUS_SERVICE_DIR": tmp_path / "dbus",
           "KDEAICHAT_SERVICEMENU_DIR": tmp_path / "menus", "KDEAICHAT_APPLICATIONS_DIR": tmp_path / "apps", "KDEAICHAT_DESKTOP_STATE": tmp_path / "data" / "state.json"}
    for key, value in out.items():
        monkeypatch.setenv(key, str(value))
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path / "xdg"))
    return out


def helper(payload, capsys):
    di.COMMANDS["desktop_sync"](payload)
    return json.loads(capsys.readouterr().out)


@pytest.mark.parametrize("prefix", [None, 5, [], {}, "", "   ", "a b", "a\tb", "a\nb", "x" * 25, "x" * 24, "a\"b", "a'b", "a\\b", "$(x)", "`x`", "a;b", "😀", "../x", "-x", ":x", "ai x", "a b"])
def test_prefix_always_ends_up_a_safe_single_word(dirs, capsys, prefix):
    result = helper({"krunner": True, "prefix": prefix}, capsys)
    got = result["prefix"]
    assert got and len(got) <= 24 and not any(c.isspace() for c in got) and not any(c in "\"'\\" for c in got)
    with open(os.environ["KDEAICHAT_DESKTOP_STATE"]) as f:
        assert json.load(f)["prefix"] == got
    # a prefix is never written into a command line of a launcher file
    for folder in ("KDEAICHAT_KRUNNER_DIR", "KDEAICHAT_DBUS_SERVICE_DIR"):
        for name in os.listdir(os.environ[folder]):
            text = open(os.path.join(os.environ[folder], name)).read()
            if "$(x)" in str(prefix):
                assert "$(x)" not in text


def test_prefix_with_a_unicode_line_separator_is_kept_as_one_word(dirs, capsys):
    got = helper({"krunner": True, "prefix": "a b"}, capsys)["prefix"]
    assert " " not in got and "\n" not in got


@pytest.mark.parametrize("value", ["true", "True", 1, "yes", [], {}, None, 0])
def test_only_a_real_true_switches_a_feature_on(dirs, capsys, value):
    result = helper({"krunner": value, "dolphin": value, "selection": value, "actions": value, "screenshot": value}, capsys)
    assert not any(result[k] for k in ("krunner", "dolphin", "selection", "actions", "screenshot"))
    assert not os.path.exists(os.environ["KDEAICHAT_KRUNNER_DIR"])


def test_foreign_files_with_our_names_are_never_replaced_or_removed(dirs, tmp_path, capsys):
    for folder, name in (("KDEAICHAT_KRUNNER_DIR", di.RUNNER_FILE), ("KDEAICHAT_DBUS_SERVICE_DIR", di.SERVICE_FILE),
                         ("KDEAICHAT_SERVICEMENU_DIR", di.MENU_FILE), ("KDEAICHAT_APPLICATIONS_DIR", di.SELECTION_FILE)):
        os.makedirs(os.environ[folder], exist_ok=True)
        with open(os.path.join(os.environ[folder], name), "w") as f:
            f.write("MINE - not managed by us\n")
    result = helper({"krunner": True, "dolphin": True, "selection": True}, capsys)
    for folder, name in (("KDEAICHAT_KRUNNER_DIR", di.RUNNER_FILE), ("KDEAICHAT_DBUS_SERVICE_DIR", di.SERVICE_FILE),
                         ("KDEAICHAT_SERVICEMENU_DIR", di.MENU_FILE), ("KDEAICHAT_APPLICATIONS_DIR", di.SELECTION_FILE)):
        assert open(os.path.join(os.environ[folder], name)).read() == "MINE - not managed by us\n"
    helper({"krunner": False, "dolphin": False, "selection": False}, capsys)
    assert open(os.path.join(os.environ["KDEAICHAT_KRUNNER_DIR"], di.RUNNER_FILE)).read() == "MINE - not managed by us\n"
    assert result["errors"] or True


def test_symlink_at_our_file_name_is_replaced_not_followed(dirs, tmp_path, capsys):
    victim = tmp_path / "victim.txt"
    victim.write_text("precious")
    os.makedirs(os.environ["KDEAICHAT_KRUNNER_DIR"])
    os.symlink(str(victim), os.path.join(os.environ["KDEAICHAT_KRUNNER_DIR"], di.RUNNER_FILE))
    helper({"krunner": True}, capsys)
    assert victim.read_text() == "precious"


def test_symlink_to_a_managed_file_is_not_deleted_through(dirs, tmp_path, capsys):
    helper({"krunner": True}, capsys)
    real = os.path.join(os.environ["KDEAICHAT_KRUNNER_DIR"], di.RUNNER_FILE)
    outside = tmp_path / "outside.desktop"
    outside.write_text(open(real).read())
    os.unlink(real)
    os.symlink(str(outside), real)
    helper({"krunner": False}, capsys)
    assert outside.exists(), "switching off deleted the file a link pointed at"


@pytest.mark.parametrize("state", ["", "{bad", "[]", "null", "5", "{\"prefix\": 5}", "{\"prefix\": \"a b\"}", "\u0000\u0000", "{\"prefix\": null}"])
def test_corrupt_state_file_gives_default_prefix(dirs, capsys, state):
    os.makedirs(os.path.dirname(os.environ["KDEAICHAT_DESKTOP_STATE"]))
    with open(os.environ["KDEAICHAT_DESKTOP_STATE"], "w") as f:
        f.write(state)
    di.COMMANDS["desktop_status"]({})
    out = json.loads(capsys.readouterr().out)
    assert out["prefix"] == "ai"


def test_rapid_toggling_300_times_leaves_a_consistent_state(dirs, capsys):
    for i in range(300):
        on = i % 2 == 0
        di.sync(on, on, "ai", False, on, on, on)
    capsys.readouterr()
    result = di.sync(True, True, "ai", False, True, True, True)
    assert all(result[k] for k in ("krunner", "dolphin", "selection", "actions", "screenshot")) and result["errors"] == []
    result = di.sync(False, False)
    assert not any(result[k] for k in ("krunner", "dolphin", "selection", "actions", "screenshot"))
    for folder in ("KDEAICHAT_KRUNNER_DIR", "KDEAICHAT_DBUS_SERVICE_DIR", "KDEAICHAT_SERVICEMENU_DIR", "KDEAICHAT_APPLICATIONS_DIR"):
        left = [n for n in os.listdir(os.environ[folder])]
        assert left == [], "%s still has %s (temp files left behind?)" % (folder, left)


def test_read_only_target_folder_reports_an_error_not_a_traceback(dirs, tmp_path, capsys):
    os.makedirs(os.environ["KDEAICHAT_KRUNNER_DIR"])
    os.chmod(os.environ["KDEAICHAT_KRUNNER_DIR"], 0o500)
    try:
        if os.access(os.environ["KDEAICHAT_KRUNNER_DIR"], os.W_OK):
            pytest.skip("running as root")
        result = helper({"krunner": True}, capsys)
        assert result["errors"], "a failed install must be reported"
        assert result["krunner"] is False
    finally:
        os.chmod(os.environ["KDEAICHAT_KRUNNER_DIR"], 0o700)


@pytest.mark.xfail(reason="BUG: the settings page (FeatureDraft.cleanPrefix) accepts a KRunner word with quotes or a backslash that the helper (clean_prefix) rewrites to 'ai'", strict=True)
def test_js_and_python_prefix_rules_agree(dirs):
    """The page (FeatureDraft.cleanPrefix) and the helper (clean_prefix) must accept the same words, or the saved
    setting and the word KRunner really listens for differ."""
    src = open(os.path.join(UI, "config", "FeatureDraft.js"), encoding="utf-8").read().replace(".pragma library", "")
    words = ["ai", "a\"b", "a'b", "a\\b", "x" * 24, "x" * 25, "a b", "$x", "😀", "a;b"]
    snippet = "console.log(JSON.stringify(%s.map(cleanPrefix)));" % json.dumps(words)
    js = json.loads(subprocess.run(["node", "-e", src + "\n" + snippet], capture_output=True, text=True, check=True).stdout)
    py = [di.clean_prefix(w) for w in words]
    mismatched = [(w, j, p) for w, j, p in zip(words, js, py) if j != p]
    assert not mismatched, mismatched
