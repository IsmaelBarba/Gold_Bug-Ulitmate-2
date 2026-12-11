"""GoldBug Matrix backtest.

Replays GoldBug Ultimate 2 v2.40's setup logic (ProfileSetup / FreshEvaluate /
BreakoutCheck) on M5 history, one decision at every M15 close, and scores each
trade with the Time Machine's exit rules (stop, breakeven at 1R, then trail
beyond the current H2 candle from 2R; 72 h horizon).

Input: a folder of <NAME>_M5.csv files (time,open,high,low,close,spread) with
time in broker SERVER seconds (GMT+2/+3, i.e. New York + 7 h), as written by
mql5/Scripts/GB_ExportHistory.mq5.

Usage: python -m backtest.matrix_bt DATA_DIR OUT_DIR [--from YYYY-MM-DD] [--to YYYY-MM-DD]
"""
from __future__ import annotations

import argparse
import csv
import json
import math
import os
from dataclasses import dataclass, field

import numpy as np
import pandas as pd

from .tfprofile import BASE, METER_TF, PROFILE, ROLE, bar_start, describe, hours, load_base, warm_days

# Timeframe roles. In the base profile (GB_TF_PROFILE=M15) these are the real M5..D1; other profiles shift them.
M5, M15, M30, H1, H2, H4, D1 = (ROLE[k] for k in ("M5", "M15", "M30", "H1", "H2", "H4", "D1"))
REAL_DAY = 86400

# ---- GoldBug inputs (v2.40 defaults as shipped in the user's file) ----
SLOTS = [(H1, 16, True), (H4, 2, True), (H1, 8, True), (M15, 16, False)]  # tf, lookback, live
MIN_SLOTS = 3
MAX_AGE = 2
MIN_BOX_ATR = 1.0
MAX_EXT_ATR = 1.0
XU_NEUTRAL_ATR = 0.10
MA_PERIOD = 24
SWING_BUF_ATR = 0.05
STOP_BARS = 3
TARGET_R = 2.0
BE_R = 1.0
MAX_SPREAD_RISK = 0.10
PAIR_MIN = 5.0
CUR_HALF = 0.5
BREAK_MIN_ATR = 0.5
BODY_PCT = 60.0
OUTER_PCT = 33.0
HILO = 3
LOCK_FRAMES = [(H4, True), (H1, True), (M30, True), (M15, False), (M5, True)]
DOT_FRAMES = [H4, H2, H1, M30, M15]                 # XU MA dots, live
XU_FRAMES = [(M15, False), (H1, True), (H4, True)]  # XU gate: M15 closed, H1/H4 live
HORIZON_H = 72
SERVER_MINUS_NY = 7

BASKET = ["EURUSD", "GBPUSD", "AUDUSD", "USDJPY", "USDCHF", "USDCAD", "EURAUD", "EURCAD", "EURCHF", "EURGBP",
          "EURJPY", "GBPJPY", "GBPCHF", "NZDUSD", "AUDCAD", "AUDJPY", "CHFJPY", "AUDNZD", "NZDJPY", "NZDCAD",
          "NZDCHF", "GBPNZD", "EURNZD", "GBPCAD", "GBPAUD", "AUDCHF", "CADCHF", "CADJPY"]
CURRENCIES = ["USD", "EUR", "GBP", "CHF", "JPY", "CAD", "AUD", "NZD"]
SCANNER = ["EURUSD", "GBPUSD", "USDJPY", "USDCAD", "AUDUSD", "NZDUSD", "EURGBP", "EURJPY", "GBPJPY", "AUDJPY",
           "NZDJPY", "CADJPY", "EURAUD", "EURCAD", "EURNZD", "GBPAUD", "GBPCAD", "GBPNZD", "AUDCAD", "AUDNZD",
           "NZDCAD", "XAUUSD", "NAS100"]
if os.environ.get("GB_SYMBOLS"):
    SCANNER = os.environ["GB_SYMBOLS"].split(",")

# Typical retail spreads, used only when the data has no spread column values.
DEFAULT_SPREAD = {"EURUSD": 1.0, "GBPUSD": 1.3, "USDJPY": 1.2, "USDCAD": 1.6, "AUDUSD": 1.2, "NZDUSD": 1.8,
                  "EURGBP": 1.5, "EURJPY": 1.8, "GBPJPY": 2.5, "AUDJPY": 2.0, "NZDJPY": 2.5, "CADJPY": 2.3,
                  "EURAUD": 2.5, "EURCAD": 2.5, "EURNZD": 3.5, "GBPAUD": 3.0, "GBPCAD": 3.0, "GBPNZD": 4.5,
                  "AUDCAD": 2.2, "AUDNZD": 2.5, "NZDCAD": 3.0}


def pip_of(name):
    if name == "XAUUSD":
        return 0.1
    if name == "NAS100":
        return 1.0
    return 0.01 if name.endswith("JPY") else 0.0001


def default_spread(name):
    if name == "XAUUSD":
        return 0.30
    if name == "NAS100":
        return 1.5
    return DEFAULT_SPREAD.get(name, 2.0) * pip_of(name)


