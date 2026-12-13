"""Reframe: the Matrix as an exhaustion map, faded with LIMIT orders (earn the spread instead of paying it).
After a switch into full (or any-3) alignment, rest a limit order x H1 ATR beyond the price, against the move,
for `valid` hours. Conservative fills: the bid must trade THROUGH the limit by one spread. After the fill: stop
k D1 ATR, optional target t D1 ATR, time exit H hours, exits at market (spread paid), commission charged,
holding cost 1%/yr. Control: the same limit placed on the other side (buy the pullback instead of fading)."""
import sys, itertools
from numba import njit
from common import *

@njit(cache=True)
def limsim(t, h, l, c, o, spr, comm, rows, sides, lims, valid_end, stops_d, tgts_d, Hs, hold_ps):
    n = len(rows); R = np.full(n, np.nan); FT = np.zeros(n, np.int64); N = len(t)
    for q in range(n):
        side = sides[q]; L = lims[q]; k = rows[q]; filled = -1
        while k < N and t[k] < valid_end[q]:
            sp = spr[k]
            if side == -1 and h[k] >= L + sp: filled = k; break
            if side == 1 and l[k] + sp <= L - sp: filled = k; break
            k += 1
        if filled < 0: continue
        entry = L; risk = stops_d[q]
        sl = entry - side * risk; tg = entry + side * tgts_d[q]; end = t[filled] + Hs
        xp = np.nan; k = filled; first = True
        while k < N:
            sp = spr[k]
            if t[k] >= end:
                xp = o[k] + (sp if side == -1 else 0.0); break
            hi_x = h[k] + (sp if side == -1 else 0.0); lo_x = l[k] + (sp if side == -1 else 0.0)
            if (side == 1 and lo_x <= sl) or (side == -1 and hi_x >= sl):
                xp = sl if first else (min(sl, o[k]) if side == 1 else max(sl, o[k] + sp)); break
            if not first and ((side == 1 and hi_x >= tg) or (side == -1 and lo_x <= tg)):
                xp = tg; break
            first = False; k += 1
        if np.isnan(xp): xp = c[N - 1]
        xt = t[min(k, N - 1)]
        R[q] = (side * (xp - entry) - comm[filled] - (xt - t[filled]) * hold_ps * entry) / risk
        FT[q] = t[filled]
    return R, FT

HOLD = 0.01 / 365 / 86400
S = load()
for st in S.values():
    st.any3, st.full = states(st)

def go(sig, x, k, tg, H, valid=24):
    out = []
    for nm, st in S.items():
        s = st.s; state = getattr(st, sig)
        d = switches(state.astype(np.int8), st.win)
        a1, aD = st.a1[d], st.aD[d]; ok = np.isfinite(a1) & np.isfinite(aD) & (aD > 0); d = d[ok]; a1 = a1[ok]; aD = aD[ok]
        sd = state[d].astype(np.int64)
        rows = s.drow[d].astype(np.int64); P = s.P[d]
        ve = s.T[d] + valid * 3600
        res = {}
        for tag, side in (("fade", -sd), ("with", sd)):
            lims = P - side * x * a1   # fade short after up-move: sell limit above price
            R, FT = limsim(s.t, s.h, s.l, s.c, s.o, s.spr, s.comm, rows, side, lims, ve, k * aD, tg * aD, H * 3600, HOLD)
            res[tag] = R
        out.append(pd.DataFrame(dict(T=s.T[d], r=res["fade"], r_opp=res["with"])))
    df = pd.concat(out)
    f = df.dropna(subset=["r"]).copy(); w = df.dropna(subset=["r_opp"]).copy(); w["r"] = w["r_opp"]
    a, b = clus(f, "r"), clus(w, "r")
    print(f"{sig:4s} x={x} k={k} tgt={tg} H={H:3d} | " + " | ".join(
        f"{p} fade n={a[p][0]} R={a[p][1]:+.3f}±{a[p][2]:.3f}  with n={b[p][0]} R={b[p][1]:+.3f}" for p in ("IS", "OOS")), flush=True)

for sig, x, k, tg, H in itertools.product(("full", "any3"), (0.5, 1.0, 2.0), (1, 2), (1.0, 99), (24, 120)):
    go(sig, x, k, tg, H)
