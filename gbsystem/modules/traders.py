"""Trader tracker: follow other traders' trades and big-money positioning.

Drop files in data/traders/:
  <name>.csv   columns: time_utc,symbol,side,price[,volume,result]  (a signal
               provider export, Myfxbook history, a copy-trading log...)
COT positioning from the `cot-contrarian-detector` skill can be dropped as JSON
in data/skills/cot/. The panel shows recent trades and whether tracked traders
agree with today's Ready setups.
"""
from __future__ import annotations

import csv
import json
from datetime import datetime, timezone

from ..contract import side_name
from .base import Module, items, kv, table


def _side(text: str) -> int:
    t = str(text).strip().lower()
    return 1 if t in ("buy", "long", "1") else -1 if t in ("sell", "short", "-1") else 0


def _t(text: str) -> float | None:
    try:
        return datetime.fromisoformat(text.replace("Z", "+00:00")).timestamp()
    except (ValueError, AttributeError):
        return None


def _norm(sym: str) -> str:
    return "".join(ch for ch in sym.upper() if ch.isalnum())[:6]


class TradersModule(Module):
    key = "traders"
    title = "Trader tracker"

    def __init__(self, cfg, root):
        super().__init__(cfg, root)
        self.cache: dict = {}
        self.loaded_at = 0.0

    def load(self, ctx):
        trades, d = [], ctx.path(self.cfg.get("dir", "data/traders"))
        for f in sorted(d.glob("*.csv")) if d.exists() else []:
            with f.open(newline="", encoding="utf-8") as fh:
                for row in csv.DictReader(fh):
                    t = _t(row.get("time_utc") or row.get("time") or "")
                    s = _side(row.get("side", ""))
                    if t and s and row.get("symbol"):
                        trades.append({"trader": f.stem, "time": t, "symbol": row["symbol"].upper(), "side": s,
                                       "price": row.get("price", ""), "result": row.get("result", "")})
        cot = []
        cd = ctx.path(self.cfg.get("cot_drop_dir", "data/skills/cot"))
        for f in sorted(cd.glob("*.json")) if cd.exists() else []:
            try:
                data = json.loads(f.read_text(encoding="utf-8"))
                cot += data if isinstance(data, list) else data.get("markets") or data.get("results") or []
            except json.JSONDecodeError:
                pass
        self.cache = {"trades": sorted(trades, key=lambda x: -x["time"]), "cot": cot}
        self.loaded_at = ctx.now

    def update(self, ctx):
        if ctx.now - self.loaded_at > 60:
            self.load(ctx)
        trades = self.cache.get("trades", [])
        recent = [t for t in trades if ctx.now - t["time"] <= 3600 * float(self.cfg.get("lookback_hours", 48))]
        agree = []
        for r in ctx.outputs.get("scanner", {}).get("ready", []):
            same = [t for t in recent if _norm(t["symbol"]) == _norm(r.symbol)]
            pro = sum(1 for t in same if t["side"] == r.setup.side)
            con = len(same) - pro
            if same:
                agree.append({"text": f"{r.symbol} {side_name(r.setup.side)}: {pro} tracked trade(s) agree, {con} disagree",
                              "tone": "ok" if pro > con else "warn"})
        rows = [{"cells": [datetime.fromtimestamp(t["time"], timezone.utc).strftime("%m-%d %H:%M"), t["trader"], t["symbol"],
                           side_name(t["side"]), t["price"], t["result"]],
                 "tone": "buy" if t["side"] == 1 else "sell"} for t in recent[:20]]
        blocks = [kv([["Traders tracked", len({t['trader'] for t in trades}) or "none (add CSVs to data/traders)"],
                      ["Trades in window", len(recent)]]),
                  items(agree, "No overlap with current Ready setups"),
                  table(["Time UTC", "Trader", "Symbol", "Side", "Price", "Result"], rows, "No recent tracked trades")]
        cot = self.cache.get("cot", [])
        if cot:
            cot_rows = [{"cells": [c.get("market") or c.get("name", "?"), c.get("cot_index") or c.get("index", ""), c.get("signal") or c.get("classification", "")]}
                        for c in cot[:12]]
            blocks.append(table(["COT market", "Index", "Signal"], cot_rows))
        ctx.outputs[self.key] = {"agreement": agree}
        return self.panel("ok", f"{len(recent)} tracked trades in the last {self.cfg.get('lookback_hours', 48)} h", blocks)
