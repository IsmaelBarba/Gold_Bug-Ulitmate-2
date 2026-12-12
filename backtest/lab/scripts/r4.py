"""Round 4: new information. News calendar, carry (interest rates + swap), COT positioning, related markets."""
import sys, time, json
sys.path.insert(0, "/home/user/Gold_Bug-Ulitmate-2")
import numpy as np, pandas as pd
from backtest.lab.exp import State, SCAN, switches, trades, report, show, both_sides
from backtest.lab.core import CUR, SPLIT, ny_parts, H1, D1
E = "/home/user/data/ext/"
t0 = time.time()
S = {nm: State(nm) for nm in SCAN}
print("loaded", round(time.time() - t0), flush=True)

# ---------------- external data mapped to decisions
cal = pd.read_csv(E + "us_calendar.csv"); ev_t = np.sort(cal.server_t.to_numpy())
rates = pd.read_csv(E + "rates_monthly.csv", index_col=0)
cot = pd.read_csv(E + "cot_net.csv"); cot["avail"] = pd.to_datetime(cot.date.astype(str)) + pd.Timedelta(days=6)
cotz = cot.set_index("avail")[["EUR","GBP","JPY","CHF","CAD","AUD","NZD","XAU","DXY"]]
cotz = (cotz - cotz.rolling(52, min_periods=26).mean()) / cotz.rolling(52, min_periods=26).std()
cotz["USD"] = cotz["DXY"]
def yh(s):
    d = json.load(open(E + f"y_{s}.json"))["chart"]["result"][0]
    return pd.Series(d["indicators"]["quote"][0]["close"], index=pd.to_datetime(d["timestamp"], unit="s").normalize()).dropna()
tnx = yh("%5ETNX"); vix = yh("%5EVIX"); dxy = yh("DX-Y.NYB")

def ext(st):
    s = st.s; T = s.T; nm = st.name
    ny = pd.to_datetime(T - 7 * 3600, unit="s")
    i = np.searchsorted(ev_t, T)
    nxt = np.where(i < len(ev_t), ev_t[np.minimum(i, len(ev_t) - 1)] - T, 10**9)
    prv = np.where(i > 0, T - ev_t[np.maximum(i - 1, 0)], 10**9)
    usd = ("USD" in nm) or nm in ("XAUUSD", "USATECH")
    st.to_next = np.where(usd, nxt / 60, 1e9); st.since = np.where(usd, prv / 60, 1e9)
    # carry: base minus quote rate, previous month's value (annual %)
    mon = (ny.to_period("M") - 1).astype(str)
    b, q = nm[:3], nm[3:6]
    if b in rates.columns and q in rates.columns:
        st.carry = (rates[b].reindex(mon).to_numpy() - rates[q].reindex(mon).to_numpy())
    elif nm == "XAUUSD":
        st.carry = -rates["USD"].reindex(mon).to_numpy()     # gold pays no interest: long gold pays USD rate
    else:
        st.carry = np.zeros(len(T))
    # COT z: base minus quote, last report available
    if b in cotz.columns and q in cotz.columns:
        z = cotz[b] - cotz[q]
    elif nm == "XAUUSD":
        z = cotz["XAU"] - cotz["USD"]
    else:
        z = None
    if z is not None:
        z = z.dropna(); k = np.searchsorted(z.index.to_numpy(), ny.to_numpy(), side="right") - 1
        st.cotz = np.where(k >= 0, z.to_numpy()[np.maximum(k, 0)], np.nan)
    else:
        st.cotz = np.full(len(T), np.nan)
    # related markets, previous day's close-to-close (known before today's session)
    day = ny.normalize()
    def prevchg(x, n=1):
        c = x.diff(n).shift(1)
        k = np.searchsorted(c.index.to_numpy(), day.to_numpy(), side="right") - 1
        return np.where(k >= 0, c.to_numpy()[np.maximum(k, 0)], np.nan)
    st.dtnx = prevchg(tnx); st.dtnx5 = prevchg(tnx, 5); st.vix = prevchg(vix, 0) if False else None
    vv = vix.shift(1); k = np.searchsorted(vv.index.to_numpy(), day.to_numpy(), side="right") - 1
    st.vix = np.where(k >= 0, vv.to_numpy()[np.maximum(k, 0)], np.nan)
    st.ddxy5 = prevchg(dxy, 5)
    st.usd_sign = 1 if q == "USD" else (-1 if b == "USD" else (-1 if nm == "XAUUSD" else 0))  # +1: pair rises when USD falls
