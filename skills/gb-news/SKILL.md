---
name: gb-news
description: >-
  News Monitor for MT5 symbols. Shows upcoming high-impact economic events
  (CPI, NFP, FOMC, central banks) and which forex, gold, crypto and index
  symbols are in a news blackout right now. US news blocks NAS100, US500, US30,
  gold and crypto too. Use when the user says "any news", "is there news on
  EURUSD", "what's on the calendar", "can I trade NAS100 now", "morning
  briefing", "why is this moving", or after /gb-scanner finds setups.
---

# gb-news

Adapted from `trader-news` (day-trader-skill, MIT), which reads stock
headlines and SEC 8-Ks. For forex, indices and crypto the market-moving news is
the economic calendar, so this skill reads that.

`GB` below means: `python "${CLAUDE_SKILL_DIR}/../gb-common/gb.py"` (use `python3` on Mac/Linux). Add `--source demo` to try it without MT5. Data comes from MT5 through the GoldBug indicator export and the GB_Bridge EA, so it works for any symbol your broker offers: forex, gold and silver, crypto CFDs (BTCUSD, ETHUSD), and index CFDs (NAS100/US100/USTEC, US500/SPX500, US30/DJ30).

```bash
GB news
GB news --json
```

Sources, merged: the calendar feed in `config/settings.json`, your own
`data/news_manual.csv` (time_utc,currency,impact,title,forecast,previous), and
JSON from the `fxmacrodata-calendar` or `economic-calendar-fetcher` skills
saved in `data/skills/calendar/`.

## Steps
1. Run `GB news`. Say which symbols are in a blackout now and why.
2. List the next high-impact events with their time and currency. Convert to
   the user's time zone (Chicago by default).
3. Mapping: a USD event affects USD pairs, XAUUSD, BTCUSD/ETHUSD and the US
   indices (NAS100, US500, US30). EUR affects EUR pairs and GER40, and so on.
4. If the feed is unreachable, say so and offer to add events to the manual CSV.
5. For the story behind a move, the `market-news-analyst` skill can help.

## Rules
- Blackout times come from config (30 min before, 15 after by default). Don't
  call a symbol safe inside one.
