"""The price list: what a model costs per million tokens, so a reply that reported no cost can get an estimate.

Prices are dollars per million tokens: ``{"input": n, "output": n, "cacheRead": n or absent, "cacheWrite": n or absent}``.
Three sources, highest priority first (no price is built into the code):

  1. the user's own prices (the ``spendingPricesJson`` setting, passed in by the widget: model id -> price);
  2. ``<data>/kdeaichat/prices.json``, written only by ``prices_update`` (the "Update prices" button), which reads
     OpenRouter's public model list (no key) and never runs by itself;
  3. OpenCode's cache ``~/.cache/opencode/models.json`` (models.dev data), read only, when it exists.

A model is matched case-insensitively: the exact id, then the part after the last "/" (so "gpt-5" finds
"openai/gpt-5" and the other way round). Nothing fuzzier. The first source that knows the model wins.

  prices_update  {}  -> {"type": "prices_updated", "count", "updatedAt"} or {"type": "prices_error", "error"}
  prices_status  {}  -> {"type": "prices_status", "updatedAt" (ms or null), "fileCount", "opencodeCount"}

``KDEAICHAT_PRICES_FILE`` and ``KDEAICHAT_OPENCODE_MODELS`` replace the two file paths (tests, dev runs).
"""
import json
import math
import os
import time
import urllib.request
from typing import Any, Dict, List, Optional

from kdeaichat import chats, http_safe
from kdeaichat.common import atomic_write_json, ensure_private_dir

OPENROUTER_URL = "https://openrouter.ai/api/v1/models"
FETCH_TIMEOUT = 20
MAX_DOWNLOAD = 20 * 1024 * 1024
MAX_PRICE = 1e6  # dollars per million tokens: anything above is a typo
FIELDS = ("input", "output", "cacheRead", "cacheWrite")
PER_TOKEN = (("input", "prompt"), ("output", "completion"), ("cacheRead", "input_cache_read"),
             ("cacheWrite", "input_cache_write"))
OPENCODE = (("input", "input"), ("output", "output"), ("cacheRead", "cache_read"), ("cacheWrite", "cache_write"))

Price = Dict[str, float]


def prices_path() -> str:
    return os.environ.get("KDEAICHAT_PRICES_FILE") or os.path.join(chats.data_root(), "prices.json")


def opencode_path() -> str:
    override = os.environ.get("KDEAICHAT_OPENCODE_MODELS")
    if override:
        return override
    cache = os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache")
    return os.path.join(cache, "opencode", "models.json")


def _number(value: Any) -> Optional[float]:
    if isinstance(value, str):
        try:
            value = float(value)
        except ValueError:
            return None
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
        return None
    return float(value) if 0 <= value <= MAX_PRICE else None


def clean_price(raw: Any) -> Optional[Price]:
    """A price with at least input and output, each a number in range; the optional ones only when valid."""
    if not isinstance(raw, dict):
        return None
    price: Price = {}
    for name in FIELDS:
        number = _number(raw.get(name))
        if number is not None:
            price[name] = number
    return price if "input" in price and "output" in price else None


def clean_table(raw: Any) -> Dict[str, Price]:
    """model id -> price, ids lower-cased; entries that are not usable are dropped."""
    table: Dict[str, Price] = {}
    if isinstance(raw, dict):
        for model, value in raw.items():
            price = clean_price(value)
            if isinstance(model, str) and model.strip() and price:
                table[model.strip().lower()] = price
    return table


def _tail(model: str) -> str:
    return model.rsplit("/", 1)[-1]


class Source:
    """One price table with the lookups: the exact id, then the part after the last "/" (either side)."""

    def __init__(self, table: Dict[str, Price]) -> None:
        self.table = table
        self.by_tail: Dict[str, Price] = {}
        for key in sorted(table):
            self.by_tail.setdefault(_tail(key), table[key])

    def find(self, model: str) -> Optional[Price]:
        tail = _tail(model)
        return self.table.get(model) or self.table.get(tail) or self.by_tail.get(tail)


def from_openrouter(data: Any) -> Dict[str, Price]:
    """OpenRouter's /models answer to a table in dollars per million tokens (it lists dollars per token as text)."""
    table: Dict[str, Price] = {}
    for item in (data.get("data") if isinstance(data, dict) else None) or []:
        pricing = item.get("pricing") if isinstance(item, dict) else None
        model = item.get("id") if isinstance(item, dict) else None
        if not isinstance(pricing, dict) or not isinstance(model, str) or not model:
            continue
        raw: Dict[str, Any] = {}
        for name, key in PER_TOKEN:
            number = _number(pricing.get(key))
            if number is not None:
                raw[name] = round(number * 1e6, 6)
        price = clean_price(raw)
        if price:
            table[model] = price
    return table


