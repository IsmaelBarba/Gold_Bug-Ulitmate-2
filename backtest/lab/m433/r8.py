"""Stage labels for the Opportunity view, and what each predicts: signed move in the stage's direction, range and
path efficiency over the next 4 h and 24 h (in D1 ATR), 2020-24 vs 2025-26, sampled hourly, inside the window."""
from common import *
from backtest.lab.core import take
S = load()
W_COMP = 0.52   # H1/16 box width <= 0.52 D1 ATR = narrowest quarter of 2020-24
out = []
for nm, st in S.items():
    s = st.s; pct = st.m["pct"]; top = st.m["top"]; bot = st.m["bot"]
    _, full = states(st)
    w = (top[2] - bot[2]) / st.aD
    h1 = pct[2]; h4 = pct[1]
    stage = np.full(len(s.T), "Range", dtype=object); sdir = np.sign(np.nan_to_num(h4)) * (np.abs(np.nan_to_num(h4)) >= 50)
    comp = (np.abs(h1) < 99) & (w <= W_COMP)
    brk = (np.abs(h1) >= 99) & ~((np.sign(h1) == np.sign(h4)) & (np.abs(h4) >= 99))
    exp_ = (np.abs(h1) >= 99) & (np.sign(h1) == np.sign(h4)) & (np.abs(h4) >= 99) & (full == 0)
    stage[comp] = "Compression"; stage[brk] = "Breakout"; stage[exp_] = "Expansion"; stage[full != 0] = "Exhaustion"
    dirn = np.where(np.isin(stage, ["Breakout", "Expansion", "Exhaustion"]), np.sign(np.nan_to_num(h1)), sdir)
    sel = np.nonzero(st.win & s.warm & ((s.T % 3600) == 0) & np.isfinite(st.aD))[0]
    mid = s.c + 0.5 * s.spr
    hh = pd.Series(s.h); ll = pd.Series(s.l)
    for H in (4, 24):
        j = np.clip(np.searchsorted(s.t, s.T[sel] + H * 3600) - 1, 0, len(s.t) - 1)
        r0 = s.drow[sel]
        # range over the path
        hi = np.array([s.h[a:b + 1].max() for a, b in zip(r0, j)]); lo = np.array([s.l[a:b + 1].min() for a, b in zip(r0, j)])
        mv = mid[j] - (s.o[r0] + 0.5 * s.spr[r0])
        aD = st.aD[sel]
        out.append(pd.DataFrame(dict(sym=nm, H=H, T=s.T[sel], stage=stage[sel], dirn=dirn[sel], signed=dirn[sel] * mv / aD,
                                     rng=(hi - lo) / aD, eff=np.abs(mv) / np.maximum(hi - lo, 1e-12), cost=st.cost[sel] / aD)))
D = pd.concat(out); D["per"] = np.where(D["T"] < SPLIT, "IS", "OOS")
D.to_parquet("/home/user/work/stages.parquet")
g = D.groupby(["H", "stage", "per"])
t = pd.DataFrame(dict(n=g.size(), share=g.size() / D.groupby(["H", "per"]).size().reindex(g.size().index.droplevel(1)).to_numpy(),
                      signed=g.signed.mean(), signed_se=g.signed.sem(), rng=g.rng.mean(), eff=g.eff.mean(), cost=g.cost.mean()))
print(t.round(4).to_string())
