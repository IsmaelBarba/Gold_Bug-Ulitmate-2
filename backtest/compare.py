"""GoldBug Matrix against classic breakout and oscillator methods, alone and combined.

Every method is turned into a direction STATE at each M15 decision (+1 buy, -1 sell, 0 none).
A trade opens when a state (or an all-agree combination of states) switches to a side, with
Ismae's rules for everything else: entry at the M15 decision price, stop beyond the last 3 H2
candles, breakeven at 1R, trail beyond the H2 candle from 2R, 72 h horizon, one trade per pair
per direction, trading window (Mon 19:00 Chicago to Fri 08:00 NY, pause 14-19 Chicago) and
spread <= 10% of the stop. So the only thing that differs between methods is WHEN and WHICH WAY
they enter.

Usage: python -m backtest.compare DATA_DIR OUT_DIR [--split 2025-01-01] [--matrix-candidates OUT_MT5/candidates.csv.gz]
"""
from __future__ import annotations

import argparse
import itertools
import json
import math
import os
import time

import numpy as np
import pandas as pd
from numba import njit

from .matrix_bt import (BASKET, D1, H1, H2, H4, M5, M15, M30, SCANNER, SWING_BUF_ATR, Sym, TF, LOCK_FRAMES,
                        DOT_FRAMES, XU_FRAMES, PAIR_MIN, CUR_HALF, MAX_SPREAD_RISK, default_spread, load,
                        lock_dir, matrix_states, meter_frame, ny_window_ok, pip_of, take, xu_dir,
                        load_sym, meter_for, slim)
from .tfprofile import PROFILE, describe, hours, warm_days

HOLD_H1 = 4          # trigger-type methods stay "on" for 4 hours after they fire (so they can line up with others)


