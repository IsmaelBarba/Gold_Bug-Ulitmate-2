"""Round 5: fade the first move after US news, robustness grid."""
import sys, time
sys.path.insert(0, "/home/user/Gold_Bug-Ulitmate-2")
import numpy as np, pandas as pd
from backtest.lab.exp import State, SCAN, report, show, both_sides
from backtest.lab.core import SPLIT
cal = pd.read_csv("/home/user/data/ext/us_calendar.csv")
USD = [n for n in SCAN if "USD" in n] + ["USATECH"]
S = {nm: State(nm) for nm in SCAN}
def fade(st, delay=30, thr=0.3, stop=1.5, hz=4, events=None, sign=-1):
    s = st.s; T = s.T
    ev = cal if events is None else cal[cal.event.isin(events)]
    d_l, s_l, e_l = [], [], []
    for e, name in zip(ev.server_t.to_numpy(), ev.event.to_numpy()):
        i0 = np.searchsorted(T, e); i1 = np.searchsorted(T, e + delay * 60)
        if i0 >= len(T) or i1 >= len(T) or T[i0] != e or T[i1] != e + delay * 60 or not s.warm[i1]: continue
        mv = s.P[i1] - s.P[i0]
        if abs(mv) > thr * st.a1[i1]:
            d_l.append(i1); s_l.append(sign * int(np.sign(mv))); e_l.append(name)
    if not d_l: return None
    d = np.array(d_l); sd = np.array(s_l)
    df = both_sides(st, d, sd, stop * st.a1[d], horizon_h=hz, target_r=1e9, be_r=1e9, trail_r=1e9, one_at_a_time=False)
    df["event"] = np.array(e_l); return df
def run(lab, syms=USD, **kw):
    fr = [f for f in (fade(S[n], **kw) for n in syms) if f is not None]
    df = pd.concat(fr); print(show(report(df, lab)), flush=True)
    # clustered by event time: one average per event, SE across events
    ev = df.groupby("T").agg(r=("r", "mean"), e=("r", lambda x: 0)).reset_index()
    ev["edge"] = df.assign(ed=df.r - df.r_rand).groupby("T").ed.mean().to_numpy()
    out = []
    for tag, m in (("IS", ev["T"] < SPLIT), ("OOS", ev["T"] >= SPLIT)):
        x = ev[m]; out.append(f"{tag}: {len(x)} events, R/event {x.r.mean():+.3f}±{x.r.std()/np.sqrt(len(x)):.3f}, edge {x.edge.mean():+.3f}±{x.edge.std()/np.sqrt(len(x)):.3f}")
    print("      clustered by event ->", " | ".join(out), flush=True)
    return df
base = run("FADE base: +30 min, >0.3 H1ATR, stop 1.5, 4h")
print("-- by event"); 
for ev, g in base.groupby("event"): print(show(report(g, "  " + ev)))
print("-- by symbol group")
for lab, m in (("FX majors+crosses", base.sym.str.len() == 6), ("XAUUSD", base.sym == "XAUUSD"), ("USATECH", base.sym == "USATECH")):
    print(show(report(base[m.to_numpy() & (base.sym != "XAUUSD").to_numpy()] if lab.startswith("FX") else base[m.to_numpy()], "  " + lab)))
print("-- by year"); base["y"] = pd.to_datetime(base["T"], unit="s").dt.year
print(base.groupby("y").agg(n=("r", "size"), R=("r", "mean"), rand=("r_rand", "mean")).round(3).T.to_string())
print("-- per symbol R (IS, OOS)")
print(base.assign(per=np.where(base["T"] < SPLIT, "IS", "OOS")).pivot_table(index="sym", columns="per", values="r", aggfunc="mean").round(3).T.to_string())
print("-- grid")
for delay in (15, 30, 60):
    for thr in (0.2, 0.3, 0.5):
        run(f"delay {delay} thr {thr}", delay=delay, thr=thr)
for stop in (1.0, 2.0):
    run(f"stop {stop}", stop=stop)
for hz in (2, 8):
    run(f"horizon {hz}h", hz=hz)
run("non-USD crosses (control: no direct news)", syms=[n for n in SCAN if n not in USD])