# --------------------------------------------------------------------------------------------
class TF:
    """Closed bars of one timeframe built from M5, plus per-M5-row running (partial) bar."""

    def __init__(self, m5: pd.DataFrame, sec: int):
        t = m5["time"].to_numpy()
        start = bar_start(t, sec)
        self.sec = sec
        self.row_start = start
        g = pd.Series(start)
        same = np.r_[False, start[1:] == start[:-1]]
        grp = np.cumsum(~same) - 1
        o = m5["open"].to_numpy(); h = m5["high"].to_numpy(); l = m5["low"].to_numpy(); c = m5["close"].to_numpy()
        self.run_open = pd.Series(o).groupby(grp).transform("first").to_numpy()
        self.run_high = pd.Series(h).groupby(grp).cummax().to_numpy()
        self.run_low = pd.Series(l).groupby(grp).cummin().to_numpy()
        self.same_prev = same
        agg = pd.DataFrame({"g": grp, "s": start, "o": o, "h": h, "l": l, "c": c}).groupby("g").agg(
            s=("s", "first"), o=("o", "first"), h=("h", "max"), l=("l", "min"), c=("c", "last"))
        self.s = agg["s"].to_numpy(); self.o = agg["o"].to_numpy(); self.h = agg["h"].to_numpy()
        self.l = agg["l"].to_numpy(); self.c = agg["c"].to_numpy()
        pc = np.r_[self.c[0], self.c[:-1]]
        tr = np.maximum(self.h, pc) - np.minimum(self.l, pc)
        tr[0] = self.h[0] - self.l[0]
        self.atr14 = pd.Series(tr).rolling(14).mean().to_numpy()       # atr14[k] = mean TR of k-13..k
        med = (self.h + self.l) / 2
        self.ema = pd.Series(med).ewm(alpha=2 / (MA_PERIOD + 1), adjust=False).mean().to_numpy().copy()
        self.ema[: MA_PERIOD * 3] = np.nan
        self.med = med
        self._roll = {}
        # Gann HiLo(3) state per closed bar
        ah = pd.Series(self.h).rolling(HILO).mean().shift(1).to_numpy()
        al = pd.Series(self.l).rolling(HILO).mean().shift(1).to_numpy()
        gann = np.zeros(len(self.c), dtype=np.int8)
        g0 = 0
        for k in range(len(self.c)):
            if not math.isnan(ah[k]):
                if self.c[k] > ah[k]:
                    g0 = 1
                elif self.c[k] < al[k]:
                    g0 = -1
            gann[k] = g0
        self.gann = gann
        self.avg_h3 = pd.Series(self.h).rolling(HILO).mean().to_numpy()   # avg of k-2..k
        self.avg_l3 = pd.Series(self.l).rolling(HILO).mean().to_numpy().copy()

    def slim(self):
        """Drop the per-row arrays once decisions are built (keeps closed bars and indicators)."""
        for k in ("row_start", "run_open", "run_high", "run_low", "same_prev"):
            setattr(self, k, None)
        return self

    def roll(self, L):
        if L not in self._roll:
            self._roll[L] = (pd.Series(self.h).rolling(L).max().to_numpy(), pd.Series(self.l).rolling(L).min().to_numpy())
        return self._roll[L]

    def closed_count(self, row):
        """Closed bars (start < start of the bar holding M5 row) for each row."""
        return np.searchsorted(self.s, self.row_start[row], side="left")

    def live(self, row, P):
        """Live bar (open, high, low) at the open of M5 row, price P."""
        sp = np.zeros_like(row, dtype=bool)
        ok = row > 0
        sp[ok] = self.same_prev[row[ok]]
        prev = np.maximum(row - 1, 0)
        o = np.where(sp, self.run_open[prev], P)
        h = np.where(sp, np.maximum(self.run_high[prev], P), P)
        l = np.where(sp, np.minimum(self.run_low[prev], P), P)
        return o, h, l


def take(a, idx):
    out = np.full(len(idx), np.nan)
    ok = (idx >= 0) & (idx < len(a))
    out[ok] = a[idx[ok]]
    return out


@dataclass
class Sym:
    name: str
    m5: pd.DataFrame
    tfs: dict = field(default_factory=dict)


def load(path, name):
    df = pd.read_csv(path)
    df = df.dropna().sort_values("time").drop_duplicates("time").reset_index(drop=True)
    df["time"] = df["time"].astype(np.int64)
    return df


# --------------------------------------------------------------------------------------------
def meter_frame(syms, dec_times: np.ndarray, loader=None):
    """Pair score and bucket of the live D1 bar (W1 on the D1 profile) for the 28 basket pairs at each decision.
    With a loader, pairs are read one at a time (low timeframes do not fit in memory all at once)."""
    score = {}; bucket = {}
    for p in BASKET:
        if loader is not None:
            df = loader(p)
            if df is None:
                continue
            s = Sym(p, df); s.tfs[METER_TF] = TF(df, METER_TF)
        elif p not in syms:
            continue
        else:
            s = syms[p]
        d1 = s.tfs[METER_TF]
        t = s.m5["time"].to_numpy()
        # decision row: first M5 row at or after T, accepted only if it is within 15 min and the same day
        row = np.searchsorted(t, dec_times, side="left")
        okr = row < len(t)
        rowc = np.minimum(row, len(t) - 1)
        P = s.m5["open"].to_numpy()[rowc]
        same_day = bar_start(t[rowc], METER_TF) == bar_start(dec_times, METER_TF)
        near = (t[rowc] - dec_times) < M15
        o, h, l = d1.live(rowc, P)
        rng = h - l
        with np.errstate(divide="ignore", invalid="ignore"):
            sc = np.where(o > P, -100 * (h - P) / rng, 100 * (P - l) / rng)
            pos = 100 * (P - l) / rng
        b = np.zeros(len(pos), dtype=float)
        for thr in [3, 10, 25, 40, 50, 60, 75, 90, 97]:
            b += (pos > thr)
        valid = okr & same_day & near & (rng > 0)
        score[p] = np.where(valid, sc, np.nan)
        bucket[p] = np.where(valid, b, np.nan)
    sc = pd.DataFrame(score, index=dec_times)
    bk = pd.DataFrame(bucket, index=dec_times)
    strength = {}
    for c in CURRENCIES:
        parts = []
        for p in bk.columns:
            if p[:3] == c:
                parts.append(bk[p])
            elif p[3:] == c:
                parts.append(9 - bk[p])
        strength[c] = pd.concat(parts, axis=1).mean(axis=1, skipna=True) if parts else pd.Series(np.nan, index=dec_times)
    return sc, pd.DataFrame(strength)


