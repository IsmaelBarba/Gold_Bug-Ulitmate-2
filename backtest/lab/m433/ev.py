"""Event study: signed forward mid return (in D1 ATR and in round-trip cost) after Matrix state switches."""
import sys
from common import *
from backtest.lab.core import take, ny_parts

S = load()
HZ = [1, 4, 12, 24, 72, 120]
rows = []
for nm, st in S.items():
    s = st.s
    st.any3, st.full = states(st)
    mid = s.c + 0.5 * s.spr
    for lab, state in (("any3", st.any3), ("full", st.full)):
        d = switches(state.astype(np.int8), st.win)
        sd = state[d].astype(float)
        r0 = s.drow[d]
        p0 = s.o[r0] + 0.5 * s.spr[r0]
        aD = st.aD[d]; cost = st.cost[d]
        # pct-of-box features
        pct = st.m["pct"]; top = st.m["top"]; bot = st.m["bot"]
        wD = (top[0, d] - bot[0, d]) / aD          # D1 box width in D1 ATR
        wH1 = (top[2, d] - bot[2, d]) / aD
        a1 = st.a1[d]
        vr = a1 * 24 / aD                          # recent H1 vol vs daily
        dow, mins = ny_parts(s.T[d])
        for h in HZ:
            tt = s.T[d] + h * 3600
            j = np.searchsorted(s.t, tt) - 1
            j = np.clip(j, 0, len(s.t) - 1)
            fr = sd * (mid[j] - p0)
            rows.append(pd.DataFrame(dict(sym=nm, sig=lab, h=h, T=s.T[d], side=sd, fD=fr / aD, fc=fr / cost,
                                          cD=cost / aD, wD=wD, wH1=wH1, vr=vr, hr=mins // 60, dow=dow)))
ev = pd.concat(rows)
ev.to_parquet("/home/user/work/ev.parquet")
ev["per"] = np.where(ev["T"] < SPLIT, "IS", "OOS")
g = ev.groupby(["sig", "h", "per"])
out = g.fD.agg(["count", "mean", "sem"]).join(g.cD.mean().rename("costD"))
print(out.round(4).to_string())
