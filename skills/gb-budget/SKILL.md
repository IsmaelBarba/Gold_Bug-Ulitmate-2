---
name: gb-budget
description: >-
  Budget Manager for MT5. Sizes a GoldBug trade in lots from the account's
  risk per trade and the symbol's real tick value (forex, gold, crypto and
  index CFDs all size correctly), and enforces the daily, weekly and monthly
  loss limits and the losing-streak pause. Use when the user says "how many
  lots", "size this trade", "how much can I risk", "how much have I lost
  today", "am I paused", "set my rules", or after /gb-timemachine.
---

# gb-budget

Adapted from `trader-budget` (day-trader-skill, MIT), which sizes whole
shares. MT5 trades in lots with a broker minimum and step, so sizing uses the
tick value and tick size GB_Bridge reports for each symbol.

`GB` below means: `python "${CLAUDE_SKILL_DIR}/../gb-common/gb.py"` (use `python3` on Mac/Linux). Add `--source demo` to try it without MT5. Data comes from MT5 through the GoldBug indicator export and the GB_Bridge EA, so it works for any symbol your broker offers: forex, gold and silver, crypto CFDs (BTCUSD, ETHUSD), and index CFDs (NAS100/US100/USTEC, US500/SPX500, US30/DJ30).

```bash
GB budget             # day / week / month P&L vs limits, streak, new trades allowed?
GB plan BTCUSD        # lots and money at risk for one setup
```

## Steps
1. Run `GB budget`. Say whether new trades are allowed. If paused, say why
   (which limit, or the losing streak and until when).
2. Run `GB plan SYMBOL`. Report the lots and the money at risk. If the size
   is 0, the stop is too wide for the minimum lot at this risk: say so, don't
   suggest a bigger risk.
3. Rules live in `config/settings.json`: `risk.risk_per_trade_pct`,
   `budget.max_daily_loss_pct` and so on. To change one, edit
   `config/settings.local.json` (personal, git-ignored) after the user agrees.
4. Next: /gb-risk.

## Rules
- Size never exceeds the risk per trade or what is left of today's loss limit.
- Nothing is placed by this skill.
