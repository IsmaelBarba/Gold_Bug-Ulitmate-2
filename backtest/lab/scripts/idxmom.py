import pandas as pd, numpy as np
SPLIT = pd.Timestamp("2025-01-01").timestamp()
for sym in ["USA500","USATECH","USA30","XAUUSD","EURUSD","USDJPY","GBPUSD"]:
    d = pd.read_parquet(f"/home/user/data/m5/{sym}.parquet")
    ny = pd.to_datetime(d.time - 7*3600, unit="s")
    d["date"] = ny.dt.date; d["hm"] = ny.dt.hour*100 + ny.dt.minute
    d = d[ny.dt.dayofweek < 5]
    piv = d.pivot_table(index="date", columns="hm", values="open", aggfunc="first")
    res = []
    for (a, b, c_, e) in [(1600, 1530, 1530, 1555), (930, 1530, 1530, 1555), (930, 1500, 1500, 1555), (930, 1000, 1000, 1555), (300,1000,1000,1555), (930, 1200, 1200, 1500)]:
        prev_close = piv[a].shift(1) if a == 1600 else piv[a]
        if c_ not in piv or e not in piv: continue
        x = (piv[b] - prev_close); y = (piv[e] - piv[c_])
        dd = pd.DataFrame({"x": x, "y": y}).dropna()
        dd["is"] = pd.to_datetime(dd.index).map(lambda z: pd.Timestamp(z).timestamp() < SPLIT)
        out = {}
        for tag, g in dd.groupby("is"):
            sig = np.sign(g.x)
            out["IS" if tag else "OOS"] = (len(g), round(g.x.corr(g.y), 3), round((sig * g.y).mean() / g.y.abs().mean(), 3))
        res.append((f"{a}->{b} predicts {c_}->{e}", out))
    print(sym); [print("  ", r) for r in res]
