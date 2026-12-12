"""Five ways to trade breakout spikes, each with and without the GoldBug Matrix as the trigger.

1. FADE  - failed-breakout fade (Linda Raschke's Turtle Soup): after a break, an M15 close back
           inside the box within 2 hours -> trade the other way, stop beyond the spike extreme.
           Also the original daily Turtle Soup (new 20-day extreme, prior extreme >= 4 days old,
           price back through it the same day).
2. SCALP - take the first burst: enter on the break, small target or a short time stop.
3. RETEST- break, then the first pullback to the box edge that holds (M15 low touches the edge
           zone and closes back outside it) within 4 hours -> enter with the break.
4. OPEN  - breaks that start in the first 2 hours of London (03:00-05:00 NY) or New York
           (08:00-10:00 NY) only, against breaks at other hours.
5. DAILY - Donchian 20 / 55-day breakouts with the Turtles' exits (2N stop, exit on a 10 / 20-day
           opposite break), with or without the Matrix agreeing at entry.

Triggers: MATRIX = the Matrix switching to 3 of 4 at +/-99 (box >= 1 ATR); the box edge is the
fastest qualifying slot's. DONCH = the live price through the prior 20 closed H1 bars.
All entries obey Ismae's trading window and the 10% spread rule. Every exit grid is ranked on
data before --split and checked after it.
"""
from __future__ import annotations

import argparse
import itertools
import math
import os
import time

import numpy as np
import pandas as pd
from numba import njit

from .compare import build_states
from .exits import sim_rule
from .matrix_bt import (BASKET, D1, H1, H2, H4, M5, M15, M30, SCANNER, SWING_BUF_ATR, Sym, TF, MAX_SPREAD_RISK,
                        default_spread, load, matrix_states, meter_frame, ny_window_ok, pip_of, take, load_sym)
from .tfprofile import PROFILE, describe, hours, warm_days


@njit(cache=True)
def sim_channel(t, o, h, l, c, spr5, rows, sides, entries, stops, lvl_b, lvl_s, horizon):
    """Turtle exits: fixed 2N stop, plus exit when price crosses the opposite N-day channel (lvl per M5 row).
    Gaps through a level fill at the bar's open."""
    n = len(rows); R = np.full(n, np.nan); HOLD = np.zeros(n); N = len(t)
    for q in range(n):
        row = rows[q]; side = sides[q]; entry = entries[q]; sl = stops[q]
        risk = side * (entry - sl)
        if not (risk > 0):
            continue
        hz = t[row] + horizon; k = row; done = False; r = 0.0; ex = t[row]
        while k < N and t[k] < hz:
            sp = spr5[k] if side == -1 else 0.0
            if side == 1:
                lvl = sl if math.isnan(lvl_b[k]) else max(sl, lvl_b[k])
                if l[k] <= lvl:
                    px = min(lvl, o[k]) if k > row else lvl
                    r = (px - entry) / risk; ex = t[k]; done = True; break
            else:
                lvl = sl if math.isnan(lvl_s[k]) else min(sl, lvl_s[k])
                if h[k] + sp >= lvl:
                    px = max(lvl, o[k] + sp) if k > row else lvl
                    r = (entry - px) / risk; ex = t[k]; done = True; break
            k += 1
        if not done:
            last = min(k, N - 1); sp = spr5[last] if side == -1 else 0.0
            r = side * (c[last] + sp - entry) / risk; ex = t[last]
        R[q] = r; HOLD[q] = (ex - t[row]) / 86400.0
    return R, HOLD


def bar_index(tf, rows_t):
    """Index of the bar of `tf` that holds each time (works on slimmed frames)."""
    from .tfprofile import bar_start
    return np.searchsorted(tf.s, bar_start(rows_t, tf.sec), side="left")