for st in S.values():
    ext(st)
print("ext done", flush=True)

rows = []
def run(lab, fn, base=None):
    fr = [f for f in (fn(st) for st in S.values()) if f is not None and len(f)]
    if not fr: print(lab, "no trades"); return None
    df = pd.concat(fr); o = report(df, lab); rows.append(o); print(show(o), flush=True); return df
def V0(st, mask=None, side=None):
    sd_all = st.side if side is None else side
    ok = st.win if mask is None else st.win & mask
    d = switches(sd_all.astype(np.int8), ok); sd = sd_all[d].astype(np.int64)
    r = st.risk(d, sd); k = (r > 0) & (st.cost[d] <= 0.10 * r)
    return d[k], sd[k]

# ---- 15 news timing
run("15 V0 all (reference)", lambda st: trades(st, *V0(st)))
for lab, m in {"within 2h before a US event": lambda st: st.to_next <= 120,
               "0-60 min after a US event": lambda st: st.since <= 60,
               "1-4 h after a US event": lambda st: (st.since > 60) & (st.since <= 240),
               "no US event within 2h either side": lambda st: (st.to_next > 120) & (st.since > 120)}.items():
    run(f"15 Matrix breakouts {lab}", lambda st, m=m: trades(st, *V0(st, m(st))))
# post-event direction: first 15 min reaction direction, entered at +15 or +30 min (post-announcement drift)
for delay in (15, 30):
    def fn(st, delay=delay):
        s = st.s; T = s.T
        if not np.isfinite(st.since).any() or st.since.min() > 1e8: return None
        d_l, s_l = [], []
        for e in ev_t:
            i0 = np.searchsorted(T, e); i1 = np.searchsorted(T, e + delay * 60)
            if i0 >= len(T) or i1 >= len(T) or T[i0] != e or not s.warm[i1]: continue
            mv = s.P[i1] - s.P[i0]
            if abs(mv) > 0.3 * st.a1[i1]:
                d_l.append(i1); s_l.append(int(np.sign(mv)))
        if not d_l: return None
        d = np.array(d_l); sd = np.array(s_l)
        return both_sides(st, d, sd, 1.5 * st.a1[d], horizon_h=4, target_r=1e9, be_r=1e9, trail_r=1e9)
    run(f"15 follow the news move (>0.3 H1 ATR), enter +{delay} min, stop 1.5 H1 ATR, 4h", fn)

# ---- 16 carry (adds swap accrual: rate diff minus 0.75%/yr broker markup, both sides)
def add_swap(df, st, dist=None):
    if df is None or not len(df): return df
    days = (df["xt"] - df["T"]).clip(lower=0) / 86400.0
    c = st.carry[df["d"].to_numpy()]; px = st.s.P[df["d"].to_numpy()]
    risk = st.risk(df["d"].to_numpy(), df["side"].to_numpy()) if dist is None else dist(df["d"].to_numpy())
    sw = lambda side: (side * c - 0.75) / 100 * px * days / 365 / risk
    df = df.copy(); df["r"] += sw(df["side"]); df["r_opp"] += sw(-df["side"]); df["r_rand"] = 0.5 * (df["r"] + df["r_opp"])
    return df
