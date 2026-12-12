"""Decision aid: what the backtests found actually changes a breakout's result.

Six years of tests (2020-2026, 25 FX pairs, gold, indices, against a matched
coin-flip control) found that no GoldBug filter predicts direction. What did
change the result was cost:

  * Cost as a share of the stop. Spread + commission is paid on every trade.
    At 5% of the stop it costs 0.05R before the trade moves; tight stops at
    15-20% made every rule lose. Trades kept to <= 5% lost about half as much.
  * Session. Breaks in the first two hours of London (03:00-05:00 New York) or
    New York (08:00-10:00) lost about -0.025R against -0.055R at other hours,
    because spreads are tighter and the move is real liquidity.
  * News ahead. A scheduled high-impact release can jump through the stop, so
    the stop no longer caps the loss at 1R.

None of these choose BUY or SELL for you. They tell you what the trade will
cost and what could break the stop. The judgement journal then measures
whether your own choices beat the indicator's.
"""
from __future__ import annotations

from datetime import datetime, timezone

from ..contract import SETUP_CONFIRMED, SETUP_PREVIEW, asset_class, exposure_currencies, side_name
from .base import Module, items, kv, table

try:
    from zoneinfo import ZoneInfo
except ImportError:  # pragma: no cover
    ZoneInfo = None


def _ny():
    try:
        return ZoneInfo("America/New_York")
    except Exception:
        return None


SESSIONS = [  # (label, start hour NY, end hour NY, tone)
    ("London open", 3, 5, "ok"),
    ("New York open", 8, 10, "ok"),
]


def session_of(epoch: float) -> tuple[str, str]:
    """('London open' | 'New York open' | 'Asia' | 'London' | 'New York' | 'Late', tone)."""
    ny = _ny()
    if ny is None:
        return "Unknown (pip install tzdata)", ""
    h = datetime.fromtimestamp(epoch, timezone.utc).astimezone(ny).hour
    for label, a, b, tone in SESSIONS:
        if a <= h < b:
            return label, tone
    if 5 <= h < 8:
        return "London", "warn"
    if 10 <= h < 17:
        return "New York", "warn"
    if 17 <= h < 19:
        return "Late (rollover)", "sell"
    return "Asia", "warn"


def commission_price(symbol: str, price: float, cfg: dict) -> float:
    """Round-trip commission in price units (0.7 bp of price for FX and metals by default)."""
    bp = (cfg.get("commission_bp") or {}).get(asset_class(symbol))
    if bp is None:
        bp = (cfg.get("commission_bp") or {}).get("default", 0.0)
    return price * float(bp) / 10_000


def cost_band(pct: float | None, cfg: dict) -> tuple[str, str]:
    if pct is None:
        return "unknown", "muted"
    good, bad = float(cfg.get("cost_good_pct", 5)), float(cfg.get("cost_bad_pct", 10))
    if pct <= good:
        return f"<= {good:g}%", "ok"
    if pct <= bad:
        return f"{good:g}-{bad:g}%", "warn"
    return f"> {bad:g}%", "sell"


def assess(row, now: float, news_events: list[dict], blocked: dict, window: tuple[bool, str] | None, cfg: dict,
           recent: list[dict] | None = None) -> dict:
    """The facts for one setup. Pure function so the journal can store them with each signal."""
    s = row.setup
    price = row.mid or s.entry or 0.0
    dist = s.risk_distance
    cost = row.spread + commission_price(row.symbol, price, cfg)
    cost_pct = round(cost / dist * 100, 1) if dist and cost else None
    band, band_tone = cost_band(cost_pct, cfg)
    sess, sess_tone = session_of(now)
    curs = set(exposure_currencies(row.symbol))
    nxt = next((e for e in news_events if e["currency"] in curs and e["time"] >= now - 900), None)
    news_min = int((nxt["time"] - now) / 60) if nxt else None
    near = float(cfg.get("news_warn_hours", 4)) * 60
    if row.symbol in blocked:
        news_text, news_tone = f"Blackout now: {blocked[row.symbol]}", "sell"
    elif nxt and news_min is not None and news_min <= near:
        news_text, news_tone = f"{nxt['currency']} {nxt['title']} in {news_min // 60}h {news_min % 60:02d}m", "warn"
    elif nxt:
        news_text, news_tone = f"Clear for {news_min // 60}h ({nxt['currency']} {nxt['title']})", "ok"
    else:
        news_text, news_tone = "No high-impact news in the calendar window", "ok"
    # Following the first 15-30 min move after a US release lost about 0.12R a trade vs the coin flip (2020-26)
    chase = float(cfg.get("news_chase_min", 30)) * 60
    spike = next((e for e in reversed(recent or []) if e["currency"] in curs and 0 <= now - e["time"] <= chase), None)
    if spike:
        news_text = f"{spike['currency']} {spike['title']} {int((now - spike['time']) / 60)} min ago: don't chase the spike"
        news_tone = "sell"
    flags = []
    if band_tone != "ok":
        flags.append("cost" if cost_pct is not None else "no stop")
    if sess_tone != "ok":
        flags.append("off-session")
    if news_tone != "ok":
        flags.append("news")
    if window is not None and not window[0]:
        flags.append("outside your window")
    return {
        "symbol": row.symbol, "side": s.side, "state": s.state, "event": s.event,
        "entry": s.entry, "stop": s.stop, "target": s.target, "risk": dist,
        "spread": row.spread, "cost": cost, "cost_pct": cost_pct, "cost_band": band, "cost_tone": band_tone,
        "session": sess, "session_tone": sess_tone,
        "news_min": news_min, "news_text": news_text, "news_tone": news_tone,
        "window_open": None if window is None else bool(window[0]), "window_reason": "" if window is None else window[1],
        "quality": getattr(row, "quality", None), "flags": flags,
    }