def prep(s: Sym, msc, mst):
    m5 = s.m5; t = m5["time"].to_numpy(); nm = s.name
    m15 = s.tfs[M15]
    first = np.r_[True, m15.row_start[1:] != m15.row_start[:-1]]
    drow = np.nonzero(first)[0]; T = m15.row_start[drow]; P = m5["open"].to_numpy()[drow]
    point = pip_of(nm) / 10 if nm not in ("XAUUSD", "NAS100") else (0.01 if nm == "XAUUSD" else 0.1)
    spr5 = m5["spread"].to_numpy() * point
    spr5 = np.where(spr5 > 0, spr5, default_spread(nm)); spr = spr5[drow]
    h2 = s.tfs[H2]; h2n = h2.closed_count(drow); o2, hh2, ll2 = h2.live(drow, P)
    lo3 = np.minimum(ll2, np.minimum(take(h2.l, h2n - 1), take(h2.l, h2n - 2)))
    hi3 = np.maximum(hh2, np.maximum(take(h2.h, h2n - 1), take(h2.h, h2n - 2)))
    buf = np.nan_to_num(SWING_BUF_ATR * take(h2.atr14, h2n - 1))
    h1 = s.tfs[H1]; n1 = h1.closed_count(drow); a1 = take(h1.atr14, n1 - 1)
    n15 = m15.closed_count(drow)
    gap_end = t[1:][np.diff(t) > 5 * 86400]
    wd = int(warm_days(60) * 86400)
    okw = T >= t[0] + wd
    for ge in gap_end:
        okw &= ~((T >= ge) & (T < ge + wd))
    win = ny_window_ok(T) & okw & ~np.isnan(a1) & (a1 > 0)
    # ---- triggers: (side, edge) at each decision where a break starts ----
    mx = matrix_states(s, drow, T, P)
    side_m = mx[True]["side"]; fast = mx[True]["fast"]
    edge_m = np.full(len(T), np.nan)
    for d in np.nonzero(side_m)[0]:
        k = fast[d]
        if k >= 0:
            edge_m[d] = mx["now_top"][k, d] if side_m[d] == 1 else mx["now_bot"][k, d]
    hh = pd.Series(h1.h).rolling(20).max().to_numpy(); ll = pd.Series(h1.l).rolling(20).min().to_numpy()
    HH = take(hh, n1 - 1); LL = take(ll, n1 - 1)
    side_d = np.where(P > HH, 1, np.where(P < LL, -1, 0))
    edge_d = np.where(side_d == 1, HH, np.where(side_d == -1, LL, np.nan))
    trig = {}
    for name, sd, ed in (("MATRIX", side_m, edge_m), ("DONCH", side_d, edge_d)):
        prev = np.r_[0, sd[:-1]]
        ev = (sd != 0) & (sd != prev) & ~np.isnan(ed)
        trig[name] = (np.nonzero(ev)[0], sd[ev].astype(np.int64), ed[ev])
    states = dict(MATRIX=side_m)
    return dict(t=t, o=m5["open"].to_numpy(), H=m5["high"].to_numpy(), L=m5["low"].to_numpy(), C=m5["close"].to_numpy(),
                spr5=spr5, drow=drow, T=T, P=P, spr=spr, lo3=lo3, hi3=hi3, buf=buf, a1=a1, win=win, n15=n15,
                m15=m15.slim(), trig=trig, states=states, d1n=s.tfs[D1].closed_count(drow), d1live=s.tfs[D1].live(drow, P),
                d1n_rows=s.tfs[D1].closed_count(np.arange(len(t))), d1=s.tfs[D1].slim())


def ny_min(T):
    ny = T - 7 * 3600
    return (ny % 86400) // 60


