"""Timeframe profiles: run every study with the whole timeframe stack shifted up or down.

The base studies decide at every M15 open and read M5, M15, M30, H1, H2, H4 and D1. A profile keeps
the same structure and moves each of those roles to the standard MT5 timeframe nearest to
role x scale, where scale = decision timeframe / M15. Session times (trading window, London and New
York opens) stay on the real clock. The currency meter keeps the live D1 bar (W1 when deciding on D1).

Pick a profile with the environment variable GB_TF_PROFILE (M1, M5, M15, M30, H1, H4 or D1; default M15).
"""
from __future__ import annotations

import math
import os

import numpy as np
import pandas as pd

DAY, WEEK = 86400, 604800
# standard MT5 timeframes, seconds (MN left out: 55 monthly bars do not fit in six years)
STANDARD = [60, 120, 180, 240, 300, 360, 600, 720, 900, 1200, 1800, 3600, 7200, 10800, 14400, 21600, 28800, 43200,
            DAY, WEEK]
DECISION = {"M1": 60, "M5": 300, "M15": 900, "M30": 1800, "H1": 3600, "H4": 14400, "D1": DAY}
# timeframe of the rows the simulator walks (finest data used for entries, stops and exits)
BASE_OF = {"M1": 60, "M5": 60, "M15": 300, "M30": 300, "H1": 300, "H4": 900, "D1": 3600}
BASE_ROLES = dict(M5=300, M15=900, M30=1800, H1=3600, H2=7200, H4=14400, D1=DAY)

PROFILE = os.environ.get("GB_TF_PROFILE", "M15").upper()
if PROFILE not in DECISION:
    raise SystemExit(f"GB_TF_PROFILE must be one of {list(DECISION)}")
SCALE = DECISION[PROFILE] / 900.0
BASE = BASE_OF[PROFILE]


def nearest(x):
    return min(STANDARD, key=lambda s: abs(math.log(s / x)))


ROLE = {}
for k, v in BASE_ROLES.items():
    ROLE[k] = nearest(v * SCALE)
ROLE["M15"] = DECISION[PROFILE]
ROLE["M5"] = max(ROLE["M5"], BASE) if PROFILE != "M15" else 300
if PROFILE == "M15":
    ROLE = dict(BASE_ROLES)
METER_TF = DAY if ROLE["M15"] < DAY else WEEK
HSCALE = SCALE                        # hours in the base study -> hours here (horizons, time stops)


def bar_start(t, sec):
    """Bar open time for server-time seconds t. Weeks start Monday 00:00 (the epoch is a Thursday)."""
    if sec >= WEEK:
        off = 4 * DAY
        return ((t - off) // sec) * sec + off
    return (t // sec) * sec


def hours(h):
    """A duration given in base-study hours, in seconds for this profile."""
    return int(round(h * 3600 * HSCALE))


def warm_days(base_days):
    """Warm-up after the start of a file or a data gap. Scales with the profile, capped at 12x: beyond that the
    indicators' own NaN warm-up (EMA, ATR, rolling windows) already blocks signals."""
    return base_days * min(max(1.0, HSCALE), 12.0)


def tf_name(sec):
    for n, s in (("W1", WEEK), ("D1", DAY), ("H12", 43200), ("H8", 28800), ("H6", 21600), ("H4", 14400), ("H3", 10800),
                 ("H2", 7200), ("H1", 3600), ("M30", 1800), ("M20", 1200), ("M15", 900), ("M12", 720), ("M10", 600),
                 ("M6", 360), ("M5", 300), ("M4", 240), ("M3", 180), ("M2", 120), ("M1", 60)):
        if sec == s:
            return n
    return f"{sec}s"


def describe():
    return {r: tf_name(s) for r, s in ROLE.items()} | {"base": tf_name(BASE), "meter": tf_name(METER_TF),
                                                       "hour_scale": HSCALE}


def load_base(data_dir, name):
    """Rows at the profile's base timeframe: <NAME>_M1.pkl (M1 profiles) or <NAME>_M5.csv resampled up."""
    if BASE == 60:
        p = os.path.join(data_dir, f"{name}_M1.pkl")
        if not os.path.exists(p):
            return None
        df = pd.read_pickle(p)
    else:
        p = os.path.join(data_dir, f"{name}_M5.csv")
        if not os.path.exists(p):
            return None
        df = pd.read_csv(p)
    df = df.dropna().sort_values("time").drop_duplicates("time").reset_index(drop=True)
    df["time"] = df["time"].astype(np.int64)
    if os.environ.get("GB_DATA_FROM"):      # trim history (the M1 profile does not fit in memory over six years)
        df = df[df["time"] >= int(pd.Timestamp(os.environ["GB_DATA_FROM"]).timestamp())].reset_index(drop=True)
    if BASE > 300:
        g = df.groupby(bar_start(df["time"].to_numpy(), BASE), sort=True)
        df = pd.DataFrame({"time": g["time"].first().index.to_numpy(), "open": g["open"].first().to_numpy(),
                           "high": g["high"].max().to_numpy(), "low": g["low"].min().to_numpy(),
                           "close": g["close"].last().to_numpy(), "spread": g["spread"].median().round().to_numpy()})
    return df
