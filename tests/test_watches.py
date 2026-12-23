"""Web-page watches: the store, the checker with a fake fetcher, alerts, the timer and the safety refusal."""
import json
import os

import pytest

from kdeaichat import watch_check, watch_store, watch_timer
from kdeaichat.schedule_notify import APP_NAME

NOW = 1_800_000_000
PRICE = {"name": "Headphones", "url": "https://shop.example/p/1", "kind": "below", "anchor": "Price", "threshold": 80,
         "intervalMinutes": 60}


class Pages:
    """A fake fetcher: the same text (or error) for every address."""

    def __init__(self, text="Price: $89.99", error=None):
        self.text, self.error, self.calls = text, error, []

    def __call__(self, url):
        self.calls.append(url)
        return (self.error, True) if self.error else (self.text, False)


@pytest.fixture
def on(sched_env):
    watch_check.sync(True)
    return sched_env


def run(ident="", pages=None, now=NOW):
    return watch_check.run_checks(ident, fetch=pages, now=now)


def test_add_list_update_remove(sched_env, capsys):
    watch = watch_store.add(PRICE, now=NOW)
    assert watch["id"].startswith("w-") and watch["enabled"] and watch["nextCheckAt"] == NOW
    assert oct(os.stat(watch_store.store_path()).st_mode & 0o777) == "0o600"
    watch_store.cmd_watch_list({})
    listed = json.loads(capsys.readouterr().out)
    assert listed["ok"] and listed["enabled"] is False and listed["watches"][0]["name"] == "Headphones"
    assert watch_store.update(watch["id"], {"enabled": False})["enabled"] is False
    assert watch_store.update(watch["id"], {"intervalMinutes": 120})["intervalMinutes"] == 120
    assert watch_store.remove(watch["id"]) is True and watch_store.read()["watches"] == []


@pytest.mark.parametrize("bad,words", [
    ({"url": "file:///etc/passwd"}, "http and https"),
    ({"url": "http://localhost:8080/x"}, "own network"),
    ({"url": "http://192.168.1.5/"}, "own network"),
    ({"url": "http://[::1]/"}, "own network"),
    ({"url": "https://user:pw@example.com/"}, "user name"),
    ({"kind": "other"}, "what to watch for"),
    ({"threshold": "abc"}, "price"),
    ({"intervalMinutes": 5}, "15 minutes"),
    ({"intervalMinutes": 2000}, "15 minutes"),
    ({"kind": "appears", "needle": " "}, "text"),
])
def test_bad_watches_are_refused_kindly(sched_env, bad, words):
    with pytest.raises(ValueError, match=words):
        watch_store.add(dict(PRICE, **bad))
    assert watch_store.read()["watches"] == []


def test_store_never_keeps_the_page_and_changing_the_target_starts_over(on):
    watch = watch_store.add(PRICE, now=NOW)
    run(pages=Pages("Price: $85"))
    stored = watch_store.read()["watches"][0]
    assert stored["lastValue"] == 85 and "Price: $85" not in json.dumps(watch_store.read())
    watch_store.update(watch["id"], {"threshold": 90})
    assert watch_store.read()["watches"][0]["lastValue"] is None


def test_below_alerts_once_and_notifies_without_a_chat(on):
    watch_store.add(PRICE, now=NOW)
    assert run(pages=Pages("Price: $89.99"))["alerts"] == 0
    assert run(pages=Pages("Price: $79.99"), now=NOW + 7200)["alerts"] == 1
    assert run(pages=Pages("Price: $79.99"), now=NOW + 14400)["alerts"] == 0
    (call,) = on.recorded("fake-notify-send")
    assert "Headphones" in " ".join(call) and "A watched page has news" in " ".join(call)


def test_each_kind_with_a_fake_fetcher(on):
    watch_store.add({"name": "A", "url": "https://a.example/", "kind": "changed"}, now=NOW)
    watch_store.add({"name": "B", "url": "https://b.example/", "kind": "appears", "needle": "in stock"}, now=NOW)
    first = run(pages=Pages("Sold out"))
    assert first["checked"] == 2 and first["alerts"] == 0
    second = run(pages=Pages("Now in stock!"), now=NOW + 7200)
    assert second["alerts"] == 2   # the page changed and the text appeared
    assert {w["lastStatus"] for w in second["watches"]} == {"ok"}


def test_not_due_and_paused_watches_are_left_alone(on):
    watch = watch_store.add(PRICE, now=NOW)
    pages = Pages()
    run(pages=pages)
    run(pages=pages, now=NOW + 60)             # not due yet
    watch_store.update(watch["id"], {"enabled": False})
    run(pages=pages, now=NOW + 99999)          # paused
    assert len(pages.calls) == 1
    assert run(watch["id"], pages, NOW + 99999)["checked"] == 1   # Check now still works


def test_failures_back_off_and_success_resets(on):
    watch_store.add(PRICE, now=NOW)
    gaps = []
    now = NOW
    for _ in range(3):
        run(pages=Pages(error="The page answered with HTTP 503."), now=now)
        w = watch_store.read()["watches"][0]
        gaps.append(w["nextCheckAt"] - now)
        now = w["nextCheckAt"]
    assert gaps == [7200, 14400, 28800]
    assert w["lastStatus"] == "error" and "503" in w["lastText"] and w["failures"] == 3
    run(pages=Pages("Price: $90"), now=now)
    w = watch_store.read()["watches"][0]
    assert w["failures"] == 0 and w["nextCheckAt"] == now + 3600 and w["lastStatus"] == "ok"


