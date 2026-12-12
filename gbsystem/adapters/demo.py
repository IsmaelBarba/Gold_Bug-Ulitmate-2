"""Synthetic data so the dashboard can be tried without MetaTrader.

Prices random-walk, setups cycle through Watching -> Preview -> Ready, and
orders are filled in memory. Nothing here touches a broker.
"""
from __future__ import annotations

import math
import random
import time
import uuid

from ..contract import Account, Position, Snapshot, SymbolSpec
from .base import Adapter

SYMBOLS = {"EURUSD": (1.0850, 5, 10.0), "GBPUSD": (1.2700, 5, 10.0), "USDJPY": (151.20, 3, 6.6),
           "AUDUSD": (0.6600, 5, 10.0), "EURJPY": (163.90, 3, 6.6), "GBPJPY": (192.10, 3, 6.6),
           "USDCAD": (1.3600, 5, 7.3), "NZDUSD": (0.6050, 5, 10.0), "XAUUSD": (2650.0, 2, 1.0),
           "NAS100": (20500.0, 1, 1.0), "US500": (5900.0, 1, 1.0), "US30": (43800.0, 1, 1.0),
           "BTCUSD": (97000.0, 2, 1.0), "ETHUSD": (3600.0, 2, 1.0)}


DEMO_BRIEFS = ["Weak breakout", "Trending H4", "Currency map", "Not held yet", "Extended"]


def DEMO_OPTIONS(rows):
    """What GoldBug v2.51 exports: every v2.50 option on (its defaults), with rows held back."""
    briefs = [r["setup"].get("brief", "") for r in rows if r["setup"]["state"] == 4]
    names = ["Quality >=0.98", "Order: slow leads", "H4 ranging", "Held 2 bars", "Strongest only",
             "Cur map >=4", "Map display", "Opp-break alert"]
    match = {0: "Weak breakout", 1: "Slot order", 3: "Not held yet", 4: "Not the strongest", 5: "Currency map"}
    out = []
    for k, n in enumerate(names):
        count = -1 if k == 6 else 0 if k == 7 else sum(1 for b in briefs if (b.startswith(("Trending ", "Ranging ")) if k == 2 else b == match.get(k)))
        out.append({"id": k, "name": n, "on": True, "count": count, "tip": ""})
    return {"preset": "v2.40 gates", "items": out}


