"""Compression into expansion. H1/16 box (the Matrix's H1 slot) measured in D1 ATR. A breakout = an M15 close outside
the box after the previous M15 close was inside. Compare breakouts from compressed boxes (narrowest fifth/quarter,
threshold fixed on 2020-24) with the rest, with H4 direction agreement, and stops at the box (natural invalidation)."""
import itertools
from common import *
from backtest.lab.core import take, M15, H1, H4, D1
from backtest.lab.exp import both_sides

S = load()
rows = []
for nm, st in S.items():
    s = st.s; b = s.tf[H1]; m = s.tf[M15]
    for L in (16, 8):
        rh = pd.Series(b.h).rolling(L).max().to_numpy(); rl = pd.Series(b.l).rolling(L).min().to_numpy()
        n1 = b.closed(s.T); top = take(rh, n1 - 1); bot = take(rl, n1 - 1)
        nm15 = m.closed(s.T); c1 = take(m.c, nm15 - 1); c0 = take(m.c, nm15 - 2)
        # previous box for the previous M15 close (same H1 box unless an H1 bar closed in between): use same box
        up = (c1 > top) & (c0 <= top); dn = (c1 < bot) & (c0 >= bot)
        ev = np.nonzero((up | dn) & st.win)[0]
        if not len(ev): continue
        side = np.where(up[ev], 1, -1)
        aD = st.aD[ev]; w = (top[ev] - bot[ev]) / aD
        h4 = st.m["pct"][1][ev]; d1 = st.m["pct"][0][ev]
        rows.append(pd.DataFrame(dict(sym=nm, L=L, d=ev, T=s.T[ev], side=side, w=w, h4=side * h4, d1=side * d1,
                                      width=(top[ev] - bot[ev]), mid=(top[ev] + bot[ev]) / 2, cost=st.cost[ev] / aD)))
E = pd.concat(rows); E = E[np.isfinite(E.w)]
IS = E["T"] < SPLIT
for L in (16, 8):
    q = E[(E.L == L) & IS].w.quantile([0.2, 0.25, 0.33])
    print(f"H1/{L} width quantiles (D1 ATR) IS:", q.round(3).to_dict())

def test(sel, label, stop="box", k=1.0, H=24, tgt=np.inf):
    fr = []
    for nm, g in sel.groupby("sym"):
        st = S[nm]; d = g.d.to_numpy(); sd = g.side.to_numpy()
        P = st.s.P[d]
        if stop == "box":     # beyond the far side of the box: invalidation
            dist = np.where(sd == 1, P - (g.mid - g.width / 2).to_numpy(), (g.mid + g.width / 2).to_numpy() - P)
        elif stop == "mid":
            dist = np.abs(P - g.mid.to_numpy())
        else:
            dist = k * st.aD[d]
        ok = dist > 0
        df = both_sides(st, d[ok], sd[ok], dist[ok], horizon_h=H, target_r=tgt, be_r=np.inf, trail_r=np.inf)
        if len(df): fr.append(df)
    df = pd.concat(fr); df["edge"] = df["r"] - df["r_rand"]
    a, e = clus(df, "r"), clus(df, "edge")
    print(f"{label[:58]:58s}| " + " | ".join(f"{t} n={a[t][0]} R={a[t][1]:+.3f}±{a[t][2]:.3f} edge={e[t][1]:+.3f}±{e[t][2]:.3f}" for t in ("IS", "OOS")), flush=True)

for L in (16, 8):
    EL = E[E.L == L]
    thr = EL[EL["T"] < SPLIT].w.quantile(0.25)
    comp = EL[EL.w <= thr]; wide = EL[EL.w > thr]
    for stop, tgt, H in (("box", np.inf, 24), ("box", 1.0, 24), ("mid", 2.0, 24), ("atr", np.inf, 72)):
        tag = f"stop={stop} tgt={tgt} {H}h"
        test(comp, f"H1/{L} COMPRESSED breakout, {tag}", stop=stop, tgt=tgt, H=H)
        test(wide, f"H1/{L} wide-box breakout,  {tag}", stop=stop, tgt=tgt, H=H)
        test(comp[comp.h4 > 0], f"H1/{L} compressed + H4 agrees, {tag}", stop=stop, tgt=tgt, H=H)
        test(comp[(comp.h4 > 0) & (comp.d1 < 99)], f"H1/{L} compressed + H4 agrees + D1 not stretched, {tag}", stop=stop, tgt=tgt, H=H)
E.to_parquet("/home/user/work/r7_events.parquet")
