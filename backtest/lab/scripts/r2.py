import sys, time, pickle, json
sys.path.insert(0, "/home/user/Gold_Bug-Ulitmate-2")
import numpy as np, pandas as pd
from backtest.lab.exp import State, SCAN, switches, trades, report, show, both_sides
from backtest.lab.core import matrix, H1, H4, M15, D1, H2, SPLIT
t0 = time.time()
S = {nm: State(nm) for nm in SCAN}
print("loaded", time.time() - t0, flush=True)
rows = []
def run(lab, fn):
    fr = [fn(st) for st in S.values()]
    fr = [f for f in fr if f is not None and len(f)]
    df = pd.concat(fr); o = report(df, lab); rows.append(o); print(show(o), flush=True); return df

def base_entries(st, side, costmax=0.10, dist=None):
    d = switches(side.astype(np.int8), st.win); sd = side[d].astype(np.int64)
    risk = st.risk(d, sd) if dist is None else dist[d]
    k = (risk > 0) & (st.cost[d] <= costmax * risk)
    return d[k], sd[k]

# ---- idea 8: Matrix geometry sweep (user exits, H2 stops) ----
geoms = {
 "v2.40 slots H1/16 H4/2 H1/8 M15/16": [(H1,16,True),(H4,2,True),(H1,8,True),(M15,16,False)],
 "half lengths H1/8 H4/1 H1/4 M15/8": [(H1,8,True),(H4,1,True),(H1,4,True),(M15,8,False)],
 "double lengths H1/32 H4/4 H1/16 M15/32": [(H1,32,True),(H4,4,True),(H1,16,True),(M15,32,False)],
 "higher TFs H4/16 D1/2 H4/8 H1/16": [(H4,16,True),(D1,2,True),(H4,8,True),(H1,16,False)],
}
for gname, slots in geoms.items():
    for thr in (90, 99, 110):
        for need in (2, 3, 4):
            if gname != "v2.40 slots H1/16 H4/2 H1/8 M15/16" and (thr != 99 or need != 3):
                continue
            def fn(st, slots=slots, thr=thr, need=need):
                m = matrix(st.s, slots=slots, thr=thr, need=need)
                d, sd = base_entries(st, m["side"])
                return trades(st, d, sd)
            run(f"8 geom {gname[:22]} thr={thr} need={need}", fn)

# ---- idea 9: fade the Matrix in quiet markets, target = box middle (via 1.5R target), stop 1 H1 ATR beyond ----
for adxmax in (20, 25, 100):
    for tgt in (1.0, 1.5):
        def fn(st, adxmax=adxmax, tgt=tgt):
            side = np.where(st.adx4 < adxmax, -st.side, 0)
            dist = 1.5 * st.a1
            d, sd = base_entries(st, side, dist=dist)
            return both_sides(st, d, sd, dist[d], horizon_h=24, target_r=tgt, be_r=1e9, trail_r=1e9)
        run(f"9 fade Matrix ADX<{adxmax} stop 1.5xH1ATR target {tgt}R 24h", fn)

# ---- idea 10: wide stops, long holds (Matrix side, stop 1.5 / 3 x D1 ATR, no target, exit after N days or opposite) ----
for k, days in ((1.0, 3), (1.5, 5), (3.0, 10)):
    def fn(st, k=k, days=days):
        dist = k * st.aD
        d, sd = base_entries(st, st.side, dist=dist)
        return both_sides(st, d, sd, dist[d], horizon_h=24 * days, target_r=1e9, be_r=1e9, trail_r=1e9)
    run(f"10 Matrix, stop {k}xD1 ATR, hold {days} d, no target", fn)
    def fn2(st, k=k, days=days):
        m = matrix(st.s, slots=geoms["higher TFs H4/16 D1/2 H4/8 H1/16"])
        dist = k * st.aD
        d, sd = base_entries(st, m["side"], dist=dist)
        return both_sides(st, d, sd, dist[d], horizon_h=24 * days, target_r=1e9, be_r=1e9, trail_r=1e9)
    run(f"10 high-TF Matrix, stop {k}xD1 ATR, hold {days} d", fn2)

# ---- idea 11: gold and indices only, by direction ----
for nm in ("XAUUSD", "USATECH"):
    st = S[nm]
    for sdir in (1, -1):
        side = np.where(st.side == sdir, sdir, 0)
        d, sd = base_entries(st, side)
        df = trades(st, d, sd); o = report(df, f"11 {nm} Matrix {'buys' if sdir==1 else 'sells'} only"); rows.append(o); print(show(o))
pd.DataFrame(rows).to_csv("/home/user/lab/r2.csv", index=False)
print("done", time.time() - t0)
