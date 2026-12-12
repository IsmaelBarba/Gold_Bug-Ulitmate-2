"""Matrix improvements and add-ons, each tested with the same stop, exits, window and spread rule.

Improvements (entry side):
  1 QUALITY  - breakout distance past the box (ATR), speed of the last hour (H1 ATR), relative tick volume
               of the last closed M15 bar; terciles set on 2021-24 entries, checked on 2025-26.
  2 ORDER    - which slot reached +/-99 first (the leader): H4, H1/16, H1/8 or M15.
  3 REGIME   - H4 ADX(14) and H4 efficiency ratio(10): breakouts only when trending, fades when ranging.
  4 HELD     - enter only after the Matrix has shown the side for k decisions in a row (k = 1..4).
  5 RANK     - at each M15 decision take only the strongest new Matrix breakout among the 23 symbols.
Add-ons:
  A ALERT    - exit an open trade when the Matrix breaks the other way.
  B CURRENCY - currency breakout map: sum of Matrix sides per currency; buy a pair only when its base is
               breaking up with more pairs than its quote.
  C VETO     - skip another system's trade when the Matrix shows the opposite side.

Usage: python -m backtest.improve DATA_DIR VOL_DIR GB_CANDIDATES OUT_DIR
"""
from __future__ import annotations

import math
import os
import sys
import time

import numpy as np
import pandas as pd
from numba import njit

from .compare import build_states, sim_all, walk
from .matrix_bt import (H1, H2, H4, M15, MAX_SPREAD_RISK, SCANNER, SWING_BUF_ATR, default_spread, load_sym,
                        matrix_states, meter_for, ny_window_ok, pip_of, take)
from .tfprofile import bar_start, hours

SPLIT = int(pd.Timestamp("2025-01-01").timestamp())
CUR = ["USD", "EUR", "GBP", "CHF", "JPY", "CAD", "AUD", "NZD"]


