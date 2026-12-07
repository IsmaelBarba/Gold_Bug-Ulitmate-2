---
name: gb-exit
description: >-
  Exit Planner for MT5 trades. For a Ready GoldBug setup it gives the entry,
  the stop (beyond the last H2 candles, from the indicator) and the trail-start
  target at 2R. For open positions it applies the rule: stop to breakeven at
  1R, trail beyond the last H2 candle from 2R, and flags trades without a stop.
  Works on forex, gold, crypto and index CFDs. Use when the user says "where's
  my stop", "plan the exit", "what's my R", "manage my trades", "should I
  move my stop", "trail it", or after /gb-entry.
---

# gb-exit

Adapted from `trader-exit` (day-trader-skill, MIT). Long and short both work.
The stop and target come from GoldBug's own plan (`InpRRStop`, `InpRRTargetR`).

`GB` below means: `python "${CLAUDE_SKILL_DIR}/../gb-common/gb.py"` (use `python3` on Mac/Linux). Add `--source demo` to try it without MT5. Data comes from MT5 through the GoldBug indicator export and the GB_Bridge EA, so it works for any symbol your broker offers: forex, gold and silver, crypto CFDs (BTCUSD, ETHUSD), and index CFDs (NAS100/US100/USTEC, US500/SPX500, US30/DJ30).

```bash
GB plan XAUUSD        # new trade: entry, stop, trail-start, R, size, risk check, odds
GB exit_planner       # open positions: current R, stage, the stop move that is due
GB move-stop <ticket> <price> --confirm "<the user's words>"   # only tightens
```

## Steps
1. New trade: run `GB plan SYMBOL`. Report the entry, the stop, the target and
   its R as printed.
2. Open trades: run `GB exit_planner`. For each row, say the R, the stage
   (Initial, Breakeven, Trailing) and any "Move stop to" suggestion.
3. To move a stop, show the exact ticket and price and ask the user. Only after
   an explicit yes, run `move-stop` with `--confirm` set to their words.
4. Next step for a new trade: /gb-timemachine, then /gb-budget.

## Rules
- A stop only ever tightens. The tool refuses a move that loosens it.
- A position without a stop is the first thing to tell the user.
