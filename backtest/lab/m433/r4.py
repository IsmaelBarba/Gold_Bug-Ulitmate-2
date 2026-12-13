"""Ideas 7, 16, 17, 23: cross-sectional 5-day reversal, month-end USD flow, London 4pm fix reversal, first signal of the day."""
from common import *
from backtest.lab.exp import both_sides
from backtest.lab.core import ny_parts
HOLD = 0.01 / 365 / 86400

def wide(st, d, sides, k, H, tgt=np.inf):
    aD = st.aD[d]; ok = np.isfinite(aD) & (aD > 0); d, sides, aD = d[ok], sides[ok], aD[ok]
    df = both_sides(st, d, sides, k * aD, horizon_h=H, target_r=tgt, be_r=np.inf, trail_r=np.inf, one_at_a_time=True)
    if len(df):
        hold = (df["xt"] - df["T"]).clip(lower=0) * HOLD * st.s.P[df["d"]] / (k * st.aD[df["d"]])
        for c in ("r", "r_opp", "r_rand"): df[c] = df[c] - hold
    return df

def pr(df, label):
    df["edge"] = df["r"] - df["r_rand"]; a, e = clus(df, "r"), clus(df, "edge")
    print(f"{label[:52]:52s}| " + " | ".join(f"{t} n={a[t][0]} R={a[t][1]:+.3f}±{a[t][2]:.3f} edge={e[t][1]:+.3f}±{e[t][2]:.3f}" for t in ("IS", "OOS")), flush=True)

S = load()
FXN = [n for n in S if n not in ("XAUUSD", "USATECH", "USA500")]
# ---- 7 cross-sectional 5-day reversal, daily at 04:00 NY
grid = None
z = {}
for nm in FXN:
    st = S[nm]; s = st.s; dow, mins = ny_parts(s.T)
    sel = (mins == 4 * 60) & (dow >= 1) & (dow <= 5) & s.warm
    d = np.nonzero(sel)[0]
    T = s.T[d]; past = np.searchsorted(s.T, T - 5 * 86400) - 0
    zz = (s.P[d] - s.P[np.clip(past, 0, len(s.P) - 1)]) / st.aD[d]
    z[nm] = pd.Series(zz, index=T); st.dmap = pd.Series(d, index=T)
Z = pd.DataFrame(z).dropna(thresh=15)
rk = Z.rank(axis=1)
for K in (2, 4):
    for H in (24, 120):
        fr = []
        for nm in FXN:
            st = S[nm]
            top = rk[nm] > rk.count(axis=1) - K; bot = rk[nm] <= K
            T = rk.index[(top | bot).to_numpy()]
            sides = np.where(top.loc[T], -1, 1)
            d = st.dmap.reindex(T).dropna().astype(np.int64).to_numpy()
            sides = sides[st.dmap.reindex(T).notna().to_numpy()]
            df = wide(st, d, sides, 2, H)
            if len(df): fr.append(df)
        pr(pd.concat(fr), f"XS 5d reversal top/bottom {K}, hold {H}h, stop 2 D1ATR")
# ---- 17 London 4pm fix: fade the 15:30-16:00 London move at 16:00 London (11:00 NY), hold 1-3 h
for H in (1, 3):
    fr = []
    for nm in FXN + ["XAUUSD"]:
        st = S[nm]; s = st.s; dow, mins = ny_parts(s.T)
        d = np.nonzero((mins == 11 * 60) & (dow >= 1) & (dow <= 5) & s.warm)[0]
        d0 = np.searchsorted(s.T, s.T[d] - 1800)
        mv = (s.P[d] - s.P[d0]) / st.a1[d]
        keep = np.abs(mv) > 0.3; d = d[keep]; sides = -np.sign(mv[keep]).astype(np.int64)
        aD = st.a1[d]
        df = both_sides(st, d, sides, 1.5 * aD, horizon_h=H, be_r=np.inf, trail_r=np.inf, one_at_a_time=True)
        if len(df): fr.append(df)
    pr(pd.concat(fr), f"fade 30-min move into London 4pm fix, {H}h")
# ---- 23 first any3 signal of the day per symbol vs later ones (user exits)
for st in S.values():
    st.any3, st.full = states(st)
def first_of_day(st, first=True):
    d, sd = entries(st, st.any3)
    day = (st.s.T[d] - 7 * 3600 + 7 * 3600) // 86400  # server day
    f = np.r_[True, day[1:] != day[:-1]]
    return (d[f], sd[f]) if first else (d[~f], sd[~f])
runc(S, lambda st: first_of_day(st, True), "any3: first signal of the day")
runc(S, lambda st: first_of_day(st, False), "any3: later signals that day")
# ---- 16 month-end: last trading day, USD pairs, 10:00-11:00 NY, direction = sell USD if USA500 month-to-date up
spx = S["USA500"].s
fr = []
for nm in [n for n in FXN if "USD" in n]:
    st = S[nm]; s = st.s; dow, mins = ny_parts(s.T)
    ny = pd.to_datetime(s.T - 7 * 3600, unit="s")
    cand = np.nonzero((mins == 10 * 60) & (dow >= 1) & (dow <= 5) & s.warm)[0]
    dts = ny[cand]
    last = pd.Series(cand, index=dts).groupby([dts.year, dts.month]).max().to_numpy()
    for d in last:
        T = s.T[d]; mstart = int(pd.Timestamp(pd.to_datetime(T - 7 * 3600, unit="s").strftime("%Y-%m-01")).timestamp()) + 7 * 3600
        i1 = np.searchsorted(spx.t, T) - 1; i0 = np.searchsorted(spx.t, mstart)
        up = spx.c[i1] > spx.c[i0]
        usd_side = -1 if up else 1   # sell USD after US stocks rose
        side = usd_side if nm.startswith("USD") else -usd_side
        df = both_sides(st, np.array([d]), np.array([side]), 1.5 * st.a1[[d]], horizon_h=1, be_r=np.inf, trail_r=np.inf)
        if len(df): fr.append(df)
pr(pd.concat(fr), "month-end USD rebalancing, 10:00-11:00 NY")
