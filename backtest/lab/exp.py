"""Experiment toolkit: per-symbol state (Matrix, stops, features) cached in memory, entry walking, matched random."""
from __future__ import annotations

import math

import numpy as np
import pandas as pd
from numba import njit

from .core import (CUR, D1, FX, H1, H2, H4, M15, SPLIT, Sym, h2_swing_stops, matrix, run_trades, take, window_ok)

SCAN = FX + ["XAUUSD", "USATECH"]


def adx(b, n=14):
    h, l, c = b.h, b.l, b.c
    up = np.r_[0, np.diff(h)]; dn = np.r_[0, -np.diff(l)]
    pdm = np.where((up > dn) & (up > 0), up, 0.0); mdm = np.where((dn > up) & (dn > 0), dn, 0.0)
    pc = np.r_[c[0], c[:-1]]; tr = np.maximum(h, pc) - np.minimum(l, pc)
    a = 1.0 / n
    atr = pd.Series(tr).ewm(alpha=a, adjust=False).mean()
    pdi = 100 * pd.Series(pdm).ewm(alpha=a, adjust=False).mean() / atr
    mdi = 100 * pd.Series(mdm).ewm(alpha=a, adjust=False).mean() / atr
    dx = 100 * (pdi - mdi).abs() / (pdi + mdi)
    out = dx.ewm(alpha=a, adjust=False).mean().to_numpy().copy()
    out[: 3 * n] = np.nan
    return out


class State:
    def __init__(self, name, **mx):
        s = Sym(name)
        self.s = s; self.name = name
        self.m = matrix(s, **mx)
        self.ls, self.ss, self.buf = h2_swing_stops(s)
        self.side = self.m["side"]
        self.win = window_ok(s.T) & s.warm
        sp = s.spr[s.drow]; cm = s.comm[s.drow]
        self.cost = sp + cm
        P = s.P
        # stop prices per side at the fill (long fills at ask)
        self.stop_b = self.ls; self.stop_s = self.ss + sp
        self.risk_b = P + sp - self.ls; self.risk_s = self.stop_s - P
        a1 = s.at(H1, s.tf[H1].atr); self.a1 = a1
        self.aD = s.at(D1, s.tf[D1].atr)
        self.adx4 = s.at(H4, adx(s.tf[H4]))
        # quality features of the Matrix setup (v2.50): distance past the fastest qualifying slot edge, speed, relvol
        sd = self.side
        pct = self.m["pct"]
        fast = np.full(len(sd), -1)
        order = np.argsort([sl[0] for sl in [(H1,), (H4,), (H1,), (M15,)]], kind="stable")
        for k in order[::-1]:
            hit = np.where(sd == 1, pct[k] >= 99, np.where(sd == -1, pct[k] <= -99, False))
            fast = np.where(hit, k, fast)
        kk = np.where(fast >= 0, fast, 0); ix = np.arange(len(sd))
        edge = np.where(sd == 1, self.m["top"][kk, ix], self.m["bot"][kk, ix])
        self.dist = np.where(fast >= 0, sd * (P - edge) / self.m["atr"][kk, ix], np.nan)
        self.speed = sd * (P - np.r_[np.full(4, np.nan), P[:-4]]) / a1
        mb = s.tf[M15]
        vv = mb.v
        rel = vv / pd.Series(vv).rolling(20, min_periods=10).mean().shift(1).to_numpy()
        self.relvol = take(rel, mb.closed(s.T) - 1)

    def stops(self, d, sides):
        return np.where(sides == 1, self.stop_b[d], self.stop_s[d])

    def risk(self, d, sides):
        return np.where(sides == 1, self.risk_b[d], self.risk_s[d])


@njit(cache=True)
def switches(state, ok):
    """Decisions where state switches into a nonzero side (and ok)."""
    out = np.empty(len(state), np.int64); m = 0; prev = 0
    for d in range(len(state)):
        s = state[d]
        if s != 0 and s != prev and ok[d]:
            out[m] = d; m += 1
        prev = s
    return out[:m]


def opposite_end(state, d_idx, sides, T, horizon_s):
    """End time: first later decision where `state` shows the opposite side, capped at the horizon."""
    ends = T[d_idx] + horizon_s
    for q in range(len(d_idx)):
        seg = state[d_idx[q] + 1: d_idx[q] + 1 + 400]
        hit = np.nonzero(seg == -sides[q])[0]
        if len(hit):
            ends[q] = min(ends[q], T[d_idx[q] + 1 + hit[0]])
    return ends