# ------------------------------------------------------------------------------------------ exits
@njit(cache=True)
def sim_all(t, h, l, c, spr5, rows, sides, entries, stops, bufs, horizon, be_r, target_r, ctf=7200):
    """ctf: the trail candle's timeframe in seconds (H2 in the base profile)."""
    off = 4 * 86400 if ctf >= 604800 else 0
    n = len(rows)
    R = np.full(n, np.nan); F = np.full(n, np.nan); X = np.zeros(n, dtype=np.int64)
    N = len(t)
    for q in range(n):
        row = rows[q]; side = sides[q]; entry = entries[q]; sl = stops[q]; buf = bufs[q]
        risk = side * (entry - sl)
        if not (risk > 0):
            continue
        T0 = t[row]; hz = T0 + horizon
        cand0 = ((T0 - off) // ctf) * ctf + off
        i = row
        while i > 0 and t[i - 1] >= cand0:
            i -= 1
        be = False; trailing = False
        cand = -1; run_lo = 1e300; run_hi = -1e300
        r_done = False; f_done = False
        r = 0.0; fx = 0.0; ex = T0
        k = i
        while k < N and t[k] < hz:
            sp = spr5[k] if side == -1 else 0.0
            hi = h[k] + sp; lo = l[k] + sp
            cs = ((t[k] - off) // ctf) * ctf + off
            if cs != cand:
                cand = cs; run_lo = 1e300; run_hi = -1e300
            if lo < run_lo:
                run_lo = lo
            if hi > run_hi:
                run_hi = hi
            if k < row:
                k += 1
                continue
            fav = (hi - entry) / risk if side == 1 else (entry - lo) / risk
            adv = (lo - entry) / risk if side == 1 else (entry - hi) / risk
            if not f_done:
                if adv <= -1.0:
                    fx = -1.0; f_done = True
                elif fav >= target_r:
                    fx = target_r; f_done = True
            if not r_done:
                hit = (lo <= sl) if side == 1 else (hi >= sl)
                if hit:
                    r = side * (sl - entry) / risk; ex = t[k]; r_done = True
                else:
                    if (not be) and fav >= be_r:
                        be = True
                        if side * (entry - sl) > 0:
                            sl = entry
                    if fav >= target_r:
                        trailing = True
                    if trailing:
                        lvl = run_lo - buf if side == 1 else run_hi + buf
                        better = (lvl > sl) if side == 1 else (lvl < sl)
                        prof = (lvl > entry) if side == 1 else (lvl < entry)
                        if better and prof:
                            sl = lvl
            if r_done and f_done:
                break
            k += 1
        last = k if k < N else N - 1
        if last >= N:
            last = N - 1
        sp = spr5[last] if side == -1 else 0.0
        if not r_done:
            r = side * (c[last] + sp - entry) / risk; ex = t[last]
        if not f_done:
            fx = side * (c[last] + sp - entry) / risk
        R[q] = r; F[q] = fx; X[q] = ex
    return R, F, X


@njit(cache=True)
def walk(state, T, ok, exit_buy, exit_sell, r_buy, r_sell):
    """Entries on switches of `state` into a side; one open trade per side. Returns decision indices and sides."""
    n = len(state)
    out_d = np.empty(n, dtype=np.int64); out_s = np.empty(n, dtype=np.int8)
    m = 0
    open_b = -1; open_s = -1
    prev = 0
    for d in range(n):
        s = state[d]
        if s != 0 and s != prev and ok[d]:
            if s == 1 and T[d] >= open_b and not math.isnan(r_buy[d]):
                out_d[m] = d; out_s[m] = 1; m += 1; open_b = exit_buy[d]
            elif s == -1 and T[d] >= open_s and not math.isnan(r_sell[d]):
                out_d[m] = d; out_s[m] = -1; m += 1; open_s = exit_sell[d]
        prev = s
    return out_d[:m], out_s[:m]


# ------------------------------------------------------------------------------------------ indicators
def stoch(tf: TF, n=14, k_s=3, d_s=3):
    hh = pd.Series(tf.h).rolling(n).max(); ll = pd.Series(tf.l).rolling(n).min()
    raw = 100 * (pd.Series(tf.c) - ll) / (hh - ll)
    k = raw.rolling(k_s).mean(); d = k.rolling(d_s).mean()
    return raw.to_numpy(), k.to_numpy(), d.to_numpy()


def ema(x, n):
    return pd.Series(x).ewm(span=n, adjust=False).mean().to_numpy()


def per_bar_to_decisions(vals_closed, tf: TF, drow, lag=1):
    """Value of the last CLOSED bar (n-1) at each decision."""
    n = tf.closed_count(drow)
    return take(vals_closed, n - lag)


def hold_events(ev, tf_n, hold_bars):
    """ev: per-closed-bar event side (+1/-1/0). Returns per-decision state active for hold_bars bars after the event."""
    # last event index <= n-1 and its side
    idx = np.where(ev != 0, np.arange(len(ev)), -1)
    last = np.maximum.accumulate(idx)
    k = tf_n - 1
    okk = k >= 0
    li = np.where(okk, last[np.clip(k, 0, len(ev) - 1)], -1)
    side = np.where(li >= 0, ev[np.clip(li, 0, len(ev) - 1)], 0)
    age = k - li
    return np.where((li >= 0) & (age < hold_bars) & okk, side, 0).astype(np.int8)


def darvas_events(tf: TF, confirm=3):
    """Darvas box on closed bars: top = high not exceeded for `confirm` bars, bottom = low after the top
    not undercut for `confirm` bars. Close beyond a complete box = event (+1 above top, -1 below bottom)."""
    h, l, c = tf.h, tf.l, tf.c
    n = len(c); ev = np.zeros(n, dtype=np.int8)
    top = None; top_i = 0; bot = None; bot_i = 0; box = None
    state = 0  # 0 seek top, 1 seek bottom, 2 box complete
    for k in range(n):
        if box is not None:
            if c[k] > box[0]:
                ev[k] = 1; box = None; state = 0; top = None
            elif c[k] < box[1]:
                ev[k] = -1; box = None; state = 0; top = None
        if state == 0:
            if top is None or h[k] > top:
                top = h[k]; top_i = k
            elif k - top_i >= confirm:
                state = 1; bot = l[k]; bot_i = k
        elif state == 1:
            if h[k] > top:
                top = h[k]; top_i = k; state = 0
            elif l[k] < bot:
                bot = l[k]; bot_i = k
            elif k - bot_i >= confirm:
                box = (top, bot); state = 2
        elif state == 2 and box is None:
            state = 0; top = h[k]; top_i = k
    return ev


def macd_hist(x):
    m = ema(x, 12) - ema(x, 26)
    return m - ema(m, 9)


def build_states(s: Sym, meter_sc, meter_st, gb_cands):
    m5 = s.m5; m15 = s.tfs[M15]
    first = np.r_[True, m15.row_start[1:] != m15.row_start[:-1]]
    drow = np.nonzero(first)[0]
    T = m15.row_start[drow]; P = m5["open"].to_numpy()[drow]
    st = {}
    h1, h4, d1 = s.tfs[H1], s.tfs[H4], s.tfs[D1]
    n1 = h1.closed_count(drow); n4 = h4.closed_count(drow); nd = d1.closed_count(drow); n15 = m15.closed_count(drow)

    # GoldBug Matrix (3 of 4 at +/-99, box >= 1 ATR) and the full setup from the indicator replay
    mx = matrix_states(s, drow, T, P)
    st["MATRIX"] = mx[True]["side"].astype(np.int8)
    st["MATRIX_RAW"] = mx[False]["side"].astype(np.int8)
    full = np.zeros(len(drow), dtype=np.int8)
    if gb_cands is not None and len(gb_cands):
        g = gb_cands
        tmap = pd.Series(np.arange(len(T)), index=T)
        dd = tmap.reindex(g["T"].to_numpy()).to_numpy()
        okd = ~np.isnan(dd)
        full[dd[okd].astype(int)] = g["side"].to_numpy()[okd]
    st["GB_FULL"] = full

    # Stochastic / Williams %R / Bollinger %B on H1 (closed bars)
    raw, k, dline = stoch(h1)
    K = per_bar_to_decisions(k, h1, drow); Kp = per_bar_to_decisions(k, h1, drow, 2)
    D = per_bar_to_decisions(dline, h1, drow); Dp = per_bar_to_decisions(dline, h1, drow, 2)
    st["STOCH_BO"] = np.where(K >= 80, 1, np.where(K <= 20, -1, 0)).astype(np.int8)
    up = (Kp <= Dp) & (K > D) & (Kp < 20); dn = (Kp >= Dp) & (K < D) & (Kp > 80)
    ev = np.zeros(len(k), dtype=np.int8)
    kk = pd.Series(k); dl = pd.Series(dline)
    ev[((kk.shift(1) <= dl.shift(1)) & (kk > dl) & (kk.shift(1) < 20)).to_numpy()] = 1
    ev[((kk.shift(1) >= dl.shift(1)) & (kk < dl) & (kk.shift(1) > 80)).to_numpy()] = -1
    st["STOCH_REV"] = hold_events(ev, n1, HOLD_H1)
    wr = raw - 100
    W = per_bar_to_decisions(wr, h1, drow)
    st["WILLR_BO"] = np.where(W >= -20, 1, np.where(W <= -80, -1, 0)).astype(np.int8)
    w = pd.Series(wr); ev = np.zeros(len(wr), dtype=np.int8)
    ev[((w.shift(1) <= -80) & (w > -80)).to_numpy()] = 1
    ev[((w.shift(1) >= -20) & (w < -20)).to_numpy()] = -1
    st["WILLR_REV"] = hold_events(ev, n1, HOLD_H1)
    sma = pd.Series(h1.c).rolling(20).mean(); sd = pd.Series(h1.c).rolling(20).std(ddof=0)
    pb = ((pd.Series(h1.c) - (sma - 2 * sd)) / (4 * sd)).to_numpy()
    PB = per_bar_to_decisions(pb, h1, drow)
    st["BB_BO"] = np.where(PB > 1, 1, np.where(PB < 0, -1, 0)).astype(np.int8)
    b = pd.Series(pb); ev = np.zeros(len(pb), dtype=np.int8)
    ev[((b.shift(1) < 0) & (b >= 0)).to_numpy()] = 1
    ev[((b.shift(1) > 1) & (b <= 1)).to_numpy()] = -1
    st["BB_REV"] = hold_events(ev, n1, HOLD_H1)

    # Donchian / Turtle: live price beyond the prior 20 / 55 daily highs or lows
    for N in (20, 55):
        hh = pd.Series(d1.h).rolling(N).max().to_numpy(); ll = pd.Series(d1.l).rolling(N).min().to_numpy()
        HH = take(hh, nd - 1); LL = take(ll, nd - 1)
        st[f"DONCH{N}"] = np.where(P > HH, 1, np.where(P < LL, -1, 0)).astype(np.int8)

    # Darvas box on H1
    st["DARVAS"] = hold_events(darvas_events(h1), n1, HOLD_H1)

    # Opening range breakouts (30 min): London 03:00 NY, New York 09:30 NY; first break of the day holds
    ny = T - 7 * 3600
    nyday = ny // 86400; nym = (ny % 86400) // 60
    m15h = m15.h; m15l = m15.l; m15s = m15.s
    rmin = 2 * M15 // 60          # opening range = the first two decision bars (30 min in the base profile)
    for name, (o_min, end_min) in {"ORB_LDN": (180, 660), "ORB_NY": (570, 900)}.items():
        stt = np.zeros(len(T), dtype=np.int8)
        # range bars: M15 bars whose NY start minute in [o_min, o_min+30)
        bny = m15s - 7 * 3600
        bday = bny // 86400; bmin = (bny % 86400) // 60
        inr = (bmin >= o_min) & (bmin < o_min + rmin)
        rng = pd.DataFrame({"day": bday[inr], "h": m15h[inr], "l": m15l[inr]}).groupby("day").agg(h=("h", "max"), l=("l", "min"), n=("h", "size"))
        rng = rng[rng.n == 2]
        RH = rng.h.reindex(nyday).to_numpy(); RL = rng.l.reindex(nyday).to_numpy()
        live = (nym >= o_min + rmin) & (nym < end_min) & ~np.isnan(RH)
        cur_day = -1; held = 0
        for d in range(len(T)):
            if nyday[d] != cur_day:
                cur_day = nyday[d]; held = 0
            if live[d]:
                if held == 0:
                    if P[d] > RH[d]:
                        held = 1
                    elif P[d] < RL[d]:
                        held = -1
                stt[d] = held
        st[name] = stt

    # Elder Triple Screen: H4 MACD-histogram slope (tide), H1 Stochastic pullback (wave), break of last H1 bar (ripple)
    mh = macd_hist(h4.c)
    tide = np.sign(take(mh, n4 - 1) - take(mh, n4 - 2))
    st["ELDER_TIDE"] = np.nan_to_num(tide).astype(np.int8)
    kmin3 = pd.Series(k).rolling(3).min().to_numpy(); kmax3 = pd.Series(k).rolling(3).max().to_numpy()
    wave_up = take(kmin3, n1 - 1) < 30; wave_dn = take(kmax3, n1 - 1) > 70
    lh = take(h1.h, n1 - 1); llw = take(h1.l, n1 - 1)
    st["ELDER"] = np.where((tide > 0) & wave_up & (P > lh), 1, np.where((tide < 0) & wave_dn & (P < llw), -1, 0)).astype(np.int8)

    # H4 + H1 + M15 all through their 20-bar box together
    def don(tf, n_, N=20, live=True, closed_px=None):
        hh = pd.Series(tf.h).rolling(N).max().to_numpy(); ll = pd.Series(tf.l).rolling(N).min().to_numpy()
        HH = take(hh, n_ - 1); LL = take(ll, n_ - 1)
        return np.where(P > HH, 1, np.where(P < LL, -1, 0))
    a4 = don(h4, n4); a1 = don(h1, n1)
    hh15 = pd.Series(m15.h).rolling(20).max().to_numpy(); ll15 = pd.Series(m15.l).rolling(20).min().to_numpy()
    c15 = take(m15.c, n15 - 1); a15 = np.where(c15 > take(hh15, n15 - 2), 1, np.where(c15 < take(ll15, n15 - 2), -1, 0))
    st["MTF3"] = np.where((a4 == a1) & (a1 == a15), a1, 0).astype(np.int8)

    # TTM Squeeze on H1: Bollinger (20,2) inside Keltner (20, 1.5 ATR); fires when it releases, momentum sign
    c = pd.Series(h1.c); atr20 = pd.Series(np.r_[h1.h[0] - h1.l[0], np.maximum(h1.h[1:], h1.c[:-1]) - np.minimum(h1.l[1:], h1.c[:-1])]).rolling(20).mean()
    kc_u = sma + 1.5 * atr20; kc_l = sma - 1.5 * atr20
    sq = ((sma + 2 * sd) < kc_u) & ((sma - 2 * sd) > kc_l)
    mid = (pd.Series(h1.h).rolling(20).max() + pd.Series(h1.l).rolling(20).min()) / 2
    mom = c - (mid + sma) / 2
    fire = sq.shift(1, fill_value=False) & ~sq
    ev = np.where(fire, np.sign(mom), 0).astype(np.int8)
    st["TTM"] = hold_events(ev, n1, HOLD_H1)
    st["SQUEEZE_ON"] = np.where(per_bar_to_decisions(sq.to_numpy().astype(float), h1, drow) > 0, 1, 0).astype(np.int8)  # direction-less

    # NR7 daily: the day after a 7-day narrowest range, trade the break of that day's high / low (first break holds)
    rngd = d1.h - d1.l
    nr7 = (pd.Series(rngd).rolling(7).min().to_numpy() == rngd)
    isnr = take(nr7.astype(float), nd - 1) > 0
    Hd = take(d1.h, nd - 1); Ld = take(d1.l, nd - 1)
    sday = nd                      # one "day" = one bar of the D1 role
    stt = np.zeros(len(T), dtype=np.int8); cur = -1; held = 0
    for d in range(len(T)):
        if sday[d] != cur:
            cur = sday[d]; held = 0
        if isnr[d]:
            if held == 0:
                if P[d] > Hd[d]:
                    held = 1
                elif P[d] < Ld[d]:
                    held = -1
            stt[d] = held
    st["NR7"] = stt

    # GoldBug's own gates as stand-alone direction filters
    xu = np.array([xu_dir(s.tfs[f], drow, P, lv) for f, lv in XU_FRAMES])
    st["XU"] = np.where((xu == 1).all(0), 1, np.where((xu == -1).all(0), -1, 0)).astype(np.int8)
    lk = np.array([lock_dir(s.tfs[f], drow, P, lv) for f, lv in LOCK_FRAMES])
    st["LOCKS"] = np.where((lk == 1).all(0), 1, np.where((lk == -1).all(0), -1, 0)).astype(np.int8)
    dt = np.array([xu_dir(s.tfs[f], drow, P, True) for f in DOT_FRAMES])
    st["DOTS"] = np.where((dt == 1).all(0), 1, np.where((dt == -1).all(0), -1, 0)).astype(np.int8)
    if s.name in BASKET and s.name in meter_sc:
        sc = meter_sc[s.name].reindex(T).to_numpy()
        bs = meter_st[s.name[:3]].reindex(T).to_numpy(); qs = meter_st[s.name[3:]].reindex(T).to_numpy()
        hi, lo = 4.5 + CUR_HALF, 4.5 - CUR_HALF
        buy = (sc > PAIR_MIN) & (bs > hi) & ~(qs > hi); sell = (sc < -PAIR_MIN) & (bs < lo) & ~(qs < lo)
        st["METER"] = np.where(buy, 1, np.where(sell, -1, 0)).astype(np.int8)
    else:
        st["METER"] = None   # not applicable (gold, indices): treated as always agreeing
    return drow, T, P, st


# ------------------------------------------------------------------------------------------ main
TRIGGERS = ["MATRIX", "MATRIX_RAW", "GB_FULL", "STOCH_BO", "STOCH_REV", "WILLR_BO", "WILLR_REV", "BB_BO", "BB_REV",
            "DONCH20", "DONCH55", "DARVAS", "ORB_LDN", "ORB_NY", "ELDER", "MTF3", "TTM", "NR7"]
FILTERS = ["ELDER_TIDE", "XU", "LOCKS", "DOTS", "METER", "SQUEEZE_ON"]
LABEL = {"MATRIX": "GoldBug Matrix (3 of 4, box >= 1 ATR)", "MATRIX_RAW": "GoldBug Matrix, no box filter",
         "GB_FULL": "GoldBug full setup (all gates)", "STOCH_BO": "Stochastic 14,3,3 H1 >80 / <20 (breakout)",
         "STOCH_REV": "Stochastic H1 cross out of 20 / 80 (reversal)", "WILLR_BO": "Williams %R 14 H1 > -20 / < -80 (breakout)",
         "WILLR_REV": "Williams %R H1 back out of -80 / -20 (reversal)", "BB_BO": "Bollinger %B 20,2 H1 > 1 / < 0 (breakout)",
         "BB_REV": "Bollinger %B H1 back inside the band (reversal)", "DONCH20": "Donchian / Turtle 20-day break",
         "DONCH55": "Donchian / Turtle 55-day break", "DARVAS": "Darvas box break (H1)",
         "ORB_LDN": "Opening range breakout, London 30 min", "ORB_NY": "Opening range breakout, New York 30 min",
         "ELDER": "Elder Triple Screen (H4 MACD tide, H1 Stoch wave, H1 break)", "MTF3": "H4 + H1 + M15 all break 20 bars",
         "TTM": "TTM Squeeze fire (H1)", "NR7": "NR7 day-after break", "ELDER_TIDE": "H4 MACD-histogram slope",
         "XU": "GoldBug XU H4/H1/M15", "LOCKS": "GoldBug Time Locks", "DOTS": "GoldBug dots", "METER": "GoldBug meter (pair + currency)",
         "SQUEEZE_ON": "H1 squeeze on (BB inside KC)"}


def stat(r):
    r = np.asarray(r, dtype=float)
    if len(r) == 0:
        return dict(n=0, avgR=np.nan, se=np.nan, win=np.nan, pf=np.nan, totR=0.0)
    pos = r[r > 0.01].sum(); neg = -r[r < -0.01].sum()
    return dict(n=int(len(r)), avgR=float(r.mean()), se=float(r.std(ddof=1) / math.sqrt(len(r))) if len(r) > 1 else np.nan,
                win=float((r > 0.01).mean()), pf=float(pos / neg) if neg > 0 else np.nan, totR=float(r.sum()))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("data"); ap.add_argument("out")
    ap.add_argument("--split", default="2025-01-01")
    ap.add_argument("--matrix-candidates", default=None)
    ap.add_argument("--max-combo", type=int, default=3)
    ap.add_argument("--min-trades", type=int, default=300)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    t0 = time.time()
    print("profile", PROFILE, describe(), flush=True)
    msc, mst = meter_for(a.data, SCANNER)
    gb = None
    if a.matrix_candidates:
        cd = pd.read_csv(a.matrix_candidates)
        cd = cd[cd.box]
        ok = cd[["fresh", "ext_ok", "xu", "locks", "dots", "pair", "cur", "dist", "hold", "body", "spread_ok"]].all(axis=1)
        gb = cd[ok]
    split = int(pd.Timestamp(a.split).timestamp())
    per = {}
    for nm in SCANNER:
        s = load_sym(a.data, nm)
        if s is None:
            continue
        drow, T, P, st = build_states(s, msc, mst, None if gb is None else gb[gb.sym == nm])
        m5 = s.m5; t = m5["time"].to_numpy()
        point = pip_of(nm) / 10 if nm not in ("XAUUSD", "NAS100") else (0.01 if nm == "XAUUSD" else 0.1)
        spr5 = m5["spread"].to_numpy() * point
        spr5 = np.where(spr5 > 0, spr5, default_spread(nm))
        spr = spr5[drow]
        h2 = s.tfs[H2]; h2n = h2.closed_count(drow); o2, hh2, ll2 = h2.live(drow, P)
        lo3 = np.minimum(ll2, np.minimum(take(h2.l, h2n - 1), take(h2.l, h2n - 2)))
        hi3 = np.maximum(hh2, np.maximum(take(h2.h, h2n - 1), take(h2.h, h2n - 2)))
        satr = take(h2.atr14, h2n - 1)
        buf = np.nan_to_num(SWING_BUF_ATR * satr)
        e_b = P + spr; s_b = lo3 - buf
        e_s = P; s_s = hi3 + buf + spr
        # warm-up and gaps
        gap_end = t[1:][np.diff(t) > 5 * 86400]
        wd = int(warm_days(20) * 86400)
        okw = T >= t[0] + wd
        for ge in gap_end:
            okw &= ~((T >= ge) & (T < ge + wd))
        win = ny_window_ok(T) & okw
        Rb, Fb, Xb = sim_all(t, m5["high"].to_numpy(), m5["low"].to_numpy(), m5["close"].to_numpy(), spr5,
                             drow.astype(np.int64), np.ones(len(drow), dtype=np.int64), e_b, s_b, buf, hours(72), 1.0, 2.0, H2)
        Rs, Fs, Xs = sim_all(t, m5["high"].to_numpy(), m5["low"].to_numpy(), m5["close"].to_numpy(), spr5,
                             drow.astype(np.int64), -np.ones(len(drow), dtype=np.int64), e_s, s_s, buf, hours(72), 1.0, 2.0, H2)
        del s
        sp_ok_b = spr <= MAX_SPREAD_RISK * (e_b - s_b); sp_ok_s = spr <= MAX_SPREAD_RISK * (s_s - e_s)
        f32 = lambda x: np.asarray(x, dtype=np.float32)
        per[nm] = dict(T=T, st=st, win=win, Rb=Rb, Rs=Rs, Fb=f32(Fb), Fs=f32(Fs), Xb=Xb, Xs=Xs, spb=sp_ok_b, sps=sp_ok_s,
                       costb=f32(spr / (e_b - s_b)), costs=f32(spr / (s_s - e_s)))
        print(f"{nm}: {len(T)} decisions, {time.time() - t0:.0f}s", flush=True)

    def evaluate(combo, collect=False):
        rows = []
        for nm, d in per.items():
            st = d["st"]
            parts = [st[c] for c in combo if st.get(c) is not None]
            if not parts:
                continue
            if any(c in ("SQUEEZE_ON",) for c in combo):
                dirs = [st[c] for c in combo if c != "SQUEEZE_ON" and st.get(c) is not None]
                if not dirs:
                    continue
                base = dirs[0]
                agree = np.all([x == base for x in dirs], axis=0) & (st["SQUEEZE_ON"] > 0)
            else:
                base = parts[0]
                agree = np.all([x == base for x in parts], axis=0)
            state = np.where(agree, base, 0).astype(np.int8)
            # spread filter is side-specific: block a side where the spread is too wide
            state = np.where((state == 1) & ~d["spb"], 0, state)
            state = np.where((state == -1) & ~d["sps"], 0, state).astype(np.int8)
            dd, ss = walk(state, d["T"], d["win"], d["Xb"], d["Xs"], d["Rb"], d["Rs"])
            r = np.where(ss == 1, d["Rb"][dd], d["Rs"][dd]); f = np.where(ss == 1, d["Fb"][dd], d["Fs"][dd])
            cost = np.where(ss == 1, d["costb"][dd], d["costs"][dd])
            rows.append(pd.DataFrame(dict(sym=nm, T=d["T"][dd], side=ss, r=r, fixed=f, cost=cost)))
        return pd.concat(rows) if rows else pd.DataFrame(columns=["sym", "T", "side", "r", "fixed", "cost"])

    def summarize(label, combo, tr):
        is_ = tr[tr["T"] < split]; oos = tr[tr["T"] >= split]
        row = dict(method=label, combo="+".join(combo))
        for tag, x in (("all", tr), ("IS", is_), ("OOS", oos)):
            s_ = stat(x["r"].to_numpy())
            row.update({f"{tag}_{k}": v for k, v in s_.items()})
        row["fixed2R_avgR"] = float(tr["fixed"].mean()) if len(tr) else np.nan
        row["gross_avgR"] = float((tr["r"] + tr["cost"]).mean()) if len(tr) else np.nan
        row["buys"] = int((tr["side"] == 1).sum())
        return row

    # baseline: every allowed decision, both sides
    allr = []
    for nm, d in per.items():
        m = d["win"]
        allr.append(np.r_[d["Rb"][m & d["spb"]], d["Rs"][m & d["sps"]]])
    allr = np.concatenate(allr); allr = allr[~np.isnan(allr)]
    base = stat(allr)
    print("Baseline (every M15 decision, both sides):", base, flush=True)

    singles = []; trades_out = []
    for c in TRIGGERS:
        tr = evaluate([c])
        singles.append(summarize(LABEL[c], [c], tr)); tr["method"] = c; trades_out.append(tr)
        print(f"{c:12s} n={len(tr):6d} avgR={tr['r'].mean():+.3f}", flush=True)
    # head to head: each classic method with the Matrix as a confirmation, and the Matrix confirmed by each
    h2h = []
    for c in TRIGGERS + FILTERS:
        if c.startswith("MATRIX") or c == "GB_FULL":
            continue
        tr = evaluate(["MATRIX", c])
        h2h.append(summarize(f"Matrix + {LABEL[c]}", ["MATRIX", c], tr))
    # combination search over all components, up to max-combo, ranked on the in-sample years
    comps = [c for c in TRIGGERS if c not in ("MATRIX_RAW", "GB_FULL")] + FILTERS
    combos = []
    for k in range(2, a.max_combo + 1):
        for cmb in itertools.combinations(comps, k):
            if all(x in FILTERS for x in cmb):
                continue
            if "SQUEEZE_ON" in cmb and len([x for x in cmb if x != "SQUEEZE_ON"]) == 0:
                continue
            tr = evaluate(list(cmb))
            if len(tr) == 0:
                continue
            combos.append(summarize(" + ".join(cmb), list(cmb), tr))
        print(f"combos up to {k}: {len(combos)} ({time.time() - t0:.0f}s)", flush=True)
    S = pd.DataFrame(singles); H = pd.DataFrame(h2h); C = pd.DataFrame(combos)
    S.to_csv(os.path.join(a.out, "singles.csv"), index=False)
    H.to_csv(os.path.join(a.out, "matrix_plus.csv"), index=False)
    C.to_csv(os.path.join(a.out, "combos.csv"), index=False)
    pd.concat(trades_out).to_csv(os.path.join(a.out, "single_trades.csv.gz"), index=False, compression="gzip")
    json.dump(dict(baseline=base, split=a.split, symbols=list(per), profile=PROFILE, roles=describe()), open(os.path.join(a.out, "meta.json"), "w"))
    print(f"done in {time.time() - t0:.0f}s")


if __name__ == "__main__":
    main()
