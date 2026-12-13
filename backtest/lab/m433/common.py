"""Matrix v4.33 replica for the lab: default slots D1/6 live, H4/12, H1/16, H1/8, M15/16 closed, no CHF symbols."""
import os, sys, time
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "..")))
import numpy as np, pandas as pd
from backtest.lab.core import D1, H1, H4, M15, SPLIT, FX
from backtest.lab.exp import State, switches, trades, report, show

SLOTS433 = [(D1, 6, True), (H4, 12, False), (H1, 16, False), (H1, 8, False), (M15, 16, False)]
UNIV = [s for s in FX if "CHF" not in s] + ["XAUUSD", "USATECH", "USA500"]


def load(slots=SLOTS433, names=UNIV, **kw):
    t0 = time.time(); S = {}
    for nm in names:
        S[nm] = State(nm, slots=slots, box_atr=0.0, **kw)
    print(f"loaded {len(S)} symbols in {time.time()-t0:.0f}s", flush=True)
    return S


def states(st, thr=99.0):
    """side_any3: >=3 slots at +-thr (and not both); side_full: all slots >= +-100 (the v4.33 alert)."""
    pct = st.m["pct"]
    up = np.nansum(pct >= thr, 0); dn = np.nansum(pct <= -thr, 0)
    any3 = np.where((up >= 3) & (dn < 3), 1, np.where((dn >= 3) & (up < 3), -1, 0)).astype(np.int8)
    allok = ~np.isnan(pct).any(0)
    full = np.where(allok & (pct >= 100).all(0), 1, np.where(allok & (pct <= -100).all(0), -1, 0)).astype(np.int8)
    return any3, full


def power(st):
    """ComputePower from v4.33 (direction neutral, 0..100) at every decision, plus signed coherence direction."""
    pct = st.m["pct"]; top = st.m["top"]; bot = st.m["bot"]
    # rank from pct: thresholds via box levels are not stored, so rebuild from pct bands of the indicator's rank:
    # rank 6 >= +100, 0 <= -100; 3 inside avg band. avgHigh/trend levels need the box averages; approximate with pct bands
    # (exact rank needs avg highs; we only use the 0/6 breakout counts and extension, which are exact).
    r = np.where(pct >= 100, 3, np.where(pct <= -100, -3, np.sign(pct) * np.where(np.abs(pct) >= 50, 2, np.where(np.abs(pct) >= 20, 1, 0))))
    ad = np.abs(r)
    used = (~np.isnan(pct)).sum(0)
    strength = np.nansum(ad / 3, 0); signed = np.nansum(r, 0); absr = np.nansum(ad, 0)
    ext = np.clip((np.abs(pct) - 100) / 100, 0, 1); ext = np.nansum(ext, 0)
    with np.errstate(all="ignore"):
        coh = np.where(absr > 0, np.abs(signed) / absr, 0)
        sc = 50 * (strength / used) * (0.25 + 0.75 * coh) + 20 * coh + 10 * ext / used
    _, full = states(st)
    sc = sc + 20 * (full != 0)
    return np.clip(np.nan_to_num(sc), 0, 100), np.sign(signed).astype(np.int8)


def entries(st, state, costmax=0.10, extra=None):
    ok = st.win.copy()
    if extra is not None:
        ok &= extra
    d = switches(state.astype(np.int8), ok)
    sides = state[d].astype(np.int64)
    risk = st.risk(d, sides)
    keep = (risk > 0) & (st.cost[d] <= costmax * risk)
    return d[keep], sides[keep]


def run(S, fn, label, opp=None, **kw):
    fr = []
    for nm, st in S.items():
        d, sd = fn(st)
        df = trades(st, d, sd, opp_state=(opp(st) if opp else None), **kw)
        if len(df):
            fr.append(df)
    df = pd.concat(fr) if fr else pd.DataFrame()
    o = report(df, label); print(show(o), flush=True)
    return df, o


def clus(df, col):
    """Mean and day-clustered standard error of df[col], in-sample and out-of-sample."""
    import math
    out = {}
    for tag, m in (("IS", df["T"] < SPLIT), ("OOS", df["T"] >= SPLIT)):
        x = df[m].dropna(subset=[col]); n = len(x)
        if not n:
            out[tag] = (0, np.nan, np.nan); continue
        mean = x[col].mean()
        res = (x[col] - mean).groupby(x["T"] // 86400).sum()
        out[tag] = (n, mean, math.sqrt((res ** 2).sum()) / n)
    return out


def runc(S, fn, label, opp=None, **kw):
    """Like run() but prints day-clustered SEs for R and edge (signal minus matched coin flip)."""
    fr = []
    for nm, st in S.items():
        d, sd = fn(st)
        df = trades(st, d, sd, opp_state=(opp(st) if opp else None), **kw)
        if len(df):
            fr.append(df)
    df = pd.concat(fr); df["edge"] = df["r"] - df["r_rand"]
    a, e, rr = clus(df, "r"), clus(df, "edge"), clus(df, "r_rand")
    print(f"{label[:52]:52s}| " + " | ".join(
        f"{t} n={a[t][0]} R={a[t][1]:+.3f}±{a[t][2]:.3f} rand={rr[t][1]:+.3f} edge={e[t][1]:+.3f}±{e[t][2]:.3f}"
        for t in ("IS", "OOS")), flush=True)
    return df


def entries_next(st, state, costmax=0.10, maxwait=24):
    """Switches into a side at any time; entry at the first decision inside the trading window (within maxwait
    decisions) while the state still holds."""
    d0 = switches(state.astype(np.int8), np.ones(len(state), bool))
    out_d, out_s = [], []
    for d in d0:
        for j in range(d, min(d + maxwait, len(state))):
            if state[j] != state[d]: break
            if st.win[j]:
                out_d.append(j); out_s.append(int(state[d])); break
    d = np.array(out_d, np.int64); sides = np.array(out_s, np.int64)
    if not len(d): return d, sides
    risk = st.risk(d, sides)
    keep = (risk > 0) & (st.cost[d] <= costmax * risk)
    return d[keep], sides[keep]
