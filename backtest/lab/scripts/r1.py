import sys, time, pickle, json
sys.path.insert(0, "/home/user/Gold_Bug-Ulitmate-2")
import numpy as np, pandas as pd
from backtest.lab.exp import State, SCAN, switches, trades, report, show
from backtest.lab.core import CUR, SPLIT
t0 = time.time()
Q = json.load(open("/mnt/project-files/trading-system/backtest/improvements/quality_score.json"))
S = {}
for nm in SCAN:
    S[nm] = State(nm)
print("loaded", time.time() - t0, flush=True)
# currency breakout map
Tall = np.unique(np.concatenate([st.s.T for st in S.values()]))
score = {c: np.zeros(len(Tall)) for c in CUR}
for nm, st in S.items():
    if nm[:3] in CUR and nm[3:] in CUR:
        pos = np.searchsorted(Tall, st.s.T); score[nm[:3]][pos] += st.side; score[nm[3:]][pos] -= st.side
for nm, st in S.items():
    if nm[:3] in CUR and nm[3:] in CUR:
        pos = np.searchsorted(Tall, st.s.T); st.cdiff = score[nm[:3]][pos] - score[nm[3:]][pos]
    else:
        st.cdiff = None
    st.quality = sum(np.nan_to_num((getattr(st, f) - Q["median"][f]) / Q["iqr"][f]) for f in ("dist", "speed", "relvol"))
pickle.dump({nm: (st.cdiff, st.quality) for nm, st in S.items()}, open("/home/user/lab/r1_extra.pkl", "wb"))

def entries(st, q=False, cur=0, adx=0, costmax=0.10):
    sd = st.side.astype(np.int8)
    ok = st.win.copy()
    d = switches(sd, ok)
    sides = sd[d].astype(np.int64)
    risk = st.risk(d, sides)
    keep = (risk > 0) & (st.cost[d] <= costmax * risk)
    if q: keep &= st.quality[d] > Q["top_third_cut"]
    if cur and st.cdiff is not None: keep &= sides * st.cdiff[d] >= cur
    if adx: keep &= st.adx4[d] < adx
    return d[keep], sides[keep]

V = {
 "V0 raw Matrix (switch, window, cost<=10% stop)": dict(),
 "V1 + quality top third": dict(q=True),
 "V2 + quality + currency>=4": dict(q=True, cur=4),
 "V3 + quality + currency + ADX<25": dict(q=True, cur=4, adx=25),
 "V4 v2.50 best (V3 + opposite-break exit)": dict(q=True, cur=4, adx=25, opp=True),
 "v2.50 best without quality": dict(cur=4, adx=25, opp=True),
 "v2.50 best without currency map": dict(q=True, adx=25, opp=True),
 "v2.50 best without ADX": dict(q=True, cur=4, opp=True),
 "V0 + opposite exit only": dict(opp=True),
 "v2.50 best, cost<=5% stop": dict(q=True, cur=4, adx=25, opp=True, costmax=0.05),
 "V0, cost<=5% stop": dict(costmax=0.05),
 "V0, cost<=3% stop": dict(costmax=0.03),
}
rows = []; allt = {}
for lab, kw in V.items():
    kw = dict(kw); opp = kw.pop("opp", False)
    fr = []
    for nm, st in S.items():
        d, sd = entries(st, **kw)
        df = trades(st, d, sd, opp_state=st.side if opp else None)
        if len(df): fr.append(df)
    df = pd.concat(fr); allt[lab] = df
    o = report(df, lab); rows.append(o); print(show(o), flush=True)
pd.DataFrame(rows).to_csv("/home/user/lab/r1.csv", index=False)
pd.concat([d.assign(variant=k) for k, d in allt.items()]).to_parquet("/home/user/lab/r1_trades.parquet")
print("done", time.time() - t0)
