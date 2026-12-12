import pandas as pd, numpy as np
SPLIT = pd.Timestamp("2025-01-01").timestamp()
df = pd.read_parquet("/home/user/lab/panel.parquet"); df = df[df.win]
df["is"] = df["T"] < SPLIT
df["grp"] = np.where(df.sym.isin(["USA30","USA500","USATECH"]), "IDX", np.where(df.sym=="XAUUSD","XAU","FX"))
out=[]
for f in ["r15","r1h","r4h","r24h","vs_pdh","vs_pdl","cur_r24h","pct0","pct3"]:
    for grp in ["FX","XAU","IDX"]:
        x = df[df.grp==grp]
        # per-symbol percentile so thresholds are scale free
        p = x.groupby("sym")[f].rank(pct=True)
        for lab, m in (("bottom 2%", p<=0.02), ("top 2%", p>=0.98)):
            row=dict(feat=f, grp=grp, tail=lab)
            for h in ("f1h","f4h","f24h"):
                for tag in (True, False):
                    y = x.loc[m & (x["is"]==tag), h]
                    row[("IS" if tag else "OOS")+"_"+h] = y.mean()
            row["n_IS"]=int((m & x["is"]).sum()); row["cost"]=x.loc[m,"cost"].median()
            out.append(row)
r=pd.DataFrame(out); pd.set_option("display.width",250)
print(r.round(3).to_string())
# unconditional drift by group
for grp in ["FX","XAU","IDX"]:
    x=df[df.grp==grp]; print(grp, "drift", x.groupby("is")[["f1h","f4h","f24h"]].mean().round(3).to_dict())
