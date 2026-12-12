import pandas as pd, numpy as np, lightgbm as lgb
SPLIT = pd.Timestamp("2025-01-01").timestamp()
df = pd.read_parquet("/home/user/lab/panel.parquet")
df = df[df.win & (df.sym.str.len()==6) & ~df.sym.isin(["XAUUSD"]) & (pd.to_datetime(df["T"], unit="s").dt.minute == 0)].copy()
df["grp"] = np.where(df.sym.isin(["USA30","USA500","USATECH"]), 2, np.where(df.sym=="XAUUSD", 1, 0))
F = ["side","up","dn","pct0","pct1","pct2","pct3","r15","r1h","r4h","r24h","r5d","atr_ratio","atr_pctile","dpos","drange",
     "vs_pdh","vs_pdl","vs_pdc","relvol","dow","nyh","cur_r4h","cur_r24h","cur_r5d","grp"]
for H in ["f24h"]:
    d = df.dropna(subset=[H])
    tr = d[d["T"] < SPLIT - 2*86400]; te = d[d["T"] >= SPLIT]
    y = tr[H].clip(-5, 5)
    m = lgb.LGBMRegressor(n_estimators=300, learning_rate=0.03, num_leaves=15, min_child_samples=2000, subsample=0.5,
                          subsample_freq=1, colsample_bytree=0.7, verbose=-1)
    # time-ordered validation inside IS: train 2020-23, check 2024
    v = tr["T"] >= pd.Timestamp("2024-01-01").timestamp()
    m.fit(tr.loc[~v, F], y[~v])
    for name, part in (("IS-holdout 2024", tr[v]), ("OOS 2025-26", te)):
        p = m.predict(part[F])
        q = pd.qcut(pd.Series(p).rank(method="first"), 10, labels=False).to_numpy()
        top = part[H].to_numpy()[q == 9].mean(); bot = part[H].to_numpy()[q == 0].mean()
        ic = pd.Series(p).corr(pd.Series(part[H].to_numpy()), method="spearman")
        print(H, name, f"IC={ic:+.4f} top-decile fwd={top:+.3f} bottom-decile fwd={bot:+.3f} (long top/short bottom avg {(top-bot)/2:+.3f} vs cost {part.cost.median():.3f})")
    imp = pd.Series(m.feature_importances_, F).sort_values(ascending=False)
    print("  top features:", imp.head(8).to_dict())