# --------------------------------------------------------------------------------------------
def matrix_states(s: Sym, drow, dec_m15, P):
    """Matrix readings at each decision. Returns dict keyed by box-filter flag (True/False)."""
    nD = len(drow)
    res = {}
    # per slot: live (now) reading and closed reading at each decision
    now_pct = []; now_ok = []; now_top = []; now_bot = []; now_atr = []
    cl_pct = []; cl_ok = []; cl_top = []; cl_bot = []; cl_atr = []
    for (sec, L, live) in SLOTS:
        tf = s.tfs[sec]
        rh, rl = tf.roll(L)
        n = tf.closed_count(drow)               # closed bars at T
        # closed reading: signal bar = n-1, box = bars n-1-L .. n-2
        m = n - 1
        top = take(rh, m - 1); bot = take(rl, m - 1); atr = take(tf.atr14, m - 1); cl = take(tf.c, m)
        half = (top - bot) / 2
        with np.errstate(divide="ignore", invalid="ignore"):
            pct = 100 * (cl - (top + bot) / 2) / half
        cl_pct.append(pct); cl_top.append(top); cl_bot.append(bot); cl_atr.append(atr)
        cl_ok.append((top - bot) >= MIN_BOX_ATR * atr)
        if live:
            top2 = take(rh, n - 1); bot2 = take(rl, n - 1); atr2 = take(tf.atr14, n - 1)
            half2 = (top2 - bot2) / 2
            with np.errstate(divide="ignore", invalid="ignore"):
                pct2 = 100 * (P - (top2 + bot2) / 2) / half2
            now_pct.append(pct2); now_top.append(top2); now_bot.append(bot2); now_atr.append(atr2)
            now_ok.append((top2 - bot2) >= MIN_BOX_ATR * atr2)
        else:
            now_pct.append(pct); now_top.append(top); now_bot.append(bot); now_atr.append(atr)
            now_ok.append(cl_ok[-1])
    now_pct = np.array(now_pct); cl_pct = np.array(cl_pct)
    for boxf in (True, False):
        nok = np.array(now_ok) if boxf else np.ones_like(now_pct, dtype=bool)
        cok = np.array(cl_ok) if boxf else np.ones_like(cl_pct, dtype=bool)
        up_now = ((now_pct >= 99) & nok).sum(0); dn_now = ((now_pct <= -99) & nok).sum(0)
        up_cl = ((cl_pct >= 99) & cok).sum(0); dn_cl = ((cl_pct <= -99) & cok).sum(0)
        side_now = np.where((up_now >= MIN_SLOTS) & (dn_now < MIN_SLOTS), 1, np.where((dn_now >= MIN_SLOTS) & (up_now < MIN_SLOTS), -1, 0))
        side_cl = np.where((up_cl >= MIN_SLOTS) & (dn_cl < MIN_SLOTS), 1, np.where((dn_cl >= MIN_SLOTS) & (up_cl < MIN_SLOTS), -1, 0))
        # FreshEvaluate (live mode): hist[j] = closed reading at decision d-(j-1), j=1..MAX_AGE+2
        age = np.full(nD, -1); late = np.zeros(nD, dtype=bool); event = np.full(nD, -1, dtype=np.int64)
        depth = MAX_AGE + 2
        for d in np.nonzero(side_now)[0]:
            sd = side_now[d]
            found = False
            for j in range(1, depth + 1):
                k = d - (j - 1)
                if k < 0:
                    break
                if side_cl[k] != sd:
                    a = j - 1
                    age[d] = a
                    event[d] = dec_m15[d] if a == 0 else dec_m15[d - (j - 2)]
                    late[d] = a > MAX_AGE
                    found = True
                    break
            if not found:
                late[d] = True; age[d] = depth
        # run-start event (for variants without the freshness rule)
        run_ev = np.full(nD, -1, dtype=np.int64)
        for d in range(nD):
            if side_now[d] != 0:
                run_ev[d] = run_ev[d - 1] if d > 0 and side_now[d - 1] == side_now[d] else dec_m15[d]
        # fastest qualifying slot on the trade side (strictly faster replaces; ties keep the first)
        fast = np.full(nD, -1)
        for d in np.nonzero(side_now)[0]:
            sd = side_now[d]; best = None
            for k, (sec, L, live) in enumerate(SLOTS):
                hit = now_pct[k, d] >= 99 if sd == 1 else now_pct[k, d] <= -99
                if hit and nok[k, d] and (best is None or sec < SLOTS[best][0]):
                    best = k
            fast[d] = -1 if best is None else best
        res[boxf] = dict(side=side_now, age=age, late=late, event=event, run_event=run_ev, fast=fast,
                         up=up_now, dn=dn_now)
    res["now_top"] = np.array(now_top); res["now_bot"] = np.array(now_bot); res["now_atr"] = np.array(now_atr)
    res["cl_top"] = np.array(cl_top); res["cl_bot"] = np.array(cl_bot); res["cl_atr"] = np.array(cl_atr)
    res["now_pct"] = now_pct
    return res


