"""The price list (kdeaichat/prices.py) and the estimates it gives the spending log (kdeaichat/usage.py)."""
import json
import os
import time

import pytest

from kdeaichat import prices, usage

NOW = time.mktime((2026, 10, 3, 12, 0, 0, 0, 0, -1)) * 1000
MONTH = usage.month_of(NOW)


@pytest.fixture
def env(tmp_path, monkeypatch):
    monkeypatch.setenv("KDEAICHAT_USAGE_DIR", str(tmp_path / "usage"))
    monkeypatch.setenv("KDEAICHAT_PRICES_FILE", str(tmp_path / "prices.json"))
    monkeypatch.setenv("KDEAICHAT_OPENCODE_MODELS", str(tmp_path / "models.json"))
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path / "data"))
    return tmp_path


def write_file(env, models, name="prices.json"):
    (env / name).write_text(json.dumps({"updatedAt": 1000, "models": models}))


def row(model="openai/gpt-5", input=1_000_000, output=100_000, cache=0, cost=None, provider="p"):
    return {"at": NOW, "provider": provider, "model": model, "mode": "direct", "input": input, "output": output,
            "cacheRead": cache, "cost": cost}


def test_match_is_exact_then_after_the_last_slash_ignoring_case(env):
    write_file(env, {"openai/gpt-5": {"input": 1, "output": 10}, "x/y/other": {"input": 2, "output": 4}})
    pricer = prices.Pricer()
    assert pricer.price("openai/gpt-5") == {"input": 1, "output": 10}
    assert pricer.price("GPT-5") == {"input": 1, "output": 10}      # the table id has a prefix
    assert pricer.price("azure/gpt-5") == {"input": 1, "output": 10}  # the part after the last "/"
    assert pricer.price("other") == {"input": 2, "output": 4}
    assert pricer.price("gpt-5-mini") is None                       # nothing fuzzy
    assert pricer.price("") is None


def test_user_prices_beat_the_file_and_the_file_beats_opencode(env):
    write_file(env, {"m": {"input": 2, "output": 2}, "n": {"input": 2, "output": 2}})
    (env / "models.json").write_text(json.dumps({"prov": {"models": {
        "m": {"cost": {"input": 3, "output": 3}}, "n": {"cost": {"input": 3, "output": 3}},
        "o": {"cost": {"input": 3, "output": 3, "cache_read": 0.5, "cache_write": 4}}}}}))
    pricer = prices.Pricer({"m": {"input": 1, "output": 1}})
    assert pricer.price("m")["input"] == 1
    assert pricer.price("n")["input"] == 2
    assert pricer.price("o") == {"input": 3, "output": 3, "cacheRead": 0.5, "cacheWrite": 4}


def test_user_prices_as_json_text_and_garbage_are_safe(env):
    assert prices.Pricer('{"m": {"input": 1, "output": 2}}').price("m") == {"input": 1, "output": 2}
    for bad in ("not json", "[1]", {"m": 5}, {"m": {"input": -1, "output": 1}}, {"m": {"input": 1}},
                {"m": {"input": "x", "output": 1}}, None):
        assert prices.Pricer(bad).price("m") is None


def test_missing_or_broken_files_mean_no_price(env):
    (env / "prices.json").write_text("{broken")
    (env / "models.json").write_text("[]")
    assert prices.Pricer().price("anything") is None


def test_openrouter_list_is_converted_to_dollars_per_million_tokens():
    data = {"data": [
        {"id": "a/b", "pricing": {"prompt": "0.000001", "completion": "0.000002", "input_cache_read": "0.0000001",
                                  "input_cache_write": "0.0000012"}},
        {"id": "router", "pricing": {"prompt": "-1", "completion": "-1"}},
        {"id": "free", "pricing": {"prompt": "0", "completion": "0"}},
        {"id": "nopricing"}, {"pricing": {}}, "junk"]}
    table = prices.from_openrouter(data)
    assert table["a/b"] == {"input": 1.0, "output": 2.0, "cacheRead": 0.1, "cacheWrite": 1.2}
    assert table["free"] == {"input": 0.0, "output": 0.0}
    assert set(table) == {"a/b", "free"}


def test_update_writes_the_file_atomically_from_the_fetch(env, monkeypatch):
    seen = []

    def fake(url):
        seen.append(url)
        return json.dumps({"data": [{"id": "a/b", "pricing": {"prompt": "0.000003", "completion": "0.000015"}}]}).encode()

    monkeypatch.setattr(prices, "_fetch", fake)
    reply = prices.update_prices()
    assert seen == [prices.OPENROUTER_URL]
    assert reply["type"] == "prices_updated" and reply["count"] == 1
    data = json.loads((env / "prices.json").read_text())
    assert data["models"]["a/b"] == {"input": 3.0, "output": 15.0}
    assert data["updatedAt"] == reply["updatedAt"]
    assert oct(os.stat(env / "prices.json").st_mode & 0o777) == "0o600"
    assert prices.status() == {"type": "prices_status", "updatedAt": reply["updatedAt"], "fileCount": 1,
                               "opencodeCount": 0}


