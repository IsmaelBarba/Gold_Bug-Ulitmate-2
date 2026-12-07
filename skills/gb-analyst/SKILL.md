---
name: gb-analyst
description: >-
  Learning Analyst for MT5 trading. Builds the journal from the account's
  closed deals and reports win rate, profit factor, expectancy in R, average
  win and loss, worst losing streak, and results by symbol, hour and weekday,
  with plain lessons (which symbol or hour is losing). Exports trades.csv for
  the weekly-performance-digest and trade-performance-coach skills. Use when
  the user says "how am I doing", "review my trades", "what should I fix",
  "weekly review", "my win rate", "which pairs lose", "journal".
---

# gb-analyst

Adapted from `trader-analyst` (day-trader-skill, MIT). That skill reads
company earnings from SEC filings. Forex, crypto and index CFDs have no company
earnings, so this skill studies the thing that matters most here: your own trades.
For a US stock or ETF, the original `trader-analyst` still works.

`GB` below means: `python "${CLAUDE_SKILL_DIR}/../gb-common/gb.py"` (use `python3` on Mac/Linux). Add `--source demo` to try it without MT5. Data comes from MT5 through the GoldBug indicator export and the GB_Bridge EA, so it works for any symbol your broker offers: forex, gold and silver, crypto CFDs (BTCUSD, ETHUSD), and index CFDs (NAS100/US100/USTEC, US500/SPX500, US30/DJ30).

```bash
GB analyst            # stats, lessons, results by symbol
GB analyst --json     # includes every trade
```

## Steps
1. Run `GB analyst`. Report win rate, profit factor, expectancy in R and the
   worst streak, then the lessons as printed.
2. Name the best and worst symbols. Group by asset class if the user trades
   several (forex, metals, crypto, indices).
3. For a deeper weekly review, point `weekly-performance-digest` or
   `trade-performance-coach` at `data/skills/exports/trades.csv`.

## Rules
- Expectancy in R needs the first stop of each trade, which the dashboard
  records while it runs. If it says "needs initial stops", say so.
- Every number comes from the run.
