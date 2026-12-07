---
name: gb-scanner
description: >-
  Chart Scanner for MT5 with GoldBug Ultimate 2. Lists every symbol the
  indicator scans (forex, gold, crypto, NASDAQ, S&P 500, Dow CFDs) with Ready
  setups first: side, status (Ready, Preview, Blocked, Watching), Matrix %,
  Time Lock arrows and the reason. Use when the user says "scan", "what's
  ready", "find me setups", "what is breaking out", "show the scanner",
  "build my watchlist", or at the start of a session before /gb-news.
---

# gb-scanner

Adapted from `trader-scanner` (day-trader-skill, MIT). That skill scans US
stocks on Yahoo data. This one reads what GoldBug Ultimate 2 already found in MT5.

`GB` below means: `python "${CLAUDE_SKILL_DIR}/../gb-common/gb.py"` (use `python3` on Mac/Linux). Add `--source demo` to try it without MT5. Data comes from MT5 through the GoldBug indicator export and the GB_Bridge EA, so it works for any symbol your broker offers: forex, gold and silver, crypto CFDs (BTCUSD, ETHUSD), and index CFDs (NAS100/US100/USTEC, US500/SPX500, US30/DJ30).

```bash
GB scanner          # table of setups, best first
GB scanner --json   # the same, machine-readable
```

## Steps
1. Run `GB scanner`. If it prints a note that the export or account file is
   missing or stale, tell the user which MT5 piece to start (the patched
   indicator or GB_Bridge), and stop.
2. Report the **Ready** rows first: symbol, BUY/SELL, the Matrix %, and the
   reason, exactly as printed. Then mention Preview rows (candle not closed
   yet) and Blocked rows (the reason says why: extended, late, spread...).
3. Group by asset class when it helps: forex, metals, crypto, indices.
4. For each Ready symbol the user cares about, hand off to /gb-news, then /gb-exit.

## Rules
- Never invent a setup. A symbol is Ready only if the indicator says so.
- The scanner symbol list is set in the indicator input `InpSymbols`. To add
  US500, US30 or BTCUSD, add them there (exact broker names) and re-attach.