def test_a_failed_update_keeps_the_old_file_and_says_so(env, monkeypatch, capsys):
    write_file(env, {"old": {"input": 1, "output": 1}})

    def boom(url):
        raise OSError("no network")

    monkeypatch.setattr(prices, "_fetch", boom)
    prices.cmd_prices_update({})
    assert json.loads(capsys.readouterr().out)["type"] == "prices_error"
    monkeypatch.setattr(prices, "_fetch", lambda url: b"<html>")
    prices.cmd_prices_update({})
    assert json.loads(capsys.readouterr().out)["type"] == "prices_error"
    monkeypatch.setattr(prices, "_fetch", lambda url: b'{"data": []}')
    prices.cmd_prices_update({})
    assert json.loads(capsys.readouterr().out)["type"] == "prices_error"
    assert "old" in json.loads((env / "prices.json").read_text())["models"]


def test_status_without_a_file(env):
    assert prices.status() == {"type": "prices_status", "updatedAt": None, "fileCount": 0, "opencodeCount": 0}


def test_estimate_counts_cached_tokens_at_the_cache_price():
    pricer = prices.Pricer({"m": {"input": 2, "output": 10, "cacheRead": 0.5}, "n": {"input": 2, "output": 10}})
    # 600k fresh at 2, 400k cached at 0.5, 100k out at 10 = 1.2 + 0.2 + 1.0
    assert pricer.estimate(row("m", 1_000_000, 100_000, 400_000)) == pytest.approx(2.4)
    # no cache price: the cached part costs the input price
    assert pricer.estimate(row("n", 1_000_000, 100_000, 400_000)) == pytest.approx(3.0)
    assert pricer.estimate(row("unknown")) is None


def test_month_estimates_only_replies_without_a_reported_cost(env):
    own = {"openai/gpt-5": {"input": 1, "output": 10}}
    usage.add_entry(row(cost=0.5), now_ms=NOW)
    usage.add_entry(row(), now_ms=NOW)               # 1.0 + 1.0 = 2.0 estimated
    usage.add_entry(row("mystery"), now_ms=NOW)      # no price: counted, no estimate
    out = usage.month_totals(MONTH, prices=own)
    total = out["providers"]["p"]
    assert total["count"] == 3 and total["cost"] == 0.5 and total["costCount"] == 1
    assert total["estimatedCount"] == 1 and total["estimatedCost"] == pytest.approx(2.0)
    assert out["days"][usage.day_of(NOW)]["estimatedCost"] == pytest.approx(2.0)
    models = {m["model"]: m for m in out["models"]}
    assert models["mystery"]["estimatedCount"] == 0
    # without any price list the month reads as before
    plain = usage.month_totals(MONTH)["providers"]["p"]
    assert plain["estimatedCount"] == 0 and plain["estimatedCost"] == 0


def test_updated_prices_apply_to_the_whole_month(env):
    usage.add_entry(row(), now_ms=NOW)
    assert usage.month_totals(MONTH)["providers"]["p"]["estimatedCount"] == 0
    write_file(env, {"openai/gpt-5": {"input": 3, "output": 0}})
    assert usage.month_totals(MONTH)["providers"]["p"]["estimatedCost"] == pytest.approx(3.0)


def test_budget_alert_counts_estimates(env):
    own = {"gpt-5": {"input": 1, "output": 0}}   # one reply = $1
    budgets = {"p": 10}
    alerts = []
    for _ in range(8):
        alerts += usage.add_entry(row(output=0), budgets, 80, now_ms=NOW, prices=own)
    assert [a["percent"] for a in alerts] == [80]
    assert alerts[0]["spent"] == pytest.approx(8.0)
    more = usage.add_entry(row(output=0), budgets, 80, now_ms=NOW, prices=own)
    more += usage.add_entry(row(output=0), budgets, 80, now_ms=NOW, prices=own)
    assert [a["percent"] for a in more] == [100]
    # reported and estimated add up too
    assert usage.add_entry(row(cost=5.0), budgets, 80, now_ms=NOW, prices=own) == []  # already alerted
    # an unpriced reply never alerts
    assert usage.add_entry(row("mystery"), budgets, 80, now_ms=NOW, prices=own) == []
