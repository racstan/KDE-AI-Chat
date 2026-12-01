"""What a web-page watch looks for, and when it checks again. Pure functions, no I/O.

Three kinds (docs/watches.md):

- ``changed``: the page's text differs from the last check. The text is first cleaned: whitespace is
  collapsed and the noise that changes on every load (clock times, dates, "5 minutes ago", long numbers
  such as view counters or ids, 'Updated ...' lines) is removed, then a SHA-256 of what is left is
  compared. Only the hash is kept.
- ``below``: the first price-like number after the user's anchor text (or the first one on the page
  when there is no anchor) is lower than the threshold. Only that number is kept.
- ``appears``: the user's text is on the page (case-insensitive). Only yes/no is kept.

``evaluate`` returns the new state and the alert text (or None). An alert fires once per new state:
``alertKey`` remembers what was last reported and is cleared when the condition stops holding.
"""
import hashlib
import re
from typing import Any, Dict, Optional, Tuple

KINDS = ("changed", "below", "appears")
MIN_INTERVAL = 15          # minutes
MAX_INTERVAL = 24 * 60
MAX_BACKOFF = 24 * 60 * 60  # seconds
ANCHOR_WINDOW = 300         # characters after the anchor where the price is looked for

_NOISE = [
    re.compile(r"\b\d{4}-\d{2}-\d{2}(?:[T ]\d{2}:\d{2}(?::\d{2})?(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})?)?"),
    re.compile(r"\b\d{1,2}[./]\d{1,2}[./]\d{2,4}\b"),
    re.compile(r"\b\d{1,2}:\d{2}(?::\d{2})?\s?(?:[ap]\.?m\.?)?", re.I),
    re.compile(r"\b(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*,?\s", re.I),
    re.compile(r"\b(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\.?\s+\d{1,2}(?:st|nd|rd|th)?,?(?:\s+\d{4})?", re.I),
    re.compile(r"\b\d+\s+(?:second|minute|hour|day|week|month|year)s?\s+ago\b", re.I),
    re.compile(r"\b(?:updated|last modified|last updated|generated)\b[^\n]*", re.I),
    re.compile(r"\b\d{7,}\b"),
]
_PRICE = re.compile(r"(?<![\w.,])(\d{1,3}(?:[.,\s]\d{3})+(?:[.,]\d{1,2})?|\d+(?:[.,]\d{1,2})?)(?![\w])")


def normalize(text: str) -> str:
    """The text with the per-load noise removed and whitespace collapsed (the input of the hash)."""
    out = str(text or "").replace("\r", "")
    out = re.sub(r"\n*\[truncated\]\s*\Z", "", out)
    for pattern in _NOISE:
        out = pattern.sub(" ", out)
    return re.sub(r"\s+", " ", out).strip()


def page_hash(text: str) -> str:
    return hashlib.sha256(normalize(text).encode("utf-8")).hexdigest()[:32]


def parse_number(raw: str) -> Optional[float]:
    """'1,299.99', '1.299,99', '1 299', '79,99' and '80' as numbers; None when it is not one."""
    s = raw.strip().replace(" ", " ")
    s = re.sub(r"(?<=\d) (?=\d{3}(\D|$))", "", s)
    commas, dots = s.count(","), s.count(".")
    if commas and dots:
        decimal = "," if s.rfind(",") > s.rfind(".") else "."
        s = s.replace("." if decimal == "," else ",", "").replace(decimal, ".")
    elif commas or dots:
        mark = "," if commas else "."
        parts = s.split(mark)
        if len(parts) > 2 or (len(parts[-1]) == 3 and len(parts[0]) <= 3):
            s = "".join(parts)             # 1,299 / 1.299 / 1,299,000: thousands
        else:
            s = ".".join(parts)            # 79,99: decimals
    try:
        return float(s)
    except ValueError:
        return None


def find_price(text: str, anchor: str = "") -> Optional[float]:
    """The first price-like number after ``anchor`` (case-insensitive), or on the page without one."""
    body = re.sub(r"\s+", " ", str(text or ""))
    if anchor.strip():
        at = body.lower().find(re.sub(r"\s+", " ", anchor.strip()).lower())
        if at < 0:
            return None
        body = body[at + len(anchor.strip()):at + len(anchor.strip()) + ANCHOR_WINDOW]
    for match in _PRICE.finditer(body):
        value = parse_number(match.group(1))
        if value is not None:
            return value
    return None


def has_text(text: str, wanted: str) -> bool:
    flat = lambda s: re.sub(r"\s+", " ", str(s)).strip().lower()  # noqa: E731
    return flat(wanted) in flat(text)


def number_text(value: float) -> str:
    return ("%.2f" % value).rstrip("0").rstrip(".") if value != int(value) else str(int(value))


def evaluate(watch: Dict[str, Any], text: str) -> Tuple[Dict[str, Any], Optional[str]]:
    """(state changes for the watch, alert text or None) for a freshly fetched page.

    Keys of the state: ``lastValue`` (hash, price or yes/no), ``alertKey``, ``summary`` (one plain line for the list).
    """
    kind = watch.get("kind")
    key = watch.get("alertKey")
    if kind == "changed":
        digest = page_hash(text)
        first = watch.get("lastValue") in (None, "")
        alert = None if first or digest == watch.get("lastValue") else "The page has changed"
        return {"lastValue": digest, "alertKey": digest if alert else key,
                "summary": "Baseline saved" if first else ("Changed" if alert else "No change")}, alert
    if kind == "below":
        price = find_price(text, str(watch.get("anchor") or ""))
        limit = float(watch.get("threshold") or 0)
        if price is None:
            return {"lastValue": watch.get("lastValue"), "alertKey": key, "summary": "No price found",
                    "problem": "No price was found" + (" after “%s”" % watch["anchor"] if watch.get("anchor") else "")}, None
        shown = number_text(price)
        if price < limit:
            alert = "Price is now %s, below %s" % (shown, number_text(limit)) if key != shown else None
            return {"lastValue": price, "alertKey": shown, "summary": "Price %s, below %s" % (shown, number_text(limit))}, alert
        return {"lastValue": price, "alertKey": None, "summary": "Price %s, not below %s" % (shown, number_text(limit))}, None
    if kind == "appears":
        present = has_text(text, str(watch.get("needle") or ""))
        if present:
            alert = "“%s” is now on the page" % watch.get("needle") if key != "present" else None
            return {"lastValue": True, "alertKey": "present", "summary": "Text is on the page"}, alert
        return {"lastValue": False, "alertKey": None, "summary": "Text is not on the page"}, None
    raise ValueError("unknown kind")


def next_delay(interval_minutes: int, failures: int) -> int:
    """Seconds until the next check: the interval, doubled for each failure in a row, at most 24 hours."""
    return min(int(interval_minutes) * 60 * 2 ** min(max(failures, 0), 12), MAX_BACKOFF)
