"""Session-open breaks per symbol: every exit rule, per symbol, IS/OOS. Used to test a pair shortlist
and to pick a shortlist on 2021-24 only and check it on 2025-26."""
from __future__ import annotations
import itertools, math, os, sys, time
import numpy as np, pandas as pd
from .exits import sim_rule
from .matrix_bt import D1, H1, H2, H4, M5, M15, M30, SCANNER, Sym, TF, MAX_SPREAD_RISK, load
from .spikes import prep, entries_for

def main():
    data, out = sys.argv[1], sys.argv[2]; split = int(pd.Timestamp("2025-01-01").timestamp())
    os.makedirs(out, exist_ok=True)
    grid = []
    for sk, tp, be, tr, hrs in itertools.product(["natural", "H2 swing", "1x H1 ATR", "2x H1 ATR", "4x H1 ATR"], [0, 0.5, 1.0, 1.5, 2.0, 3.0],
                                                 [0, 1.0], [(0, 0, 0), (1, 1.0, 0), (2, 1.0, 2.0)], [1, 2, 4, 12, 72]):
        if (tr[0] and tp and tp <= tr[1]) or (be and tp and tp <= be):
            continue
        grid.append((sk, tp, be, tr, hrs))
    rows = []
    for nm in SCANNER:
        p = os.path.join(data, f"{nm}_M5.csv")
        if not os.path.exists(p):
            continue
        s = Sym(nm, load(p, nm))
        for sec in (M5, M15, M30, H1, H2, H4, D1):
            s.tfs[sec] = TF(s.m5, sec)
        d = prep(s, None, None)
        for trig in ("MATRIX", "DONCH"):
            D, S, NS = entries_for(d, "OPEN", trig)
            okm = d["win"][D]; D, S, NS = D[okm], S[okm], NS[okm]
            P = d["P"][D]; spr = d["spr"][D]; a1 = d["a1"][D]; Tt = d["T"][D]
            entry = np.where(S == 1, P + spr, P)
            for gi, (sk, tp, be, (tm, ts, tk), hrs) in enumerate(grid):
                if sk == "natural": stop = NS
                elif sk == "H2 swing": stop = np.where(S == 1, d["lo3"][D] - d["buf"][D], d["hi3"][D] + d["buf"][D] + spr)
                else: stop = entry - S * float(sk[0]) * a1
                risk = S * (entry - stop)
                good = (risk > 0) & (spr <= MAX_SPREAD_RISK * np.where(risk > 0, risk, np.inf))
                R, _, _ = sim_rule(d["t"], d["H"], d["L"], d["C"], d["spr5"], d["drow"][D[good]].astype(np.int64), S[good], entry[good], stop[good],
                                   d["buf"][D[good]], a1[good], tp, be, 0.0, tm, ts, tk, hrs * 3600, 0.0, 0.0)
                T2 = Tt[good]; ok = ~np.isnan(R); R = R[ok]; T2 = T2[ok]
                for tag, m in (("IS", T2 < split), ("OOS", T2 >= split)):
                    x = R[m]
                    rows.append(dict(sym=nm, trigger=trig, rule=gi, stop=sk, target=tp, be=be, trail=tm, trail_start=ts, trail_k=tk, hours=hrs,
                                     period=tag, n=int(len(x)), sumR=float(x.sum()), sumsq=float((x ** 2).sum())))
        print(nm, flush=True)
    pd.DataFrame(rows).to_csv(os.path.join(out, "open_by_symbol.csv.gz"), index=False, compression="gzip")

if __name__ == "__main__":
    main()
