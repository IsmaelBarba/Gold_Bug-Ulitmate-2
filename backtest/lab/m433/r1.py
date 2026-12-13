"""Round 1: Matrix v4.33 as shipped (any-3 highlight, full-alignment alert, power ranking) vs matched coin flip."""
import pickle
from common import *

S = load()
for st in S.values():
    st.any3, st.full = states(st)
    st.pw, st.pdir = power(st)

res = {}
res["A any-3-of-5 at +-99 (highlight)"] = run(S, lambda st: entries(st, st.any3), "A any-3-of-5 at +-99 (highlight)")
res["B all 5 >= +-100 (alert)"] = run(S, lambda st: entries(st, st.full), "B all 5 >= +-100 (alert)")
res["A + opposite exit"] = run(S, lambda st: entries(st, st.any3), "A + opposite-any3 exit", opp=lambda st: st.any3)
res["B + opposite exit"] = run(S, lambda st: entries(st, st.full), "B + opposite-full exit", opp=lambda st: st.full)
for cut in (55, 80):
    lab = f"C power >= {cut}, side = coherence sign"
    res[lab] = run(S, lambda st, c=cut: entries(st, np.where(st.pw >= c, st.pdir, 0)), lab)
# fades of the shipped signals
res["A fade"] = run(S, lambda st: entries(st, -st.any3), "A fade any-3")
res["B fade"] = run(S, lambda st: entries(st, -st.full), "B fade full")
pickle.dump({k: v[1] for k, v in res.items()}, open("/home/user/work/r1.pkl", "wb"))