def entries_for(d, strat, trig_name):
    """Returns arrays (dec_index, side, natural_stop)."""
    D, S, NS = [], [], []
    m15 = d["m15"]; n15 = d["n15"]; a1 = d["a1"]; P = d["P"]; spr = d["spr"]
    evd, evs, eve = d["trig"][trig_name]
    nD = len(P)
    if strat in ("SCALP", "BREAK", "OPEN", "OFFHOURS"):
        nm = ny_min(d["T"][evd])
        sess = ((nm >= 180) & (nm < 300)) | ((nm >= 480) & (nm < 600))
        m = np.ones(len(evd), bool) if strat in ("SCALP", "BREAK") else (sess if strat == "OPEN" else ~sess)
        for d0, s, e in zip(evd[m], evs[m], eve[m]):
            D.append(d0); S.append(s)
            NS.append(e - s * 0.5 * a1[d0])          # natural stop: half an ATR back inside the box
        return np.array(D, dtype=np.int64), np.array(S, dtype=np.int64), np.array(NS)
    if strat == "FADE":
        for d0, s, e in zip(evd, evs, eve):
            ext = P[d0]
            for dd in range(d0 + 1, min(d0 + 9, nD)):
                j = n15[dd] - 1                       # last closed M15 bar
                ext = max(ext, m15.h[j]) if s == 1 else min(ext, m15.l[j])
                if s * (m15.c[j] - e) < 0:           # closed back inside the box
                    D.append(dd); S.append(-s)
                    NS.append(ext + s * (0.1 * a1[dd]) + (spr[dd] if s == 1 else 0.0))
                    break
        return np.array(D, dtype=np.int64), np.array(S, dtype=np.int64), np.array(NS)
    if strat == "RETEST":
        for d0, s, e in zip(evd, evs, eve):
            a = a1[d0]
            for dd in range(d0 + 2, min(d0 + 17, nD)):
                j = n15[dd] - 1
                if s * (m15.c[j] - e) < -0.5 * a:     # failed: closed well back inside
                    break
                touch = (m15.l[j] <= e + 0.2 * a) if s == 1 else (m15.h[j] >= e - 0.2 * a)
                held = s * (m15.c[j] - e) > 0
                if touch and held:
                    ext = min(m15.l[j], e) if s == 1 else max(m15.h[j], e)
                    D.append(dd); S.append(s); NS.append(ext - s * 0.5 * a + (spr[dd] if s == -1 else 0.0))
                    break
        return np.array(D, dtype=np.int64), np.array(S, dtype=np.int64), np.array(NS)
    raise ValueError(strat)


def soup_daily(d, with_matrix):
    """Raschke's Turtle Soup on D1: today trades through the prior 20-day low (made >= 4 days ago), then
    price is back above that low -> buy (mirror for sells), stop just beyond today's extreme. Once per day per side."""
    d1 = d["d1"]; T = d["T"]; P = d["P"]; a1 = d["a1"]; spr = d["spr"]
    nd = d["d1n"]
    lows = pd.Series(d1.l); highs = pd.Series(d1.h)
    low20 = lows.rolling(20).min().to_numpy(); high20 = highs.rolling(20).max().to_numpy()
    age_lo = lows.rolling(20).apply(lambda x: 19 - int(np.argmin(x)), raw=True).to_numpy()
    age_hi = highs.rolling(20).apply(lambda x: 19 - int(np.argmax(x)), raw=True).to_numpy()
    L20 = take(low20, nd - 1); H20 = take(high20, nd - 1); AL = take(age_lo, nd - 1); AH = take(age_hi, nd - 1)
    o, hh, ll = d["d1live"]
    D, S, NS = [], [], []
    day = nd; done = {}                  # one "day" = one bar of the D1 role
    for i in range(len(T)):
        if math.isnan(L20[i]):
            continue
        if ll[i] < L20[i] and P[i] > L20[i] and AL[i] >= 3 and not done.get((day[i], 1)):
            D.append(i); S.append(1); NS.append(ll[i] - 0.1 * a1[i]); done[(day[i], 1)] = True
        if hh[i] > H20[i] and P[i] < H20[i] and AH[i] >= 3 and not done.get((day[i], -1)):
            D.append(i); S.append(-1); NS.append(hh[i] + 0.1 * a1[i] + spr[i]); done[(day[i], -1)] = True
    D = np.array(D, dtype=np.int64); S = np.array(S, dtype=np.int64); NS = np.array(NS)
    if with_matrix and len(D):
        # the Matrix must show the break that failed (its side = the opposite of our trade) within the last 2 hours
        st = d["states"]["MATRIX"]
        keep = np.array([np.any(st[max(0, i - 8):i + 1] == -s) for i, s in zip(D, S)])
        D, S, NS = D[keep], S[keep], NS[keep]
    return D, S, NS


