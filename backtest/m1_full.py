import sys, zipfile, pandas as pd, numpy as np
zf, member, out, tmin = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
df = pd.read_csv(zipfile.ZipFile(zf).open(member), sep="\t", usecols=[0,1,2,3,4,5,8], names=["d","tm","open","high","low","close","spread"], header=0)
df["time"] = pd.to_datetime(df.d + " " + df.tm, format="%Y.%m.%d %H:%M:%S").to_numpy().astype("datetime64[s]").astype("int64")
df = df[["time","open","high","low","close","spread"]]
df = df[df.time >= tmin].dropna().sort_values("time").drop_duplicates("time").reset_index(drop=True)
df.to_pickle(out)
print(out, len(df), flush=True)