class DecisionAidModule(Module):
    key = "decision_aid"
    title = "Decision aid"

    def update(self, ctx):
        snap = ctx.snapshot
        out: dict = {"by_symbol": {}}
        ctx.outputs[self.key] = out
        if snap is None:
            return self.panel("idle", "Waiting for the indicator", [])
        news = ctx.outputs.get("news", {})
        timer = ctx.outputs.get("entry_timer", {})
        mine = ctx.outputs.get("judgement", {}).get("buckets", {})
        states = set(self.cfg.get("show_states", [SETUP_PREVIEW, SETUP_CONFIRMED]))
        rows = [r for r in snap.rows if r.setup.state in states and r.setup.side]
        rows.sort(key=lambda r: (r.setup.state != SETUP_CONFIRMED, r.symbol))
        table_rows, clean = [], 0
        for r in rows:
            cls = asset_class(r.symbol)
            window = timer.get("by_class", {}).get(cls)
            a = assess(r, ctx.now, news.get("events", []), news.get("blocked", {}), window, self.cfg, news.get("recent", []))
            out["by_symbol"][r.symbol] = a
            if not a["flags"]:
                clean += 1
            rec = mine.get(f"cost:{a['cost_band']}") or {}
            rec_s = mine.get(f"session:{a['session']}") or {}
            record = "; ".join(x for x in (
                f"cost {a['cost_band']}: {rec['text']}" if rec.get("text") else "",
                f"{a['session']}: {rec_s['text']}" if rec_s.get("text") else "") if x) or "not enough of your trades yet"
            sid = f"{r.symbol}|{r.setup.side}|{r.setup.event}"
            actions = []
            if r.setup.state == SETUP_CONFIRMED:
                actions = [{"label": "Taking it", "module": "judgement", "action": "intent", "payload": {"id": sid, "decision": "take"}}] + [
                    {"label": f"Skip: {why}", "module": "judgement", "action": "intent", "payload": {"id": sid, "decision": "skip", "reason": why}}
                    for why in self.cfg.get("quick_skip_reasons", ["cost", "news", "chart"])]
            tone = "" if len(a["flags"]) <= 1 else "muted"
            table_rows.append({"cells": [
                r.symbol, side_name(r.setup.side), r.setup.label,
                f"{a['cost_pct']:.1f}%" if a["cost_pct"] is not None else "-",
                a["session"], a["news_text"],
                "Open" if a["window_open"] in (True, None) else "Closed",
                ", ".join(a["flags"]) or "all clear", record], "tone": tone, "actions": actions})
        ready = sum(1 for r in rows if r.setup.state == SETUP_CONFIRMED)
        summary = f"{clean} of {len(rows)} setups clear on cost, session and news" if rows else "No Preview or Ready setups"
        notes = [
            {"text": "These do not pick BUY or SELL. In six years of tests nothing from price did. They show what a trade costs and what can jump its stop.", "tone": "muted"},
            {"text": f"Cost of stop: spread + commission. <= {self.cfg.get('cost_good_pct', 5)}% lost about half as much as wider; > {self.cfg.get('cost_bad_pct', 10)}% made every rule lose.", "tone": "muted"},
            {"text": "Session: breaks at the London open (03-05 NY) or New York open (08-10 NY) lost about -0.025R vs -0.055R at other hours.", "tone": "muted"},
            {"text": "News: chasing the first 15-30 min move after US releases (NFP, CPI, FOMC...) lost about 0.12R a trade vs the coin flip, 2020-26.", "tone": "muted"},
            {"text": "Exit: dropping breakeven for a plain 2R target lost -0.043R vs -0.072R; a 4x H1 ATR stop, 1.5R target and 12 h limit lost least (-0.026R).", "tone": "muted"},
            {"text": "Press Taking it / Skip so the judgement journal knows why. It logs every Ready signal and your trades either way.", "tone": "info"},
        ]
        return self.panel("ok" if clean else ("warn" if rows else "idle"), summary, [
            table(["Symbol", "Side", "Status", "Cost of stop", "Session", "News ahead", "Your window", "Flags", "Your record here"],
                  table_rows, "No Preview or Ready setups right now"),
            items(notes, ""),
        ])
