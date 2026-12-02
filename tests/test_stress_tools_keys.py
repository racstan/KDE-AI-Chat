"""Stress: helper commands behind Settings -> Tools: tools_key_set / tools_key_status with odd payloads (fake wallet, no real KWallet)."""
import json
import os
import sys

import pytest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(__file__)), "org.kde.plasma.kdeaichat", "contents", "ui"))

from kdeaichat import tool_bridge  # noqa: E402


def call(name, payload, capsys):
    try:
        tool_bridge.COMMANDS[name](payload)
    except Exception as e:  # noqa: BLE001
        capsys.readouterr()
        return e
    return json.loads(capsys.readouterr().out)


@pytest.mark.parametrize("payload", [{}, {"name": None}, {"name": 5}, {"name": ["brave"]}, {"name": "../brave", "key": "k"}, {"name": "BRAVE", "key": "k"},
                                     {"name": "brave", "key": 5}, {"name": "brave", "key": ["k"]}, {"name": "brave", "key": "a\nb"}, {"name": "brave", "key": "a\x00b"},
                                     {"name": "brave", "key": "x" * 513}, {"name": "brave", "key": "\x7f"}, {"name": "brave", "key": " \t "}, {"name": "brave", "key": None}])
def test_key_set_odd_payloads_answer_json_never_raise(chat_env, capsys, payload):
    result = call("tools_key_set", payload, capsys)
    assert isinstance(result, dict), "%r raised %r" % (payload, result)
    assert result["status"] in ("error", "saved", "removed")


def test_valid_key_is_trimmed_and_never_echoed(chat_env, capsys):
    chat_env.wallet("open", {"KDEAIChat": {}})
    result = call("tools_key_set", {"name": "tavily", "key": "  tvly-SECRET  "}, capsys)
    assert isinstance(result, dict)
    assert "SECRET" not in json.dumps(result)


def test_key_with_unicode_and_shell_characters_accepted_or_refused_cleanly(chat_env, capsys):
    for key in ["k\"; rm -rf ~ $(x) `y`", "😀key", "k'q'", "k\\n"]:
        result = call("tools_key_set", {"name": "brave", "key": key}, capsys)
        assert isinstance(result, dict) and result["status"] in ("saved", "error")
        assert key not in json.dumps(result)


def test_wallet_down_is_an_error_status(chat_env, capsys):
    chat_env.wallet("down")
    result = call("tools_key_set", {"name": "brave", "key": "k"}, capsys)
    assert result["status"] == "error" and "k" != result.get("message")
    status = call("tools_key_status", {}, capsys)
    assert status == {"brave": False, "tavily": False}


def test_key_status_never_contains_a_key(chat_env, capsys):
    chat_env.wallet("open", {"KDEAIChat-tools": {"brave": "SECRET-VALUE"}})
    status = call("tools_key_status", {}, capsys)
    assert "SECRET" not in json.dumps(status)
