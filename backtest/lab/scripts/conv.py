import sys, zipfile, pandas as pd, numpy as np, os
zf, member, outdir = sys.argv[1], sys.argv[2], sys.argv[3]
name = member.split("_M1_")[0].replace(".IDX","")
df = pd.read_csv(zipfile.ZipFile(zf).open(member), sep="\t", usecols=[0,1,2,3,4,5,6,8],
                 names=["d","tm","open","high","low","close","vol","spread"], header=0)
t = pd.to_datetime(df.d + " " + df.tm, format="%Y.%m.%d %H:%M:%S").to_numpy().astype("datetime64[s]").astype("int64")
df = pd.DataFrame({"time": t, "open": df.open, "high": df.high, "low": df.low, "close": df.close, "vol": df.vol, "spread": df.spread})
df = df.dropna().sort_values("time").drop_duplicates("time")
g = df.groupby(df.time // 300 * 300)
m5 = pd.DataFrame({"time": g.time.first().index.values, "open": g.open.first().values, "high": g.high.max().values,
                   "low": g.low.min().values, "close": g.close.last().values, "vol": g.vol.sum().values,
                   "spread": g.spread.median().values})
m5.to_parquet(os.path.join(outdir, name + ".parquet"))
print(name, len(df), len(m5), flush=True)