for lab, f in {"Matrix breakouts in the carry direction": lambda st: np.sign(st.carry) == st.side,
               "Matrix breakouts against carry": lambda st: np.sign(st.carry) == -st.side}.items():
    def fn(st, f=f):
        d, sd = V0(st, f(st) & (np.abs(st.carry) >= 1.0))
        return add_swap(trades(st, d, sd), st)
    run(f"16 {lab} (|diff| >= 1%), your exits + swap", fn)
    def fn2(st, f=f):
        d, sd = V0(st, f(st) & (np.abs(st.carry) >= 1.0))
        dist = 3 * st.aD[d]
        return add_swap(both_sides(st, d, sd, dist, horizon_h=240, target_r=1e9, be_r=1e9, trail_r=1e9), st, lambda dd: 3 * st.aD[dd])
    run(f"16 {lab} (|diff| >= 1%), 3 D1 ATR stop, 10 d + swap", fn2)
def pure_carry(st):
    # weekly: every Monday 03:00 NY hold the high-yielder 5 days, stop 3 D1 ATR
    dow, mins = ny_parts(st.s.T)
    m = (dow == 1) & (mins == 180) & st.s.warm & (np.abs(st.carry) >= 1.0)
    d = np.nonzero(m)[0]; sd = np.sign(st.carry[d]).astype(np.int64)
    if not len(d): return None
    return add_swap(both_sides(st, d, sd, 3 * st.aD[d], horizon_h=24 * 5, target_r=1e9, be_r=1e9, trail_r=1e9, one_at_a_time=False), st, lambda dd: 3 * st.aD[dd])
run("16 pure carry: hold the high-yielder Mon-Fri, 3 D1 ATR stop + swap", pure_carry)

# ---- 17 COT positioning (z-score of speculators' net position, base minus quote)
for lab, f in {"Matrix with crowd (cot z agrees, >0.5)": lambda st: st.cotz * st.side > 0.5,
               "Matrix against crowd (cot z opposite, >0.5)": lambda st: st.cotz * st.side < -0.5}.items():
    run(f"17 {lab}", lambda st, f=f: trades(st, *V0(st, f(st))))
def cot_fade(st, thr=1.5, follow=False):
    dow, mins = ny_parts(st.s.T)
    m = (dow == 1) & (mins == 180) & st.s.warm & (np.abs(st.cotz) >= thr)
    d = np.nonzero(m)[0]
    if not len(d): return None
    sd = (np.sign(st.cotz[d]) * (1 if follow else -1)).astype(np.int64)
    return both_sides(st, d, sd, 3 * st.aD[d], horizon_h=24 * 5, target_r=1e9, be_r=1e9, trail_r=1e9, one_at_a_time=False)
run("17 weekly fade of crowded positioning (|z|>=1.5), 5 d", cot_fade)
run("17 weekly follow of crowded positioning (|z|>=1.5), 5 d", lambda st: cot_fade(st, follow=True))

# ---- 18 related markets
for lab, f in {"USD pairs: Matrix agrees with yesterday's US 10y move": lambda st: (st.usd_sign != 0) & (-st.usd_sign * np.sign(st.dtnx) == st.side) & (np.abs(st.dtnx) > 0.03),
               "USD pairs: Matrix against yesterday's US 10y move": lambda st: (st.usd_sign != 0) & (st.usd_sign * np.sign(st.dtnx) == st.side) & (np.abs(st.dtnx) > 0.03),
               "USD pairs: Matrix agrees with 5-day dollar index trend": lambda st: (st.usd_sign != 0) & (-st.usd_sign * np.sign(st.ddxy5) == st.side),
               "USD pairs: Matrix against 5-day dollar index trend": lambda st: (st.usd_sign != 0) & (st.usd_sign * np.sign(st.ddxy5) == st.side),
               "VIX > 20 (stressed)": lambda st: st.vix > 20, "VIX < 15 (calm)": lambda st: st.vix < 15}.items():
    run(f"18 {lab}", lambda st, f=f: trades(st, *V0(st, f(st))))
pd.DataFrame(rows).to_csv("/home/user/lab/r4.csv", index=False)
print("done", round(time.time() - t0))
