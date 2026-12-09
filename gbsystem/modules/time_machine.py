"""Time machine: records every snapshot, replays any day, and scores the
indicator's own Ready setups against what price did next.

Recording : data/history/YYYY-MM-DD.jsonl.gz (one line per change)
Replay    : python -m gbsystem --source replay --day YYYY-MM-DD --speed 120
Outcomes  : for each Ready setup with entry/stop, did price reach the trail-start
            target (Target R) or the stop first, within `outcome_horizon_hours`?
For full strategy backtests in MT5's Strategy Tester see the `backtest-expert`
and `mt5-robot-tester` skills (docs/SKILLS.md).
"""
from __future__ import annotations

import csv
import gzip
import json
from collections import defaultdict
from datetime import datetime, timezone

from ..contract import SETUP_CONFIRMED, side_name
from .base import Module, kv, table
from .replay_odds import build_pool, simulate


def score_setups(records: list[dict], horizon_sec: float) -> list[dict]:
    """records: [{"t": epoch, "snapshot": gb.snapshot/1 dict}] in time order."""
    seen, open_, results = set(), [], []
    for rec in records:
        t, snap = rec["t"], rec.get("snapshot") or {}
        prices = {}
        for row in snap.get("rows", []):
            bid, ask = row.get("bid"), row.get("ask")
            if bid and ask:
                prices[row["symbol"]] = (bid, ask)
        still = []
        for s in open_:  # walk forward open setups
            px = prices.get(s["symbol"])
            if px:
                exit_px = px[0] if s["side"] == 1 else px[1]  # a buy exits on the bid
                r = (exit_px - s["entry"]) * s["side"] / s["risk"]
                s["mfe"], s["mae"] = max(s["mfe"], r), min(s["mae"], r)
                if r <= -1:
                    s.update(outcome="stop", r=-1.0, closed=t)
                elif r >= s["target_r"]:
                    s.update(outcome="target", r=s["target_r"], closed=t)
                elif t - s["t"] > horizon_sec:
                    s.update(outcome="timeout", r=round(r, 2), closed=t)
            (results if s.get("outcome") else still).append(s)
        open_ = still
        for row in snap.get("rows", []):
            st = row.get("setup") or {}
            if st.get("state") != SETUP_CONFIRMED or not st.get("entry") or not st.get("stop"):
                continue
            k = (row["symbol"], st.get("side"), st.get("event"))
            if k in seen:
                continue
            seen.add(k)
            risk = abs(st["entry"] - st["stop"])
            if risk <= 0:
                continue
            target_r = abs((st.get("target") or st["entry"]) - st["entry"]) / risk or 2.0
            open_.append({"symbol": row["symbol"], "side": st["side"], "t": t, "entry": st["entry"], "risk": risk,
                          "target_r": round(target_r, 2), "trigger": st.get("trigger", ""), "mfe": 0.0, "mae": 0.0})
    for s in open_:
        s.update(outcome="open", r=None)
    return results + open_


def mt5_results(path) -> list[dict]:
    """Rows of gbsys/timemachine/results.csv written by the GB_TimeMachine MT5 indicator."""
    try:
        with open(path, newline="", encoding="utf-8", errors="replace") as fh:
            rows = list(csv.DictReader(fh))
    except OSError:
        return []
    out = []
    for r in rows:
        try:
            if r.get("rules_outcome") in ("open", "no data"):
                continue
            out.append({"symbol": r["symbol"], "r": float(r["rules_r"]), "fixed_r": float(r["fixed_r"])})
        except (KeyError, ValueError):
            continue
    return out


def mt5_summary(rows: list[dict]) -> str:
    if not rows:
        return "-"
    n = len(rows)
    win = sum(1 for r in rows if r["r"] > 0.01) / n
    avg = sum(r["r"] for r in rows) / n
    favg = sum(r["fixed_r"] for r in rows) / n
    return f"{n} setups, {win:.0%} won, avg {avg:+.2f} R your rules / {favg:+.2f} R fixed target"


