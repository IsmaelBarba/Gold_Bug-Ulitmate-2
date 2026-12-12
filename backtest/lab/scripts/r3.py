import sys, time
sys.path.insert(0, "/home/user/Gold_Bug-Ulitmate-2")
import numpy as np, pandas as pd
from backtest.lab.exp import State, SCAN, switches, trades, report, show, both_sides
from backtest.lab.core import ny_parts, SPLIT, H1, D1
t0 = time.time()
S = {nm: State(nm) for nm in SCAN}
rows = []
def run(lab, fn):
    fr = [f for f in (fn(st) for st in S.values()) if f is not None and len(f)]
    df = pd.concat(fr); o = report(df, lab); rows.append(o); print(show(o), flush=True); return df
def ent(st, side, ok=None):
    ok = st.win if ok is None else (st.win & ok)
    d = switches(side.astype(np.int8), ok); sd = side[d].astype(np.int64)
    r = st.risk(d, sd); k = (r > 0) & (st.cost[d] <= 0.10 * r)
    return d[k], sd[k]
# 12 session-specific Matrix breakouts (London open 02-05 NY, NY open 08-11 NY, Asia 20-01 NY, rest)
for lab, (a, b) in {"London open 02-05 NY": (2, 5), "NY open 08-11 NY": (8, 11), "Asia 20-24 NY": (20, 24), "midday 11-15 NY": (11, 15)}.items():
    def fn(st, a=a, b=b):
        h = ny_parts(st.s.T)[1] // 60
        d, sd = ent(st, st.side, (h >= a) & (h < b))
        return trades(st, d, sd)
    run(f"12 Matrix breakouts {lab}", fn)
    def fn2(st, a=a, b=b):
        h = ny_parts(st.s.T)[1] // 60
        d, sd = ent(st, -st.side, (h >= a) & (h < b))
        return trades(st, d, sd)
    run(f"12 Matrix FADE {lab}", fn2)
# 13 pullback entry: after a Matrix switch, wait up to 4 decisions for a 15-minute move against the side, enter then
def fn(st):
    d0, sd0 = ent(st, st.side)
    P = st.s.P; out_d = []; out_s = []
    for d, sd in zip(d0, sd0):
        for j in range(1, 5):
            if d + j >= len(P): break
            if st.side[d + j] != sd: break
            if sd * (P[d + j] - P[d + j - 1]) < 0:
                out_d.append(d + j); out_s.append(sd); break
    return trades(st, np.array(out_d, np.int64), np.array(out_s, np.int64))
run("13 Matrix entry on first 15m pullback (within 1h)", fn)
# 14 weekend gap fade: first decision after the weekend, gap vs Friday close > 0.3 D1 ATR, fade to Friday close
def fn(st):
    s = st.s; T = s.T
    gap_i = np.nonzero(np.diff(T) > 36 * 3600)[0] + 1
    d_l = []; sd_l = []
    for i in gap_i:
        fri_close = s.c[s.drow[i] - 1]; g = s.P[i] - fri_close
        if abs(g) > 0.3 * st.aD[i] and st.s.warm[i]:
            d_l.append(i); sd_l.append(-int(np.sign(g)))
    d = np.array(d_l, np.int64); sd = np.array(sd_l, np.int64)
    if not len(d): return None
    dist = st.aD[d] * 0.5
    return both_sides(st, d, sd, dist, horizon_h=24, target_r=1.0, be_r=1e9, trail_r=1e9)
run("14 weekend gap > 0.3 D1 ATR: fade, stop 0.5 D1 ATR, 1R target, 24h", fn)
pd.DataFrame(rows).to_csv("/home/user/lab/r3.csv", index=False)