def xu_dir(tf: TF, drow, P, live):
    n = tf.closed_count(drow)
    atr = take(tf.atr14, n - 1)
    if live:
        o, h, l = tf.live(drow, P)
        gap = (h + l) / 2 - take(tf.ema, n - 1)
    else:
        gap = take(tf.med, n - 1) - take(tf.ema, n - 2)
    d = np.where(gap > 0, 1, -1)
    d = np.where(np.abs(gap) < XU_NEUTRAL_ATR * atr, 0, d)
    return np.where(np.isnan(gap) | np.isnan(atr), 0, d)


def lock_dir(tf: TF, drow, P, live):
    n = tf.closed_count(drow)
    g_prev = take(tf.gann.astype(float), n - 1)
    if not live:
        return np.nan_to_num(g_prev).astype(int)
    ah = take(tf.avg_h3, n - 1); al = take(tf.avg_l3, n - 1)
    d = np.where(P > ah, 1, np.where(P < al, -1, g_prev))
    return np.nan_to_num(d).astype(int)


def breakout_check(s: Sym, m15: TF, mx, d, k, side, hold_on=True):
    """BreakoutCheck on closed M15 bars j=1..MAX_AGE+2 before decision d. Returns dist_ok, hold_ok, body_ok."""
    n = m15n = mx["m15_n"][d]          # closed M15 bars at T (bar j is index n-j)
    maxj = max(2, MAX_AGE + 2)
    j1 = j2 = 0; e1 = e2 = a1 = a2 = 0.0
    for j in range(1, maxj + 1):
        dd = d - (j - 1)
        if dd < 0 or n - j < 0:
            break
        e = mx["cl_top"][k, dd] if side == 1 else mx["cl_bot"][k, dd]
        a = mx["cl_atr"][k, dd]
        if not (a > 0):
            break
        cj = m15.c[n - j]
        if side * (cj - e) <= 0:
            continue
        held = all(side * (m15.c[n - i] - e) > 0 for i in range(1, j))
        if not held:
            continue
        if j1 == 0:
            j1, e1, a1 = j, e, a
        if j >= 2:
            j2, e2, a2 = j, e, a
            break
    hold_ok = j2 > 0
    jb, eb, ab = (j2, e2, a2) if hold_on else (j1, e1, a1)
    if jb == 0:
        return False, hold_ok, False
    o, h, l, c = m15.o[n - jb], m15.h[n - jb], m15.l[n - jb], m15.c[n - jb]
    dist_ok = side * (c - eb) / ab >= BREAK_MIN_ATR
    rng = h - l
    body_ok = False
    if rng > 0:
        body = 100 * abs(c - o) / rng
        outer = 100 * ((h - c) if side == 1 else (c - l)) / rng
        body_ok = side * (c - o) > 0 and body >= BODY_PCT and outer <= OUTER_PCT
    return dist_ok, hold_ok, body_ok


def ny_window_ok(T):
    """Ismae's window: Mon 19:00 Chicago to Fri 08:00 New York, daily pause 14:00-19:00 Chicago."""
    ny = pd.to_datetime(T - SERVER_MINUS_NY * 3600, unit="s")
    dow = (ny.dayofweek.to_numpy() + 1) % 7         # 0 = Sunday, like MQL
    mins = ny.hour.to_numpy() * 60 + ny.minute.to_numpy()
    wm = dow * 1440 + mins
    inside = (wm >= 1 * 1440 + 19 * 60 + 60) & (wm < 5 * 1440 + 8 * 60)
    cm = (mins - 60) % 1440
    paused = (cm >= 14 * 60) & (cm < 19 * 60)
    if M15 >= REAL_DAY:
        return np.ones(len(wm), dtype=bool)    # daily decisions open at 17:00 NY, inside the pause: no session rule
    return inside & ~paused


