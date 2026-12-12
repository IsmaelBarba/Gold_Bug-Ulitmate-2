"""Judgement journal: every Ready signal, whether you took it, and who was right.

The backtests measured the indicator trading on its own. This measures you.

For every Ready signal it stores the facts the decision aid showed (cost of
stop, session, news ahead) and follows two paper trades from that moment:

  * plan   - the indicator's side, its stop, a fixed target and time limit
  * mirror - the other side, same stop distance, same exits (the coin flip)

Then it matches your real MT5 trades to the signals (same symbol, opened
within `match_window_min`): same side = taken, other side = against. A signal
with no trade after the window is skipped; buttons on the decision aid record
why. Trades with no signal are your own ideas.

The report answers four questions, each with its uncertainty:
  1. Indicator edge   - plan vs mirror over all signals (direction vs a coin flip)
  2. Selection edge   - plan R of the signals you took minus the ones you skipped
  3. Management edge  - your real R minus the plan R on the same trades (your exits)
  4. Your direction   - your real R on trades against the signal and on your own ideas

Nothing here sends or changes an order.
"""
from __future__ import annotations

import csv
import math
from collections import defaultdict
from datetime import datetime, timezone

from ..contract import SETUP_CONFIRMED, asset_class, side_name
from .base import Module, form, items, kv, load_json, save_json, table
from .decision_aid import assess, commission_price

DONE = ("stop", "target", "timeout")


def walk(paper: dict, bid: float, ask: float, now: float, horizon_sec: float) -> None:
    """Advance one paper trade on the current quote. Exits: -1R stop, target, time limit."""
    if paper.get("outcome") in DONE:
        return
    exit_px = bid if paper["side"] == 1 else ask
    r = (exit_px - paper["fill"]) * paper["side"] / paper["risk"]
    paper["mfe"] = max(paper.get("mfe", 0.0), r)
    paper["mae"] = min(paper.get("mae", 0.0), r)
    cost_r = paper.get("comm", 0.0) / paper["risk"]
    if r <= -1:  # gaps while the dashboard was off are capped at the stop
        paper.update(outcome="stop", r=round(-1 - cost_r, 3), closed=now)
    elif r >= paper["target_r"]:
        paper.update(outcome="target", r=round(paper["target_r"] - cost_r, 3), closed=now)
    elif now - paper["t"] >= horizon_sec:
        paper.update(outcome="timeout", r=round(r - cost_r, 3), closed=now)
    else:
        paper.update(outcome="open", r=round(r - cost_r, 3))


def new_paper(side: int, bid: float, ask: float, risk: float, comm: float, target_r: float, now: float) -> dict:
    fill = ask if side == 1 else bid
    return {"side": side, "fill": fill, "risk": risk, "comm": comm, "target_r": target_r, "t": now,
            "outcome": "open", "r": 0.0, "mfe": 0.0, "mae": 0.0}


def mean_se(xs: list[float]) -> tuple[float | None, float | None]:
    n = len(xs)
    if not n:
        return None, None
    m = sum(xs) / n
    if n < 2:
        return m, None
    var = sum((x - m) ** 2 for x in xs) / (n - 1)
    return m, math.sqrt(var / n)


def diff_se(a: list[float], b: list[float]) -> tuple[float | None, float | None]:
    ma, sa = mean_se(a)
    mb, sb = mean_se(b)
    if ma is None or mb is None:
        return None, None
    if sa is None or sb is None:
        return ma - mb, None
    return ma - mb, math.sqrt(sa ** 2 + sb ** 2)


def verdict(d: float | None, se: float | None, n: int, min_n: int, better: str, worse: str) -> tuple[str, str]:
    if d is None or n < min_n or se is None:
        return f"Too early: {n} of {min_n} needed", "muted"
    if d > 2 * se:
        return better, "ok"
    if d < -2 * se:
        return worse, "sell"
    return "No clear difference yet (inside 2 SE)", "muted"


