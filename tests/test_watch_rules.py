"""Web-page watches: what each kind looks for, the noise it ignores and the back-off (watch_rules.py)."""
import pytest

from kdeaichat import watch_rules as rules

PAGE = "Shop\n\nWidget Pro\n\nPrice: $89.99\n\nUpdated 2026-12-01 10:15\n\nIn stock soon. 3 minutes ago: 1234567 views"


def test_changed_ignores_whitespace_and_noise():
    a = rules.page_hash("Hello   world\nUpdated 10:15\nSeen 5 minutes ago, 12345678 views, on 2026-12-01")
    b = rules.page_hash("Hello world\n\nUpdated 11:47\nSeen 9 minutes ago, 87654321 views, on 2026-12-02")
    assert a == b
    assert rules.page_hash("Hello world") != rules.page_hash("Hello there")


def test_changed_first_check_is_a_baseline_then_alerts_once():
    watch = {"kind": "changed"}
    state, alert = rules.evaluate(watch, "one")
    assert alert is None and state["lastValue"]
    watch.update(state)
    assert rules.evaluate(watch, "one")[1] is None
    state, alert = rules.evaluate(watch, "two")
    assert alert == "The page has changed"
    watch.update(state)
    assert rules.evaluate(watch, "two")[1] is None   # the same new state is not reported again


@pytest.mark.parametrize("raw,value", [("1,299.99", 1299.99), ("1.299,99", 1299.99), ("79,99", 79.99), ("80", 80.0),
                                       ("1,299", 1299.0), ("1 299,50", 1299.5), ("0.99", 0.99)])
def test_parse_number(raw, value):
    assert rules.parse_number(raw) == value


def test_find_price_uses_the_anchor_or_the_first_number():
    assert rules.find_price(PAGE) == 89.99
    assert rules.find_price("Was $120.00 now $79.99", "now") == 79.99
    assert rules.find_price("Was $120.00 now $79.99", "NOW") == 79.99
    assert rules.find_price("no numbers here") is None
    assert rules.find_price("Price: $5", "missing anchor") is None


def test_below_alerts_once_per_new_price_and_resets_when_it_rises():
    watch = {"kind": "below", "anchor": "Price", "threshold": 80}
    state, alert = rules.evaluate(watch, "Price: $89.99")
    assert alert is None and state["lastValue"] == 89.99
    watch.update(state)
    state, alert = rules.evaluate(watch, "Price: $79.99")
    assert alert == "Price is now 79.99, below 80"
    watch.update(state)
    assert rules.evaluate(watch, "Price: $79.99")[1] is None
    state, alert = rules.evaluate(watch, "Price: $70")
    assert alert == "Price is now 70, below 80"
    watch.update(state)
    watch.update(rules.evaluate(watch, "Price: $95")[0])
    assert watch["alertKey"] is None
    assert rules.evaluate(watch, "Price: $70")[1] == "Price is now 70, below 80"


def test_below_without_a_price_is_a_problem_not_an_alert():
    state, alert = rules.evaluate({"kind": "below", "anchor": "Price", "threshold": 80}, "Sold out")
    assert alert is None and "No price was found after “Price”" in state["problem"]


def test_appears_is_case_insensitive_and_alerts_on_the_way_in():
    watch = {"kind": "appears", "needle": "in stock"}
    state, alert = rules.evaluate(watch, "Currently OUT of stock")
    assert alert is None and state["lastValue"] is False
    watch.update(state)
    state, alert = rules.evaluate(watch, "Now IN   Stock!")
    assert alert == "“in stock” is now on the page"
    watch.update(state)
    assert rules.evaluate(watch, "in stock")[1] is None
    watch.update(rules.evaluate(watch, "gone")[0])
    assert rules.evaluate(watch, "in stock")[1] is not None


def test_backoff_doubles_and_caps_at_a_day():
    assert rules.next_delay(15, 0) == 900
    assert rules.next_delay(15, 1) == 1800
    assert rules.next_delay(15, 3) == 7200
    assert rules.next_delay(60, 10) == 86400
    assert rules.next_delay(1440, 0) == 86400
    assert rules.next_delay(15, 999) == 86400