# --------------------------------------------------------------------------------------------
def candidates(s: Sym, meter_sc, meter_st, t_from, t_to):
    """All decisions where the Matrix shows a side (with or without the box filter), with every check."""
    m5 = s.m5
    t = m5["time"].to_numpy()
    m15 = s.tfs[M15]
    # decision = open of each M15 bar (first M5 row in it)
    first = np.r_[True, m15.row_start[1:] != m15.row_start[:-1]]
    drow = np.nonzero(first)[0]
    T = m15.row_start[drow]
    P = m5["open"].to_numpy()[drow]
    spread_col = m5["spread"].to_numpy() if "spread" in m5 else np.zeros(len(m5))
    point = pip_of(s.name) / 10 if s.name not in ("XAUUSD", "NAS100") else (0.01 if s.name == "XAUUSD" else 0.1)
    spr = spread_col[drow] * point
    spr = np.where(spr > 0, spr, default_spread(s.name))
    mx = matrix_states(s, drow, T, P)
    mx["m15_n"] = m15.closed_count(drow)
    xu = np.array([xu_dir(s.tfs[f], drow, P, lv) for f, lv in XU_FRAMES])
    locks = np.array([lock_dir(s.tfs[f], drow, P, lv) for f, lv in LOCK_FRAMES])
    dots = np.array([xu_dir(s.tfs[f], drow, P, True) for f in DOT_FRAMES])
    h2 = s.tfs[H2]
    h2n = h2.closed_count(drow)
    o2, hh2, ll2 = h2.live(drow, P)
    lo3 = np.minimum(ll2, np.minimum(take(h2.l, h2n - 1), take(h2.l, h2n - 2)))
    hi3 = np.maximum(hh2, np.maximum(take(h2.h, h2n - 1), take(h2.h, h2n - 2)))
    satr = take(h2.atr14, h2n - 1)
    window = ny_window_ok(T)
    fx = s.name in BASKET
    if fx:
        sc = meter_sc[s.name].reindex(T).to_numpy() if s.name in meter_sc else np.full(len(T), np.nan)
        bs = meter_st[s.name[:3]].reindex(T).to_numpy(); qs = meter_st[s.name[3:]].reindex(T).to_numpy()
    # skip 15 days after any data gap longer than 5 days (indicators need to warm up again)
    tt = m5["time"].to_numpy()
    gap_end = tt[1:][np.diff(tt) > 5 * 86400]
    blocked = np.zeros(len(T), dtype=bool)
    for ge in gap_end:
        blocked |= (T >= ge) & (T < ge + warm_days(15) * 86400)
    rows = []
    for d in range(len(drow)):
        if T[d] < t_from or T[d] >= t_to or blocked[d]:
            continue
        for boxf in (True, False):
            st = mx[boxf]
            side = int(st["side"][d])
            if side == 0:
                continue
            k = int(st["fast"][d])
            if k < 0:
                continue
            entry = P[d] + (spr[d] if side == 1 else 0.0)
            stop = (lo3[d] - SWING_BUF_ATR * satr[d]) if side == 1 else (hi3[d] + SWING_BUF_ATR * satr[d] + spr[d])
            risk = side * (entry - stop)
            if not (risk > 0) or math.isnan(risk):
                continue
            top = mx["now_top"][k, d]; bot = mx["now_bot"][k, d]; a = mx["now_atr"][k, d]
            bid, ask = P[d], P[d] + spr[d]
            ext = ((bid - top) if side == 1 else (bot - ask)) / a if a > 0 else 0.0
            dist_ok, hold_ok, body_ok = breakout_check(s, m15, mx, d, k, side, True)
            dist_ok1, _, body_ok1 = breakout_check(s, m15, mx, d, k, side, False)
            if fx:
                pair_ok = bool(side * sc[d] > PAIR_MIN) if not math.isnan(sc[d]) else False
                hi, lo = 4.5 + CUR_HALF, 4.5 - CUR_HALF
                if math.isnan(bs[d]) or math.isnan(qs[d]):
                    cur_ok = False
                else:
                    cur_ok = (bs[d] > hi and not qs[d] > hi) if side == 1 else (bs[d] < lo and not qs[d] < lo)
            else:
                pair_ok = cur_ok = True
            rows.append(dict(
                sym=s.name, d=d, row=int(drow[d]), T=int(T[d]), box=boxf, side=side, entry=entry, stop=stop, risk=risk,
                spread=spr[d], fresh=not bool(st["late"][d]), age=int(st["age"][d]), event=int(st["event"][d]),
                run_event=int(st["run_event"][d]), ext_ok=bool(ext <= MAX_EXT_ATR), ext=float(ext),
                xu=bool(all(xu[:, d] == side)), locks=bool(all(locks[:, d] == side)), dots=bool(all(dots[:, d] == side)),
                pair=pair_ok, cur=cur_ok, dist=bool(dist_ok), hold=bool(hold_ok), body=bool(body_ok),
                dist1=bool(dist_ok1), body1=bool(body_ok1),
                spread_ok=bool(spr[d] <= MAX_SPREAD_RISK * risk), window=bool(window[d]), slot=k,
                risk_atr=float(risk / satr[d]) if satr[d] > 0 else float("nan")))
    return rows