def fmt(m: float | None, se: float | None = None, n: int | None = None) -> str:
    if m is None:
        return "-"
    s = f"{m:+.3f}R"
    if se is not None:
        s += f" ± {se:.3f}"
    if n is not None:
        s += f" (n={n})"
    return s


def server_offset(acct) -> int:
    """Server minus GMT, rounded to 30 min (MT5 trade times are server time)."""
    if not acct or not acct.server_time or not acct.gmt_time:
        return 0
    return int(round((acct.server_time - acct.gmt_time) / 1800.0)) * 1800


class JudgementModule(Module):
    key = "judgement"
    title = "Judgement journal"

    def __init__(self, cfg, root):
        super().__init__(cfg, root)
        self.path = root / self.cfg.get("file", "data/judgement_journal.json")
        self.data = load_json(self.path, {"signals": {}, "own": {}})
        self.data.setdefault("signals", {})
        self.data.setdefault("own", {})
        self.data.setdefault("started", None)  # trades opened before this are history, not judged
        self.dirty = False
        self.saved_at = 0.0
        self.exported_at = 0.0

    # ---- recording -------------------------------------------------------
    def log_signals(self, ctx):
        snap = ctx.snapshot
        news = ctx.outputs.get("news", {})
        timer = ctx.outputs.get("entry_timer", {})
        target_r = float(self.cfg.get("plan_target_r", 2.0))
        for row in snap.rows:
            s = row.setup
            if s.state != SETUP_CONFIRMED or not s.side or not s.has_plan or not row.bid or not row.ask:
                continue
            sid = f"{row.symbol}|{s.side}|{s.event}"
            if sid in self.data["signals"]:
                continue
            # one breakout can re-fire with a new event id: keep the first of a run
            dedupe = 60 * float(self.cfg.get("dedupe_min", 60))
            if any(o["symbol"] == row.symbol and o["side"] == s.side and ctx.now - o["t"] < dedupe
                   for o in self.data["signals"].values()):
                continue
            window = timer.get("by_class", {}).get(asset_class(row.symbol))
            facts = assess(row, ctx.now, news.get("events", []), news.get("blocked", {}), window,
                           ctx.config.get("modules", {}).get("decision_aid", {}), news.get("recent", []))
            fill = row.ask if s.side == 1 else row.bid
            risk = abs(fill - s.stop)
            if risk <= 0 or (s.stop - fill) * s.side >= 0:  # stop already through price
                continue
            comm = commission_price(row.symbol, row.mid or fill, ctx.config.get("modules", {}).get("decision_aid", {}))
            self.data["signals"][sid] = {
                "id": sid, "t": ctx.now, "symbol": row.symbol, "side": s.side, "trigger": s.trigger,
                "entry": s.entry, "stop": s.stop, "target": s.target, "risk": risk,
                "facts": {k: facts[k] for k in ("cost_pct", "cost_band", "session", "news_min", "news_text",
                                                 "window_open", "quality", "flags")},
                "decision": "pending", "reason": "", "intent": "", "trade": None,
                "plan": new_paper(s.side, row.bid, row.ask, risk, comm, target_r, ctx.now),
                "mirror": new_paper(-s.side, row.bid, row.ask, risk, comm, target_r, ctx.now),
            }
            self.dirty = True

    def walk_papers(self, ctx):
        quotes = {r.symbol: (r.bid, r.ask) for r in ctx.snapshot.rows if r.bid and r.ask}
        horizon = 3600 * float(self.cfg.get("plan_hours", 72))
        for sig in self.data["signals"].values():
            q = quotes.get(sig["symbol"])
            if not q:
                continue
            for k in ("plan", "mirror"):
                before = sig[k].get("outcome")
                walk(sig[k], q[0], q[1], ctx.now, horizon)
                if sig[k].get("outcome") != before:
                    self.dirty = True

    def match_trades(self, ctx):
        acct = ctx.account
        if acct is None:
            return
        off = server_offset(acct)
        window = 60 * float(self.cfg.get("match_window_min", 120))
        early = 60 * float(self.cfg.get("match_before_min", 5))
        closed = {t["position"]: t for t in ctx.outputs.get("analyst", {}).get("trades", [])}
        opened = []  # (position id, symbol, side, open time UTC)
        for p in acct.positions:
            opened.append((p.ticket, p.symbol, p.side, p.open_time - off))
        for pid, t in closed.items():
            opened.append((pid, t["symbol"], t["side"], t["open_time"] - off))
        linked = {str(s["trade"]["position"]) for s in self.data["signals"].values() if s.get("trade")}
        sigs = sorted(self.data["signals"].values(), key=lambda s: s["t"])
        start = self.data["started"] or ctx.now
        for pid, sym, side, t_open in opened:
            if str(pid) in linked or t_open < start - early:
                continue
            cand = [s for s in sigs if s["symbol"] == sym and not s.get("trade") and s["t"] - early <= t_open <= s["t"] + window]
            if cand:
                s = min(cand, key=lambda s: (s["side"] != side, abs(t_open - s["t"])))
                s["trade"] = {"position": pid, "side": side, "open": t_open}
                s["decision"] = "taken" if side == s["side"] else "against"
                linked.add(str(pid))
                self.dirty = True
            elif str(pid) not in self.data["own"]:
                self.data["own"][str(pid)] = {"position": pid, "symbol": sym, "side": side, "open": t_open, "reason": ""}
                self.dirty = True
        # real R from the learning analyst once a trade closes
        for s in self.data["signals"].values():
            tr = s.get("trade")
            if tr and tr.get("r") is None:
                c = closed.get(tr["position"])
                if c and c.get("r") is not None:
                    tr["r"], tr["pnl"] = c["r"], c["pnl"]
                    self.dirty = True
        for o in self.data["own"].values():
            if o.get("r") is None:
                c = closed.get(o["position"])
                if c and c.get("r") is not None:
                    o["r"], o["pnl"] = c["r"], c["pnl"]
                    self.dirty = True
        for s in self.data["signals"].values():
            if s["decision"] == "pending" and ctx.now - s["t"] > window:
                s["decision"] = "skipped"
                s["reason"] = s["reason"] or (s.get("intent_reason") or "no reason given")
                self.dirty = True

    # ---- report ----------------------------------------------------------
    def report(self) -> dict:
        sigs = list(self.data["signals"].values())
        done = [s for s in sigs if s["plan"].get("outcome") in DONE and s["mirror"].get("outcome") in DONE]
        plan_all = [s["plan"]["r"] for s in done]
        mirror_all = [s["mirror"]["r"] for s in done]
        taken = [s for s in done if s["decision"] == "taken"]
        skipped = [s for s in done if s["decision"] == "skipped"]
        against = [s for s in sigs if s["decision"] == "against" and s["trade"] and s["trade"].get("r") is not None]
        managed = [s for s in sigs if s["decision"] == "taken" and s["trade"] and s["trade"].get("r") is not None
                   and s["plan"].get("outcome") in DONE]
        own = [o["r"] for o in self.data["own"].values() if o.get("r") is not None]
        min_n = int(self.cfg.get("min_trades_for_verdict", 30))
        r = {}
        d, se = diff_se(plan_all, mirror_all)
        r["indicator"] = {"m": mean_se(plan_all), "mirror": mean_se(mirror_all), "edge": (None if d is None else d / 2, None if se is None else se / 2),
                          "n": len(done)}
        r["selection"] = {"taken": mean_se([s["plan"]["r"] for s in taken]), "skipped": mean_se([s["plan"]["r"] for s in skipped]),
                          "edge": diff_se([s["plan"]["r"] for s in taken], [s["plan"]["r"] for s in skipped]),
                          "n": min(len(taken), len(skipped)), "n_taken": len(taken), "n_skipped": len(skipped)}
        mg = [s["trade"]["r"] - s["plan"]["r"] for s in managed]
        r["management"] = {"edge": mean_se(mg), "n": len(mg), "real": mean_se([s["trade"]["r"] for s in managed])}
        ag_real = [s["trade"]["r"] for s in against]
        r["against"] = {"real": mean_se(ag_real), "n": len(ag_real),
                        "mirror": mean_se([s["mirror"]["r"] for s in against if s["mirror"].get("outcome") in DONE])}
        r["own"] = {"real": mean_se(own), "n": len(own)}
        by_reason = defaultdict(list)
        for s in skipped:
            by_reason[s["reason"] or "no reason given"].append(s["plan"]["r"])
        r["reasons"] = {k: mean_se(v) + (len(v),) for k, v in by_reason.items()}
        # your record by condition, for the decision aid: real R where you traded, else plan R of what you took
        buckets = defaultdict(list)
        for s in done:
            if s["decision"] != "taken":
                continue
            val = s["trade"]["r"] if s.get("trade") and s["trade"].get("r") is not None else s["plan"]["r"]
            buckets[f"cost:{s['facts'].get('cost_band')}"].append(val)
            buckets[f"session:{s['facts'].get('session')}"].append(val)
        min_b = int(self.cfg.get("min_trades_for_bucket", 10))
        r["buckets"] = {k: {"n": len(v), "m": sum(v) / len(v),
                            "text": f"{sum(v) / len(v):+.2f}R over {len(v)}" if len(v) >= min_b else ""}
                        for k, v in buckets.items()}
        r["min_n"] = min_n
        r["counts"] = {k: sum(1 for s in sigs if s["decision"] == k) for k in ("pending", "taken", "against", "skipped")}
        r["counts"]["own"] = len(self.data["own"])
        return r

    def export(self, ctx):
        out = ctx.path(self.cfg.get("export_file", "data/skills/exports/judgement_journal.csv"))
        out.parent.mkdir(parents=True, exist_ok=True)
        cols = ["time_utc", "symbol", "signal_side", "decision", "reason", "intent", "cost_pct", "session", "news_min",
                "window_open", "quality", "plan_outcome", "plan_r", "mirror_r", "your_side", "your_r", "your_pnl"]
        with out.open("w", newline="", encoding="utf-8") as fh:
            w = csv.writer(fh)
            w.writerow(cols)
            for s in sorted(self.data["signals"].values(), key=lambda s: s["t"]):
                f, tr = s["facts"], s.get("trade") or {}
                w.writerow([datetime.fromtimestamp(s["t"], timezone.utc).strftime("%Y-%m-%d %H:%M"), s["symbol"], side_name(s["side"]),
                            s["decision"], s["reason"], s.get("intent", ""), f.get("cost_pct"), f.get("session"), f.get("news_min"),
                            f.get("window_open"), f.get("quality"), s["plan"].get("outcome"), s["plan"].get("r"), s["mirror"].get("r"),
                            side_name(tr["side"]) if tr else "", tr.get("r", ""), tr.get("pnl", "")])
            for o in self.data["own"].values():
                w.writerow([datetime.fromtimestamp(o["open"], timezone.utc).strftime("%Y-%m-%d %H:%M"), o["symbol"], "", "own idea",
                            o.get("reason", ""), "", "", "", "", "", "", "", "", "", side_name(o["side"]), o.get("r", ""), o.get("pnl", "")])

    # ---- module API ------------------------------------------------------
    def update(self, ctx):
        if self.data["started"] is None:
            self.data["started"] = ctx.now
            self.dirty = True
        if ctx.adapter.name != "replay" or self.cfg.get("record_replay", False):
            if ctx.snapshot is not None:
                self.log_signals(ctx)
                self.walk_papers(ctx)
            self.match_trades(ctx)
        if self.dirty and ctx.now - self.saved_at > 10:
            save_json(self.path, self.data)
            self.dirty, self.saved_at = False, ctx.now
        if ctx.now - self.exported_at > 300 and self.data["signals"]:
            self.export(ctx)
            self.exported_at = ctx.now
        rep = self.report()
        ctx.outputs[self.key] = rep
        c = rep["counts"]
        min_n = rep["min_n"]

        ind_m, ind_se = rep["indicator"]["edge"]
        ind_v = verdict(ind_m, ind_se, rep["indicator"]["n"], min_n, "Indicator beats the coin flip", "Indicator worse than the coin flip")
        sel = rep["selection"]
        sel_v = verdict(*sel["edge"], sel["n"], min_n, "You pick better signals than you skip", "The signals you skip do better")
        mg = rep["management"]
        mg_v = verdict(*mg["edge"], mg["n"], min_n, "Your exits beat the plan", "The plan's exits beat yours")
        ag = rep["against"]
        ag_v = verdict(ag["real"][0], ag["real"][1], ag["n"], min_n, "Trading against the signal pays", "Trading against the signal loses")
        own = rep["own"]
        own_v = verdict(own["real"][0], own["real"][1], own["n"], min_n, "Your own ideas make money", "Your own ideas lose")

        summary_rows = [
            {"cells": ["Indicator vs coin flip", fmt(*rep["indicator"]["m"], rep["indicator"]["n"]),
                       f"mirror {fmt(*rep['indicator']['mirror'])}", fmt(ind_m, ind_se), ind_v[0]], "tone": ind_v[1]},
            {"cells": ["Your selection (taken vs skipped)", f"taken {fmt(*sel['taken'], sel['n_taken'])}",
                       f"skipped {fmt(*sel['skipped'], sel['n_skipped'])}", fmt(*sel["edge"]), sel_v[0]], "tone": sel_v[1]},
            {"cells": ["Your exits (real minus plan)", f"real {fmt(*mg['real'], mg['n'])}", "", fmt(*mg["edge"]), mg_v[0]], "tone": mg_v[1]},
            {"cells": ["Against the signal", f"real {fmt(*ag['real'], ag['n'])}", f"mirror plan {fmt(*ag['mirror'])}", fmt(*ag["real"]), ag_v[0]], "tone": ag_v[1]},
            {"cells": ["Your own ideas (no signal)", f"real {fmt(*own['real'], own['n'])}", "", fmt(*own["real"]), own_v[0]], "tone": own_v[1]},
        ]
        reason_rows = [{"cells": [k, n, fmt(m, se), "skipping saved you" if m is not None and m < 0 else "skipping cost you" if m is not None and m > 0 else "-"],
                        "tone": "ok" if (m or 0) < 0 else "sell" if (m or 0) > 0 else ""}
                       for k, (m, se, n) in sorted(rep["reasons"].items(), key=lambda kv_: -kv_[1][2])]
        recent = sorted(self.data["signals"].values(), key=lambda s: -s["t"])[: int(self.cfg.get("recent_rows", 15))]
        disp = ctx.config.get("timezone", {}).get("display", "America/Chicago")
        try:
            from zoneinfo import ZoneInfo
            tz = ZoneInfo(disp)
        except Exception:
            tz = timezone.utc
        recent_rows = []
        for s in recent:
            tr = s.get("trade") or {}
            acts = []
            if s["decision"] in ("pending", "skipped"):
                acts = [{"label": f"Skip: {why}", "module": self.key, "action": "intent",
                         "payload": {"id": s["id"], "decision": "skip", "reason": why}}
                        for why in self.cfg.get("skip_reasons", ["cost", "news", "session", "chart", "away"])
                        if why != s.get("reason")][:5]
            recent_rows.append({"cells": [
                datetime.fromtimestamp(s["t"], timezone.utc).astimezone(tz).strftime("%a %H:%M"), s["symbol"], side_name(s["side"]),
                s["decision"] + (f" ({s['reason']})" if s.get("reason") else ""),
                f"{s['facts'].get('cost_pct')}%" if s["facts"].get("cost_pct") is not None else "-", s["facts"].get("session", ""),
                f"{s['plan'].get('outcome')} {s['plan'].get('r', 0):+.2f}", f"{s['mirror'].get('r', 0):+.2f}",
                f"{tr['r']:+.2f}" if tr.get("r") is not None else ("open" if tr else "-")],
                "tone": "buy" if s["decision"] == "taken" else "sell" if s["decision"] == "against" else "muted" if s["decision"] == "skipped" else "",
                "actions": acts})
        blocks = [
            kv([["Signals logged", f"{sum(c[k] for k in ('pending', 'taken', 'against', 'skipped'))} "
                                   f"(taken {c['taken']}, against {c['against']}, skipped {c['skipped']}, waiting {c['pending']})"],
                ["Your own trades", c["own"]],
                ["Plan used to score signals", f"stop -1R, target {self.cfg.get('plan_target_r', 2.0)}R, {self.cfg.get('plan_hours', 72)} h limit, costs included"],
                ["Verdicts need", f"{min_n} finished trades per group; a gap must exceed 2 standard errors"]]),
            table(["Question", "A", "B", "Difference", "Verdict"], summary_rows, "No finished signals yet"),
            table(["Why you skipped", "Signals", "Indicator plan R", "Meaning"], reason_rows, "No skipped signals with results yet"),
            table(["Time", "Symbol", "Signal", "You", "Cost", "Session", "Plan", "Mirror", "Your R"], recent_rows, "No Ready signals logged yet"),
            form("note_own", [{"name": "position", "label": "Own trade ticket", "type": "text"},
                              {"name": "reason", "label": "Why you took it", "type": "text"}], "Save reason"),
            items([{"text": "Plan and mirror are paper trades from the moment the signal turned Ready, followed on the dashboard's quotes. "
                            "They only advance while the dashboard runs; a gap through the stop counts as -1R.", "tone": "muted"}], ""),
        ]
        status = "ok" if sel_v[1] == "ok" or mg_v[1] == "ok" else "warn" if "sell" in (sel_v[1], mg_v[1]) else "idle" if not self.data["signals"] else "ok"
        return self.panel(status, f"{c['taken']} taken, {c['skipped']} skipped, {c['against']} against | selection: {sel_v[0]}", blocks)

    def handle(self, ctx, action, payload):
        if action == "intent":
            sid = payload.get("id", "")
            s = self.data["signals"].get(sid)
            if s is None:
                # The Ready signal may not be logged yet (pressed in the same second): log it now.
                if ctx.snapshot is not None:
                    self.log_signals(ctx)
                s = self.data["signals"].get(sid)
            if s is None:
                return {"ok": False, "message": "Signal not found (it needs entry and stop from the indicator)"}
            if payload.get("decision") == "take":
                s["intent"] = "take"
                msg = f"Noted: you plan to take {s['symbol']} {side_name(s['side'])}. It links to your MT5 trade when it appears."
            else:
                s["intent"] = "skip"
                s["intent_reason"] = payload.get("reason", "")
                if s["decision"] in ("pending", "skipped"):
                    s["reason"] = payload.get("reason", "")
                msg = f"Noted: skipping {s['symbol']} {side_name(s['side'])} ({payload.get('reason', '')})"
            self.dirty = True
            save_json(self.path, self.data)
            return {"ok": True, "message": msg}
        if action == "note_own":
            pid = str(payload.get("position", "")).strip()
            o = self.data["own"].get(pid)
            if o is None:
                return {"ok": False, "message": f"No own-idea trade with ticket {pid}"}
            o["reason"] = payload.get("reason", "")
            save_json(self.path, self.data)
            return {"ok": True, "message": f"Saved reason for {o['symbol']} {pid}"}
        return super().handle(ctx, action, payload)