@njit(cache=True)
def sim_h(t, h, l, c, spr5, rows, sides, entries, stops, bufs, hz_abs, ctf):
    """sim_all with a per-trade end time (used to close on an opposite Matrix break)."""
    n = len(rows); R = np.full(n, np.nan); N = len(t)
    for q in range(n):
        row = rows[q]; side = sides[q]; entry = entries[q]; sl = stops[q]; buf = bufs[q]
        risk = side * (entry - sl)
        if not (risk > 0):
            continue
        T0 = t[row]; hz = hz_abs[q]
        cand0 = (T0 // ctf) * ctf
        i = row
        while i > 0 and t[i - 1] >= cand0:
            i -= 1
        be = False; trailing = False; cand = -1; run_lo = 1e300; run_hi = -1e300; done = False; r = 0.0
        k = i
        while k < N and t[k] < hz:
            sp = spr5[k] if side == -1 else 0.0
            hi = h[k] + sp; lo = l[k] + sp
            cs = (t[k] // ctf) * ctf
            if cs != cand:
                cand = cs; run_lo = 1e300; run_hi = -1e300
            run_lo = min(run_lo, lo); run_hi = max(run_hi, hi)
            if k < row:
                k += 1
                continue
            fav = (hi - entry) / risk if side == 1 else (entry - lo) / risk
            if (lo <= sl) if side == 1 else (hi >= sl):
                r = side * (sl - entry) / risk; done = True; break
            if (not be) and fav >= 1.0:
                be = True
                if side * (entry - sl) > 0:
                    sl = entry
            if fav >= 2.0:
                trailing = True
            if trailing:
                lvl = run_lo - buf if side == 1 else run_hi + buf
                if ((lvl > sl) if side == 1 else (lvl < sl)) and ((lvl > entry) if side == 1 else (lvl < entry)):
                    sl = lvl
            k += 1
        if not done:
            last = min(k, N - 1)
            sp = spr5[last] if side == -1 else 0.0
            r = side * (c[last] + sp - entry) / risk     # closes at the open of the bar after the end time
        R[q] = r
    return R


def adx_er(tf, n=14, er_n=10):
    h, l, c = tf.h, tf.l, tf.c
    up = np.r_[0, np.diff(h)]; dn = np.r_[0, -np.diff(l)]
    pdm = np.where((up > dn) & (up > 0), up, 0.0); mdm = np.where((dn > up) & (dn > 0), dn, 0.0)
    pc = np.r_[c[0], c[:-1]]; tr = np.maximum(h, pc) - np.minimum(l, pc)
    a = 1.0 / n
    atr = pd.Series(tr).ewm(alpha=a, adjust=False).mean()
    pdi = 100 * pd.Series(pdm).ewm(alpha=a, adjust=False).mean() / atr
    mdi = 100 * pd.Series(mdm).ewm(alpha=a, adjust=False).mean() / atr
    dx = 100 * (pdi - mdi).abs() / (pdi + mdi)
    adx = dx.ewm(alpha=a, adjust=False).mean().to_numpy().copy()
    adx[: 3 * n] = np.nan
    cs = pd.Series(c)
    er = ((cs - cs.shift(er_n)).abs() / cs.diff().abs().rolling(er_n).sum()).to_numpy()
    return adx, er


def runlen(mask):
    out = np.zeros(len(mask), dtype=np.int32); r = 0
    for i, m in enumerate(mask):
        r = r + 1 if m else 0
        out[i] = r
    return out


def prep(s, msc, mst, gb, vol_dir):
    nm = s.name
    drow, T, P, st = build_states(s, msc, mst, gb)
    m5 = s.m5; t = m5["time"].to_numpy()
    point = pip_of(nm) / 10 if nm not in ("XAUUSD", "NAS100") else (0.01 if nm == "XAUUSD" else 0.1)
    spr5 = np.where(m5["spread"].to_numpy() * point > 0, m5["spread"].to_numpy() * point, default_spread(nm))
    spr = spr5[drow]
    h2 = s.tfs[H2]; h2n = h2.closed_count(drow); o2, hh2, ll2 = h2.live(drow, P)
    lo3 = np.minimum(ll2, np.minimum(take(h2.l, h2n - 1), take(h2.l, h2n - 2)))
    hi3 = np.maximum(hh2, np.maximum(take(h2.h, h2n - 1), take(h2.h, h2n - 2)))
    buf = np.nan_to_num(SWING_BUF_ATR * take(h2.atr14, h2n - 1))
    e_b = P + spr; s_b = lo3 - buf; e_s = P; s_s = hi3 + buf + spr
    gap_end = t[1:][np.diff(t) > 5 * 86400]
    okw = T >= t[0] + 20 * 86400
    for ge in gap_end:
        okw &= ~((T >= ge) & (T < ge + 20 * 86400))
    win = ny_window_ok(T) & okw
    H, L, C = m5["high"].to_numpy(), m5["low"].to_numpy(), m5["close"].to_numpy()
    ones = np.ones(len(drow), dtype=np.int64)
    Rb, Fb, Xb = sim_all(t, H, L, C, spr5, drow.astype(np.int64), ones, e_b, s_b, buf, hours(72), 1.0, 2.0, H2)
    Rs, Fs, Xs = sim_all(t, H, L, C, spr5, drow.astype(np.int64), -ones, e_s, s_s, buf, hours(72), 1.0, 2.0, H2)
    spb = spr <= MAX_SPREAD_RISK * (e_b - s_b); sps = spr <= MAX_SPREAD_RISK * (s_s - e_s)
    # ---- features ----
    mx = matrix_states(s, drow, T, P)
    side = mx[True]["side"]; fast = mx[True]["fast"]
    k = np.where(fast >= 0, fast, 0); ix = np.arange(len(T))
    edge = np.where(side == 1, mx["now_top"][k, ix], mx["now_bot"][k, ix]); a = mx["now_atr"][k, ix]
    dist = np.where(fast >= 0, side * (P - edge) / a, np.nan)
    h1 = s.tfs[H1]; a1 = take(h1.atr14, h1.closed_count(drow) - 1)
    speed = side * (P - np.r_[np.full(4, np.nan), P[:-4]]) / a1
    pct = mx["now_pct"]                              # slots x decisions
    with np.errstate(all="ignore"):
        strength = np.nanmean(np.clip(side * pct, -300, 300), axis=0)
    # slot run lengths at +/-99 in the setup's direction -> leader
    runs = np.array([runlen(pct[j] >= 99) * (side == 1) + runlen(pct[j] <= -99) * (side == -1) for j in range(pct.shape[0])])
    lead = np.where(side != 0, np.argmax(runs, axis=0), -1)
    held = np.zeros(len(side), dtype=np.int32); r_ = 0
    for i in range(len(side)):
        r_ = r_ + 1 if (side[i] != 0 and i > 0 and side[i] == side[i - 1]) else (1 if side[i] != 0 else 0)
        held[i] = r_
    h4 = s.tfs[H4]; adx, er = adx_er(h4); n4 = h4.closed_count(drow)
    ADX = take(adx, n4 - 1); ER = take(er, n4 - 1)
    relvol = np.full(len(T), np.nan)
    vp = os.path.join(vol_dir, f"{nm}_VOL.csv")
    if os.path.exists(vp):
        v = pd.read_csv(vp)
        m15 = s.tfs[M15]
        vb = v.groupby(bar_start(v["time"].to_numpy(), M15))["tickvol"].sum()
        vv = vb.reindex(m15.s).to_numpy().astype(float)
        rel = vv / pd.Series(vv).rolling(20, min_periods=10).mean().shift(1).to_numpy()
        relvol = take(rel, m15.closed_count(drow) - 1)
    return dict(name=nm, T=T, P=P, drow=drow, t=t, H=H, L=L, C=C, spr5=spr5, e_b=e_b, s_b=s_b, e_s=e_s, s_s=s_s, buf=buf,
                win=win, Rb=Rb, Rs=Rs, Xb=Xb, Xs=Xs, spb=spb, sps=sps, st=st, side=side.astype(np.int8), dist=dist,
                speed=speed, strength=strength, lead=lead, held=held, ADX=ADX, ER=ER, relvol=relvol)


def entries(d, state):
    state = np.where((state == 1) & ~d["spb"], 0, state)
    state = np.where((state == -1) & ~d["sps"], 0, state).astype(np.int8)
    dd, ss = walk(state, d["T"], d["win"], d["Xb"], d["Xs"], d["Rb"], d["Rs"])
    return dd, ss


def rvals(d, dd, ss):
    return np.where(ss == 1, d["Rb"][dd], d["Rs"][dd])


def stat(label, group, frames):
    df = pd.concat(frames) if frames else pd.DataFrame(columns=["T", "r"])
    out = dict(group=group, variant=label, n=len(df))
    for tag, m in (("all", np.ones(len(df), bool)), ("IS", df["T"].to_numpy() < SPLIT), ("OOS", df["T"].to_numpy() >= SPLIT)):
        x = df["r"].to_numpy()[m]
        out[f"{tag}_n"] = int(len(x)); out[f"{tag}_avgR"] = float(x.mean()) if len(x) else np.nan
        out[f"{tag}_se"] = float(x.std(ddof=1) / math.sqrt(len(x))) if len(x) > 1 else np.nan
    return out


def main():
    data, vol_dir, gbp, out = sys.argv[1:5]
    os.makedirs(out, exist_ok=True)
    t0 = time.time()
    msc, mst = meter_for(data, SCANNER)
    cd = pd.read_csv(gbp); cd = cd[cd.box]
    gb = cd[cd[["fresh", "ext_ok", "xu", "locks", "dots", "pair", "cur", "dist", "hold", "body", "spread_ok"]].all(axis=1)]
    per = {}
    for nm in SCANNER:
        s = load_sym(data, nm)
        if s is None:
            continue
        per[nm] = prep(s, msc, mst, gb[gb.sym == nm], vol_dir); del s
        print("prep", nm, f"{time.time() - t0:.0f}s", flush=True)
    rows = []

    def run(group, label, fn):
        """fn(d) -> (dd, ss) entries, or (dd, ss, r) with r given."""
        fr = []
        for nm, d in per.items():
            res = fn(d)
            if res is None:
                continue
            dd, ss = res[0], res[1]
            r = res[2] if len(res) > 2 else rvals(d, dd, ss)
            fr.append(pd.DataFrame(dict(sym=nm, T=d["T"][dd], side=ss, r=r)))
        rec = stat(label, group, fr); rows.append(rec)
        print(f"{group:10s} {label:60s} n={rec['n']:6d} all={rec['all_avgR']:+.3f} IS={rec['IS_avgR']:+.3f} OOS={rec['OOS_avgR']:+.3f}", flush=True)
        return pd.concat(fr) if fr else None

    base_m = run("0 base", "Matrix (3 of 4, box >= 1 ATR)", lambda d: entries(d, d["st"]["MATRIX"]))
    run("0 base", "GoldBug full setup", lambda d: entries(d, d["st"]["GB_FULL"]))

    # ---- 1 quality: terciles from the in-sample Matrix entries ----
    feats = {}
    for nm, d in per.items():
        dd, ss = entries(d, d["st"]["MATRIX"])
        feats[nm] = (dd, ss)
    for f in ("dist", "speed", "relvol", "strength"):
        vals = np.concatenate([per[nm][f][dd][per[nm]["T"][dd] < SPLIT] for nm, (dd, ss) in feats.items()])
        vals = vals[~np.isnan(vals)]
        if len(vals) < 100:
            continue
        q1, q2 = np.quantile(vals, [1 / 3, 2 / 3])
        for lab, lo_, hi_ in (("low third", -np.inf, q1), ("middle third", q1, q2), ("top third", q2, np.inf)):
            run("1 quality", f"{f} {lab} ({lo_:.2f} to {hi_:.2f})",
                lambda d, lo_=lo_, hi_=hi_, f=f: (lambda dd, ss: (dd[(d[f][dd] > lo_) & (d[f][dd] <= hi_)], ss[(d[f][dd] > lo_) & (d[f][dd] <= hi_)]))(*feats[d["name"]]))
    # combined score: rank-average of dist, speed, relvol (each scaled by its in-sample tercile cut)
    allv = {f: np.concatenate([per[nm][f][dd][per[nm]["T"][dd] < SPLIT] for nm, (dd, ss) in feats.items()]) for f in ("dist", "speed", "relvol")}
    med = {f: np.nanmedian(v) for f, v in allv.items()}
    iqr = {f: np.nanquantile(v, 0.75) - np.nanquantile(v, 0.25) for f, v in allv.items()}
    for nm, d in per.items():
        sc = sum(np.nan_to_num((d[f] - med[f]) / iqr[f]) for f in ("dist", "speed", "relvol"))
        d["quality"] = sc
    qv = np.concatenate([per[nm]["quality"][dd][per[nm]["T"][dd] < SPLIT] for nm, (dd, ss) in feats.items()])
    for qq in (0.5, 2 / 3, 0.8):
        cut = np.quantile(qv, qq)
        run("1 quality", f"combined score, top {int(round((1 - qq) * 100))}%",
            lambda d, cut=cut: (lambda dd, ss: (dd[d["quality"][dd] > cut], ss[d["quality"][dd] > cut]))(*feats[d["name"]]))
        run("1 quality", f"combined score, bottom {int(round(qq * 100))}% (control)",
            lambda d, cut=cut: (lambda dd, ss: (dd[d["quality"][dd] <= cut], ss[d["quality"][dd] <= cut]))(*feats[d["name"]]))

    # ---- 2 slot order ----
    for j, lab in enumerate(["H1/16 led", "H4/2 led", "H1/8 led", "M15/16 led"]):
        run("2 order", lab, lambda d, j=j: (lambda dd, ss: (dd[d["lead"][dd] == j], ss[d["lead"][dd] == j]))(*feats[d["name"]]))

    # ---- 3 regime ----
    M = lambda d: d["st"]["MATRIX"].astype(np.int8)
    for thr in (20, 25, 30):
        run("3 regime", f"breakouts only when H4 ADX >= {thr}", lambda d, thr=thr: entries(d, np.where(d["ADX"] >= thr, M(d), 0).astype(np.int8)))
        run("3 regime", f"breakouts only when H4 ADX < {thr}", lambda d, thr=thr: entries(d, np.where(d["ADX"] < thr, M(d), 0).astype(np.int8)))
        run("3 regime", f"fade when H4 ADX < {thr}", lambda d, thr=thr: entries(d, np.where(d["ADX"] < thr, -M(d), 0).astype(np.int8)))
    for thr in (0.3, 0.5):
        run("3 regime", f"breakouts only when H4 efficiency >= {thr}", lambda d, thr=thr: entries(d, np.where(d["ER"] >= thr, M(d), 0).astype(np.int8)))
        run("3 regime", f"fade when H4 efficiency < {thr}", lambda d, thr=thr: entries(d, np.where(d["ER"] < thr, -M(d), 0).astype(np.int8)))
    run("3 regime", "switch: break when ADX >= 25, fade when ADX < 20",
        lambda d: entries(d, np.where(d["ADX"] >= 25, M(d), np.where(d["ADX"] < 20, -M(d), 0)).astype(np.int8)))

    # ---- 4 time held at +/-99 ----
    for kk in (2, 3, 4, 8):
        run("4 held", f"enter after {kk} decisions in a row ({kk * 15} min)", lambda d, kk=kk: entries(d, np.where(d["held"] >= kk, M(d), 0).astype(np.int8)))

    # ---- 5 rank across pairs ----
    allm = []
    for nm, (dd, ss) in feats.items():
        d = per[nm]
        allm.append(pd.DataFrame(dict(sym=nm, T=d["T"][dd], side=ss, r=rvals(d, dd, ss), strength=d["strength"][dd], quality=d["quality"][dd], dist=d["dist"][dd])))
    allm = pd.concat(allm)
    for key in ("strength", "quality", "dist"):
        for top in (1, 3):
            x = allm.sort_values(key, ascending=False).groupby("T").head(top)
            rows.append(stat(f"strongest {top} per M15 bar by {key}", "5 rank", [x])); print(rows[-1])
    lone = allm.groupby("T").filter(lambda g: len(g) == 1)
    rows.append(stat("only bars with a single new breakout", "5 rank", [lone])); print(rows[-1])
    crowd = allm.groupby("T").filter(lambda g: len(g) >= 3)
    rows.append(stat("bars with 3+ new breakouts at once", "5 rank", [crowd])); print(rows[-1])

    # ---- B currency breakout map ----
    Tall = np.unique(np.concatenate([d["T"] for d in per.values()]))
    score = {c: np.zeros(len(Tall)) for c in CUR}
    for nm, d in per.items():
        if nm[:3] not in CUR or nm[3:] not in CUR:
            continue
        pos = np.searchsorted(Tall, d["T"]); sd = d["st"]["MATRIX"].astype(float)
        score[nm[:3]][pos] += sd; score[nm[3:]][pos] -= sd
    for nm, d in per.items():
        if nm[:3] in CUR and nm[3:] in CUR:
            pos = np.searchsorted(Tall, d["T"])
            d["cdiff"] = score[nm[:3]][pos] - score[nm[3:]][pos]
        else:
            d["cdiff"] = None
    for thr in (2, 3, 4):
        run("B currency", f"Matrix trade only when base-minus-quote breakouts >= {thr} its way",
            lambda d, thr=thr: entries(d, M(d) if d["cdiff"] is None else np.where(M(d) * d["cdiff"] >= thr, M(d), 0).astype(np.int8)))
        run("B currency", f"pure currency map: trade the pair when base-minus-quote >= {thr}",
            lambda d, thr=thr: None if d["cdiff"] is None else entries(d, np.where(d["cdiff"] >= thr, 1, np.where(d["cdiff"] <= -thr, -1, 0)).astype(np.int8)))

    # ---- A alert: close on an opposite Matrix break ----
    rng = np.random.default_rng(5)
    for src in ("MATRIX", "GB_FULL", "ELDER", "RANDOM"):
        def fn(d, src=src, mode="plain"):
            if src == "RANDOM":
                okd = np.nonzero(d["win"])[0]
                dd = np.sort(rng.choice(okd, size=min(2500, len(okd)), replace=False)); ss = rng.choice(np.array([1, -1]), size=len(dd)).astype(np.int8)
                keep = np.where(ss == 1, d["spb"][dd], d["sps"][dd]); dd, ss = dd[keep], ss[keep]
                d["_rand"] = (dd, ss)
            else:
                dd, ss = entries(d, d["st"][src])
            if mode == "plain":
                return dd, ss
            sd = d["st"]["MATRIX"]; T = d["T"]
            hz = T[dd] + hours(72)
            # first later decision where the Matrix shows the opposite side
            for q in range(len(dd)):
                opp = np.nonzero(sd[dd[q] + 1: dd[q] + 300] == -ss[q])[0]
                if len(opp):
                    hz[q] = min(hz[q], T[dd[q] + 1 + opp[0]])
            ss64 = ss.astype(np.int64)
            r = sim_h(d["t"], d["H"], d["L"], d["C"], d["spr5"], d["drow"][dd].astype(np.int64), ss64,
                      np.where(ss64 == 1, d["e_b"][dd], d["e_s"][dd]), np.where(ss64 == 1, d["s_b"][dd], d["s_s"][dd]),
                      d["buf"][dd], hz.astype(np.int64), H2)
            return dd, ss, r
        if src == "RANDOM":
            run("A alert", "random entries, your exits", lambda d: fn(d))
            run("A alert", "random entries, + close on opposite Matrix break",
                lambda d: (lambda dd, ss: fn_alert(d, dd, ss))(*d["_rand"]))
        else:
            run("A alert", f"{src}, your exits", lambda d, src=src: fn(d, src))
            run("A alert", f"{src}, + close on opposite Matrix break", lambda d, src=src: fn(d, src, "alert"))

    # ---- C veto for other systems ----
    for src in ("ELDER", "DONCH20", "DARVAS", "BB_BO", "STOCH_REV", "ORB_NY"):
        run("C veto", f"{src} alone", lambda d, src=src: entries(d, d["st"][src]))
        run("C veto", f"{src}, skipped when the Matrix shows the other side",
            lambda d, src=src: entries(d, np.where(d["st"][src] * d["side"] < 0, 0, d["st"][src]).astype(np.int8)))
        run("C veto", f"{src}, skipped when the Matrix broke the other way in the last 2 h",
            lambda d, src=src: entries(d, np.where(recent_opp(d["side"], d["st"][src], 8), 0, d["st"][src]).astype(np.int8)))
    # ---- 6 the helpful pieces together ----
    qcut = np.quantile(qv, 2 / 3)
    import json
    json.dump(dict(median={f: float(v) for f, v in med.items()}, iqr={f: float(v) for f, v in iqr.items()}, top_third_cut=float(qcut),
                   speed_bars=4, relvol_bars=20), open(os.path.join(out, "quality_score.json"), "w"), indent=1)

    def combo(d, base, q=False, cur=0, adx=0, held=0, alert=False):
        st = d["st"][base].astype(np.int8).copy()
        if held:
            st = np.where(d["held"] >= held, st, 0).astype(np.int8)
        if adx:
            st = np.where(d["ADX"] < adx, st, 0).astype(np.int8)
        if cur and d["cdiff"] is not None:
            st = np.where(st * d["cdiff"] >= cur, st, 0).astype(np.int8)
        dd, ss = entries(d, st)
        if q:
            k = d["quality"][dd] > qcut
            dd, ss = dd[k], ss[k]
        return fn_alert(d, dd, ss) if alert else (dd, ss)

    for base in ("MATRIX", "GB_FULL"):
        for lab, kw in (("quality top third", dict(q=True)),
                        ("quality top third + close on opposite break", dict(q=True, alert=True)),
                        ("quality + currency map >= 4 + opposite-break exit", dict(q=True, cur=4, alert=True)),
                        ("quality + currency >= 4 + H4 ADX < 25 + opposite-break exit", dict(q=True, cur=4, adx=25, alert=True)),
                        ("quality + held 2 bars + currency >= 4 + opposite-break exit", dict(q=True, cur=4, held=2, alert=True))):
            run("6 together", f"{base}: {lab}", lambda d, base=base, kw=kw: combo(d, base, **kw))
    pd.DataFrame(rows).to_csv(os.path.join(out, "improvements.csv"), index=False)
    print("done", f"{time.time() - t0:.0f}s")


def fn_alert(d, dd, ss):
    sd = d["st"]["MATRIX"]; T = d["T"]
    hz = T[dd] + hours(72)
    for q in range(len(dd)):
        opp = np.nonzero(sd[dd[q] + 1: dd[q] + 300] == -ss[q])[0]
        if len(opp):
            hz[q] = min(hz[q], T[dd[q] + 1 + opp[0]])
    ss64 = ss.astype(np.int64)
    r = sim_h(d["t"], d["H"], d["L"], d["C"], d["spr5"], d["drow"][dd].astype(np.int64), ss64,
              np.where(ss64 == 1, d["e_b"][dd], d["e_s"][dd]), np.where(ss64 == 1, d["s_b"][dd], d["s_s"][dd]),
              d["buf"][dd], hz.astype(np.int64), H2)
    return dd, ss, r


def recent_opp(mside, st, w):
    """True where the Matrix showed the side opposite to st at any of the last w decisions."""
    out = np.zeros(len(st), dtype=bool)
    up = pd.Series((mside == 1).astype(float)).rolling(w, min_periods=1).max().to_numpy() > 0
    dn = pd.Series((mside == -1).astype(float)).rolling(w, min_periods=1).max().to_numpy() > 0
    out |= (st == 1) & dn
    out |= (st == -1) & up
    return out


if __name__ == "__main__":
    main()
