"""Chart scanning: every symbol the indicator watches, best setups first."""
from __future__ import annotations

from ..contract import SETUP_CONFIRMED, SETUP_LABELS, SETUP_RANK, side_name
from .base import Module, items, table


def arrows(dirs: list[int]) -> str:
    return "".join("▲" if d == 1 else "▼" if d == -1 else "·" for d in dirs)


def matrix_text(pct) -> str:
    if not pct:
        return "-"
    return " ".join("-" if v is None else f"{v:+.0f}" for v in pct)


class ScannerModule(Module):
    key = "scanner"
    title = "Chart scanner"

    def __init__(self, cfg, root):
        super().__init__(cfg, root)
        self.seen_ready: dict[str, int] = {}

    def update(self, ctx):
        snap = ctx.snapshot
        if snap is None:
            return self.panel("idle", "Waiting for the indicator", [items([{"text": p, "tone": "warn"} for p in ctx.problems])])
        show = set(self.cfg.get("show_states", [1, 2, 3, 4]))
        rows = sorted((r for r in snap.rows if r.setup.state in show),
                      key=lambda r: (-SETUP_RANK.get(r.setup.state, 0), -abs(sum(v or 0 for v in (r.matrix_pct or [])))))
        rows = rows[: int(self.cfg.get("max_rows", 40))]
        ready = [r for r in snap.rows if r.setup.state == SETUP_CONFIRMED]
        for r in ready:
            key = f"{r.symbol}:{r.setup.side}:{r.setup.event}"
            if self.seen_ready.get(r.symbol) != hash(key):
                self.seen_ready[r.symbol] = hash(key)
                ctx.notify(f"{r.symbol} {side_name(r.setup.side)} is Ready ({r.setup.trigger})", "alert", self.key, key)
        for sym in list(self.seen_ready):
            if not any(r.symbol == sym for r in ready):
                del self.seen_ready[sym]
        ctx.outputs[self.key] = {"ready": ready, "rows": snap.rows}
        out = []
        for r in rows:
            s = r.setup
            tone = ("buy" if s.side == 1 else "sell") if s.state == SETUP_CONFIRMED else "warn" if s.state == 4 else "muted" if s.state <= 1 else ""
            age = int((snap.server_time - s.since) / 60) if s.since else None
            out.append({"cells": [r.symbol, side_name(s.side), s.label or SETUP_LABELS.get(s.state, ""),
                                  matrix_text(r.matrix_pct), arrows(r.lock_directions),
                                  f"{age} min" if age is not None and age >= 0 else "-", s.reason[:90]],
                        "tone": tone, "symbol": r.symbol})
        summary = f"{len(ready)} ready, {sum(1 for r in snap.rows if r.setup.state == 2)} preview, {len(snap.rows)} symbols | {snap.profile}"
        return self.panel("alert" if ready else "ok", summary,
                          [table(["Symbol", "Side", "Status", "Matrix %", "Time Locks", "In state", "Why"], out, "No setups in the chosen states")])
