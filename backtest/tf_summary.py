"""Headline numbers of every study for each timeframe profile, side by side.

Usage: python -m backtest.tf_summary ROOT OUT.csv [PROFILE=DIR ...]
ROOT/<PROFILE>/{mbt,cmp,exits,spk,open} as written by run_profile.sh. Extra PROFILE=DIR pairs point a
profile at another layout (the original M15 run): DIR holds summary.csv, trades.csv, singles.csv, ...
"""
from __future__ import annotations

import json
import math
import os
import sys

import numpy as np
import pandas as pd

SPLIT = int(pd.Timestamp("2025-01-01").timestamp())
ORDER = ["M1", "M5", "M15", "M30", "H1", "H4", "D1"]


def f(path):
    return path if os.path.exists(path) else None


def mbt_rows(p, d):
    out = []
    s = pd.read_csv(d["summary"])
    tr = pd.read_csv(d["trades"], usecols=["variant", "T", "r"])
    for var, lab in (("1 Raw Matrix (3 of 4 at ±99)", "Raw Matrix"), ("11 + your trading window = FULL", "GoldBug full setup"),
                     ("Random entries (same stop and exits)", "Random entries, same stop and exits")):
        x = tr[tr.variant == var]
        row = s[s.variant == var]
        rec = dict(profile=p, study="1 Matrix ladder", item=lab, n=len(x), avgR=x.r.mean(),
                   se=x.r.std(ddof=1) / math.sqrt(len(x)) if len(x) > 1 else np.nan,
                   IS_avgR=x[x["T"] < SPLIT].r.mean(), OOS_avgR=x[x["T"] >= SPLIT].r.mean(),
                   IS_n=int((x["T"] < SPLIT).sum()), OOS_n=int((x["T"] >= SPLIT).sum()))
        if len(row):
            rec["fwd24"] = float(row.iloc[0].get("fwd24h", np.nan))
        out.append(rec)
    # which single gate helps most (FULL without X: the drop when X is removed)
    full = s[s.variant == "11 + your trading window = FULL"].avgR.iloc[0]
    wo = s[s.variant.str.startswith("FULL without")].copy()
    wo["adds"] = full - wo.avgR
    b = wo.sort_values("adds").iloc[-1]
    out.append(dict(profile=p, study="1 Matrix ladder", item="Gate that adds most: " + b.variant.replace("FULL without ", ""),
                    avgR=b.adds, n=int(b.n)))
    return out


def cmp_rows(p, d, min_n):
    out = []
    meta = json.load(open(d["meta"]))
    out.append(dict(profile=p, study="2 Classic methods", item="Every decision, both sides (baseline)", n=meta["baseline"]["n"],
                    avgR=meta["baseline"]["avgR"], se=meta["baseline"]["se"]))
    S = pd.read_csv(d["singles"])
    S = S[S.all_n >= 30]
    for tag, r in (("Best single method", S.sort_values("all_avgR").iloc[-1]), ("Worst single method", S.sort_values("all_avgR").iloc[0])):
        out.append(dict(profile=p, study="2 Classic methods", item=f"{tag}: {r.method}", n=int(r.all_n), avgR=r.all_avgR, se=r.all_se,
                        IS_avgR=r.IS_avgR, OOS_avgR=r.OOS_avgR, IS_n=r.IS_n, OOS_n=r.OOS_n))
    for c in ("MATRIX", "GB_FULL"):
        r = pd.read_csv(d["singles"]).set_index("combo").loc[c]
        out.append(dict(profile=p, study="2 Classic methods", item=f"{r.method}", n=int(r.all_n), avgR=r.all_avgR, se=r.all_se,
                        IS_avgR=r.IS_avgR, OOS_avgR=r.OOS_avgR, IS_n=r.IS_n, OOS_n=r.OOS_n))
    C = pd.concat([pd.read_csv(d["combos"]), pd.read_csv(d["matrix_plus"])])
    C = C[(C.IS_n >= min_n) & (C.OOS_n >= min_n / 3)]
    if len(C):
        b = C.sort_values("IS_avgR").iloc[-1]
        out.append(dict(profile=p, study="2 Classic methods", item=f"Best combination in 2021-24: {b.combo}", n=int(b.all_n), avgR=b.all_avgR,
                        IS_avgR=b.IS_avgR, OOS_avgR=b.OOS_avgR, IS_n=b.IS_n, OOS_n=b.OOS_n))
        both = C[(C.IS_avgR > 0) & (C.OOS_avgR > 0)]
        out.append(dict(profile=p, study="2 Classic methods", item=f"Combinations positive in both periods (of {len(C)} with enough trades)",
                        n=len(both), avgR=np.nan))
    return out


def exit_rows(p, d, min_n):
    out = []
    E = pd.read_csv(d["exits"])
    cur = E[(E.stop == "H2 swing (now)") & (E.target == "none") & (E.breakeven == "at 1R") & (E.trail == "H2 candle from 2R")
            & (E.max_hours == 72) & (E.partial == "none")]
    for key, lab in (("GB_FULL", "full setup"), ("MATRIX", "raw Matrix"), ("RANDOM", "random entries"), ("MATRIX_FADE", "fading the Matrix")):
        if len(cur):
            r = cur.iloc[0]
            out.append(dict(profile=p, study="3 Exits", item=f"Your current exits, {lab}", n=r[f"{key}_all_n"], avgR=r[f"{key}_all_avgR"],
                            se=r[f"{key}_all_se"], IS_avgR=r[f"{key}_IS_avgR"], OOS_avgR=r[f"{key}_OOS_avgR"],
                            IS_n=r[f"{key}_IS_n"], OOS_n=r[f"{key}_OOS_n"]))
        X = E[E[f"{key}_IS_n"] >= min_n]
        if len(X):
            r = X.sort_values(f"{key}_IS_avgR").iloc[-1]
            rule = f"{r.stop}, target {r.target}, BE {r.breakeven}, trail {r.trail}, {r.max_hours}h, partial {r.partial}"
            out.append(dict(profile=p, study="3 Exits", item=f"Best exit in 2021-24, {lab}: {rule}", n=r[f"{key}_all_n"],
                            avgR=r[f"{key}_all_avgR"], IS_avgR=r[f"{key}_IS_avgR"], OOS_avgR=r[f"{key}_OOS_avgR"],
                            IS_n=r[f"{key}_IS_n"], OOS_n=r[f"{key}_OOS_n"]))
    return out


