"""News monitor: high-impact economic events and per-symbol blackout windows.

Sources (all optional, merged):
  * JSON calendar feeds in the ForexFactory weekly format (config `feeds`)
  * a manual CSV you keep: time_utc,currency,impact,title
  * JSON dropped by the fxmacrodata-calendar / economic-calendar-fetcher skills
"""
from __future__ import annotations

import csv
import json
import time
import urllib.request
from datetime import datetime, timezone

from ..contract import exposure_currencies
from .base import Module, items, kv, table


def parse_time(text: str) -> float | None:
    if not text:
        return None
    try:
        return datetime.fromisoformat(text.replace("Z", "+00:00")).timestamp()
    except ValueError:
        return None


def normalize(raw: dict) -> dict | None:
    """Accept FF feed rows, skill output rows and manual rows."""
    t = parse_time(raw.get("date") or raw.get("time_utc") or raw.get("datetime") or raw.get("release_time") or "")
    cur = (raw.get("country") or raw.get("currency") or "").upper()
    if t is None or not cur:
        return None
    impact = str(raw.get("impact") or raw.get("tier") or "").strip()
    impact = {"1": "High", "3": "High", "high": "High", "2": "Medium", "medium": "Medium"}.get(impact.lower(), impact.title() or "Low")
    return {"time": t, "currency": cur, "impact": impact, "title": raw.get("title") or raw.get("event") or raw.get("name") or "",
            "forecast": raw.get("forecast", ""), "previous": raw.get("previous", "")}


class NewsModule(Module):
    key = "news"
    title = "News monitor"

    def __init__(self, cfg, root):
        super().__init__(cfg, root)
        self.events: list[dict] = []
        self.fetched_at = 0.0
        self.errors: list[str] = []

    def refresh(self, ctx):
        events, errors = [], []
        for url in self.cfg.get("feeds", []):
            try:
                req = urllib.request.Request(url, headers={"User-Agent": "gbsystem/0.1"})
                with urllib.request.urlopen(req, timeout=15) as resp:
                    events += [e for e in map(normalize, json.loads(resp.read().decode("utf-8"))) if e]
            except Exception as exc:  # network is optional
                errors.append(f"Feed unavailable ({type(exc).__name__}); using cached / manual events")
        manual = ctx.path(self.cfg.get("manual_file", "data/news_manual.csv"))
        if manual.exists():
            with manual.open(newline="", encoding="utf-8") as fh:
                events += [e for e in map(normalize, csv.DictReader(fh)) if e]
        drop = ctx.path(self.cfg.get("skill_drop_dir", "data/skills/calendar"))
        for f in sorted(drop.glob("*.json")) if drop.exists() else []:
            try:
                data = json.loads(f.read_text(encoding="utf-8"))
                rows = data if isinstance(data, list) else data.get("events") or data.get("data") or []
                events += [e for e in map(normalize, rows) if e]
            except (json.JSONDecodeError, AttributeError):
                errors.append(f"Could not read {f.name}")
        seen, unique = set(), []
        for e in sorted(events, key=lambda e: e["time"]):
            k = (round(e["time"]), e["currency"], e["title"])
            if k not in seen:
                seen.add(k)
                unique.append(e)
        if unique or not self.events:
            self.events = unique
        self.errors = errors
        self.fetched_at = time.time()

    def update(self, ctx):
        if time.time() - self.fetched_at > 60 * float(self.cfg.get("refresh_min", 60)):
            self.refresh(ctx)
        before = 60 * float(self.cfg.get("blackout_before_min", 30))
        after = 60 * float(self.cfg.get("blackout_after_min", 15))
        impacts = set(self.cfg.get("impacts", ["High"]))
        horizon = ctx.now + 3600 * float(self.cfg.get("lookahead_hours", 36))
        relevant = [e for e in self.events if e["impact"] in impacts and ctx.now - after <= e["time"] <= horizon]
        # Blackouts per symbol on the scanner
        blocked: dict[str, str] = {}
        symbols = [r.symbol for r in ctx.snapshot.rows] if ctx.snapshot else []
        for e in relevant:
            if e["time"] - before <= ctx.now <= e["time"] + after:
                for sym in symbols:
                    if e["currency"] in exposure_currencies(sym):
                        blocked.setdefault(sym, f"{e['currency']} {e['title']}")
                ctx.notify(f"News blackout: {e['currency']} {e['title']}", "warn", self.key, f"news:{e['time']}:{e['title']}")
        ctx.outputs[self.key] = {"blocked": blocked, "events": relevant,
                                 "recent": [e for e in self.events if e["impact"] in impacts and ctx.now - 3600 <= e["time"] <= ctx.now]}
        rows = []
        for e in relevant[:25]:
            mins = int((e["time"] - ctx.now) / 60)
            when = f"in {mins // 60}h {mins % 60:02d}m" if mins >= 0 else f"{-mins} min ago"
            hot = e["time"] - before <= ctx.now <= e["time"] + after
            rows.append({"cells": [when, e["currency"], e["impact"], e["title"], e["forecast"], e["previous"]],
                         "tone": "warn" if hot else ""})
        blocks = [kv([["Blackout now", ", ".join(sorted(blocked)) or "none", "warn" if blocked else "ok"]]),
                  table(["When", "Ccy", "Impact", "Event", "Fcst", "Prev"], rows, "No high-impact events in range")]
        if self.errors:
            blocks.append(items([{"text": e, "tone": "muted"} for e in self.errors]))
        nxt = relevant[0] if relevant else None
        summary = f"Next: {nxt['currency']} {nxt['title']}" if nxt else "No high-impact events ahead"
        return self.panel("warn" if blocked else "ok", summary, blocks)
