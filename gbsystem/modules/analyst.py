"""Learning analyst: builds the trade journal from MT5 deals and finds patterns.

The journal stores each trade's initial risk (first stop seen) so results can be
read in R. It also exports CSV/JSON that the Claude Trading Skills
`trade-performance-coach`, `weekly-performance-digest` and `signal-postmortem`
can analyse (see docs/SKILLS.md).
"""
from __future__ import annotations

import csv
import json
from collections import defaultdict
from datetime import datetime, timezone

from .base import Module, kv, load_json, save_json, table


def build_trades(deals: list[dict]) -> list[dict]:
    """Group MT5 deals by position id into round-trip trades (closed only)."""
    by_pos: dict[int, list[dict]] = defaultdict(list)
    for d in deals:
        if d.get("type") in (0, 1):
            by_pos[int(d.get("position", 0))].append(d)
    trades = []
    for pid, ds in by_pos.items():
        ins = [d for d in ds if d.get("entry") == 0]
        outs = [d for d in ds if d.get("entry") in (1, 3)]
        if not ins or not outs:
            continue
        first = min(ins, key=lambda d: d["time"])
        vol_in = sum(d["volume"] for d in ins) or 1
        trades.append({
            "position": pid, "symbol": first["symbol"], "side": 1 if first["type"] == 0 else -1,
            "open_time": first["time"], "close_time": max(d["time"] for d in outs),
            "open_price": sum(d["price"] * d["volume"] for d in ins) / vol_in,
            "close_price": sum(d["price"] * d["volume"] for d in outs) / (sum(d["volume"] for d in outs) or 1),
            "volume": vol_in, "magic": first.get("magic", 0), "comment": first.get("comment", ""),
            "pnl": round(sum(d.get("profit", 0) + d.get("commission", 0) + d.get("swap", 0) for d in ds), 2),
        })
    return sorted(trades, key=lambda t: t["close_time"])


def stats(trades: list[dict]) -> dict:
    n = len(trades)
    if not n:
        return {"trades": 0}
    wins = [t for t in trades if t["pnl"] > 0]
    losses = [t for t in trades if t["pnl"] <= 0]
    gross_win, gross_loss = sum(t["pnl"] for t in wins), -sum(t["pnl"] for t in losses)
    rs = [t["r"] for t in trades if t.get("r") is not None]
    streak = worst = 0
    for t in trades:
        streak = streak + 1 if t["pnl"] <= 0 else 0
        worst = max(worst, streak)
    return {"trades": n, "win_rate": len(wins) / n, "net": round(gross_win - gross_loss, 2),
            "profit_factor": round(gross_win / gross_loss, 2) if gross_loss else None,
            "avg_win": round(gross_win / len(wins), 2) if wins else 0, "avg_loss": round(gross_loss / len(losses), 2) if losses else 0,
            "expectancy_r": round(sum(rs) / len(rs), 2) if rs else None, "worst_streak": worst, "current_streak": streak}


