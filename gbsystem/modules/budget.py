"""Budget manager: loss limits per day / week / month and a losing-streak pause.

Same rules as the `drawdown-circuit-breaker` skill, computed live from MT5 deals.
Publishes `new_risk_allowed` and `risk_left` for the risk manager.
"""
from __future__ import annotations

from datetime import datetime, timedelta, timezone

from .analyst import build_trades
from .base import Module, kv


def period_starts(now: datetime) -> dict[str, datetime]:
    day = now.replace(hour=0, minute=0, second=0, microsecond=0)
    return {"day": day, "week": day - timedelta(days=day.weekday()), "month": day.replace(day=1)}


class BudgetModule(Module):
    key = "budget"
    title = "Budget manager"

    def update(self, ctx):
        acct = ctx.account
        if acct is None:
            ctx.outputs[self.key] = {"new_risk_allowed": False, "risk_left": 0.0, "reason": "No account data"}
            return self.panel("idle", "Waiting for the account bridge", [])
        now = datetime.fromtimestamp(ctx.now, timezone.utc)
        trades = build_trades(acct.deals)
        starts = period_starts(now)
        pnl = {k: sum(t["pnl"] for t in trades if t["close_time"] >= v.timestamp()) for k, v in starts.items()}
        open_pnl = sum(p.profit + p.swap for p in acct.positions)
        limits = {"day": self.cfg.get("max_daily_loss_pct", 3.0), "week": self.cfg.get("max_weekly_loss_pct", 6.0),
                  "month": self.cfg.get("max_monthly_loss_pct", 10.0)}
        rows, allowed, reasons, left = [], True, [], float("inf")
        for k in ("day", "week", "month"):
            start_bal = acct.balance - pnl[k]
            limit = start_bal * limits[k] / 100
            used = max(0.0, -(pnl[k] + min(0.0, open_pnl)))
            remaining = limit - used
            left = min(left, remaining)
            tone = "ok" if remaining > limit * 0.34 else "warn" if remaining > 0 else "sell"
            rows.append([f"This {k}", f"{pnl[k]:+,.2f}  (limit -{limit:,.0f}, {max(0, remaining):,.0f} left)", tone])
            if remaining <= 0:
                allowed = False
                reasons.append(f"{k} loss limit reached")
        streak = 0
        for t in reversed(trades):
            if t["pnl"] > 0:
                break
            streak += 1
        pause_n = int(self.cfg.get("losing_streak_pause", 3))
        if pause_n and streak >= pause_n and trades:
            until = trades[-1]["close_time"] + 3600 * float(self.cfg.get("pause_hours_after_streak", 24))
            if ctx.now < until:
                allowed = False
                reasons.append(f"{streak} losses in a row: paused until {datetime.fromtimestamp(until, timezone.utc):%a %H:%M} UTC")
        target = acct.balance - pnl["month"]
        target_amt = target * self.cfg.get("monthly_profit_target_pct", 8.0) / 100
        rows += [["Balance / equity", f"{acct.balance:,.2f} / {acct.equity:,.2f} {acct.currency}"],
                 ["Open P&L", f"{open_pnl:+,.2f}", "buy" if open_pnl >= 0 else "sell"],
                 ["Month target", f"{pnl['month']:+,.0f} of {target_amt:,.0f} ({(pnl['month'] / target_amt if target_amt else 0):.0%})"],
                 ["Losing streak", streak, "warn" if streak >= 2 else ""],
                 ["New trades", "Allowed" if allowed else "Paused: " + "; ".join(reasons), "ok" if allowed else "sell"]]
        ctx.outputs[self.key] = {"new_risk_allowed": allowed, "risk_left": max(0.0, left), "reason": "; ".join(reasons), "pnl": pnl}
        if not allowed:
            ctx.notify("Budget: new trades paused (" + "; ".join(reasons) + ")", "warn", self.key, "budget:" + ";".join(reasons))
        return self.panel("ok" if allowed else "alert", "New trades allowed" if allowed else "Paused: " + reasons[0], [kv(rows)])
