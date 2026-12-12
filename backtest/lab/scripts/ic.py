import pandas as pd, numpy as np, sys
SPLIT = pd.Timestamp("2025-01-01").timestamp()
df = pd.read_parquet("/home/user/lab/panel.parquet")
df = df[df.win]
df["msig"] = df.side.astype(float)
df["pctmean"] = df[["pct0","pct1","pct2","pct3"]].mean(axis=1)
feats = ["msig","pctmean","pct0","pct1","pct2","pct3","r15","r1h","r4h","r24h","r5d","dpos","vs_pdh","vs_pdl","vs_pdc","cur_r4h","cur_r24h","cur_r5d"]
print("median cost (H1 ATR):", df.cost.median().round(3), df.groupby("sym").cost.median().round(3).to_dict())
res = []
for f in feats:
    for h in ("f1h","f4h","f24h"):
        row = dict(feat=f, h=h)
        for tag, m in (("IS", df["T"] < SPLIT), ("OOS", df["T"] >= SPLIT)):
            x = df.loc[m, [f, h]].dropna()
            row[tag + "_ic"] = x[f].rank().corr(x[h].rank())
            q = pd.qcut(x[f].rank(method="first"), 5, labels=False)
            g = x[h].groupby(q).mean()
            row[tag + "_q5-q1"] = g.iloc[-1] - g.iloc[0]
        # per-symbol sign agreement of IC (IS)
        ics = df[df["T"] < SPLIT].groupby("sym").apply(lambda g: g[f].corr(g[h], method="spearman"))
        row["sym_pos"] = (ics > 0).mean()
        res.append(row)
r = pd.DataFrame(res)
pd.set_option("display.width", 200)
print(r.round(4).to_string())
