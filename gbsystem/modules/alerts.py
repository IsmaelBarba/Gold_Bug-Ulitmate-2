"""Price alerts you set from the dashboard, plus the feed of every system alert."""
from __future__ import annotations

import time
import uuid

from .base import Module, form, items, load_json, save_json, table


class AlertsModule(Module):
    key = "alerts"
    title = "Price alerts"

    def __init__(self, cfg, root):
        super().__init__(cfg, root)
        self.path = root / cfg.get("file", "data/alerts.json")
        self.alerts = load_json(self.path, [])

    def update(self, ctx):
        snap = ctx.snapshot
        changed = False
        for a in self.alerts:
            if a.get("fired") or snap is None:
                continue
            r = snap.row(a["symbol"])
            px = r.mid if r else None
            if px is None:
                continue
            hit = px >= a["price"] if a["op"] == "above" else px <= a["price"]
            if hit:
                a["fired"] = time.time()
                changed = True
                ctx.notify(f"{a['symbol']} {a['op']} {a['price']} (now {px}) {a.get('note', '')}".strip(), "alert", self.key, a["id"])
        if changed:
            save_json(self.path, self.alerts)
        symbols = sorted(r.symbol for r in snap.rows) if snap else []
        rows = []
        for a in self.alerts:
            r = snap.row(a["symbol"]) if snap else None
            rows.append({"cells": [a["symbol"], a["op"], a["price"], r.mid if r else "-", a.get("note", ""), "fired" if a.get("fired") else "armed"],
                         "tone": "warn" if a.get("fired") else "",
                         "actions": [{"label": "Delete", "module": self.key, "action": "delete", "payload": {"id": a["id"]}}]})
        history = ctx.outputs.get("_alert_history", [])
        armed = sum(1 for a in self.alerts if not a.get("fired"))
        return self.panel("alert" if any(a.get("fired") for a in self.alerts) else "ok", f"{armed} armed", [
            form("add", [{"name": "symbol", "label": "Symbol", "type": "select", "options": symbols},
                         {"name": "op", "label": "When", "type": "select", "options": ["above", "below"]},
                         {"name": "price", "label": "Price", "type": "number"},
                         {"name": "note", "label": "Note", "type": "text"}], "Add alert"),
            table(["Symbol", "When", "Price", "Now", "Note", "State"], rows, "No price alerts"),
            items(history[:15], "No system alerts yet"),
        ])

    def handle(self, ctx, action, payload):
        if action == "add":
            try:
                price = float(payload.get("price"))
            except (TypeError, ValueError):
                return {"ok": False, "message": "Price must be a number"}
            if payload.get("op") not in ("above", "below") or not payload.get("symbol"):
                return {"ok": False, "message": "Pick a symbol and above/below"}
            self.alerts.append({"id": uuid.uuid4().hex[:8], "symbol": payload["symbol"], "op": payload["op"],
                                "price": price, "note": str(payload.get("note", ""))[:80], "created": time.time()})
            save_json(self.path, self.alerts)
            return {"ok": True, "message": "Alert added"}
        if action == "delete":
            self.alerts = [a for a in self.alerts if a["id"] != payload.get("id")]
            save_json(self.path, self.alerts)
            return {"ok": True, "message": "Alert deleted"}
        return super().handle(ctx, action, payload)
