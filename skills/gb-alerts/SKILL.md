---
name: gb-alerts
description: >-
  Price Alerts for MT5 symbols. Sets, lists and deletes price alerts (above or
  below a level) on any scanner symbol: forex, gold, crypto, NASDAQ, S&P 500,
  Dow CFDs. Alerts ring once on the dashboard (sound and optional webhook) and
  sit beside the system alerts (Ready setups, stop moves due, news blackouts).
  Use when the user says "alert me when", "tell me if US30 hits", "watch my
  stop", "watch this level", "list my alerts", "delete that alert".
---

# gb-alerts

Adapted from `trader-alerts` (day-trader-skill, MIT). Prices come from MT5,
not delayed Yahoo quotes.

`GB` below means: `python "${CLAUDE_SKILL_DIR}/../gb-common/gb.py"` (use `python3` on Mac/Linux). Add `--source demo` to try it without MT5. Data comes from MT5 through the GoldBug indicator export and the GB_Bridge EA, so it works for any symbol your broker offers: forex, gold and silver, crypto CFDs (BTCUSD, ETHUSD), and index CFDs (NAS100/US100/USTEC, US500/SPX500, US30/DJ30).

```bash
GB alert add US30 above 44000 "range high"
GB alert add XAUUSD below 2620
GB alert list
GB alert delete <id>
GB alerts            # the panel: armed / fired alerts and the latest system alerts
```

## Steps
1. Use the exact symbol from `GB scanner` (broker names like US500.cash matter).
2. After a plan from /gb-exit, offer two alerts: the stop and the trail-start level.
3. The dashboard must be running for alerts to ring (`python -m gbsystem`).
   To get them on the phone, set `alerts.webhook_url` (Discord, Slack, ntfy).
