"""B% Currency Strength meter (BStrength_Meter, drawn by GoldBug v2.51) on the web dashboard.

Each pair's Matrix B% per timeframe; a currency is the average over its 7 pairs
(sign flipped as quote). Ranked strongest first, top N green, bottom N red, plus
the pairs whose base is in the top N and quote in the bottom N (or the mirror).
Display only: nothing here gates a trade.
"""
from __future__ import annotations

from .base import Module, items, table

ARROW = {1: "▲", -1: "▼", 0: "·"}


def num(v) -> str:
    return "n/a" if v is None else f"{v:+.0f}"


class CurrencyMeterModule(Module):
    key = "currency_meter"
    title = "B% Currency Strength"

    def update(self, ctx):
        snap = ctx.snapshot
        if snap is None:
            return self.panel("idle", "Waiting for the indicator", [])
        bsm = (snap.raw or {}).get("bstrength") or {}
        cur = bsm.get("currencies") or {}
        if not cur:
            return self.panel("warn", "No B% reading yet",
                              [items([{"text": "GoldBug v2.51 sends the B% meter once its 28 pairs have loaded.", "tone": "warn"}])])
        frames = bsm.get("frames") or ["M15", "H1", "H4"]
        top_n = int(bsm.get("top_n", 3) or 3)
        ranked = sorted(cur.items(), key=lambda kv: (kv[1].get("rank") or 99))
        valid = sum(1 for _, v in ranked if v.get("rank"))
        rows = []
        for ccy, v in ranked:
            r = int(v.get("rank") or 0)
            tone = "buy" if 0 < r <= top_n else "sell" if r and valid >= 2 * top_n and r > valid - top_n else ""
            fr = list(v.get("frames") or [])
            rows.append({"cells": [str(r) if r else "-", ccy, f"{num(v.get('combined'))} {ARROW.get(int(v.get('move') or 0), '')}"]
                         + [num(fr[i] if i < len(fr) else None) for i in range(len(frames))], "tone": tone})
        best = bsm.get("best") or []
        pairs = [{"text": f"{'BUY' if b.get('side') == 1 else 'SELL'} {b.get('pair')}  (gap {b.get('spread', 0):.0f})",
                  "tone": "buy" if b.get("side") == 1 else "sell"} for b in best]
        strong = ranked[0][0] if ranked and ranked[0][1].get("rank") else "-"
        weak = next((c for c, v in reversed(ranked) if v.get("rank")), "-")
        summary = f"strongest {strong}, weakest {weak} | pairs {bsm.get('pairs_found', '?')}/28"
        ctx.outputs[self.key] = {"ranked": [c for c, _ in ranked], "best": best}
        return self.panel("ok", summary,
                          [table(["#", "CCY", "Combined"] + frames, rows),
                           items(pairs, f"No pair has its base in the top {top_n} and quote in the bottom {top_n}")])
