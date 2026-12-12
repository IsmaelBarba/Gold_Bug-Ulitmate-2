"""Research lab: fast data, Matrix, cost model and trade simulator for the improvement loop.

Data: M5 parquet files <NAME>.parquet (time in server seconds = New York + 7 h, bid OHLC, tick volume,
median M1 spread in points), made from the DATA1-8 M1 exports by backtest/lab/convert.py.

Costs: the bar's spread (floored at a typical minimum) is paid on every round trip, plus a commission of
0.7 bp of price for FX and metals (a raw-spread account at about $7 per lot round turn). Indices: spread only.
"""
from __future__ import annotations

import math
import os

import numpy as np
import pandas as pd
from numba import njit

DATA = os.environ.get("GB_LAB_DATA", "/home/user/data/m5")
SPLIT = int(pd.Timestamp("2025-01-01").timestamp())
M5, M15, M30, H1, H2, H4, D1 = 300, 900, 1800, 3600, 7200, 14400, 86400
FX = ["EURUSD", "GBPUSD", "USDJPY", "USDCAD", "AUDUSD", "NZDUSD", "USDCHF", "EURGBP", "EURJPY", "GBPJPY", "AUDJPY",
      "NZDJPY", "CADJPY", "CHFJPY", "EURAUD", "EURCAD", "EURNZD", "EURCHF", "GBPAUD", "GBPCAD", "GBPNZD", "GBPCHF",
      "AUDCAD", "AUDCHF", "NZDCAD"]
OTHER = ["XAUUSD", "USATECH", "USA500", "USA30"]
ALL = FX + OTHER
CUR = ["USD", "EUR", "GBP", "CHF", "JPY", "CAD", "AUD", "NZD"]
# typical minimum spread in price units (floor under the exported spread, which is sometimes 0)
FLOOR = {"XAUUSD": 0.12, "USATECH": 1.0, "USA500": 0.4, "USA30": 2.0}
COMM_BP = float(os.environ.get("GB_COMM_BP", "0.7"))   # round-trip commission in basis points of price (FX, XAU)


def point_of(name):
    if name in ("XAUUSD",):
        return 0.001
    if name in ("USATECH", "USA500", "USA30"):
        return 0.001
    return 0.001 if name.endswith("JPY") else 0.00001


def pip_of(name):
    return {"XAUUSD": 0.1, "USATECH": 1.0, "USA500": 1.0, "USA30": 1.0}.get(name, 0.01 if name.endswith("JPY") else 0.0001)


