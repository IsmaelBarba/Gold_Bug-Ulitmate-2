import sys
sys.path.insert(0, "/home/user/Gold_Bug-Ulitmate-2")
import numpy as np, pandas as pd
from backtest.lab.exp import State, SCAN, report, show, both_sides
S = {nm: State(nm) for nm in SCAN}
for delay in (0, 4, 8):
  for thr in (0.2, 0.4):
    fr = []
    for st in S.values():
        s = st.s; T = s.T
        gap_i = np.nonzero(np.diff(T) > 36 * 3600)[0] + 1
        d_l = []; sd_l = []
        for i in gap_i:
            j = i + delay
            if j >= len(T) or not s.warm[j]: continue
            fri = s.c[s.drow[i] - 1] + 0.5 * s.spr[s.drow[i] - 1]
            mid = s.P[j] + 0.5 * s.spr[s.drow[j]]
            g = mid - fri
            if abs(g) > thr * st.aD[j]:
                d_l.append(j); sd_l.append(-int(np.sign(g)))
        if not d_l: continue
        d = np.array(d_l, np.int64); sd = np.array(sd_l, np.int64)
        fr.append(both_sides(st, d, sd, 0.5 * st.aD[d], horizon_h=24, target_r=1.0, be_r=1e9, trail_r=1e9))
    df = pd.concat(fr)
    print(show(report(df, f"gap fade, mid-based, entry {delay*15} min after open, gap>{thr} D1ATR")))
