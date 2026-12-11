"""Exit planner: Ismae's management rule for every open position.

  * below `breakeven_r`: keep the original stop
  * at `breakeven_r` (1R): stop to entry (+ a few points)
  * from `trail_start_r` (2R): trail just beyond the last `trail_bars` candles
    of the stop timeframe (H2 by default)
  * v2.50 add-on (`close_on_opposite_break`, on by default): when the GoldBug Matrix breaks
    against the position, suggest closing it (in the 6-year test this helped every entry type)
Suggestions appear as buttons; with `auto_send_modifies` they are sent through
the execution module.
"""
from __future__ import annotations

from ..contract import side_name
from .base import Module, table


def plan_position(p, init_sl: float | None, spec, cfg: dict) -> dict:
    point = spec.point if spec and spec.point else 10 ** -(spec.digits if spec else 5)
    digits = spec.digits if spec else 5
    risk = abs(p.open_price - init_sl) if init_sl else 0.0
    r_now = (p.price - p.open_price) * p.side / risk if risk else None
    be_r, trail_r = float(cfg.get("breakeven_r", 1.0)), float(cfg.get("trail_start_r", 2.0))
    stage, new_sl = "Initial stop", None
    if r_now is None:
        stage = "No stop! Set one" if not p.sl else "Unknown 1R"
    elif r_now >= trail_r:
        stage = "Trailing"
        bars = (spec.candles if spec else [])[: int(cfg.get("trail_bars", 1))]
        if bars:
            buf = float(cfg.get("trail_buffer_points", 20)) * point
            new_sl = (min(b[3] for b in bars) - buf) if p.side == 1 else (max(b[2] for b in bars) + buf)
    elif r_now >= be_r:
        stage = "Breakeven"
        new_sl = p.open_price + p.side * float(cfg.get("breakeven_lock_points", 10)) * point
    if new_sl is not None:
        new_sl = round(new_sl, digits)
        improves = (not p.sl) or (new_sl - p.sl) * p.side > point / 2
        beyond_price = (p.price - new_sl) * p.side <= 0
        if not improves or beyond_price:
            new_sl = None
    return {"ticket": p.ticket, "symbol": p.symbol, "side": p.side, "r": r_now, "stage": stage,
            "sl": p.sl, "new_sl": new_sl, "tp": p.tp}


class ExitPlannerModule(Module):
    key = "exit_planner"
    title = "Exit planner"

    def update(self, ctx):
        acct = ctx.account
        ctx.outputs[self.key] = {"modifies": []}
        if acct is None:
            return self.panel("idle", "Waiting for the account bridge", [])
        cfg = dict(self.cfg)
        if ctx.snapshot:  # follow the indicator's own R settings when exported
            cfg["breakeven_r"] = ctx.snapshot.settings.get("breakeven_r", cfg.get("breakeven_r", 1.0))
            cfg["trail_start_r"] = ctx.snapshot.settings.get("target_r", cfg.get("trail_start_r", 2.0))
            cfg["trail_bars"] = ctx.snapshot.settings.get("trail_bars", cfg.get("trail_bars", 1))
        stops = ctx.outputs.get("analyst", {}).get("initial_stops", {})
        rows, modifies = [], []
        for p in acct.positions:
            init = stops.get(str(p.ticket), {}).get("sl") or p.sl or None
            plan = plan_position(p, init, acct.symbols.get(p.symbol), cfg)
            actions = []
            row = ctx.snapshot.row(p.symbol) if ctx.snapshot else None
            if self.cfg.get("close_on_opposite_break", True) and row is not None and row.matrix_side == -p.side:
                plan["stage"] = "Matrix broke against: close"
                close = {"action": "CLOSE", "ticket": p.ticket, "symbol": p.symbol}
                actions.append({"label": "Close (Matrix broke against)", "module": "execution", "action": "send", "payload": close})
                ctx.notify(f"{p.symbol} #{p.ticket}: Matrix broke {'down' if p.side == 1 else 'up'} against the trade, consider closing",
                           "alert", self.key, f"opp:{p.ticket}")
            if plan["new_sl"] is not None:
                mod = {"action": "MODIFY", "ticket": p.ticket, "symbol": p.symbol, "sl": plan["new_sl"], "tp": p.tp or 0}
                modifies.append(mod)
                actions.append({"label": f"Move stop to {plan['new_sl']}", "module": "execution", "action": "send", "payload": mod})
                ctx.notify(f"{p.symbol} at {plan['r']:.1f}R: {plan['stage'].lower()}, move stop to {plan['new_sl']}", "alert",
                           self.key, f"exit:{p.ticket}:{plan['stage']}")
            r_txt = f"{plan['r']:+.2f}R" if plan["r"] is not None else "-"
            rows.append({"cells": [p.symbol, side_name(p.side), f"{p.volume:.2f}", p.open_price, p.price, p.sl or "none",
                                   r_txt, plan["stage"], f"{p.profit:+,.2f}"],
                         "tone": "sell" if not p.sl else ("buy" if (plan["r"] or 0) > 0 else ""), "actions": actions})
        ctx.outputs[self.key] = {"modifies": modifies, "auto": bool(self.cfg.get("auto_send_modifies", False))}
        no_stop = sum(1 for p in acct.positions if not p.sl)
        status = "alert" if no_stop or modifies else "ok"
        summary = f"{len(acct.positions)} open, {len(modifies)} stop move(s) due" + (f", {no_stop} WITHOUT STOP" if no_stop else "")
        return self.panel(status, summary, [table(["Symbol", "Side", "Lots", "Open", "Price", "Stop", "R", "Stage", "P&L"], rows, "No open positions")])