class Bars:
    """OHLC bars of one timeframe built from M5 rows, with helpers to read closed bars at a time."""

    def __init__(self, t, o, h, l, c, v, sec):
        b = (t // sec) * sec
        brk = np.r_[True, b[1:] != b[:-1]]
        g = np.cumsum(brk) - 1
        self.sec = sec
        self.s = b[brk]
        self.o = o[brk]
        self.h = np.maximum.reduceat(h, np.nonzero(brk)[0])
        self.l = np.minimum.reduceat(l, np.nonzero(brk)[0])
        self.c = c[np.r_[np.nonzero(brk)[0][1:] - 1, len(c) - 1]]
        self.v = np.add.reduceat(v, np.nonzero(brk)[0]).astype(float)
        self.row_group = g
        pc = np.r_[self.c[0], self.c[:-1]]
        tr = np.maximum(self.h, pc) - np.minimum(self.l, pc)
        self.tr = tr
        self.atr = pd.Series(tr).rolling(14).mean().to_numpy()

    def closed(self, T):
        """Number of closed bars at time T (bars that started before the bar holding T)."""
        return np.searchsorted(self.s, (T // self.sec) * self.sec, side="left")


def take(a, i):
    out = np.full(len(i), np.nan)
    ok = (i >= 0) & (i < len(a))
    out[ok] = a[i[ok]]
    return out


class Sym:
    def __init__(self, name, frames=(M15, M30, H1, H2, H4, D1), date_from=None):
        df = pd.read_parquet(os.path.join(DATA, name + ".parquet"))
        if date_from:
            df = df[df.time >= int(pd.Timestamp(date_from).timestamp())]
        self.name = name
        self.t = df.time.to_numpy(np.int64)
        self.o = df.open.to_numpy(float); self.h = df.high.to_numpy(float)
        self.l = df.low.to_numpy(float); self.c = df.close.to_numpy(float)
        self.v = df.vol.to_numpy(float)
        sp = df.spread.to_numpy(float) * point_of(name)
        self.spr = np.maximum(sp, FLOOR.get(name, 0.0))
        self.comm = COMM_BP * 1e-4 * self.c if name not in ("USATECH", "USA500", "USA30") else np.zeros(len(self.c))
        self.tf = {sec: Bars(self.t, self.o, self.h, self.l, self.c, self.v, sec) for sec in frames}
        # decisions: open of each M15 bar = first M5 row in it
        m = self.tf[M15]
        first = np.r_[True, (self.t[1:] // M15) != (self.t[:-1] // M15)]
        self.drow = np.nonzero(first)[0]
        self.T = self.t[self.drow]
        self.P = self.o[self.drow]
        # skip 20 days after the start and after any gap > 5 days
        ok = self.T >= self.t[0] + 20 * 86400
        gaps = self.t[1:][np.diff(self.t) > 5 * 86400]
        for ge in gaps:
            ok &= ~((self.T >= ge) & (self.T < ge + 20 * 86400))
        self.warm = ok

    def at(self, sec, arr, lag=1):
        """Value of a per-bar array of timeframe sec for the last closed bar (lag=1) at every decision."""
        n = self.tf[sec].closed(self.T)
        return take(arr, n - lag)


def ny_parts(T):
    ny = T - 7 * 3600
    dow = ((ny // 86400) + 4) % 7          # 0 = Sunday
    mins = (ny % 86400) // 60
    return dow, mins


def window_ok(T):
    """The user's window: Mon 19:00 Chicago to Fri 08:00 New York, daily pause 14:00-19:00 Chicago."""
    dow, mins = ny_parts(T)
    wm = dow * 1440 + mins
    inside = (wm >= 1 * 1440 + 20 * 60) & (wm < 5 * 1440 + 8 * 60)
    cm = (mins - 60) % 1440
    return inside & ~((cm >= 14 * 60) & (cm < 19 * 60))


# ------------------------------------------------------------------------------------------------ Matrix
SLOTS_V240 = [(H1, 16, True), (H4, 2, True), (H1, 8, True), (M15, 16, False)]


def matrix(s: Sym, slots=SLOTS_V240, thr=99.0, need=3, box_atr=1.0):
    """GoldBug Matrix at every decision. Returns side (+1/-1/0), per-slot pct, box top/bottom/atr per slot."""
    nS = len(slots); nD = len(s.T)
    pct = np.full((nS, nD), np.nan); top = np.full((nS, nD), np.nan); bot = np.full((nS, nD), np.nan)
    atr = np.full((nS, nD), np.nan)
    for k, (sec, L, live) in enumerate(slots):
        b = s.tf[sec]
        rh = pd.Series(b.h).rolling(L).max().to_numpy(); rl = pd.Series(b.l).rolling(L).min().to_numpy()
        n = b.closed(s.T)
        if live:
            tp = take(rh, n - 1); bt = take(rl, n - 1); a = take(b.atr, n - 1); price = s.P
        else:
            tp = take(rh, n - 2); bt = take(rl, n - 2); a = take(b.atr, n - 2); price = take(b.c, n - 1)
        half = (tp - bt) / 2
        with np.errstate(all="ignore"):
            p = 100 * (price - (tp + bt) / 2) / half
        ok = (tp - bt) >= box_atr * a
        pct[k] = np.where(ok, p, np.nan)
        top[k] = tp; bot[k] = bt; atr[k] = a
    up = np.nansum(pct >= thr, axis=0) if True else 0
    dn = np.nansum(pct <= -thr, axis=0)
    side = np.where((up >= need) & (dn < need), 1, np.where((dn >= need) & (up < need), -1, 0)).astype(np.int8)
    return dict(side=side, pct=pct, top=top, bot=bot, atr=atr, up=up, dn=dn)


# ------------------------------------------------------------------------------------------------ stops
def h2_swing_stops(s: Sym, buf_atr=0.05):
    """v2.40 stop: beyond the extreme of the last 3 H2 candles (incl. live) +- 0.05 H2 ATR. Returns (long_stop, short_stop, buf)."""
    b = s.tf[H2]; n = b.closed(s.T)
    # live H2 bar extremes up to the decision (M5 rows of the current H2 bar before drow)
    g = b.row_group
    lo_run = pd.Series(s.l).groupby(g).cummin().to_numpy(); hi_run = pd.Series(s.h).groupby(g).cummax().to_numpy()
    prev = np.maximum(s.drow - 1, 0)
    same = (s.t[prev] // H2) == (s.T // H2)
    lo_live = np.where(same & (s.drow > 0), np.minimum(lo_run[prev], s.P), s.P)
    hi_live = np.where(same & (s.drow > 0), np.maximum(hi_run[prev], s.P), s.P)
    lo3 = np.fmin(lo_live, np.fmin(take(b.l, n - 1), take(b.l, n - 2)))
    hi3 = np.fmax(hi_live, np.fmax(take(b.h, n - 1), take(b.h, n - 2)))
    buf = np.nan_to_num(buf_atr * take(b.atr, n - 1))
    return lo3 - buf, hi3 + buf, buf


# ------------------------------------------------------------------------------------------------ simulator
@njit(cache=True)
def simulate(t, o, h, l, c, spr, comm, rows, sides, stops, ends, target_r, be_r, trail_r, trail_sec, bufs):
    """Walk M5 bid bars from the open of `rows`. A long fills at ask (open + spread) and exits on bid; a short fills
    at bid and exits on ask. Commission (price units) is charged once. Exits: stop, optional target (R), breakeven
    once be_r is reached, trail beyond the current trail_sec candle once trail_r is reached, and a time end
    (closed at the open of the first bar at or after `ends`). Stop distance (risk) is measured from the fill.
    A bar that touches both stop and target counts as a stop. Returns net R, gross R (no spread/commission),
    exit time, MFE and MAE (R)."""
    n = len(rows); R = np.full(n, np.nan); G = np.full(n, np.nan); X = np.zeros(n, np.int64)
    MF = np.zeros(n); MA = np.zeros(n); N = len(t)
    for q in range(n):
        row = rows[q]; side = sides[q]; sl = stops[q]; end = ends[q]; buf = bufs[q]
        sp0 = spr[row]
        entry = o[row] + sp0 if side == 1 else o[row]
        risk = side * (entry - sl)
        if not (risk > 0):
            continue
        mid_entry = o[row] + 0.5 * sp0
        cand0 = (t[row] // trail_sec) * trail_sec
        i = row
        while i > 0 and t[i - 1] >= cand0:
            i -= 1
        be = False; trailing = False; cand = -1; run_lo = 1e300; run_hi = -1e300
        mfe = 0.0; mae = 0.0; done = False; xp = 0.0; xt = 0
        tgt = entry + side * target_r * risk
        k = i
        while k < N:
            if k >= row and t[k] >= end:
                sp = spr[k] if side == -1 else 0.0
                xp = o[k] + sp; xt = t[k]; done = True
                break
            sp = spr[k] if side == -1 else 0.0
            hi = h[k] + sp; lo = l[k] + sp
            cs = (t[k] // trail_sec) * trail_sec
            if cs != cand:
                cand = cs; run_lo = 1e300; run_hi = -1e300
            if k < row:
                run_lo = min(run_lo, lo); run_hi = max(run_hi, hi)
                k += 1
                continue
            fav = (hi - entry) / risk if side == 1 else (entry - lo) / risk
            adv = (lo - entry) / risk if side == 1 else (entry - hi) / risk
            if adv < mae:
                mae = adv
            # stop first (pessimistic); a gap through the stop fills at the open
            if (lo <= sl) if side == 1 else (hi >= sl):
                op = o[k] + sp
                xp = min(sl, op) if side == 1 else max(sl, op)
                if k == row:
                    xp = sl
                xt = t[k]; done = True
                break
            if fav > mfe:
                mfe = fav
            if fav >= target_r:
                xp = tgt; xt = t[k]; done = True
                break
            if (not be) and fav >= be_r:
                be = True
                if side * (entry - sl) > 0:
                    sl = entry
            if fav >= trail_r:
                trailing = True
            run_lo = min(run_lo, lo); run_hi = max(run_hi, hi)
            if trailing:
                lvl = run_lo - buf if side == 1 else run_hi + buf
                if ((lvl > sl) if side == 1 else (lvl < sl)) and ((lvl > entry) if side == 1 else (lvl < entry)):
                    sl = lvl
            k += 1
        if not done:
            k = N - 1
            sp = spr[k] if side == -1 else 0.0
            xp = c[k] + sp; xt = t[k]
        R[q] = (side * (xp - entry) - comm[row]) / risk
        exit_mid = xp - (0.5 * spr[min(k, N - 1)] if side == -1 else -0.5 * spr[min(k, N - 1)])
        G[q] = side * (exit_mid - mid_entry) / risk
        X[q] = xt; MF[q] = mfe; MA[q] = mae
    return R, G, X, MF, MA


def run_trades(s: Sym, d_idx, sides, stops, horizon_h=72, end_times=None, target_r=np.inf, be_r=1.0, trail_r=2.0,
               trail_sec=H2, bufs=None):
    """Simulate entries at decisions d_idx (indices into s.T). Returns a DataFrame."""
    d_idx = np.asarray(d_idx, np.int64); sides = np.asarray(sides, np.int64)
    rows = s.drow[d_idx].astype(np.int64)
    ends = s.T[d_idx] + int(horizon_h * 3600) if end_times is None else np.asarray(end_times, np.int64)
    bufs = np.zeros(len(d_idx)) if bufs is None else np.asarray(bufs, float)
    R, G, X, MF, MA = simulate(s.t, s.o, s.h, s.l, s.c, s.spr, s.comm, rows, sides, np.asarray(stops, float), ends,
                               float(target_r), float(be_r), float(trail_r), int(trail_sec), bufs)
    return pd.DataFrame(dict(sym=s.name, d=d_idx, T=s.T[d_idx], side=sides, r=R, g=G, xt=X, mfe=MF, mae=MA))


def one_at_a_time(d_idx, sides, xt, T):
    """Keep trades so that a symbol never holds two trades in the same direction at once (xt = exit times)."""
    keep = np.zeros(len(d_idx), bool); busy = {1: -1, -1: -1}
    for i in np.argsort(T[d_idx], kind="stable"):
        sd = int(sides[i])
        if T[d_idx[i]] >= busy[sd]:
            keep[i] = True; busy[sd] = xt[i]
    return keep


def summary(df, label=""):
    """avg net R in-sample (to 2024) and out-of-sample (2025-26), with standard errors, plus gross R."""
    out = dict(label=label, n=len(df))
    for tag, m in (("IS", df["T"] < SPLIT), ("OOS", df["T"] >= SPLIT)):
        x = df.loc[m, "r"].dropna().to_numpy(); g = df.loc[m, "g"].dropna().to_numpy()
        out[tag + "_n"] = len(x)
        out[tag + "_R"] = x.mean() if len(x) else np.nan
        out[tag + "_se"] = x.std(ddof=1) / math.sqrt(len(x)) if len(x) > 1 else np.nan
        out[tag + "_gross"] = g.mean() if len(g) else np.nan
    return out


def fmt(o):
    return (f"{o['label'][:58]:58s} IS n={o['IS_n']:6d} {o['IS_R']:+.3f}±{o['IS_se']:.3f} (gross {o['IS_gross']:+.3f}) | "
            f"OOS n={o['OOS_n']:5d} {o['OOS_R']:+.3f}±{o['OOS_se']:.3f} (gross {o['OOS_gross']:+.3f})")
