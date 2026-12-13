"""Idea: fade multi-timeframe exhaustion. After v4.33 alignment switches on, trade the opposite way for days,
with wide D1-ATR stops, holding cost 1%/yr of price, clustered (per day) standard errors."""
import itertools, math
from common import *
from backtest.lab.exp import both_sides

HOLD = 0.01 / 365 / 86400  # holding cost per second as a fraction of price

def clus(df, col):
    out = {}
    for tag, m in (("IS", df["T"] < SPLIT), ("OOS", df["T"] >= SPLIT)):
        x = df[m]
        day = x.groupby(x["T"] // 86400)[col].sum()
        n = len(x)
        mean = x[col].mean()
        # clustered SE: sum over days of residual sums
        res = x.assign(e=x[col] - mean).groupby(x["T"] // 86400)["e"].sum()
        se = math.sqrt((res ** 2).sum()) / n if n else float("nan")
        out[tag] = (n, mean, se)
    return out

S = load()
for st in S.values():
    st.any3, st.full = states(st)

def go(sig, k, H, tgt, grp=None, delay=0):
    fr = []
    for nm, st in S.items():
        if grp and nm not in grp: continue
        state = getattr(st, sig)
        d = switches(state.astype(np.int8), st.win)
        d = d + delay
        d = d[d < len(st.s.T)]
        sides = -state[d - delay].astype(np.int64)
        aD = st.aD[d]
        ok = np.isfinite(aD) & (aD > 0)
        d, sides, aD = d[ok], sides[ok], aD[ok]
        df = both_sides(st, d, sides, k * aD, horizon_h=H, target_r=tgt, be_r=np.inf, trail_r=np.inf, one_at_a_time=True)
        if not len(df): continue
        hold = (df["xt"] - df["T"]).clip(lower=0) * HOLD * st.s.P[df["d"]] / (k * aD[np.searchsorted(d, df["d"])])
        for c in ("r", "r_opp", "r_rand"): df[c] = df[c] - hold
        fr.append(df)
    df = pd.concat(fr); df["edge"] = df["r"] - df["r_rand"]
    a, e = clus(df, "r"), clus(df, "edge")
    print(f"{sig:4s} k={k} H={H:3d} tgt={tgt} {('grp' if grp else 'all'):3s} d={delay}| " + " | ".join(
        f"{t} n={a[t][0]} R={a[t][1]:+.3f}±{a[t][2]:.3f} edge={e[t][1]:+.3f}±{e[t][2]:.3f}" for t in ("IS", "OOS")), flush=True)
    return df

for sig, k, H, tgt in itertools.product(("full", "any3"), (1, 2), (24, 72, 120), (np.inf, 1.0)):
    go(sig, k, H, tgt)
