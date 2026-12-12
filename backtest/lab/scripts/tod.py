import pandas as pd, numpy as np
SPLIT = pd.Timestamp("2025-01-01").timestamp()
df = pd.read_parquet("/home/user/lab/panel.parquet")
df = df[(df.dow>=1)&(df.dow<=5)]
df["is"] = df["T"] < SPLIT
# hour-of-day mean of next-1h return (decisions at the top of each hour only)
h = df[(~df.nyh.isin([16,17,18]))&(pd.to_datetime(df["T"],unit="s").dt.minute==0)]
prof = h.groupby(["sym","is","nyh"]).f1h.mean().unstack("nyh")
rows=[]
for s in df.sym.unique():
    a=prof.loc[(s,True)]; b=prof.loc[(s,False)]
    rows.append(dict(sym=s, corr=a.corr(b), IS_absmean=a.abs().mean(), OOS_absmean=b.abs().mean(),
                     best_IS_hour=int(a.abs().idxmax()), IS_val=a[a.abs().idxmax()], OOS_val=b[a.abs().idxmax()]))
print(pd.DataFrame(rows).round(3).to_string())