def daily_trend(d, N_in, N_out, with_matrix):
    d1 = d["d1"]; T = d["T"]; P = d["P"]; spr = d["spr"]; drow = d["drow"]; t = d["t"]
    nd = d["d1n"]
    hin = take(pd.Series(d1.h).rolling(N_in).max().to_numpy(), nd - 1)
    lin = take(pd.Series(d1.l).rolling(N_in).min().to_numpy(), nd - 1)
    pc = np.r_[d1.c[0], d1.c[:-1]]
    tr = np.maximum(d1.h, pc) - np.minimum(d1.l, pc)
    natr = pd.Series(tr).ewm(alpha=1 / 20, adjust=False).mean().to_numpy()
    Nv = take(natr, nd - 1)
    side = np.where(P > hin, 1, np.where(P < lin, -1, 0))
    prev = np.r_[0, side[:-1]]
    ev = np.nonzero((side != 0) & (side != prev) & d["win"])[0]
    if with_matrix:
        ev = ev[d["states"]["MATRIX"][ev] == side[ev]]
    S = side[ev].astype(np.int64)
    entry = np.where(S == 1, P[ev] + spr[ev], P[ev])
    stop = entry - S * 2 * Nv[ev]
    # exit channel per M5 row from closed D1 bars
    ndm = d["d1n_rows"]
    lvl_b = take(pd.Series(d1.l).rolling(N_out).min().to_numpy(), ndm - 1)
    lvl_s = take(pd.Series(d1.h).rolling(N_out).max().to_numpy(), ndm - 1)
    R, HOLD = sim_channel(t, d["o"], d["H"], d["L"], d["C"], d["spr5"], drow[ev].astype(np.int64), S, entry, stop,
                          lvl_b, lvl_s, hours(250 * 24))
    # one position per direction at a time, as the Turtles held one unit per signal
    keep = np.zeros(len(ev), bool); free = {1: -1.0, -1: -1.0}
    for q in range(len(ev)):
        if math.isnan(R[q]):
            continue
        if T[ev[q]] >= free[int(S[q])]:
            keep[q] = True; free[int(S[q])] = T[ev[q]] + HOLD[q] * 86400
    return ev[keep], S[keep], R[keep], HOLD[keep]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("data"); ap.add_argument("out")
    ap.add_argument("--split", default="2025-01-01")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    t0 = time.time()
    print("profile", PROFILE, describe(), flush=True)
    split = int(pd.Timestamp(a.split).timestamp())
    per = {}
    for nm in SCANNER:
        s = load_sym(a.data, nm)
        if s is not None:
            per[nm] = prep(s, None, None); del s
            print("prep", nm, f"{time.time() - t0:.0f}s", flush=True)

    # exit grid for the intraday strategies
    stops = ["natural", "H2 swing", "1x H1 ATR", "2x H1 ATR", "4x H1 ATR"]
    grid = []
    for sk, tp, be, tr, hrs in itertools.product(stops, [0, 0.5, 1.0, 1.5, 2.0, 3.0], [0, 1.0], [(0, 0, 0), (1, 1.0, 0), (2, 1.0, 2.0)],
                                                 [1, 2, 4, 12, 72]):
        if tr[0] and tp and tp <= tr[1]:
            continue
        if be and tp and tp <= be:
            continue
        grid.append((sk, tp, be, tr, hrs))
    print("exit rules:", len(grid), flush=True)

    rows = []
    daily_only = os.environ.get("GB_DAILY_ONLY") == "1"

    def score(label, strat, trig, ent):
        for gi, (sk, tp, be, (tm, ts, tk), hrs) in enumerate(grid):
            Rs, Ts = [], []
            for nm, d in per.items():
                D, S, NS = ent[nm]
                if len(D) == 0:
                    continue
                okm = d["win"][D]
                D, S, NS = D[okm], S[okm], NS[okm]
                P = d["P"][D]; spr = d["spr"][D]; a1 = d["a1"][D]
                entry = np.where(S == 1, P + spr, P)
                if sk == "natural":
                    stop = NS
                elif sk == "H2 swing":
                    stop = np.where(S == 1, d["lo3"][D] - d["buf"][D], d["hi3"][D] + d["buf"][D] + spr)
                else:
                    m = float(sk[0]); stop = entry - S * m * a1
                risk = S * (entry - stop)
                good = (risk > 0) & (spr <= MAX_SPREAD_RISK * np.where(risk > 0, risk, np.inf))
                if not good.any():
                    continue
                R, MF, HOLD = sim_rule(d["t"], d["H"], d["L"], d["C"], d["spr5"], d["drow"][D[good]].astype(np.int64), S[good],
                                       entry[good], stop[good], d["buf"][D[good]], a1[good], tp, be, 0.0, tm, ts, tk,
                                       hours(hrs), 0.0, 0.0, H2, H1)
                Rs.append(R); Ts.append(d["T"][D[good]])
            if not Rs:
                continue
            R = np.concatenate(Rs); Tt = np.concatenate(Ts); ok = ~np.isnan(R); R = R[ok]; Tt = Tt[ok]
            rec = dict(strategy=label, strat=strat, trigger=trig, stop=sk, target=(f"{tp:g}R" if tp else "none"),
                       breakeven=(f"at {be:g}R" if be else "none"),
                       trail={0: "none", 1: f"H2 candle from {ts:g}R", 2: f"{tk:g}x H1 ATR from {ts:g}R"}[tm], max_hours=hrs)
            for tag, m in (("all", np.ones(len(R), bool)), ("IS", Tt < split), ("OOS", Tt >= split)):
                x = R[m]; rec[f"{tag}_n"] = int(len(x)); rec[f"{tag}_avgR"] = float(x.mean()) if len(x) else np.nan
                rec[f"{tag}_se"] = float(x.std(ddof=1) / math.sqrt(len(x))) if len(x) > 1 else np.nan
            rec["win"] = float((R > 0.01).mean())
            rows.append(rec)

    for strat, label in ([] if daily_only else (("FADE", "1 Fade the failed break (intraday Turtle Soup)"), ("SCALP", "2 Spike scalp"),
                         ("RETEST", "3 Break and retest"), ("OPEN", "4 Break at the London / NY open"),
                         ("OFFHOURS", "4b Break at other hours"))):
        for trig in ("MATRIX", "DONCH"):
            ent = {nm: entries_for(d, strat, trig) for nm, d in per.items()}
            print(strat, trig, sum(len(v[0]) for v in ent.values()), f"{time.time() - t0:.0f}s", flush=True)
            score(label, strat, trig, ent)
    for wm in (() if daily_only else (False, True)):
        ent = {nm: soup_daily(d, wm) for nm, d in per.items()}
        print("SOUP_D1", wm, sum(len(v[0]) for v in ent.values()), flush=True)
        score("1b Daily Turtle Soup (Raschke)", "SOUP_D1", "MATRIX" if wm else "none", ent)
    G = pd.DataFrame(rows)
    if not daily_only:
        G.to_csv(os.path.join(a.out, "spike_grid.csv"), index=False)

    # daily trend following with Turtle exits
    trows = []
    for (nin, nout, lab) in ((20, 10, "Turtle System 1 (20-day in, 10-day out)"), (55, 20, "Turtle System 2 (55-day in, 20-day out)")):
        for wm in (False, True):
            Rs, Ts, Hs = [], [], []
            for nm, d in per.items():
                ev, S, R, HOLD = daily_trend(d, nin, nout, wm)
                Rs.append(R); Ts.append(d["T"][ev]); Hs.append(HOLD)
            R = np.concatenate(Rs); Tt = np.concatenate(Ts); H = np.concatenate(Hs); ok = ~np.isnan(R)
            R, Tt, H = R[ok], Tt[ok], H[ok]
            rec = dict(strategy="5 Daily trend: " + lab, trigger=("MATRIX agrees" if wm else "none"), hold_days=float(np.median(H)),
                       win=float((R > 0.01).mean()), avg_win=float(R[R > 0.01].mean()), avg_loss=float(R[R < -0.01].mean()))
            for tag, m in (("all", np.ones(len(R), bool)), ("IS", Tt < split), ("OOS", Tt >= split)):
                x = R[m]; rec[f"{tag}_n"] = int(len(x)); rec[f"{tag}_avgR"] = float(x.mean()) if len(x) else np.nan
                rec[f"{tag}_se"] = float(x.std(ddof=1) / math.sqrt(len(x))) if len(x) > 1 else np.nan
            trows.append(rec); print(rec, flush=True)
    pd.DataFrame(trows).to_csv(os.path.join(a.out, "daily_trend.csv"), index=False)
    print("done", f"{time.time() - t0:.0f}s")


if __name__ == "__main__":
    main()
