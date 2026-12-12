"""Daily time-series momentum and Donchian trend tests, vol-scaled, costs charged on position changes."""
import sys; sys.path.insert(0, "/home/user/Gold_Bug-Ulitmate-2")
import pandas as pd, numpy as np
from backtest.lab.core import ALL, point_of, FLOOR, COMM_BP
SPLIT = pd.Timestamp("2025-01-01")
rows = []; daily = {}
for nm in ALL:
    d = pd.read_parquet(f"/home/user/data/m5/{nm}.parquet")
    day = pd.to_datetime(d.time // 86400 * 86400, unit="s")   # server day = 17:00 NY close
    g = d.groupby(day)
    D = pd.DataFrame({"o": g.open.first(), "h": g.high.max(), "l": g.low.min(), "c": g.close.last(),
                      "sp": g.spread.median() * point_of(nm)})
    D = D[D.index.dayofweek < 5]   # drop Sunday stubs (server Sunday rarely); keep weekdays
    D["sp"] = np.maximum(D.sp, FLOOR.get(nm, 0)) + (0 if nm.startswith("USA") else COMM_BP * 1e-4 * D.c)
    daily[nm] = D
res = []
for nm, D in daily.items():
    c = D.c; ret = c.diff()
    tr = np.maximum(D.h, c.shift()) - np.minimum(D.l, c.shift()); atr = tr.rolling(20).mean()
    for kind, N in [("tsmom", 20), ("tsmom", 60), ("tsmom", 120), ("donch", 20), ("donch", 55)]:
        if kind == "tsmom":
            pos = np.sign(c - c.shift(N))
        else:
            hi = D.h.rolling(N).max().shift(1); lo = D.l.rolling(N).min().shift(1)
            ex_hi = D.h.rolling(N // 2).max().shift(1); ex_lo = D.l.rolling(N // 2).min().shift(1)
            p = np.zeros(len(c)); cur = 0
            for i in range(len(c)):
                if cur == 0:
                    if c.iat[i] > hi.iat[i]: cur = 1
                    elif c.iat[i] < lo.iat[i]: cur = -1
                elif cur == 1 and c.iat[i] < ex_lo.iat[i]: cur = 0
                elif cur == -1 and c.iat[i] > ex_hi.iat[i]: cur = 0
                p[i] = cur
            pos = pd.Series(p, index=c.index)
        units = pos / atr                              # 1 ATR of risk per unit
        pnl = units.shift(1) * ret - (units.diff().abs() * D.sp).fillna(0)   # cost: spread on each change in size
        pnl_gross = units.shift(1) * ret
        for tag, m in (("IS", pnl.index < SPLIT), ("OOS", pnl.index >= SPLIT)):
            x = pnl[m].dropna(); xg = pnl_gross[m].dropna()
            res.append(dict(sym=nm, rule=f"{kind}{N}", per=tag, mean=x.mean(), gross=xg.mean(), sd=x.std(), n=len(x),
                            turns=float(units.diff().abs()[m].gt(0).mean())))
r = pd.DataFrame(res)
r["sharpe"] = r["mean"] / r["sd"] * np.sqrt(252)
pd.set_option("display.width", 200)
agg = r.groupby(["rule", "per"]).agg(mean_sharpe=("sharpe", "mean"), pos_share=("sharpe", lambda s: (s > 0).mean()),
                                    gross=("gross", "mean"), net=("mean", "mean")).round(3)
print(agg.to_string())
# equal-weight portfolio sharpe across instruments
for rule in r.rule.unique():
    print(rule, end=": ")
    for tag in ("IS", "OOS"):
        pass
    print()
r.to_csv("/home/user/lab/tsmom.csv", index=False)
