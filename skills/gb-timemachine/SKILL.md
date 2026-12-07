---
name: gb-timemachine
description: >-
  Time Machine for MT5. Replays a GoldBug trade plan 2,000 times from the
  symbol's own M15 bars (forex, gold, crypto, NASDAQ, S&P 500, Dow CFDs, all
  hours) and gives the odds of target first, stop first or neither, the average
  R and one verdict. Also scores every past Ready setup the dashboard recorded
  and replays recorded days. Use when the user says "run the time machine",
  "what are the odds", "simulate this trade", "monte carlo", "backtest this
  setup", "is this a coin flip", "replay yesterday", or after /gb-exit.
---

# gb-timemachine

Adapted from `trader-timemachine` (day-trader-skill, MIT). Same method:
same-time-of-day bars resampled and scaled to the price, stop checked before
the target, fixed seed. It uses MT5 M15 bars around the clock instead of Yahoo
5-minute bars in the New York session. GB_Bridge exports the bars when asked.

`GB` below means: `python "${CLAUDE_SKILL_DIR}/../gb-common/gb.py"` (use `python3` on Mac/Linux). Add `--source demo` to try it without MT5. Data comes from MT5 through the GoldBug indicator export and the GB_Bridge EA, so it works for any symbol your broker offers: forex, gold and silver, crypto CFDs (BTCUSD, ETHUSD), and index CFDs (NAS100/US100/USTEC, US500/SPX500, US30/DJ30).

```bash
GB plan EURUSD        # the odds for that symbol's Ready setup
GB time_machine       # odds for every Ready setup + scored history of past setups
python -m gbsystem --source replay --day 2026-12-08   # replay a recorded day on the dashboard
```

## Steps
1. Run `GB plan SYMBOL` (or `GB time_machine` for all). If the odds say
   "waiting for bars from GB_Bridge", wait a minute and run again.
2. Tell the user in this order: target first, stop first, neither, average R,
   then the verdict line exactly as printed. Say the number of replays and the seed.
3. Then the recorded history from `time_machine`: how many past Ready setups
   reached the target first, and the average R by symbol.
4. Say once: this is built from the last weeks of bars, not a prediction. News
   (see /gb-news) and weekend gaps (crypto trades through them; index and FX
   CFDs gap) can do things the bars never did.
5. If the user still wants the trade, hand off to /gb-budget.

## Rules
- Never round a coin flip into an edge. A 2R plan needs the target first in
  33 % of decided replays to break even; the verdict already weighs that.
- Horizon (72 h), replays (2,000) and seed (19) are in config under `time_machine`.
