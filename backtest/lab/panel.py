"""Build a decision panel: every M15 decision inside the trading window, with features and forward mid returns.

Forward returns are in H1 ATR(14) units, gross of costs; `cost` is the round-trip cost (spread + commission) in
the same units, so a rule needs a mean signed forward return above its cost to make money.
"""
from __future__ import annotations

import sys

import numpy as np
import pandas as pd

from .core import ALL, CUR, D1, H1, H4, M15, Sym, matrix, ny_parts, take, window_ok

HZ = {"f1h": 4, "f4h": 16, "f24h": 96}   # in M15 decisions (approx; uses decision index, gaps ignored)


def sym_panel(name):
    s = Sym(name)
    m = matrix(s)
    T, P = s.T, s.P
    a1 = s.at(H1, s.tf[H1].atr)
    aD = s.at(D1, s.tf[D1].atr)
    mid = P + 0.5 * s.spr[s.drow]
    cost = (s.spr[s.drow] + s.comm[s.drow]) / a1
    df = pd.DataFrame(dict(sym=name, T=T, side=m["side"], up=m["up"], dn=m["dn"], cost=cost))
    for k in range(m["pct"].shape[0]):
        df[f"pct{k}"] = np.clip(m["pct"][k], -400, 400)
    # past returns in H1 ATR
    for lab, lag in (("r15", 1), ("r1h", 4), ("r4h", 16), ("r24h", 96), ("r5d", 480)):
        df[lab] = (mid - np.r_[np.full(lag, np.nan), mid[:-lag]]) / a1
    for lab, lag in HZ.items():
        df[lab] = (np.r_[mid[lag:], np.full(lag, np.nan)] - mid) / a1
    # volatility state
    df["atr_ratio"] = a1 * 24 / aD                         # H1 ATR x 24 / D1 ATR: intraday activity vs daily
    a1s = pd.Series(a1)
    df["atr_pctile"] = a1s.rolling(96 * 20, min_periods=96 * 5).rank(pct=True).to_numpy()
    # live D1 position (0..1) and range so far vs D1 ATR
    d = s.tf[D1]; n = d.closed(T)
    g = d.row_group
    hi_run = pd.Series(s.h).groupby(g).cummax().to_numpy(); lo_run = pd.Series(s.l).groupby(g).cummin().to_numpy()
    prev = np.maximum(s.drow - 1, 0); same = (s.t[prev] // D1) == (T // D1)
    dh = np.where(same, np.maximum(hi_run[prev], P), P); dl = np.where(same, np.minimum(lo_run[prev], P), P)
    with np.errstate(all="ignore"):
        df["dpos"] = (P - dl) / (dh - dl)
    df["drange"] = (dh - dl) / aD
    prev_h = take(d.h, n - 1); prev_l = take(d.l, n - 1); prev_c = take(d.c, n - 1)
    df["vs_pdh"] = (P - prev_h) / aD; df["vs_pdl"] = (P - prev_l) / aD; df["vs_pdc"] = (P - prev_c) / aD
    # relative tick volume of the last closed M15 bar vs the same time-of-day average of the last 20 days
    mb = s.tf[M15]
    vv = pd.Series(mb.v)
    tod = (mb.s % 86400) // 900
    vt = vv.groupby(tod).transform(lambda x: x.shift(1).rolling(20, min_periods=5).mean())
    rel = (vv / vt).to_numpy()
    df["relvol"] = take(rel, mb.closed(T) - 1)
    dow, mins = ny_parts(T)
    df["dow"] = dow; df["nyh"] = mins // 60
    df["win"] = window_ok(T) & s.warm
    return df


def main():
    out = sys.argv[1]
    parts = []
    for nm in ALL:
        try:
            parts.append(sym_panel(nm)); print(nm, len(parts[-1]), flush=True)
        except FileNotFoundError:
            print("missing", nm)
    df = pd.concat(parts, ignore_index=True)
    # currency momentum: base-minus-quote average 24h move across all pairs holding each currency
    for col in ("r24h", "r5d", "r4h"):
        w = df.pivot_table(index="T", columns="sym", values=col)
        cs = {}
        for c in CUR:
            parts_ = [w[p] for p in w.columns if p[:3] == c] + [-w[p] for p in w.columns if p[3:] == c and p[:3] in CUR]
            cs[c] = pd.concat(parts_, axis=1).mean(axis=1)
        cs = pd.DataFrame(cs)
        base = df.sym.str[:3]; quote = df.sym.str[3:6]
        bv = np.full(len(df), np.nan); qv = np.full(len(df), np.nan)
        idx = cs.index.get_indexer(df["T"])
        for c in CUR:
            mb = (base == c).to_numpy(); mq = (quote == c).to_numpy()
            bv[mb] = cs[c].to_numpy()[idx[mb]]; qv[mq] = cs[c].to_numpy()[idx[mq]]
        val = bv - qv
        ok = base.isin(CUR) & quote.isin(CUR)
        df["cur_" + col] = np.where(ok, val, np.nan)
    df.to_parquet(out)
    print("rows", len(df))


if __name__ == "__main__":
    main()