def trades(st: State, d_idx, sides, opp_state=None, horizon_h=72, matched=True, one_at_a_time=True, **kw):
    """Simulate trades with the user's exits (BE 1R, trail H2 from 2R) unless kw overrides. With matched=True also
    simulates the opposite side at the same moment with the same stop distance (the random-direction control)."""
    s = st.s
    d_idx = np.asarray(d_idx, np.int64); sides = np.asarray(sides, np.int64)
    if len(d_idx) == 0:
        return pd.DataFrame()
    stops = st.stops(d_idx, sides)
    ends = s.T[d_idx] + int(horizon_h * 3600)
    if opp_state is not None:
        ends = opposite_end(opp_state, d_idx, sides, s.T, int(horizon_h * 3600))
    df = run_trades(s, d_idx, sides, stops, end_times=ends, bufs=st.buf[d_idx], **kw)
    if one_at_a_time:
        keep = np.zeros(len(df), bool); busy = {1: -1, -1: -1}
        for i in range(len(df)):
            sd = int(sides[i])
            if df["T"].iat[i] >= busy[sd]:
                keep[i] = True; busy[sd] = df["xt"].iat[i]
        df = df[keep]; d_idx = d_idx[keep]; sides = sides[keep]; ends = ends[keep]
    if matched and len(df):
        # same moment, other side, same stop distance measured from that side's fill
        o = -sides
        sp = s.spr[s.drow[d_idx]]
        risk = st.risk(d_idx, sides)
        fill = np.where(o == 1, s.P[d_idx] + sp, s.P[d_idx])
        ostop = fill - o * risk
        oe = ends if opp_state is None else s.T[d_idx] + int(horizon_h * 3600)
        if opp_state is not None:
            oe = opposite_end(opp_state, d_idx, o, s.T, int(horizon_h * 3600))
        od = run_trades(s, d_idx, o, ostop, end_times=oe, bufs=st.buf[d_idx], **kw)
        df = df.assign(r_opp=od["r"].to_numpy(), g_opp=od["g"].to_numpy())
        df["r_rand"] = 0.5 * (df["r"] + df["r_opp"])
    return df


def report(df, label):
    out = dict(label=label)
    for tag, m in (("IS", df["T"] < SPLIT), ("OOS", df["T"] >= SPLIT)):
        x = df.loc[m]
        r = x["r"].dropna()
        out[f"{tag}_n"] = len(r)
        out[f"{tag}_R"] = r.mean() if len(r) else np.nan
        out[f"{tag}_se"] = r.std(ddof=1) / math.sqrt(len(r)) if len(r) > 1 else np.nan
        if "r_rand" in x:
            e = (x["r"] - x["r_rand"]).dropna()
            out[f"{tag}_rand"] = x["r_rand"].mean()
            out[f"{tag}_edge"] = e.mean()
            out[f"{tag}_edge_se"] = e.std(ddof=1) / math.sqrt(len(e)) if len(e) > 1 else np.nan
        out[f"{tag}_gross"] = x["g"].mean()
    return out


def show(o):
    s = f"{o['label'][:60]:60s}"
    for tag in ("IS", "OOS"):
        s += (f" | {tag} n={o[tag+'_n']:5d} R={o[tag+'_R']:+.3f}±{o[tag+'_se']:.3f} rand={o.get(tag+'_rand', np.nan):+.3f} "
              f"edge={o.get(tag+'_edge', np.nan):+.3f}±{o.get(tag+'_edge_se', np.nan):.3f}")
    return s


def both_sides(st: State, d_idx, sides, dist, horizon_h=72, ends=None, one_at_a_time=True, **kw):
    """Signal side and its mirror at the same moment with stop distance `dist` (price units, from each fill).
    Returns trades with r (signal), r_opp, r_rand. kw go to the simulator (target_r, be_r, trail_r, trail_sec)."""
    s = st.s
    d_idx = np.asarray(d_idx, np.int64); sides = np.asarray(sides, np.int64); dist = np.asarray(dist, float)
    if len(d_idx) == 0:
        return pd.DataFrame()
    sp = s.spr[s.drow[d_idx]]
    fill = lambda sd: np.where(sd == 1, s.P[d_idx] + sp, s.P[d_idx])
    e = s.T[d_idx] + int(horizon_h * 3600) if ends is None else np.asarray(ends, np.int64)
    bufs = st.buf[d_idx] if kw.get("trail_r", 2.0) < 1e9 else np.zeros(len(d_idx))
    a = run_trades(s, d_idx, sides, fill(sides) - sides * dist, end_times=e, bufs=bufs, **kw)
    b = run_trades(s, d_idx, -sides, fill(-sides) + sides * dist, end_times=e, bufs=bufs, **kw)
    a = a.assign(r_opp=b["r"].to_numpy(), g_opp=b["g"].to_numpy())
    a["r_rand"] = 0.5 * (a["r"] + a["r_opp"])
    if one_at_a_time:
        keep = np.zeros(len(a), bool); busy = {1: -1, -1: -1}
        for i in range(len(a)):
            sd = int(sides[i])
            if a["T"].iat[i] >= busy[sd]:
                keep[i] = True; busy[sd] = a["xt"].iat[i]
        a = a[keep]
    return a
