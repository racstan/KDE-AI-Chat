"""Tool permissions for background tasks: the same rules as chat/ToolRules.js decide() (Settings › Tools ›
Tool permissions). toolsAlwaysAllowed lists the tools allowed in all chats; toolRulesJson holds
{"deny": [names], "projects": {projectId: {"allow": [names], "deny": [names]}}}. Order: the project's rule,
then "never" for all chats, then "always" for all chats, else ask."""
import json
from typing import Any, Dict, List

MAX_NAMES = 500


def _names(value: Any) -> List[str]:
    out: List[str] = []
    for item in value if isinstance(value, list) else []:
        name = item.strip() if isinstance(item, str) else ""
        if name and name not in out and len(out) < MAX_NAMES:
            out.append(name)
    return out


def _json(text: Any, fallback: Any) -> Any:
    try:
        value = json.loads(str(text or ""))
    except ValueError:
        return fallback
    return fallback if value is None else value


def parse(config: Dict[str, Any]) -> Dict[str, Any]:
    raw = _json(config.get("toolRulesJson"), {})
    raw = raw if isinstance(raw, dict) else {}
    projects: Dict[str, Dict[str, List[str]]] = {}
    for pid, rules in (raw.get("projects") if isinstance(raw.get("projects"), dict) else {}).items():
        rules = rules if isinstance(rules, dict) else {}
        allow = _names(rules.get("allow"))
        deny = [n for n in _names(rules.get("deny")) if n not in allow]
        if pid and (allow or deny):
            projects[pid] = {"allow": allow, "deny": deny}
    allow_all = _names(_json(config.get("toolsAlwaysAllowed"), []))
    return {"allow": allow_all, "deny": [n for n in _names(raw.get("deny")) if n not in allow_all], "projects": projects}


def decide(rules: Dict[str, Any], project_id: str, name: str) -> str:
    """"allow", "deny" or "ask" for a tool in a chat of project project_id ("" = none)."""
    project = rules["projects"].get(project_id) if project_id else None
    if project and name in project["deny"]:
        return "deny"
    if project and name in project["allow"]:
        return "allow"
    if name in rules["deny"]:
        return "deny"
    return "allow" if name in rules["allow"] else "ask"
