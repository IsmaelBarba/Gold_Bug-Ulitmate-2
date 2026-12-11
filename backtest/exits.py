"""Exit study: the same entries scored under many exit rules.

Entry sets: the GoldBug full setup, the raw Matrix (3 of 4, box filter) and random entries
(random allowed M15 decision, random side). Entries are fixed (taken once with Ismae's current
exits and one trade per pair per direction), then every exit rule is applied to the same list.

Exit rule = stop type x target x breakeven x trailing x time limit (x optional partial).
Ranked on data before --split, checked after it.

Usage: python -m backtest.exits DATA_DIR OUT_DIR --matrix-candidates OUT/candidates.csv.gz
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

from .compare import build_states, sim_all, walk
from .matrix_bt import (BASKET, D1, H1, H2, H4, M5, M15, M30, SCANNER, SWING_BUF_ATR, Sym, TF, MAX_SPREAD_RISK,
                        default_spread, load, meter_frame, ny_window_ok, pip_of, take)


@njit(cache=True)
def sim_rule(t, h, l, c, spr5, rows, sides, entries, stops, bufs, atrs,
             tp_r, be_r, be_lock, trail_mode, trail_start, trail_k, horizon, part_r, part_frac):
    """trail_mode 0 none, 1 beyond current H2 candle, 2 chandelier k x H1 ATR from the best price, 3 beyond current H1 candle.
    be_lock: R locked in when breakeven triggers (0 = entry). part_r > 0: close part_frac at part_r."""
    n = len(rows)
    R = np.full(n, np.nan); MF = np.zeros(n); HOLD = np.zeros(n)
    N = len(t)
    for q in range(n):
        row = rows[q]; side = sides[q]; entry = entries[q]; sl = stops[q]; buf = bufs[q]; atr = atrs[q]
        risk = side * (entry - sl)
        if not (risk > 0) or math.isnan(risk):
            continue
        T0 = t[row]; hz = T0 + horizon
        tf = 7200 if trail_mode == 1 else 3600
        cand0 = (T0 // tf) * tf
        i = row
        while i > 0 and t[i - 1] >= cand0:
            i -= 1
        be = False; trailing = False; part_done = False
        cand = -1; run_lo = 1e300; run_hi = -1e300
        best = entry
        done = False; r = 0.0; banked = 0.0; left = 1.0; mfe = 0.0
        k = i; ex = T0
        while k < N and t[k] < hz:
            sp = spr5[k] if side == -1 else 0.0
            hi = h[k] + sp; lo = l[k] + sp
            cs = (t[k] // tf) * tf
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
            if fav > mfe:
                mfe = fav
            # stop first (conservative), then target, then updates for the next bar
            hit = (lo <= sl) if side == 1 else (hi >= sl)
            if hit:
                r = side * (sl - entry) / risk; ex = t[k]; done = True
                break
            if part_r > 0 and not part_done and fav >= part_r:
                banked += part_frac * part_r; left = 1.0 - part_frac; part_done = True
            if tp_r > 0 and fav >= tp_r:
                r = tp_r; ex = t[k]; done = True
                break
            if be_r > 0 and not be and fav >= be_r:
                be = True
                lvl = entry + side * be_lock * risk
                if side * (lvl - sl) > 0:
                    sl = lvl
            if trail_mode > 0 and fav >= trail_start:
                trailing = True
            if side == 1:
                if hi > best:
                    best = hi
            else:
                if lo < best:
                    best = lo
            if trailing:
                if trail_mode == 2:
                    lvl = best - trail_k * atr if side == 1 else best + trail_k * atr
                else:
                    lvl = run_lo - buf if side == 1 else run_hi + buf
                if (lvl > sl if side == 1 else lvl < sl):
                    sl = lvl
            k += 1
        if not done:
            last = k if k < N else N - 1
            if last >= N:
                last = N - 1
            sp = spr5[last] if side == -1 else 0.0
            r = side * (c[last] + sp - entry) / risk; ex = t[last]
        R[q] = banked + left * r
        MF[q] = mfe; HOLD[q] = (ex - T0) / 3600.0
    return R, MF, HOLD


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("data"); ap.add_argument("out")
    ap.add_argument("--split", default="2025-01-01")
    ap.add_argument("--matrix-candidates", required=True)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    t0 = time.time()
    syms = {}
    for nm in sorted({*SCANNER, *BASKET}):
        p = os.path.join(a.data, f"{nm}_M5.csv")
        if not os.path.exists(p):
            continue
        df = load(p, nm); s = Sym(nm, df)
        for sec in (M5, M15, M30, H1, H2, H4, D1):
            s.tfs[sec] = TF(df, sec)
        syms[nm] = s
    all_t = np.unique(np.concatenate([s.tfs[M15].s for s in syms.values()]))
    msc, mst = meter_frame(syms, all_t)
    cd = pd.read_csv(a.matrix_candidates); cd = cd[cd.box]
    gb = cd[cd[["fresh", "ext_ok", "xu", "locks", "dots", "pair", "cur", "dist", "hold", "body", "spread_ok"]].all(axis=1)]
    split = int(pd.Timestamp(a.split).timestamp())
    rng = np.random.default_rng(11)
    per = {}
    for nm in SCANNER:
        if nm not in syms:
            continue
        s = syms[nm]; m5 = s.m5; t = m5["time"].to_numpy()
        drow, T, P, st = build_states(s, msc, mst, gb[gb.sym == nm])
        point = pip_of(nm) / 10 if nm not in ("XAUUSD", "NAS100") else (0.01 if nm == "XAUUSD" else 0.1)
        spr5 = m5["spread"].to_numpy() * point
        spr5 = np.where(spr5 > 0, spr5, default_spread(nm))
        spr = spr5[drow]
        h2 = s.tfs[H2]; h2n = h2.closed_count(drow); o2, hh2, ll2 = h2.live(drow, P)
        lo3 = np.minimum(ll2, np.minimum(take(h2.l, h2n - 1), take(h2.l, h2n - 2)))
        hi3 = np.maximum(hh2, np.maximum(take(h2.h, h2n - 1), take(h2.h, h2n - 2)))
        buf = np.nan_to_num(SWING_BUF_ATR * take(h2.atr14, h2n - 1))
        h1 = s.tfs[H1]; a1 = take(h1.atr14, h1.closed_count(drow) - 1)
        e_b = P + spr; s_b = lo3 - buf; e_s = P; s_s = hi3 + buf + spr
        gap_end = t[1:][np.diff(t) > 5 * 86400]
        okw = T >= t[0] + 20 * 86400
        for ge in gap_end:
            okw &= ~((T >= ge) & (T < ge + 20 * 86400))
        win = ny_window_ok(T) & okw & ~np.isnan(a1)
        H, L, C = m5["high"].to_numpy(), m5["low"].to_numpy(), m5["close"].to_numpy()
        ones = np.ones(len(drow), dtype=np.int64)
        Rb, Fb, Xb = sim_all(t, H, L, C, spr5, drow.astype(np.int64), ones, e_b, s_b, buf, 72 * 3600, 1.0, 2.0)
        Rs, Fs, Xs = sim_all(t, H, L, C, spr5, drow.astype(np.int64), -ones, e_s, s_s, buf, 72 * 3600, 1.0, 2.0)
        spb = spr <= MAX_SPREAD_RISK * (e_b - s_b); sps = spr <= MAX_SPREAD_RISK * (s_s - e_s)
        sets = {}
        for key in ("GB_FULL", "MATRIX"):
            state = st[key].copy()
            state = np.where((state == 1) & ~spb, 0, state); state = np.where((state == -1) & ~sps, 0, state).astype(np.int8)
            dd, ss = walk(state, T, win, Xb, Xs, Rb, Rs)
            sets[key] = (dd, ss.astype(np.int64))
        for key in ("GB_FULL", "MATRIX"):
            dd, ss = sets[key]
            fs = -ss
            keep = np.where(fs == 1, spb[dd], sps[dd])
            sets[key + "_FADE"] = (dd[keep], fs[keep])
        okd = np.nonzero(win)[0]
        dd = np.sort(rng.choice(okd, size=min(2500, len(okd)), replace=False))
        ss = rng.choice(np.array([1, -1]), size=len(dd))
        keep = np.where(ss == 1, spb[dd], sps[dd])
        sets["RANDOM"] = (dd[keep], ss[keep].astype(np.int64))
        per[nm] = dict(t=t, H=H, L=L, C=C, spr5=spr5, drow=drow, T=T, P=P, spr=spr, lo3=lo3, hi3=hi3, buf=buf, a1=a1, sets=sets)
        print(nm, {k: len(v[0]) for k, v in sets.items()}, f"{time.time() - t0:.0f}s", flush=True)

    # ---- the rule grid ----
    stops = [("H2 swing (now)", "swing", 0), ("1.0 x H1 ATR", "atr", 1.0), ("1.5 x H1 ATR", "atr", 1.5),
             ("2 x H1 ATR", "atr", 2.0), ("3 x H1 ATR", "atr", 3.0), ("4 x H1 ATR", "atr", 4.0)]
    targets = [0, 0.5, 1.0, 1.5, 2.0, 3.0]
    bes = [(0, 0), (1.0, 0), (0.5, 0), (1.0, 0.25)]
    trails = [(0, 0, 0), (1, 2.0, 0), (1, 1.0, 0), (2, 1.0, 1.5), (2, 1.0, 3.0), (2, 0.5, 2.0), (3, 1.0, 0)]
    times = [12, 24, 72, 168]
    partials = [(0, 0), (1.0, 0.5)]
    rules = []
    for (sn, sk, sm), tp, (be, bl), (tm, ts, tk), th, (pr, pf) in itertools.product(stops, targets, bes, trails, times, partials):
        if tp > 0 and tm > 0 and ts >= tp:
            continue                      # trail would never start
        if pr > 0 and tp > 0 and tp <= pr:
            continue
        if be > 0 and tp > 0 and be >= tp:
            continue
        rules.append(dict(stop=sn, sk=sk, sm=sm, tp=tp, be=be, be_lock=bl, trail=tm, trail_start=ts, trail_k=tk, hours=th, part_r=pr, part_frac=pf))
    print("rules:", len(rules), flush=True)

    def tname(r):
        if r["trail"] == 0:
            return "none"
        if r["trail"] == 1:
            return f"H2 candle from {r['trail_start']:g}R"
        if r["trail"] == 3:
            return f"H1 candle from {r['trail_start']:g}R"
        return f"{r['trail_k']:g} x H1 ATR from {r['trail_start']:g}R"

    out = []
    for ri, rule in enumerate(rules):
        rec = dict(rule_id=ri, stop=rule["stop"], target=(f"{rule['tp']:g}R" if rule["tp"] else "none"),
                   breakeven=("none" if not rule["be"] else (f"at {rule['be']:g}R" + (f" lock {rule['be_lock']:g}R" if rule["be_lock"] else ""))),
                   trail=tname(rule), max_hours=rule["hours"],
                   partial=(f"{int(rule['part_frac'] * 100)}% at {rule['part_r']:g}R" if rule["part_r"] else "none"))
        for key in ("GB_FULL", "MATRIX", "RANDOM", "GB_FULL_FADE", "MATRIX_FADE"):
            Rs_, Ts_, Hs_ = [], [], []
            for nm, d in per.items():
                dd, ss = d["sets"][key]
                if len(dd) == 0:
                    continue
                spr = d["spr"][dd]; P = d["P"][dd]
                entry = np.where(ss == 1, P + spr, P)
                if rule["sk"] == "swing":
                    stop = np.where(ss == 1, d["lo3"][dd] - d["buf"][dd], d["hi3"][dd] + d["buf"][dd] + spr)
                else:
                    stop = np.where(ss == 1, entry - rule["sm"] * d["a1"][dd], entry + rule["sm"] * d["a1"][dd])
                R, MF, HOLD = sim_rule(d["t"], d["H"], d["L"], d["C"], d["spr5"], d["drow"][dd].astype(np.int64), ss, entry, stop,
                                       d["buf"][dd], d["a1"][dd], rule["tp"], rule["be"], rule["be_lock"], rule["trail"],
                                       rule["trail_start"], rule["trail_k"], rule["hours"] * 3600, rule["part_r"], rule["part_frac"])
                Rs_.append(R); Ts_.append(d["T"][dd]); Hs_.append(HOLD)
            R = np.concatenate(Rs_); Tt = np.concatenate(Ts_); Ho = np.concatenate(Hs_)
            ok = ~np.isnan(R); R = R[ok]; Tt = Tt[ok]; Ho = Ho[ok]
            for tag, m in (("all", np.ones(len(R), bool)), ("IS", Tt < split), ("OOS", Tt >= split)):
                x = R[m]
                rec[f"{key}_{tag}_n"] = int(len(x))
                rec[f"{key}_{tag}_avgR"] = float(x.mean()) if len(x) else np.nan
                rec[f"{key}_{tag}_se"] = float(x.std(ddof=1) / math.sqrt(len(x))) if len(x) > 1 else np.nan
            rec[f"{key}_win"] = float((R > 0.01).mean()); rec[f"{key}_avg_win"] = float(R[R > 0.01].mean()) if (R > 0.01).any() else np.nan
            rec[f"{key}_avg_loss"] = float(R[R < -0.01].mean()) if (R < -0.01).any() else np.nan
            rec[f"{key}_hold_h"] = float(np.median(Ho))
            pos = R[R > 0].sum(); neg = -R[R < 0].sum(); rec[f"{key}_pf"] = float(pos / neg) if neg > 0 else np.nan
        out.append(rec)
        if ri % 100 == 0:
            print(ri, f"{time.time() - t0:.0f}s", flush=True)
    df = pd.DataFrame(out)
    df.to_csv(os.path.join(a.out, "exit_rules.csv"), index=False)
    print("done", f"{time.time() - t0:.0f}s")


if __name__ == "__main__":
    main()
