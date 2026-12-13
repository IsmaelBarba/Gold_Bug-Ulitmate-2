"""Ideas: (a) clustered re-check of shipped signals; (b) higher-TF breakout + M15 pullback; (c) 6-day D1 close breakout."""
from common import *
S = load()
for st in S.values():
    st.any3, st.full = states(st)
    p = st.m["pct"]
    st.pb_d1 = np.where((p[0] >= 99) & (p[4] <= -99), 1, np.where((p[0] <= -99) & (p[4] >= 99), -1, 0))
    st.pb_h4 = np.where((p[1] >= 99) & (p[4] <= -99), 1, np.where((p[1] <= -99) & (p[4] >= 99), -1, 0))
    st.pb_both = np.where((p[0] >= 99) & (p[1] >= 99) & (p[4] <= -99), 1, np.where((p[0] <= -99) & (p[1] <= -99) & (p[4] >= 99), -1, 0))
runc(S, lambda st: entries(st, st.any3), "A any3 (clustered)")
runc(S, lambda st: entries(st, st.full), "B full alert (clustered)")
runc(S, lambda st: entries(st, st.pb_d1), "D1 break + M15 pullback")
runc(S, lambda st: entries(st, st.pb_h4), "H4 break + M15 pullback")
runc(S, lambda st: entries(st, st.pb_both), "D1+H4 break + M15 pullback")
# closed D1 6-day breakout (slot repeated so the State helpers see 4 slots); enter at the first window decision
S2 = load(slots=[(D1, 6, False)] * 4, names=list(S))
for st in S2.values():
    p = st.m["pct"][0]
    st.dc = np.where(p >= 100, 1, np.where(p <= -100, -1, 0))
runc(S2, lambda st: entries_next(st, st.dc), "D1 close beyond 6-day box, user exits")
runc(S2, lambda st: entries_next(st, st.dc), "D1 6-day close break, opp exit 10d", opp=lambda st: st.dc, horizon_h=240, be_r=np.inf, trail_r=np.inf)
runc(S2, lambda st: entries_next(st, -st.dc), "fade D1 6-day close break, user exits")
