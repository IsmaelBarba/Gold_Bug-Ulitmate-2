"""Confirmation of the post-news fade on new events (ECB, BoE, RBA decisions). Rules fixed in advance:
fade the move from the release to +30 min if it exceeds 0.3 H1 ATR; stop 1.5 H1 ATR; exit after 4 h; costs as before."""
import sys
sys.path.insert(0, "/home/user/Gold_Bug-Ulitmate-2")
import numpy as np, pandas as pd
from backtest.lab.exp import State, SCAN, report, show, both_sides
from backtest.lab.core import SPLIT
cb = pd.read_csv("/home/user/data/ext/cb_calendar.csv")
S = {}
def fade(nm, times, delay=30, thr=0.3, stop=1.5, hz=4):
    st = S.get(nm) or S.setdefault(nm, State(nm)); s = st.s; T = s.T
    d_l, s_l = [], []
    for e in times:
        i0 = np.searchsorted(T, e); i1 = np.searchsorted(T, e + delay * 60)
        if i0 >= len(T) or i1 >= len(T) or T[i0] != e or T[i1] != e + delay * 60 or not s.warm[i1]: continue
        mv = s.P[i1] - s.P[i0]
        if abs(mv) > thr * st.a1[i1]:
            d_l.append(i1); s_l.append(-int(np.sign(mv)))
    if not d_l: return None
    d = np.array(d_l); sd = np.array(s_l)
    return both_sides(st, d, sd, stop * st.a1[d], horizon_h=hz, target_r=1e9, be_r=1e9, trail_r=1e9, one_at_a_time=False)
def clustered(df, lab):
    print(show(report(df, lab)))
    ev = df.assign(ed=df.r - df.r_rand).groupby("T").agg(r=("r", "mean"), edge=("ed", "mean")).reset_index()
    out = []
    for tag, m in (("IS", ev["T"] < SPLIT), ("OOS", ev["T"] >= SPLIT), ("ALL", ev["T"] > 0)):
        x = ev[m]; out.append(f"{tag}: {len(x)} events, R/event {x.r.mean():+.3f}±{x.r.std()/np.sqrt(len(x)):.3f}, edge {x.edge.mean():+.3f}±{x.edge.std()/np.sqrt(len(x)):.3f}")
    print("      per event ->", " | ".join(out), flush=True)
allf = []
for ev, g in cb.groupby("event"):
    cur = g.cur.iat[0]; fr = []
    for nm in SCAN:
        if cur in (nm[:3], nm[3:6]):
            f = fade(nm, g.server_t.to_numpy())
            if f is not None: fr.append(f.assign(event=ev))
    df = pd.concat(fr); allf.append(df); clustered(df, f"{ev} decisions, {cur} pairs")
clustered(pd.concat(allf), "ALL central bank decisions (new events)")
