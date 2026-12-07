from __future__ import annotations

import json
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Optional

from ..contract import Account, Snapshot


@dataclass
class Context:
    """Everything a module may look at during one engine cycle."""
    root: Path
    config: dict
    adapter: Any
    snapshot: Optional[Snapshot] = None
    account: Optional[Account] = None
    problems: list[str] = field(default_factory=list)
    now: float = field(default_factory=time.time)
    outputs: dict[str, Any] = field(default_factory=dict)  # module key -> data shared with later modules
    notifications: list[dict] = field(default_factory=list)

    def notify(self, text: str, level: str = "info", source: str = "", key: str = "") -> None:
        """Raise an alert. `key` de-duplicates: the same key fires once."""
        self.notifications.append({"text": text, "level": level, "source": source, "key": key or text, "time": self.now})

    def path(self, rel: str) -> Path:
        p = Path(rel)
        return p if p.is_absolute() else self.root / p


def kv(items: list) -> dict:
    """items: [label, value] or [label, value, tone]."""
    return {"kind": "kv", "items": items}


def table(columns: list[str], rows: list[dict], empty: str = "Nothing to show") -> dict:
    """rows: {"cells": [...], "tone": "buy|sell|warn|ok|muted", "actions": [{"label", "action", "payload"}]}"""
    return {"kind": "table", "columns": columns, "rows": rows, "empty": empty}


def items(entries: list[dict], empty: str = "Nothing yet") -> dict:
    """entries: {"text", "tone", "time"}"""
    return {"kind": "list", "items": entries, "empty": empty}


def form(action: str, fields: list[dict], submit: str) -> dict:
    """fields: {"name", "label", "type": text|number|select, "options": [...]}"""
    return {"kind": "form", "action": action, "fields": fields, "submit": submit}


def load_json(path: Path, default):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (FileNotFoundError, json.JSONDecodeError):
        return default


def save_json(path: Path, data) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(data, indent=2, default=str), encoding="utf-8")
    tmp.replace(path)


class Module:
    key = "base"
    title = "Module"

    def __init__(self, cfg: dict, root: Path):
        self.cfg = cfg or {}
        self.root = root
        self.enabled = self.cfg.get("enabled", True)

    def update(self, ctx: Context) -> dict:
        """Return a panel: {"status", "summary", "blocks": [...]} and optionally publish to ctx.outputs."""
        raise NotImplementedError

    def handle(self, ctx: Context, action: str, payload: dict) -> dict:
        """Dashboard button / form handler. Return {"ok": bool, "message": str}."""
        return {"ok": False, "message": f"{self.key} has no action {action!r}"}

    def panel(self, status: str, summary: str, blocks: list[dict]) -> dict:
        return {"key": self.key, "title": self.title, "status": status, "summary": summary, "blocks": blocks}