def test_local_addresses_are_refused_by_the_real_fetcher(on):
    watch_store.add(PRICE, now=NOW)
    store = watch_store.read()
    store["watches"][0]["url"] = "http://127.0.0.1:9/"   # as if an old file or a redirect pointed there
    watch_store.write(store)
    w = run()["watches"][0]   # the real fetch_url
    assert w["lastStatus"] == "error" and "public internet" in w["lastText"]


def test_off_means_no_checks(sched_env):
    watch_store.add(PRICE, now=NOW)
    pages = Pages()
    result = run(pages=pages)
    assert result["off"] is True and pages.calls == []


def test_a_check_that_lost_the_race_does_not_alert_twice(on):
    watch_store.add(PRICE, now=NOW)

    def racing(url):
        run(pages=Pages("Price: $70"), now=NOW + 1)   # another checker finishes first
        return "Price: $70", False
    assert run(pages=racing)["alerts"] == 0
    assert len(on.recorded("fake-notify-send")) == 1


def test_alert_goes_into_the_chat_and_widget_notifies(on, chat_env, monkeypatch):
    chat_env.add_chat("s-1")
    chat_env.config(notifyOnScheduled=True)
    monkeypatch.setenv("KDEAICHAT_WIDGET_RUNNING", "1")
    watch_store.add(dict(PRICE, chatId="s-1"), now=NOW)
    run(pages=Pages("Price: $75"))
    (message,) = chat_env.messages("s-1")
    assert message["role"] == "assistant" and "Price is now 75, below 80" in message["content"]
    assert "https://shop.example/p/1" in message["content"]
    entry = chat_env.inbox_entry(chat_env.inbox()[0])
    assert entry["watchUrl"] == PRICE["url"] and entry["notify"] is True and entry["notified"] is False
    assert on.recorded("fake-notify-send") == []


def test_incognito_watch_has_no_chat_line_and_a_generic_notification(on, chat_env):
    chat_env.add_chat("s-incognito-1")
    watch = watch_store.add(dict(PRICE, chatId="s-incognito-1", name="Secret gift"), now=NOW)
    assert watch["incognito"] is True and watch["chatId"] == ""
    run(pages=Pages("Price: $75"))
    assert chat_env.messages("s-incognito-1") == [] and chat_env.inbox() == []
    (call,) = on.recorded("fake-notify-send")
    text = " ".join(call)
    assert "Secret gift" not in text and "75" not in text and "shop.example" not in text and APP_NAME in text


def test_timer_follows_the_switch_and_the_active_watches(sched_env):
    unit = os.path.join(sched_env.units, "kdeaichat-watch.timer")
    service = os.path.join(sched_env.units, "kdeaichat-watch.service")
    watch = watch_store.add(PRICE, now=NOW)
    assert not os.path.exists(unit)                       # the feature is off
    assert watch_check.sync(True)["timer"] is True
    assert os.path.exists(unit) and "OnUnitActiveSec=15min" in open(unit).read()
    assert 'kde_ai_helper.py" watch_check' in open(service).read()
    assert "--user enable --now kdeaichat-watch.timer" in sched_env.calls()
    watch_store.update(watch["id"], {"enabled": False})   # nothing active
    assert not os.path.exists(unit) and not os.path.exists(service)
    watch_store.update(watch["id"], {"enabled": True})
    assert os.path.exists(unit)
    watch_check.sync(False)                               # switched off: the watch is kept
    assert not os.path.exists(unit) and len(watch_store.read()["watches"]) == 1
    watch_store.add(PRICE)
    assert not os.path.exists(unit)


def test_removing_the_last_watch_removes_the_timer(on):
    watch = watch_store.add(PRICE, now=NOW)
    assert os.path.exists(os.path.join(on.units, "kdeaichat-watch.timer"))
    watch_store.remove(watch["id"])
    assert not os.path.exists(os.path.join(on.units, "kdeaichat-watch.timer"))
    assert watch_timer.wanted(watch_store.read()) is False


def test_the_service_line_carries_no_address():
    text = watch_timer.service_text("/h/kde_ai_helper.py", "/usr/bin/python3")
    assert text.count("ExecStart=") == 1 and "http" not in text


def test_draft_is_taken_once(sched_env, capsys):
    watch_store.cmd_watch_draft_set({"draft": {"url": "https://x.example/", "kind": "appears", "needle": "hi", "junk": 1}})
    capsys.readouterr()
    watch_store.cmd_watch_draft_take({})
    assert json.loads(capsys.readouterr().out)["draft"] == {"url": "https://x.example/", "kind": "appears", "needle": "hi"}
    watch_store.cmd_watch_draft_take({})
    assert json.loads(capsys.readouterr().out)["draft"] is None


def test_check_command_answers_with_json(tmp_path, monkeypatch, capsys):
    """The command itself, as "Check now" and the timer run it."""
    monkeypatch.setattr(watch_check, "run_checks", lambda ident: {"ok": True, "checked": 1, "alerts": 0, "watches": []})
    watch_check.cmd_watch_check({"id": "w-1"})
    assert json.loads(capsys.readouterr().out) == {"ok": True, "checked": 1, "alerts": 0, "watches": []}