def from_opencode(data: Any) -> Dict[str, Price]:
    """models.dev data (provider -> models -> {cost}) as one table. A model listed twice keeps the first (sorted)."""
    table: Dict[str, Price] = {}
    if not isinstance(data, dict):
        return table
    for provider in sorted(k for k in data if isinstance(k, str)):
        models = data[provider].get("models") if isinstance(data[provider], dict) else None
        if not isinstance(models, dict):
            continue
        for model in sorted(k for k in models if isinstance(k, str)):
            cost = models[model].get("cost") if isinstance(models[model], dict) else None
            price = clean_price({name: cost.get(key) for name, key in OPENCODE}) if isinstance(cost, dict) else None
            if price:
                table.setdefault(model.lower(), price)
    return table


def _read_json(path: str) -> Any:
    try:
        if os.path.getsize(path) > MAX_DOWNLOAD:
            return None
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def read_file() -> Dict[str, Any]:
    data = _read_json(prices_path())
    return data if isinstance(data, dict) else {}


class Pricer:
    """Looks a model's price up in the three sources and estimates a reply's cost."""

    def __init__(self, user: Any = None) -> None:
        if isinstance(user, str):
            try:
                user = json.loads(user)
            except ValueError:
                user = None
        self.sources: List[Source] = [Source(clean_table(user)),
                                      Source(clean_table(read_file().get("models"))),
                                      Source(from_opencode(_read_json(opencode_path())))]
        self.cache: Dict[str, Optional[Price]] = {}

    def price(self, model: str) -> Optional[Price]:
        key = str(model or "").strip().lower()
        if not key:
            return None
        if key not in self.cache:
            self.cache[key] = next((p for p in (s.find(key) for s in self.sources) if p), None)
        return self.cache[key]

    def estimate(self, row: Dict[str, Any]) -> Optional[float]:
        """Dollars for one logged reply, or None without a price. ``input`` includes ``cacheRead``; a model
        without a cache price is charged the input price for its cached part."""
        price = self.price(row.get("model", ""))
        if price is None:
            return None
        cached = min(row.get("cacheRead", 0), row["input"])
        cache_price = price.get("cacheRead", price["input"])
        return ((row["input"] - cached) * price["input"] + cached * cache_price + row["output"] * price["output"]) / 1e6


def _fetch(url: str) -> bytes:
    request = urllib.request.Request(url, headers={"Accept": "application/json", "User-Agent": "kdeaichat"})
    with http_safe.urlopen(request, timeout=FETCH_TIMEOUT) as response:
        data = response.read(MAX_DOWNLOAD + 1)
    if len(data) > MAX_DOWNLOAD:
        raise ValueError("the price list is too big")
    return data


def update_prices() -> Dict[str, Any]:
    """Fetches OpenRouter's list and writes the price file atomically. Raises ValueError/OSError on failure."""
    table = from_openrouter(json.loads(_fetch(OPENROUTER_URL).decode("utf-8")))
    if not table:
        raise ValueError("the list had no prices")
    now = int(time.time() * 1000)
    path = prices_path()
    ensure_private_dir(os.path.dirname(path))
    atomic_write_json(path, {"updatedAt": now, "source": "openrouter", "models": table})
    return {"type": "prices_updated", "count": len(table), "updatedAt": now}


def status() -> Dict[str, Any]:
    data = read_file()
    stamp = data.get("updatedAt")
    ok = isinstance(stamp, (int, float)) and not isinstance(stamp, bool) and math.isfinite(stamp)
    return {"type": "prices_status", "updatedAt": int(stamp) if ok else None,
            "fileCount": len(clean_table(data.get("models"))),
            "opencodeCount": len(from_opencode(_read_json(opencode_path())))}


def cmd_prices_update(payload: Dict[str, Any]) -> None:
    try:
        reply = update_prices()
    except (ValueError, OSError) as error:  # URLError is an OSError; bad JSON is a ValueError
        reply = {"type": "prices_error", "error": "Could not update the prices: %s" % str(error)[:200]}
    print(json.dumps(reply), flush=True)


def cmd_prices_status(payload: Dict[str, Any]) -> None:
    print(json.dumps(status()), flush=True)


COMMANDS = {"prices_update": cmd_prices_update, "prices_status": cmd_prices_status}