def spike_rows(p, d, min_n):
    out = []
    G = pd.read_csv(d["spikes"]) if d.get("spikes") else pd.DataFrame()
    if len(G):
        for (lab, trig), g in G.groupby(["strategy", "trigger"]):
            g = g[g.IS_n >= min_n]
            if not len(g):
                continue
            r = g.sort_values("IS_avgR").iloc[-1]
            out.append(dict(profile=p, study="4 Spike strategies", item=f"{lab} [{trig}] best 2021-24 exit: {r.stop}, target {r.target}, "
                            f"BE {r.breakeven}, trail {r.trail}, {r.max_hours}h", n=r.all_n, avgR=r.all_avgR, IS_avgR=r.IS_avgR,
                            OOS_avgR=r.OOS_avgR, IS_n=r.IS_n, OOS_n=r.OOS_n))
    if d.get("daily"):
        for _, r in pd.read_csv(d["daily"]).iterrows():
            out.append(dict(profile=p, study="4 Spike strategies", item=f"{r.strategy} [{r.trigger}]", n=r.all_n, avgR=r.all_avgR, se=r.all_se,
                            IS_avgR=r.IS_avgR, OOS_avgR=r.OOS_avgR, IS_n=r.IS_n, OOS_n=r.OOS_n))
    return out


def open_rows(p, d):
    if not d.get("open"):
        return []
    O = pd.read_csv(d["open"])
    out = []
    for trig, g in O.groupby("trigger"):
        best = None
        for rule, gr in g.groupby("rule"):
            IS = gr[gr.period == "IS"].set_index("sym"); OOS = gr[gr.period == "OOS"].set_index("sym")
            pick = IS[(IS.n >= 30) & (IS.sumR / IS.n.clip(lower=1) > 0)].index
            if len(pick) == 0:
                continue
            isn = IS.loc[pick].n.sum(); isr = IS.loc[pick].sumR.sum() / isn
            o = OOS.reindex(pick).dropna(); on = o.n.sum()
            rec = (isr, rule, list(pick), isn, (o.sumR.sum() / on) if on else np.nan, on)
            if isn >= 300 and (best is None or rec[0] > best[0]):
                best = rec
        if best:
            out.append(dict(profile=p, study="5 Session-open pairs", item=f"Pairs picked on 2021-24 [{trig}], {len(best[2])} symbols",
                            IS_avgR=best[0], IS_n=best[3], OOS_avgR=best[4], OOS_n=best[5]))
    return out


def main():
    root, outp = sys.argv[1], sys.argv[2]
    extra = dict(x.split("=", 1) for x in sys.argv[3:])
    rows = []
    for p in ORDER:
        if p in extra:
            b = extra[p]
            d = dict(summary=f"{b}/summary.csv", trades=f"{b}/matrix_trades.csv.gz", meta=f"{b}/compare_meta.json", singles=f"{b}/singles.csv",
                     combos=f"{b}/combos.csv", matrix_plus=f"{b}/matrix_plus.csv", exits=f"{b}/exit_rules.csv",
                     spikes=f(f"{b}/spike_grid.csv"), daily=f(f"{b}/daily_trend.csv"), open=f(f"{b}/open_by_symbol.csv.gz"))
        else:
            b = os.path.join(root, p)
            if not os.path.exists(f"{b}/mbt/summary.csv"):
                continue
            d = dict(summary=f"{b}/mbt/summary.csv", trades=f"{b}/mbt/trades.csv", meta=f"{b}/cmp/meta.json", singles=f"{b}/cmp/singles.csv",
                     combos=f"{b}/cmp/combos.csv", matrix_plus=f"{b}/cmp/matrix_plus.csv", exits=f(f"{b}/exits/exit_rules.csv"),
                     spikes=f(f"{b}/spk/spike_grid.csv"), daily=f(f"{b}/spk/daily_trend.csv"), open=f(f"{b}/open/open_by_symbol.csv.gz"))
        min_n = 100 if p in ("H4", "D1") else 300
        rows += mbt_rows(p, d)
        if os.path.exists(d["singles"]):
            rows += cmp_rows(p, d, min_n)
        if d.get("exits") and os.path.exists(d["exits"]):
            rows += exit_rows(p, d, min_n // 3)
        rows += spike_rows(p, d, min_n // 3)
        rows += open_rows(p, d)
    df = pd.DataFrame(rows)
    df.to_csv(outp, index=False)
    with pd.option_context("display.width", 250, "display.max_colwidth", 95, "display.max_rows", 500):
        print(df[["profile", "study", "item", "n", "avgR", "IS_avgR", "OOS_avgR", "IS_n", "OOS_n"]].round(3).to_string(index=False))


if __name__ == "__main__":
    main()