class DemoAdapter(Adapter):
    name = "demo"
    can_trade = True

    def __init__(self, cfg: dict, root=None, seed: int = 7):
        self.rng = random.Random(seed)
        self.t0 = time.time()
        self.price = {s: p for s, (p, _, _) in SYMBOLS.items()}
        self.phase = {s: self.rng.randint(0, 40) for s in SYMBOLS}
        self.side = {s: self.rng.choice([1, -1]) for s in SYMBOLS}
        self.event = {s: int(time.time()) - self.phase[s] * 60 for s in SYMBOLS}
        self.balance = 10_000.0
        self.positions: list[Position] = []
        self.results: list[dict] = []
        self.ticket = 5000
        now = int(time.time())
        self.deals = self._history(now)
        self.candles = {s: self._candles(s, now) for s in SYMBOLS}

    def _history(self, now: int) -> list[dict]:
        deals, pid = [], 100
        for i in range(30):
            sym = self.rng.choice(list(SYMBOLS))
            t_in = now - (30 - i) * 86400 + self.rng.randint(0, 20000)
            win = self.rng.random() < 0.48
            pnl = round(self.rng.uniform(150, 260) if win else -self.rng.uniform(80, 110), 2)
            deals.append({"ticket": 900 + 2 * i, "position": pid, "symbol": sym, "type": 0, "entry": 0, "volume": 0.2,
                          "price": SYMBOLS[sym][0], "profit": 0.0, "commission": -1.4, "swap": 0.0, "sl": 0,
                          "time": t_in, "magic": 240240, "comment": "GB2 demo"})
            deals.append({"ticket": 901 + 2 * i, "position": pid, "symbol": sym, "type": 1, "entry": 1, "volume": 0.2,
                          "price": SYMBOLS[sym][0], "profit": pnl, "commission": -1.4, "swap": 0.0, "sl": 0,
                          "time": t_in + self.rng.randint(3600, 40000), "magic": 240240, "comment": "GB2 demo"})
            self.balance += pnl - 2.8
            pid += 1
        return deals

    def _candles(self, sym: str, now: int) -> list[list[float]]:
        p, d, _ = SYMBOLS[sym]
        out, step = [], p * 0.0015
        start = now - now % 7200
        for i in range(10):
            o = p + self.rng.uniform(-step, step)
            c = o + self.rng.uniform(-step, step)
            out.append([start - i * 7200, round(o, d), round(max(o, c) + step * 0.3, d), round(min(o, c) - step * 0.3, d), round(c, d)])
        return out

    def _tick(self):
        for s, (p0, d, _) in SYMBOLS.items():
            vol = p0 * 0.0002
            self.price[s] = round(self.price[s] + self.rng.gauss(0, vol), d)
            self.phase[s] = (self.phase[s] + 1) % 60
            if self.phase[s] == 0:
                self.side[s] = self.rng.choice([1, -1])
                self.event[s] = int(time.time())
        for pos in self.positions:
            pos.price = self.price[pos.symbol]
            pip_val = SYMBOLS[pos.symbol][2]
            pos.profit = round((pos.price - pos.open_price) * pos.side / (10 ** -(SYMBOLS[pos.symbol][1] - 1)) * pip_val * pos.volume, 2)

    def read(self):
        self._tick()
        now = int(time.time())
        rows = []
        for s, (p0, d, _) in SYMBOLS.items():
            ph, side, px = self.phase[s], self.side[s], self.price[s]
            state = 1 if ph < 25 else 2 if ph < 35 else 3 if ph < 50 else 4
            atr = p0 * 0.003
            entry = px if state in (2, 3, 4) else None
            stop = round(px - side * atr, d) if entry else None
            target = round(px + side * 2 * atr, d) if entry else None
            spread = 10 ** -(d - 1) * 0.8 if d in (3, 5) else 10 ** -d * 30
            pct = [round(self.rng.uniform(40, 100) * side, 1) for _ in range(4)] + [None]
            rows.append({
                "symbol": s, "digits": d, "bid": px, "ask": round(px + spread, d),
                "setup": {"state": state, "side": side if state > 1 else 0,
                          "reason": {1: "Waiting for 3 of 4 Matrix slots", 2: "Live candle, not closed yet",
                                     3: "All gates passed", 4: "Extended: price 1.3 ATR past the box"}[state],
                          "trigger": "Matrix 3/4 + XU", "brief": "", "event": self.event[s], "since": self.event[s],
                          "entry": entry, "stop": stop, "target": target},
                "locks": {"directions": [side, side, side if ph % 3 else -side, side, side, -side if ph % 5 == 0 else side],
                          "opportunities": [0, 0, 0, 0, side if state == 3 else 0, 0], "full_opportunity": side if state == 3 else 0,
                          "stage": 2, "bias": side, "ready": True, "full_signal_time": now - 1800},
                "matrix": {"pct": pct, "color_code": side if state == 3 else 2 * side, "conflict": False,
                           "side": side if state >= 2 else 0, "quality": round(self.rng.uniform(-1.5, 3.0), 2) if state >= 2 else None},
                "error": ""})
            if state == 4:   # demo: some blocks come from the v2.50 options
                brief = DEMO_BRIEFS[ph % len(DEMO_BRIEFS)]
                rows[-1]["setup"]["brief"] = brief
                rows[-1]["setup"]["reason"] = brief + " | " + rows[-1]["setup"]["reason"]
        snap = Snapshot.from_dict({"schema": "gb.snapshot/1", "profile": "GoldBug + XU (demo)", "server_time": now + 7200,
                                   "local_time": now, "gmt_time": now, "chart_symbol": "EURUSD",
                                   "lock_timeframes": ["D1", "H4", "H1", "M30", "M15", "M5"],
                                   "settings": {"target_r": 2.0, "breakeven_r": 1.0, "trail_bars": 1, "stop_tf": "H2"},
                                   "version": "2.51", "currency_breakouts": self._cmap(rows), "options": DEMO_OPTIONS(rows), "bstrength": self._bsm(),
                                   "rows": rows})
        tick_values = {"XAUUSD": 1.0, "NAS100": 0.1, "US500": 0.1, "US30": 0.1, "BTCUSD": 0.01, "ETHUSD": 0.01}
        specs = {s: SymbolSpec(digits=d, point=10 ** -d, tick_value=tick_values.get(s, pv / 10),
                               tick_size=10 ** -d, vol_min=0.01, vol_step=0.01, vol_max=50, spread_points=8,
                               candles=self.candles[s]) for s, (_, d, pv) in SYMBOLS.items()}
        equity = self.balance + sum(p.profit for p in self.positions)
        acct = Account(currency="USD", balance=round(self.balance, 2), equity=round(equity, 2), free_margin=round(equity * 0.9, 2),
                       trading_allowed=True, magic=240240, server_time=now + 7200, gmt_time=now, stop_tf="H2",
                       positions=list(self.positions), symbols=specs, deals=list(self.deals))
        return snap, acct, ["Demo data: synthetic prices, no broker connected."]

    def _bsm(self):
        ccys = ["USD", "EUR", "GBP", "JPY", "AUD", "NZD", "CAD", "CHF"]
        t = time.time() - self.t0
        vals = {c: round(80 * math.sin(t / 300 + i * 0.8), 1) for i, c in enumerate(ccys)}
        order = sorted(ccys, key=lambda c: -vals[c])
        cur = {c: {"combined": vals[c], "move": 1 if math.cos(t / 300 + i * 0.8) > 0 else -1, "rank": order.index(c) + 1,
                   "frames": [round(vals[c] * k, 1) for k in (1.2, 0.9, 0.7)]} for i, c in enumerate(ccys)}
        pairs = [p for p in SYMBOLS if p[:3] in ccys and p[3:6] in ccys]
        best = []
        for p in pairs:
            b, q = cur[p[:3]]["rank"], cur[p[3:6]]["rank"]
            if b <= 3 and q >= 6:
                best.append({"pair": p, "side": 1, "spread": vals[p[:3]] - vals[p[3:6]]})
            elif q <= 3 and b >= 6:
                best.append({"pair": p, "side": -1, "spread": vals[p[3:6]] - vals[p[:3]]})
        best.sort(key=lambda x: -x["spread"])
        return {"frames": ["M15", "H1", "H4"], "top_n": 3, "pairs_found": 28, "currencies": cur, "best": best[:4]}

    @staticmethod
    def _cmap(rows):
        m = {c: 0 for c in ("USD", "EUR", "GBP", "JPY", "CHF", "CAD", "AUD", "NZD")}
        for r in rows:
            b, q, sd = r["symbol"][:3], r["symbol"][3:6], r["matrix"]["side"]
            if b in m and q in m and sd:
                m[b] += sd
                m[q] -= sd
        return m

    def bars(self, symbols):
        out = {}
        for sym in symbols:
            if sym not in SYMBOLS:
                continue
            if not hasattr(self, "_bars"):
                self._bars = {}
            if sym not in self._bars:
                rng, (p, d, _) = random.Random(sym), SYMBOLS[sym]
                now = int(time.time()) // 900 * 900
                bars, c = [], p
                for i in range(3000, 0, -1):
                    t = now - i * 900
                    if time.gmtime(t).tm_wday >= 5:
                        continue
                    o = c
                    c = o * (1 + rng.gauss(0, 0.0009))
                    hi, lo = max(o, c) * (1 + abs(rng.gauss(0, 0.0004))), min(o, c) * (1 - abs(rng.gauss(0, 0.0004)))
                    bars.append([t, round(o, d), round(hi, d), round(lo, d), round(c, d)])
                self._bars[sym] = bars
            out[sym] = self._bars[sym]
        return out

    def send_command(self, command: dict) -> str:
        cid = command.get("id") or uuid.uuid4().hex[:12]
        action, sym = command.get("action"), command.get("symbol", "")
        ok, msg, ticket = True, "done (demo)", 0
        if action in ("BUY", "SELL"):
            self.ticket += 1
            ticket = self.ticket
            px = self.price.get(sym, 0)
            self.positions.append(Position(ticket=ticket, symbol=sym, side=1 if action == "BUY" else -1,
                                           volume=float(command.get("volume", 0.01)), open_price=px, price=px,
                                           sl=float(command.get("sl") or 0), tp=float(command.get("tp") or 0), profit=0.0,
                                           open_time=int(time.time()), magic=240240, comment=command.get("comment", "")))
        elif action == "MODIFY":
            ticket = int(command.get("ticket", 0))
            for p in self.positions:
                if p.ticket == ticket:
                    p.sl = float(command.get("sl") or p.sl)
                    p.tp = float(command.get("tp") or p.tp)
        elif action == "CLOSE":
            ticket = int(command.get("ticket", 0))
            keep = []
            for p in self.positions:
                if p.ticket == ticket:
                    self.balance += p.profit
                    now = int(time.time())
                    self.deals += [{"ticket": now, "position": p.ticket, "symbol": p.symbol, "type": 0 if p.side == 1 else 1, "entry": 0,
                                    "volume": p.volume, "price": p.open_price, "profit": 0.0, "commission": 0, "swap": 0, "sl": p.sl,
                                    "time": p.open_time, "magic": p.magic, "comment": p.comment},
                                   {"ticket": now + 1, "position": p.ticket, "symbol": p.symbol, "type": 1 if p.side == 1 else 0, "entry": 1,
                                    "volume": p.volume, "price": p.price, "profit": p.profit, "commission": 0, "swap": 0, "sl": p.sl,
                                    "time": now, "magic": p.magic, "comment": p.comment}]
                else:
                    keep.append(p)
            self.positions = keep
        else:
            ok, msg = False, f"unknown action {action}"
        self.results.append({"id": cid, "ok": ok, "message": msg, "ticket": str(ticket)})
        return cid

    def poll_results(self) -> list[dict]:
        out, self.results = self.results, []
        return out