class TimeMachineModule(Module):
    key = "time_machine"
    title = "Time machine"

    def __init__(self, cfg, root):
        super().__init__(cfg, root)
        self.dir = root / cfg.get("dir", "data/history")
        self.last_sig = None
        self.scored: list[dict] = []
        self.scored_at = 0.0
        self.odds: dict[str, dict | None] = {}

    def record(self, ctx):
        snap = ctx.snapshot
        if snap is None or ctx.adapter.name == "replay":
            return
        sig = json.dumps([[r.symbol, r.setup.state, r.setup.side, r.bid] for r in snap.rows])
        if sig == self.last_sig:
            return
        self.last_sig = sig
        self.dir.mkdir(parents=True, exist_ok=True)
        day = datetime.fromtimestamp(ctx.now, timezone.utc).strftime("%Y-%m-%d")
        line = {"t": int(ctx.now), "snapshot": snap.raw}
        if ctx.account:
            a = ctx.account
            line["equity"] = a.equity
            line["positions"] = len(a.positions)
        with gzip.open(self.dir / f"{day}.jsonl.gz", "at", encoding="utf-8") as fh:
            fh.write(json.dumps(line, separators=(",", ":")) + "\n")

    def rescore(self, ctx):
        records = []
        for f in sorted(self.dir.glob("*.jsonl.gz"))[-30:]:
            try:
                with gzip.open(f, "rt", encoding="utf-8") as fh:
                    records += [json.loads(l) for l in fh if l.strip()]
            except (OSError, EOFError, json.JSONDecodeError):
                continue  # a file still being written
        self.scored = score_setups(records, 3600 * float(self.cfg.get("outcome_horizon_hours", 72)))
        self.scored_at = ctx.now

    def replay_odds(self, ctx) -> list[dict]:
        """Monte Carlo odds for each current risk ticket (method from the trader-timemachine skill)."""
        tickets = [t for t in ctx.outputs.get("risk", {}).get("tickets", []) if t.get("entry") and t.get("sl") and t.get("target")]
        if not tickets or not self.cfg.get("replay_odds", True):
            return []
        tf_sec = 60 * int(self.cfg.get("odds_tf_min", 15))
        bars = ctx.adapter.bars([t["symbol"] for t in tickets])
        rows = []
        for t in tickets:
            if t["id"] not in self.odds and t["symbol"] in bars:
                horizon = int(3600 * float(self.cfg.get("outcome_horizon_hours", 72)) // tf_sec)
                self.odds[t["id"]] = simulate(build_pool(bars[t["symbol"]], tf_sec), t["entry"], t["sl"], t["target"], t["side"],
                                              int(ctx.now), tf_sec, horizon, int(self.cfg.get("odds_replays", 2000)),
                                              int(self.cfg.get("odds_seed", 19)))
            mc = self.odds.get(t["id"])
            if mc:
                rows.append({"cells": [t["symbol"], side_name(t["side"]), f"{mc['p_target']:.0%}", f"{mc['p_stop']:.0%}",
                                       f"{mc['p_neither']:.0%}", f"{mc['avg_R']:+.2f}", mc["verdict"]],
                             "tone": "buy" if "target" in mc["verdict"].split(":")[0] else "sell" if "stop" in mc["verdict"].split(":")[0] else "muted"})
            else:
                rows.append({"cells": [t["symbol"], side_name(t["side"]), "-", "-", "-", "-",
                                       "waiting for bars from GB_Bridge" if t["id"] not in self.odds else "not enough history"], "tone": "muted"})
        live = {t["id"] for t in tickets}
        self.odds = {k: v for k, v in self.odds.items() if k in live}
        return rows

    def update(self, ctx):
        if self.cfg.get("record", True):
            self.record(ctx)
        if ctx.now - self.scored_at > 600:
            self.rescore(ctx)
        odds_rows = self.replay_odds(ctx)
        ctx.outputs[self.key] = {"odds": self.odds}
        days = sorted(f.name.split(".")[0] for f in self.dir.glob("*.jsonl.gz")) if self.dir.exists() else []
        mt5_dir = getattr(ctx.adapter, "dir", None)
        mt5_rows = mt5_results(mt5_dir / "timemachine" / "results.csv") if mt5_dir is not None else []
        done = [s for s in self.scored if s["outcome"] in ("stop", "target", "timeout")]
        wins = [s for s in done if (s["r"] or 0) > 0]
        by_sym = defaultdict(list)
        for s in done:
            by_sym[s["symbol"]].append(s["r"])
        rows = [{"cells": [datetime.fromtimestamp(s["t"], timezone.utc).strftime("%m-%d %H:%M"), s["symbol"], side_name(s["side"]),
                           s["outcome"], f"{s['r']:+.2f}" if s["r"] is not None else "-", f"{s['mfe']:+.2f}", f"{s['mae']:+.2f}"],
                 "tone": "buy" if (s["r"] or 0) > 0 else "sell" if s["outcome"] == "stop" else "muted"}
                for s in sorted(self.scored, key=lambda s: -s["t"])[:15]]
        avg = sum(s["r"] for s in done) / len(done) if done else 0
        sym_text = ", ".join(f"{k} {sum(v) / len(v):+.2f}R" for k, v in sorted(by_sym.items(), key=lambda kv_: -sum(kv_[1]))[:6])
        return self.panel("ok", f"{len(days)} day(s) recorded, {len(done)} setups scored", [
            kv([["Recording", "on" if self.cfg.get("record", True) else "off"],
                ["Days", f"{days[0]} to {days[-1]}" if days else "none yet"],
                ["Ready setups scored", f"{len(done)} ({len(wins) / len(done):.0%} reached target)" if done else "need more history"],
                ["Average result", f"{avg:+.2f} R" if done else "-"],
                ["By symbol", sym_text or "-"],
                ["MT5 Time Machine", mt5_summary(mt5_rows) if mt5_rows else "attach GB_TimeMachine in MT5 (see docs/TIME_MACHINE.md)"],
                ["Replay a day", f"python -m gbsystem --source replay --day {days[-1] if days else 'YYYY-MM-DD'}"]]),
            table(["Ready now", "Side", "Target 1st", "Stop 1st", "Neither", "Avg R", f"Verdict ({self.cfg.get('odds_replays', 2000)} replays, seed {self.cfg.get('odds_seed', 19)})"],
                  odds_rows, "No Ready setups to replay"),
            table(["Time UTC", "Symbol", "Side", "Outcome", "R", "Best R", "Worst R"], rows, "No Ready setups recorded yet"),
        ])
