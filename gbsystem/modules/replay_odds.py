"""Monte Carlo odds for a planned trade, from the symbol's own recent bars.

The method is ported from the `trader-timemachine` skill in
Jakeschincariol/day-trader-skill (MIT licence). That skill only handles US
stocks during the New York session, with Yahoo 5-minute data. This version runs
on MT5 bars (M15 by default), all 24 hours, so it works for FX, gold and indices.

One replay: start at the entry. For each bar ahead, pick a past bar from the
same time of day (plus or minus `window` bars) at random, and scale its
open/high/low/close ratios to the current price. Check the stop first, then the
target. A bar that touches both counts as the stop. The same seed gives the same
numbers every time.
"""
from __future__ import annotations

import random
import statistics
from collections import defaultdict

COIN_FLIP, STRONG = 5.0, 15.0  # points away from break-even, as in the skill


def build_pool(bars: list[list[float]], tf_sec: int) -> dict[int, list[tuple]]:
    """bars oldest first: [time, o, h, l, c]. Returns slot-of-day -> list of ratio tuples."""
    slots = 86400 // tf_sec
    pool: dict[int, list[tuple]] = defaultdict(list)
    for prev, bar in zip(bars, bars[1:]):
        pc = prev[4]
        if pc <= 0 or bar[0] - prev[0] > 3 * tf_sec:  # skip weekend / data gaps
            continue
        pool[int(bar[0] % 86400) // tf_sec % slots].append((bar[1] / pc, bar[2] / pc, bar[3] / pc, bar[4] / pc))
    return pool


def simulate(pool, entry: float, stop: float, target: float, side: int, start_time: int, tf_sec: int,
             horizon_bars: int, replays: int = 2000, seed: int = 19, window: int = 1) -> dict | None:
    slots = 86400 // tf_sec
    if sum(len(v) for v in pool.values()) < 20 * 24 or entry == stop:
        return None
    risk = (entry - stop) * side
    if risk <= 0:
        return None
    r_target = round((target - entry) * side / risk, 3)
    first = int(start_time % 86400) // tf_sec
    rng = random.Random(seed)
    outcomes, Rs, closes = {"target": 0, "stop": 0, "neither": 0}, [], []
    for _ in range(replays):
        p, out = entry, None
        for i in range(1, horizon_bars + 1):
            s = (first + i + (rng.randint(-window, window) if window else 0)) % slots
            choices = pool.get(s) or pool.get((first + i) % slots)
            if not choices:
                continue
            _, h, l, c = rng.choice(choices)
            hi, lo = p * h, p * l
            if side == 1:
                if lo <= stop:
                    out = "stop"
                elif hi >= target:
                    out = "target"
            else:
                if hi >= stop:
                    out = "stop"
                elif lo <= target:
                    out = "target"
            p *= c
            if out:
                break
        out = out or "neither"
        outcomes[out] += 1
        closes.append(p)
        Rs.append(r_target if out == "target" else -1.0 if out == "stop" else (p - entry) * side / risk)
    srt = sorted(closes)
    res = {"replays": replays, "seed": seed, "horizon_bars": horizon_bars, "r_at_target": r_target,
           "p_target": outcomes["target"] / replays, "p_stop": outcomes["stop"] / replays,
           "p_neither": outcomes["neither"] / replays, "avg_R": round(statistics.mean(Rs), 3),
           "p5": srt[int(0.05 * (len(srt) - 1))], "p95": srt[int(0.95 * (len(srt) - 1))]}
    res["verdict"] = verdict(res)
    return res


def verdict(mc: dict) -> str:
    pt, ps = mc["p_target"], mc["p_stop"]
    if pt + ps == 0:
        return "No replay reached the target or the stop in the horizon."
    r = mc["r_at_target"] or 1.0
    share, even = pt / (pt + ps), 1 / (1 + r)
    d = 100 * (share - even)
    if abs(d) < COIN_FLIP:
        head = "Close to a coin flip" if abs(r - 1) < 0.005 else "Close to break-even"
    elif abs(d) < STRONG:
        head = "Leans toward the target" if d > 0 else "Leans toward the stop"
    else:
        head = "Strongly toward the target" if d > 0 else "Strongly toward the stop"
    return f"{head}: at {round(r, 2):g}R the target must come first in {even:.0%} of decided replays; it did in {share:.0%}."
