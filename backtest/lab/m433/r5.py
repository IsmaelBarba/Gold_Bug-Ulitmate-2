"""Idea: Matrix on currency baskets. Build 7 currency indices (EUR GBP USD JPY CAD AUD NZD) from the 20 non-CHF pairs,
run the v4.33 Matrix on each index, and trade pair XY when X's basket breaks up (any-3) while Y's breaks down."""
from types import SimpleNamespace
from common import *
from backtest.lab.core import Bars, matrix, M15, M30, H2

S = load()
FXN = [n for n in S if n not in ("XAUUSD", "USATECH", "USA500")]
CURS = ["EUR", "GBP", "USD", "JPY", "CAD", "AUD", "NZD"]
grid = np.unique(np.concatenate([S[n].s.t for n in FXN]))
L = {}
for nm in FXN:
    s = S[nm].s
    L[nm] = pd.Series(np.log(s.c), index=s.t).reindex(grid).ffill().to_numpy()
idx = {}
for c in CURS:
    parts = [L[n] if n[:3] == c else -L[n] for n in FXN if c in (n[:3], n[3:])]
    idx[c] = np.nanmean(np.vstack(parts), 0)
ok = ~np.isnan(np.vstack(list(idx.values()))).any(0)
g = grid[ok]
first = np.r_[True, (g[1:] // M15) != (g[:-1] // M15)]
cm = {}
for c in CURS:
    x = idx[c][ok]
    xo = np.r_[x[0], x[:-1]]  # value at bar open = previous close
    fake = SimpleNamespace(tf={sec: Bars(g, xo, np.maximum(xo, x), np.minimum(xo, x), x, np.ones(len(x)), sec)
                               for sec in (M15, H1, H4, D1)}, T=g[first], P=xo[first])
    m = matrix(fake, slots=SLOTS433, box_atr=0.0)
    pct = m["pct"]
    up = np.nansum(pct >= 99, 0); dn = np.nansum(pct <= -99, 0)
    cm[c] = (g[first], np.where(up >= 3, 1, np.where(dn >= 3, -1, 0)), np.where((pct >= 100).all(0), 1, np.where((pct <= -100).all(0), -1, 0)))
for nm in FXN:
    st = S[nm]; a, b = nm[:3], nm[3:]
    T = st.s.T
    def at(c, k):
        tt, *arr = cm[c]; j = np.searchsorted(tt, T, side="right") - 1
        return np.where(j >= 0, arr[k][np.clip(j, 0, None)], 0)
    sa, sb = at(a, 0), at(b, 0)
    st.bk = np.where((sa == 1) & (sb == -1), 1, np.where((sa == -1) & (sb == 1), -1, 0)).astype(np.int8)
    fa, fb = at(a, 1), at(b, 1)
    st.bkf = np.where((fa == 1) & (fb == -1), 1, np.where((fa == -1) & (fb == 1), -1, 0)).astype(np.int8)
    # one-sided: either currency breaking, the other not opposite
    st.bk1 = np.sign(sa - sb).astype(np.int8)
S = {n: S[n] for n in FXN}
runc(S, lambda st: entries(st, st.bk), "basket any3: X up & Y down")
runc(S, lambda st: entries(st, st.bk), "basket any3, opposite exit", opp=lambda st: st.bk)
runc(S, lambda st: entries(st, st.bkf), "basket full: X all up & Y all down")
runc(S, lambda st: entries(st, st.bk1), "basket any3 difference (either side)")
runc(S, lambda st: entries(st, -st.bk), "fade basket any3")
