---
name: gb-entry
description: >-
  Entry Timer for MT5 and GoldBug. Counts down to the next M15 decision, says
  whether the trading window is open for each asset class (forex and gold:
  Monday 7 PM Chicago to Friday 8 AM New York with a 2-7 PM Chicago pause;
  indices the same by default; crypto 24/7), and whether a symbol's setup has
  triggered. Use when the user says "when do I get in", "is the window open",
  "next candle", "has EURUSD triggered", "can I trade now", "time my entry",
  or before /gb-exit.
---

# gb-entry

Adapted from `trader-entry` (day-trader-skill, MIT), which watches a US
stock's opening-range breakout. GoldBug decides entries at each M15 candle
close, so this skill times that and checks your trading window.

`GB` below means: `python "${CLAUDE_SKILL_DIR}/../gb-common/gb.py"` (use `python3` on Mac/Linux). Add `--source demo` to try it without MT5. Data comes from MT5 through the GoldBug indicator export and the GB_Bridge EA, so it works for any symbol your broker offers: forex, gold and silver, crypto CFDs (BTCUSD, ETHUSD), and index CFDs (NAS100/US100/USTEC, US500/SPX500, US30/DJ30).

```bash
GB entry_timer          # countdown + window per asset class
GB scanner              # which symbols are Ready at this decision
GB plan US500           # one symbol: triggered or not, and why
```

## Steps
1. Run `GB entry_timer`. Say the countdown to the next M15 decision and
   whether the window is open for forex/metals, indices and crypto.
2. If the user names a symbol, run `GB plan SYMBOL`. Ready = triggered. If it
   prints "No Ready setup", repeat the status and reason (e.g. Preview: live
   candle, not closed yet).
3. Triggered and the window is open: hand off to /gb-exit.

## Rules
- Window times live in `config/settings.json` under `entry_timer`
  (`asset_classes` overrides per class). Report what it says; don't guess.
- It never places an order.