def baseline(s: Sym, rng, n, t_from, t_to):
    """Random entries (random time inside the window, random side) with the same stop and exit rules."""
    m5 = s.m5; m15 = s.tfs[M15]
    first = np.r_[True, m15.row_start[1:] != m15.row_start[:-1]]
    drow = np.nonzero(first)[0]; T = m15.row_start[drow]; P = m5["open"].to_numpy()[drow]
    point = pip_of(s.name) / 10 if s.name not in ("XAUUSD", "NAS100") else (0.01 if s.name == "XAUUSD" else 0.1)
    spr = m5["spread"].to_numpy()[drow] * point
    spr = np.where(spr > 0, spr, default_spread(s.name))
    h2 = s.tfs[H2]; h2n = h2.closed_count(drow); o2, hh2, ll2 = h2.live(drow, P)
    lo3 = np.minimum(ll2, np.minimum(take(h2.l, h2n - 1), take(h2.l, h2n - 2)))
    hi3 = np.maximum(hh2, np.maximum(take(h2.h, h2n - 1), take(h2.h, h2n - 2)))
    satr = take(h2.atr14, h2n - 1)
    ok = np.nonzero(ny_window_ok(T) & (T >= t_from) & (T < t_to) & ~np.isnan(satr))[0]
    out = []
    for d in rng.choice(ok, size=min(n, len(ok)), replace=False):
        side = int(rng.choice([1, -1]))
        entry = P[d] + (spr[d] if side == 1 else 0.0)
        stop = (lo3[d] - SWING_BUF_ATR * satr[d]) if side == 1 else (hi3[d] + SWING_BUF_ATR * satr[d] + spr[d])
        if side * (entry - stop) <= 0:
            continue
        sim = simulate(s, int(drow[d]), side, entry, stop)
        out.append(dict(variant="Random entries (same stop and exits)", sym=s.name, T=int(T[d]), side=side, r=sim["r"],
                        fixed=sim["fixed"], out=sim["out"], mfe=sim["mfe"], mae=sim["mae"], risk_atr=float("nan")))
    return out


hours_ = hours


def forward_edge(s: Sym, Ts, sides, hours):
    """Side-signed move from the decision price after `hours`, in H1 ATR(14) units."""
    m5 = s.m5; t = m5["time"].to_numpy(); o = m5["open"].to_numpy()
    h1 = s.tfs[H1]
    i0 = np.searchsorted(t, Ts); i1 = np.searchsorted(t, Ts + hours_(hours))
    ok = i1 < len(t)
    n = np.searchsorted(h1.s, bar_start(t[np.minimum(i0, len(t) - 1)], H1), side="left"); atr = take(h1.atr14, n - 1)
    v = np.where(ok, sides * (o[np.minimum(i1, len(t) - 1)] - o[np.minimum(i0, len(t) - 1)]) / atr, np.nan)
    return v


# --------------------------------------------------------------------------------------------
def simulate(s: Sym, row, side, entry, stop):
    """Time Machine 'your rules' exit plus the fixed 2R leg, on M5 bars from the entry bar."""
    m5 = s.m5
    t = m5["time"].to_numpy(); h = m5["high"].to_numpy(); l = m5["low"].to_numpy(); c = m5["close"].to_numpy()
    spread_col = m5["spread"].to_numpy()
    point = pip_of(s.name) / 10 if s.name not in ("XAUUSD", "NAS100") else (0.01 if s.name == "XAUUSD" else 0.1)
    dflt = default_spread(s.name)
    h2 = s.tfs[H2]
    risk = side * (entry - stop)
    T0 = t[row]
    horizon = T0 + hours(HORIZON_H)
    c0 = bar_start(T0, H2)
    n2 = np.searchsorted(h2.s, c0, side="left")
    buf = SWING_BUF_ATR * (h2.atr14[n2 - 1] if n2 >= 1 and not math.isnan(h2.atr14[n2 - 1]) else 0.0)
    sl = stop; be = False; trailing = False
    mfe = 0.0; mae = 0.0
    cand = -1; run_lo = math.inf; run_hi = -math.inf
    # trail candle starts with the M5 bars of the current H2 candle before entry
    i = row
    while i > 0 and t[i - 1] >= c0:
        i -= 1
    res = {"r": None, "out": None, "exit_t": None, "fixed": None, "mfe": 0, "mae": 0}
    fixed = None
    k = i
    N = len(t)
    while k < N and t[k] < horizon:
        sp = (spread_col[k] * point if spread_col[k] > 0 else dflt) if side == -1 else 0.0
        hi = h[k] + sp; lo = l[k] + sp
        cs = bar_start(t[k], H2)
        if cs != cand:
            cand = cs; run_lo = math.inf; run_hi = -math.inf
        run_lo = min(run_lo, lo); run_hi = max(run_hi, hi)
        if k < row:
            k += 1
            continue
        fav = (hi - entry if side == 1 else entry - lo) / risk
        adv = (lo - entry if side == 1 else entry - hi) / risk
        mfe = max(mfe, fav); mae = min(mae, adv)
        if fixed is None:
            if adv <= -1.0:
                fixed = -1.0
            elif fav >= TARGET_R:
                fixed = TARGET_R
        if res["r"] is None:
            hit = lo <= sl if side == 1 else hi >= sl
            if hit:
                r = side * (sl - entry) / risk
                res["r"] = r; res["exit_t"] = int(t[k])
                res["out"] = "trail" if r > 0.01 else ("be" if be and abs(r) <= 0.01 else "stop")
            else:
                if not be and fav >= BE_R:
                    be = True
                    if side * (entry - sl) > 0:
                        sl = entry
                if fav >= TARGET_R:
                    trailing = True
                if trailing:
                    lvl = run_lo - buf if side == 1 else run_hi + buf
                    if (lvl > sl if side == 1 else lvl < sl) and (lvl > entry if side == 1 else lvl < entry):
                        sl = lvl
        if res["r"] is not None and fixed is not None:
            break
        k += 1
    last = min(k, N - 1)
    if res["r"] is None:
        sp = (spread_col[last] * point if spread_col[last] > 0 else dflt) if side == -1 else 0.0
        res["r"] = side * (c[last] + sp - entry) / risk; res["out"] = "timeout"; res["exit_t"] = int(t[last])
    if fixed is None:
        sp = (spread_col[last] * point if spread_col[last] > 0 else dflt) if side == -1 else 0.0
        fixed = side * (c[last] + sp - entry) / risk
    res["fixed"] = fixed; res["mfe"] = mfe; res["mae"] = mae
    res["complete"] = bool(t[last] >= horizon or res["out"] != "timeout")
    return res