class AnalystModule(Module):
    key = "analyst"
    title = "Learning analyst"

    def __init__(self, cfg, root):
        super().__init__(cfg, root)
        self.journal_path = root / cfg.get("journal_file", "data/journal.json")
        self.journal = load_json(self.journal_path, {"initial_stops": {}, "notes": {}})
        self.last_export = 0

    def update(self, ctx):
        acct = ctx.account
        if acct is None:
            ctx.outputs[self.key] = {"trades": [], "stats": {"trades": 0}, "initial_stops": self.journal["initial_stops"]}
            return self.panel("idle", "Waiting for the account bridge", [])
        changed = False
        for p in acct.positions:  # remember the first stop of every position = its 1R
            k = str(p.ticket)
            if p.sl and k not in self.journal["initial_stops"]:
                self.journal["initial_stops"][k] = {"sl": p.sl, "open": p.open_price, "symbol": p.symbol}
                changed = True
        trades = build_trades(acct.deals)
        for t in trades:
            init = self.journal["initial_stops"].get(str(t["position"]))
            risk = abs(t["open_price"] - init["sl"]) if init else 0
            t["r"] = round((t["close_price"] - t["open_price"]) * t["side"] / risk, 2) if risk else None
        if changed:
            save_json(self.journal_path, self.journal)
        st = stats(trades)
        ctx.outputs[self.key] = {"trades": trades, "stats": st, "initial_stops": self.journal["initial_stops"]}
        if trades and ctx.now - self.last_export > 300:
            self.export(ctx, trades)
            self.last_export = ctx.now
        if not st["trades"]:
            return self.panel("idle", "No closed trades yet", [])
        by_sym, by_hour, by_day = defaultdict(list), defaultdict(list), defaultdict(list)
        for t in trades:
            by_sym[t["symbol"]].append(t["pnl"])
            dt = datetime.fromtimestamp(t["open_time"], timezone.utc)
            by_hour[dt.hour].append(t["pnl"])
            by_day[dt.strftime("%a")].append(t["pnl"])
        lessons = self.lessons(st, by_sym, by_hour, by_day)
        sym_rows = [{"cells": [s, len(v), f"{sum(1 for x in v if x > 0) / len(v):.0%}", f"{sum(v):,.2f}"],
                     "tone": "buy" if sum(v) > 0 else "sell"} for s, v in sorted(by_sym.items(), key=lambda kv_: -sum(kv_[1]))]
        return self.panel("ok" if st["net"] >= 0 else "warn",
                          f"{st['trades']} trades, {st['win_rate']:.0%} win, net {st['net']:,.2f}", [
            kv([["Win rate", f"{st['win_rate']:.0%}"], ["Profit factor", st["profit_factor"] or "-"],
                ["Expectancy", f"{st['expectancy_r']} R" if st["expectancy_r"] is not None else "needs initial stops"],
                ["Avg win / loss", f"{st['avg_win']:,.2f} / {st['avg_loss']:,.2f}"],
                ["Worst losing streak", st["worst_streak"]]]),
            {"kind": "list", "items": [{"text": l, "tone": "info"} for l in lessons], "empty": ""},
            table(["Symbol", "Trades", "Win", "Net"], sym_rows),
        ])

    @staticmethod
    def lessons(st, by_sym, by_hour, by_day) -> list[str]:
        out = []
        worst_sym = min(by_sym.items(), key=lambda kv_: sum(kv_[1]))
        if sum(worst_sym[1]) < 0 and len(worst_sym[1]) >= 3:
            out.append(f"{worst_sym[0]} lost {sum(worst_sym[1]):,.2f} over {len(worst_sym[1])} trades: review or drop it.")
        hours = [(h, sum(v)) for h, v in by_hour.items() if len(v) >= 3]
        if hours:
            h, v = min(hours, key=lambda x: x[1])
            if v < 0:
                out.append(f"Entries at {h:02d}:00 UTC are net negative ({v:,.2f}).")
        days = [(d, sum(v)) for d, v in by_day.items() if len(v) >= 3]
        if days:
            d, v = max(days, key=lambda x: x[1])
            out.append(f"Best day so far: {d} ({v:,.2f}).")
        if st.get("avg_loss") and st.get("avg_win") and st["avg_win"] < st["avg_loss"]:
            out.append("Average win is smaller than average loss: check that trades reach the 2R trail stage.")
        return out

    def export(self, ctx, trades):
        d = ctx.path(self.cfg.get("export_dir", "data/skills/exports"))
        d.mkdir(parents=True, exist_ok=True)
        with (d / "trades.csv").open("w", newline="", encoding="utf-8") as fh:
            w = csv.writer(fh)
            w.writerow(["position", "symbol", "side", "open_time_utc", "close_time_utc", "open_price", "close_price", "volume", "pnl", "r_multiple", "comment"])
            for t in trades:
                w.writerow([t["position"], t["symbol"], "long" if t["side"] == 1 else "short",
                            datetime.fromtimestamp(t["open_time"], timezone.utc).isoformat(),
                            datetime.fromtimestamp(t["close_time"], timezone.utc).isoformat(),
                            t["open_price"], t["close_price"], t["volume"], t["pnl"], t.get("r"), t["comment"]])
        (d / "trades.json").write_text(json.dumps(trades, indent=1), encoding="utf-8")
