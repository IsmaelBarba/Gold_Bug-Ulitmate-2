"""Indicator options: the v2.50 Matrix options as GoldBug v2.51 reports them.

Shows each option (on/off, its setting, how many rows it is blocking now), the
currency breakout map, and which rows each option is holding back. The options
are switched on the chart (click the options bar); this panel only shows them.
"""
from __future__ import annotations

from ..contract import SETUP_BLOCKED, side_name
from .base import Module, items, table

# What the 6-year test (2020-26, 23 symbols, backtest/improve.py and backtest/lab) found, by option id.
TESTED = {
    0: ("helped", "Quality score: better than plain Matrix, but no edge over a coin flip once costs are in"),
    1: ("no gain", "Slot order made no difference"),
    2: ("helped a little", "Breakouts did worse while H4 was trending"),
    3: ("no gain", "Waiting for the side to hold did not help"),
    4: ("no gain", "Keeping only the strongest breakout did not help"),
    5: ("helped", "Currency map >= 4 was part of the best combination"),
    6: ("display", "Shows B = net Matrix breakouts per currency"),
    7: ("helped", "Closing on an opposite Matrix break helped every entry type"),
}
# The setup "brief" each blocking option writes, by option id (2 = regime, matched by prefix).
BRIEFS = {0: "Weak breakout", 1: "Slot order", 3: "Not held yet", 4: "Not the strongest", 5: "Currency map"}


def option_for_brief(brief: str):
    for k, b in BRIEFS.items():
        if brief == b:
            return k
    if brief.startswith("Trending ") or brief.startswith("Ranging "):
        return 2
    return None


class IndicatorOptionsModule(Module):
    key = "indicator_options"
    title = "Indicator options (v2.50)"

    def update(self, ctx):
        snap = ctx.snapshot
        if snap is None:
            return self.panel("idle", "Waiting for the indicator", [])
        raw = snap.raw or {}
        opts = (raw.get("options") or {}).get("items") or []
        version = raw.get("version", "?")
        if not opts:
            return self.panel("warn", f"Indicator {version} does not report its options",
                              [items([{"text": "Load GoldBug_Ultimate_2_v251.mq5 on the chart to see the v2.50 options here.",
                                       "tone": "warn"}])])
        names = {int(o.get("id", -1)): o.get("name", "") for o in opts}
        out = []
        for o in opts:
            k = int(o.get("id", -1))
            on = bool(o.get("on"))
            n = int(o.get("count", 0) or 0)
            verdict, note = TESTED.get(k, ("", ""))
            now = "-" if n < 0 else (f"{n} open trade{'s' if n != 1 else ''} against" if k == 7 else f"blocking {n}")
            tone = ("warn" if n > 0 else "ok") if on else "muted"
            if k == 7 and on and n > 0:
                tone = "sell"
            out.append({"cells": ["ON" if on else "off", o.get("name", ""), now, verdict, note], "tone": tone})
        blocked = []
        for r in snap.rows:
            if r.setup.state != SETUP_BLOCKED:
                continue
            k = option_for_brief(r.setup.brief or "")
            if k is None:
                continue
            q = r.quality
            blocked.append({"cells": [r.symbol, side_name(r.setup.side), names.get(k, BRIEFS.get(k, "")),
                                      "-" if q is None else f"{q:+.2f}", (r.setup.reason or "")[:110]],
                            "tone": "muted", "symbol": r.symbol})
        cmap = raw.get("currency_breakouts") or {}
        cmap_text = "   ".join(f"{c} {int(v):+d}" for c, v in sorted(cmap.items(), key=lambda kv_: -int(kv_[1])))
        on_count = sum(1 for o in opts if o.get("on"))
        preset = (raw.get("options") or {}).get("preset", "")
        summary = f"{on_count} of {len(opts)} on | {len(blocked)} rows held back | gates: {preset} | indicator {version}"
        blocks = [table(["State", "Option", "Now", "6-year test", "What it found"], out),
                  table(["Symbol", "Side", "Held back by", "Quality", "Why"], blocked, "No row is held back by a v2.50 option")]
        if cmap_text:
            blocks.append({"kind": "kv", "items": [["Currency breakouts (net Matrix, strongest first)", cmap_text]]})
        blocks.append(items([{"text": "Switch an option with its button on the chart's options bar; this panel follows within seconds.",
                              "tone": "muted"}]))
        ctx.outputs[self.key] = {"options": opts, "blocked": blocked}
        return self.panel("warn" if blocked else "ok", summary, blocks)