# --------------------------------------------------------------------------------------------
GATES = ["box", "fresh", "ext_ok", "xu", "locks", "dots", "pair", "cur", "dist", "hold", "body", "spread_ok", "window"]


def run_variant(cands_by_sym, sims, flags: set, label: str):
    """Walk decisions in order per symbol; one trade per pair per direction; one trade per breakout event."""
    trades = []
    for sym, rows in cands_by_sym.items():
        if isinstance(rows, pd.DataFrame):
            rows = rows.to_dict("records")          # candidates are kept as frames to save memory on low timeframes
        box = "box" in flags
        open_until = {1: -1, -1: -1}
        last_event = {1: None, -1: None}
        for c in rows:
            if c["box"] != box:
                continue
            ok = True
            for g in GATES:
                if g == "box":
                    continue
                if g in flags:
                    if g in ("dist", "body") and "hold" not in flags:
                        if not c[g + "1"]:
                            ok = False; break
                    elif not c[g]:
                        ok = False; break
            if not ok:
                continue
            side = c["side"]
            ev = c["event"] if "fresh" in flags else c["run_event"]
            if ev == last_event[side]:
                continue
            if c["T"] < open_until[side]:
                continue
            key = (sym, c["row"], side, round(c["entry"], 10), round(c["stop"], 10))
            sim = sims(key)
            last_event[side] = ev
            open_until[side] = sim["exit_t"]
            trades.append(dict(variant=label, sym=sym, T=c["T"], side=side, r=sim["r"], fixed=sim["fixed"],
                               out=sim["out"], mfe=sim["mfe"], mae=sim["mae"], risk_atr=c["risk_atr"]))
    return trades


def stats(tr):
    if not tr:
        return dict(n=0)
    r = np.array([x["r"] for x in tr]); f = np.array([x["fixed"] for x in tr])
    eq = np.cumsum(r[np.argsort([x["T"] for x in tr])])
    dd = float(np.max(np.maximum.accumulate(np.r_[0, eq]) - np.r_[0, eq]))
    pos = r[r > 0.01].sum(); neg = -r[r < -0.01].sum()
    fpos = f[f > 0].sum(); fneg = -f[f < 0].sum()
    se = r.std(ddof=1) / math.sqrt(len(r)) if len(r) > 1 else float("nan")
    return dict(n=len(r), win=float((r > 0.01).mean()), be=float((np.abs(r) <= 0.01).mean()), avgR=float(r.mean()),
                se=float(se), totR=float(r.sum()), pf=float(pos / neg) if neg > 0 else float("inf"), maxDD=dd,
                fixed_win=float((f > 0).mean()), fixed_avgR=float(f.mean()), fixed_pf=float(fpos / fneg) if fneg > 0 else float("inf"),
                avg_mfe=float(np.mean([x["mfe"] for x in tr])), buys=int(sum(1 for x in tr if x["side"] == 1)))


FRAMES = sorted({M5, M15, M30, H1, H2, H4, D1, METER_TF})


def load_sym(data, nm):
    df = load_base(data, nm)
    if df is None:
        return None
    s = Sym(nm, df)
    for sec in FRAMES:
        s.tfs[sec] = TF(df, sec)
    return s


def slim(s: Sym, keep=(H1, H2)):
    s.tfs = {k: v.slim() for k, v in s.tfs.items() if k in keep}
    return s


