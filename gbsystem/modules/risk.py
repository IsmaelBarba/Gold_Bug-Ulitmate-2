"""Risk manager: turns each Ready setup into a sized, checked order ticket.

Checks (each one can be switched in config): budget allows new risk, trading
window open, no news blackout, spread vs stop, total open risk, number of
positions, same-currency exposure, one trade per side per symbol.
"""
from __future__ import annotations

import math

from ..contract import SETUP_CONFIRMED, asset_class, exposure_currencies, side_name
from .base import Module, kv, table


def money_per_unit(spec, symbol: str, fallback: dict) -> float:
    """Account-currency value of a 1.0 price move for 1 lot."""
    if spec and spec.tick_value and spec.tick_size:
        return spec.tick_value / spec.tick_size
    pip_val = fallback.get(symbol, fallback.get(asset_class(symbol), fallback.get("default", 10.0)))
    digits = spec.digits if spec else 5
    pip = 10 ** -(digits - 1) if digits in (3, 5) else 10 ** -digits
    return pip_val / pip


def size_lots(risk_money: float, distance: float, per_unit: float, spec) -> float:
    if distance <= 0 or per_unit <= 0:
        return 0.0
    raw = risk_money / (distance * per_unit)
    step = spec.vol_step if spec and spec.vol_step else 0.01
    lots = math.floor(raw / step + 1e-9) * step
    vmin = spec.vol_min if spec else 0.01
    vmax = spec.vol_max if spec else 100
    return round(min(lots, vmax), 2) if lots >= vmin else 0.0


class RiskModule(Module):
    key = "risk"
    title = "Risk manager"

    def update(self, ctx):
        acct, snap = ctx.account, ctx.snapshot
        tickets: list[dict] = []
        ctx.outputs[self.key] = {"tickets": tickets}
        if acct is None or snap is None:
            return self.panel("idle", "Needs indicator and account data", [])
        c = self.cfg
        budget = ctx.outputs.get("budget", {})
        timer = ctx.outputs.get("entry_timer", {})
        blocked_news = ctx.outputs.get("news", {}).get("blocked", {})
        fallback = c.get("fallback_pip_value_per_lot", {})

        # Current exposure
        open_risk = 0.0
        ccy_count: dict[str, int] = {}
        for p in acct.positions:
            spec = acct.symbols.get(p.symbol)
            if p.sl:
                loss = (p.open_price - p.sl) * p.side
                open_risk += max(0.0, loss) * money_per_unit(spec, p.symbol, fallback) * p.volume
            for cur in exposure_currencies(p.symbol):
                ccy_count[cur] = ccy_count.get(cur, 0) + 1
        bal = acct.balance or 1
        heat = open_risk / bal * 100
        per_trade = bal * c.get("risk_per_trade_pct", 1.0) / 100
        per_trade = min(per_trade, budget.get("risk_left", per_trade))

        rows = []
        for r in ctx.outputs.get("scanner", {}).get("ready", []):
            s = r.setup
            spec = acct.symbols.get(r.symbol)
            checks: list[str] = []
            if not s.has_plan:
                checks.append("no entry/stop from the indicator")
            if not budget.get("new_risk_allowed", False):
                checks.append(budget.get("reason") or "budget closed")
            if c.get("require_trading_window", True):
                w_open, w_reason = timer.get("by_class", {}).get(asset_class(r.symbol), (timer.get("window_open", True), timer.get("reason", "")))
                if not w_open:
                    checks.append(w_reason or "outside window")
            if c.get("require_no_news", True) and r.symbol in blocked_news:
                checks.append("news: " + blocked_news[r.symbol])
            cls_limit = c.get("max_positions_per_class", {}).get(asset_class(r.symbol))
            if cls_limit is not None and sum(1 for p in acct.positions if asset_class(p.symbol) == asset_class(r.symbol)) >= cls_limit:
                checks.append(f"max {asset_class(r.symbol)} positions open")
            if len(acct.positions) >= c.get("max_positions", 3):
                checks.append("max positions open")
            if any(p.symbol == r.symbol and p.side == s.side for p in acct.positions):
                checks.append("already in this trade")
            for cur in exposure_currencies(r.symbol):
                if ccy_count.get(cur, 0) >= c.get("max_same_currency", 2):
                    checks.append(f"too much {cur} exposure")
            dist = s.risk_distance
            if dist and r.spread and c.get("max_spread_risk_pct", 0) and r.spread / dist * 100 > c["max_spread_risk_pct"]:
                checks.append(f"spread {r.spread / dist:.0%} of stop")
            per_unit = money_per_unit(spec, r.symbol, fallback)
            lots = size_lots(per_trade, dist, per_unit, spec)
            risk_money = lots * dist * per_unit
            if heat + risk_money / bal * 100 > c.get("max_open_risk_pct", 3.0):
                checks.append("total open risk cap")
            if s.has_plan and lots <= 0:
                checks.append("stop too wide for minimum lot")
            approved = not checks
            ticket = {"id": f"{r.symbol}-{s.side}-{s.event}", "symbol": r.symbol, "side": s.side, "volume": lots,
                      "entry": s.entry, "sl": s.stop, "tp": None, "target": s.target, "risk_money": round(risk_money, 2),
                      "approved": approved, "checks": checks, "trigger": s.trigger}
            tickets.append(ticket)
            rows.append({"cells": [r.symbol, side_name(s.side), f"{lots:.2f}", s.entry, s.stop, s.target,
                                   f"{risk_money:,.2f}", "OK" if approved else "; ".join(checks)],
                         "tone": ("buy" if s.side == 1 else "sell") if approved else "muted"})
        approved_n = sum(t["approved"] for t in tickets)
        return self.panel("ok" if heat < c.get("max_open_risk_pct", 3.0) else "warn",
                          f"Open risk {heat:.1f}% of {c.get('max_open_risk_pct', 3.0)}% | {approved_n} ticket(s) approved", [
            kv([["Risk per trade", f"{per_trade:,.2f} {acct.currency} ({c.get('risk_per_trade_pct', 1.0)}%)"],
                ["Open risk", f"{open_risk:,.2f} ({heat:.1f}%)", "warn" if heat >= c.get("max_open_risk_pct", 3.0) else "ok"],
                ["Positions", f"{len(acct.positions)} / {c.get('max_positions', 3)}"]]),
            table(["Symbol", "Side", "Lots", "Entry", "Stop", "Trail from", "Risk", "Checks"], rows, "No Ready setups right now"),
        ])