def meter_for(data, names):
    """Decision times (union over `names`) and the meter at each of them, reading pairs one at a time."""
    ts = []
    for nm in names:
        df = load_base(data, nm)
        if df is not None:
            ts.append(np.unique(bar_start(df["time"].to_numpy(), M15)))
    all_t = np.unique(np.concatenate(ts))
    return meter_frame(None, all_t, loader=lambda p: load_base(data, p))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("data"); ap.add_argument("out")
    ap.add_argument("--from", dest="dfrom", default=None); ap.add_argument("--to", dest="dto", default=None)
    ap.add_argument("--symbols", default=",".join(SCANNER))
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    print("profile", PROFILE, describe(), flush=True)
    scan = [x for x in a.symbols.split(",")]
    msc, mst = meter_for(a.data, scan)
    print("meter done", flush=True)
    t_from = int(pd.Timestamp(a.dfrom).timestamp()) if a.dfrom else 0
    t_to = int(pd.Timestamp(a.dto).timestamp()) if a.dto else 2 ** 62
    # warm-up: skip the first 15 days of each file (EMA seeding, H4 boxes), scaled with the profile
    rng = np.random.default_rng(7)
    cands = {}; syms = {}; base = []
    for nm in scan:
        s = load_sym(a.data, nm)
        if s is None:
            print("missing", nm); continue
        start = int(s.m5["time"].iloc[0]) + int(warm_days(15) * 86400)
        cands[nm] = pd.DataFrame(candidates(s, msc, mst, max(t_from, start), t_to))
        per = min(3000, max(60, int(len(cands[nm]) / 4)))
        base += baseline(s, rng, per, max(t_from, start), t_to)
        syms[nm] = slim(s)
        print("candidates", nm, len(cands[nm]), flush=True)
    cache = {}

    def sims(key):
        if key not in cache:
            sym, row, side, entry, stop = key
            cache[key] = simulate(syms[sym], row, side, entry, stop)
        return cache[key]

    full = set(GATES)
    ladder = [
        ("1 Raw Matrix (3 of 4 at ±99)", set()),
        ("2 + box ≥ 1 ATR", {"box"}),
        ("3 + fresh ≤ 2 bars", {"box", "fresh"}),
        ("4 + not extended > 1 ATR", {"box", "fresh", "ext_ok"}),
        ("5 + XU H4/H1/M15", {"box", "fresh", "ext_ok", "xu"}),
        ("6 + Time Locks", {"box", "fresh", "ext_ok", "xu", "locks"}),
        ("7 + dots", {"box", "fresh", "ext_ok", "xu", "locks", "dots"}),
        ("8 + meter (pair + currency)", {"box", "fresh", "ext_ok", "xu", "locks", "dots", "pair", "cur"}),
        ("9 + anti-spike (dist, hold, body)", {"box", "fresh", "ext_ok", "xu", "locks", "dots", "pair", "cur", "dist", "hold", "body"}),
        ("10 + spread ≤ 10% of stop", full - {"window"}),
        ("11 + your trading window = FULL", full),
    ]
    variants = list(ladder)
    for g, nm_ in [("box", "box"), ("fresh", "fresh"), ("ext_ok", "extension"), ("xu", "XU"), ("locks", "Time Locks"),
                   ("dots", "dots"), ("pair", "pair strength"), ("cur", "currency meter"), ("dist", "break distance"),
                   ("hold", "hold"), ("body", "body"), ("spread_ok", "spread"), ("window", "trading window")]:
        variants.append((f"FULL without {nm_}", full - {g}))
    variants.append(("Matrix + box + fresh + window only", {"box", "fresh", "window"}))
    variants.append(("Matrix filters + window (no gates)", {"box", "fresh", "ext_ok", "window"}))
    variants.append(("Matrix filters + anti-spike + window", {"box", "fresh", "ext_ok", "dist", "hold", "body", "spread_ok", "window"}))
    # candidates first (the classic-method and exit studies read them), then free them
    cdf = pd.concat(list(cands.values()), ignore_index=True)
    cdf.to_csv(os.path.join(a.out, "candidates.csv.gz"), index=False, compression="gzip")
    meta = dict(symbols=list(cands), first=int(cdf["T"].min()) if len(cdf) else None,
                last=int(cdf["T"].max()) if len(cdf) else None, profile=PROFILE, roles=describe())
    json.dump(meta, open(os.path.join(a.out, "meta.json"), "w"))
    del cdf
    allt = []; summary = []
    for label, flags in variants:
        tr = run_variant(cands, sims, flags, label)
        st = stats(tr); st["variant"] = label; summary.append(st); allt.append(pd.DataFrame(tr)); del tr
        print(f"{label:45s} n={st.get('n',0):5d} win={st.get('win',0):.2f} avgR={st.get('avgR',0):+.3f} "
              f"totR={st.get('totR',0):+.1f} pf={st.get('pf',0):.2f} | 2R fixed avg={st.get('fixed_avgR',0):+.3f}", flush=True)
    st = stats(base); st["variant"] = "Random entries (same stop and exits)"; summary.append(st); allt.append(pd.DataFrame(base)); del base
    print(f"{'Random entries':45s} n={st['n']:5d} win={st['win']:.2f} avgR={st['avgR']:+.3f} pf={st['pf']:.2f} | 2R fixed avg={st['fixed_avgR']:+.3f}")
    # directional edge: side-signed move after 1, 4, 24 h in H1 ATR, for each variant's entries
    cache.clear(); cands.clear()
    tdf = pd.concat(allt, ignore_index=True); del allt
    for hrs in (1, 4, 24):
        col = f"fwd{hrs}h"; tdf[col] = np.nan
        for nm, g in tdf.groupby("sym"):
            tdf.loc[g.index, col] = forward_edge(syms[nm], g["T"].to_numpy(), g["side"].to_numpy(), hrs)
    fw = tdf.groupby("variant")[["fwd1h", "fwd4h", "fwd24h"]].mean()
    summary = [dict(x, **{k: float(fw.loc[x["variant"], k]) for k in fw.columns}) if x["variant"] in fw.index else x for x in summary]
    tdf["year"] = pd.to_datetime(tdf["T"], unit="s").dt.year
    by_year = tdf.groupby(["variant", "year"]).r.agg(["count", "mean", "sum"]).reset_index()
    by_year.to_csv(os.path.join(a.out, "by_year.csv"), index=False)
    by_sym = tdf.groupby(["variant", "sym"]).r.agg(["count", "mean", "sum"]).reset_index()
    by_sym.to_csv(os.path.join(a.out, "by_symbol.csv"), index=False)
    pd.DataFrame(summary).to_csv(os.path.join(a.out, "summary.csv"), index=False)
    tdf.drop(columns=["year"]).to_csv(os.path.join(a.out, "trades.csv"), index=False)


if __name__ == "__main__":
    main()
